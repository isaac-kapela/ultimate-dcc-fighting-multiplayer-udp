extends Node
## NetworkManager do cliente. Registrado como autoload "Rede".
##
## Guarda a conexão com o servidor (uma SessaoUDP), traduz as mensagens do
## protocolo em sinais para as telas e mostra o ping no canto da tela.
##
## Se o jogo for aberto com "-- --servidor", vira o servidor dedicado:
##   ./ultimate_dcc_fighting.x86_64 --headless -- --servidor --porta=7777

signal conectado
signal desconectado(motivo: String)
signal erro_recebido(mensagem: String)
signal lista_salas_recebida(salas: Array)
signal sala_atualizada(sala: Dictionary)
signal snapshot_recebido(snapshot: Dictionary)
signal evento_recebido(evento: Dictionary)
signal partida_encerrada(vencedor: int, motivo: int)

enum Estado { DESCONECTADO, CONECTANDO, CONECTADO }

const CENA_SERVIDOR := "res://scenes/rede/servidor.tscn"
const CENA_CONEXAO := "res://scenes/rede/tela_conexao.tscn"
const CENA_SALAS := "res://scenes/rede/tela_salas.tscn"
const CENA_SALA := "res://scenes/rede/tela_sala.tscn"
const CENA_LUTA := "res://scenes/main_game.tscn"

var estado := Estado.DESCONECTADO
var meu_id := 0
var meu_nome := ""
var meu_slot := 0          ## 1 ou 2 dentro da sala
var salas: Array = []      ## última lista recebida
var sala: Dictionary = {}  ## sala atual (vazio = fora de sala)
var em_partida := false
var ping_ms := -1
var mensagem_erro := ""    ## motivo da última queda, para a tela de conexão mostrar
var ip_servidor := ""
var porta_servidor := Protocolo.PORTA_PADRAO

var transporte := TransporteUDP.new()
var sessao: SessaoUDP = null

var _inicio_conexao_ms := 0
var _timeout_conexao_ms := 5000
var _ultimo_connect_ms := 0
var _ultimo_ping_ms := 0
var _historico_input: Array = []
var _pid_servidor := -1
var _rotulo_ping: Label


func _ready() -> void:
	if eh_servidor_dedicado():
		get_tree().change_scene_to_file.call_deferred(CENA_SERVIDOR)
		set_process(false)
		return
	var camada := CanvasLayer.new()
	camada.layer = 90
	add_child(camada)
	_rotulo_ping = Label.new()
	_rotulo_ping.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	_rotulo_ping.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_rotulo_ping.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_rotulo_ping.add_theme_font_size_override("font_size", 20)
	_rotulo_ping.add_theme_color_override("font_outline_color", Color.BLACK)
	_rotulo_ping.add_theme_constant_override("outline_size", 6)
	_rotulo_ping.visible = false
	camada.add_child(_rotulo_ping)


static func eh_servidor_dedicado() -> bool:
	return "--servidor" in OS.get_cmdline_user_args() or "--servidor" in OS.get_cmdline_args()


# ------------------------------------------------------------- conexão

func conectar(ip: String, porta: int, nome: String, timeout_ms: int = 5000) -> Error:
	desconectar(false)
	ip = ip.strip_edges()
	if not ip.is_valid_ip_address():
		ip = IP.resolve_hostname(ip, IP.TYPE_IPV4)
		if ip == "":
			return ERR_CANT_RESOLVE
	var err := transporte.abrir(0)
	if err != OK:
		return err
	ip_servidor = ip
	porta_servidor = porta
	meu_nome = nome.strip_edges().left(Protocolo.TAM_NOME)
	sessao = SessaoUDP.new(transporte, ip, porta)
	estado = Estado.CONECTANDO
	_inicio_conexao_ms = Time.get_ticks_msec()
	_timeout_conexao_ms = timeout_ms
	_enviar_connect()
	return OK


## Abre um servidor dedicado nesta máquina (outro processo, sem janela) e conecta nele.
func hospedar(porta: int, nome: String) -> Error:
	var exe := OS.get_executable_path()
	var args := PackedStringArray()
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(["--headless", "--", "--servidor", "--porta=%d" % porta])
	_matar_servidor()
	_pid_servidor = OS.create_process(exe, args)
	if _pid_servidor <= 0:
		_pid_servidor = -1
		return FAILED
	# o servidor leva um instante para abrir: o CONNECT é repetido até ele responder
	return conectar("127.0.0.1", porta, nome, 15000)


func hospedando() -> bool:
	return _pid_servidor > 0 and OS.is_process_running(_pid_servidor)


## Sai do modo online. Se este computador abriu o servidor, ele é encerrado.
func desconectar(encerrar_servidor: bool = true) -> void:
	if sessao and estado == Estado.CONECTADO:
		for i in 3:
			sessao.enviar(Protocolo.DISCONNECT)
	transporte.fechar()
	_resetar()
	if encerrar_servidor:
		_matar_servidor()


func _resetar() -> void:
	sessao = null
	estado = Estado.DESCONECTADO
	meu_id = 0
	meu_slot = 0
	salas = []
	sala = {}
	em_partida = false
	ping_ms = -1
	_historico_input.clear()


func _cair(motivo: String) -> void:
	var estava_online := estado != Estado.DESCONECTADO
	transporte.fechar()
	_resetar()
	Engine.time_scale = 1.0
	mensagem_erro = motivo
	push_warning("Rede: " + motivo)
	desconectado.emit(motivo)
	if estava_online and get_tree().current_scene and get_tree().current_scene.scene_file_path in [CENA_SALAS, CENA_SALA, CENA_LUTA]:
		trocar_cena(CENA_CONEXAO)


## Troca de cena esperando um fade em andamento terminar (o GerenciadorCenas
## ignora pedidos durante a transição, e uma mensagem da rede pode chegar nessa hora).
func trocar_cena(caminho: String) -> void:
	while GerenciadorCenas.em_transicao:
		await GerenciadorCenas.transicao_terminada
	GerenciadorCenas.trocar_cena(caminho)


func _matar_servidor() -> void:
	if _pid_servidor > 0 and OS.is_process_running(_pid_servidor):
		OS.kill(_pid_servidor)
	_pid_servidor = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		desconectar()


# ---------------------------------------------------------------- lobby

func pedir_salas() -> void:
	_enviar(Protocolo.LIST_ROOMS, PackedByteArray(), true)


func criar_sala(nome_sala: String) -> void:
	_enviar(Protocolo.CREATE_ROOM, Protocolo.escrever_nome(nome_sala.strip_edges()), true)


func entrar_sala(id_sala: int) -> void:
	_enviar(Protocolo.JOIN_ROOM, PackedByteArray([id_sala]), true)


func sair_sala() -> void:
	_enviar(Protocolo.LEAVE_ROOM, PackedByteArray(), true)
	sala = {}
	em_partida = false


func selecionar_personagem(indice: int, pronto: bool) -> void:
	_enviar(Protocolo.SELECT_CHAR, Protocolo.escrever_selecao(indice, pronto), true)


## Chamado pelo HUD no fim da luta online.
func sair_da_partida() -> void:
	em_partida = false
	trocar_cena(CENA_SALA if not sala.is_empty() else CENA_SALAS)


## Envia o input do tick junto com os anteriores (redundância contra perda).
func enviar_input(tick: int, bits: int) -> void:
	_historico_input.append(bits)
	if _historico_input.size() > Protocolo.JANELA_INPUT:
		_historico_input.pop_front()
	_enviar(Protocolo.INPUT, Protocolo.escrever_input(tick, _historico_input), false)


func _enviar(op: int, payload: PackedByteArray, confiavel: bool) -> void:
	if sessao and estado == Estado.CONECTADO:
		sessao.enviar(op, payload, confiavel)


func _enviar_connect() -> void:
	_ultimo_connect_ms = Time.get_ticks_msec()
	sessao.enviar(Protocolo.CONNECT, Protocolo.escrever_connect(meu_nome))


# ---------------------------------------------------------------- laço

func _process(_delta: float) -> void:
	_atualizar_rotulo()
	if estado == Estado.DESCONECTADO:
		return
	var agora := Time.get_ticks_msec()
	for r in transporte.receber():
		if sessao == null:
			return
		if r[1] != sessao.ip or r[2] != sessao.porta:
			continue  # só aceitamos pacotes do servidor
		for m in sessao.receber(r[0]):
			_tratar(m[0], m[1])
			if sessao == null:
				return
	match estado:
		Estado.CONECTANDO:
			if agora - _inicio_conexao_ms > _timeout_conexao_ms:
				_cair("O servidor %s:%d não respondeu" % [ip_servidor, porta_servidor])
			elif agora - _ultimo_connect_ms >= Protocolo.INTERVALO_CONNECT_MS:
				_enviar_connect()
		Estado.CONECTADO:
			if not sessao.atualizar():
				_cair("Conexão perdida: " + sessao.motivo_queda)
				return
			if agora - _ultimo_ping_ms >= Protocolo.INTERVALO_PING_MS:
				_ultimo_ping_ms = agora
				sessao.enviar(Protocolo.PING, Protocolo.escrever_u32(agora))


func _tratar(op: int, p: PackedByteArray) -> void:
	match op:
		Protocolo.ACCEPT:
			var d := Protocolo.ler_accept(p)
			if d.is_empty() or estado != Estado.CONECTANDO:
				return
			meu_id = d.id
			estado = Estado.CONECTADO
			mensagem_erro = ""
			conectado.emit()
		Protocolo.REJECT:
			_cair("Servidor recusou: " + Protocolo.texto_erro(p[0] if p.size() > 0 else 0))
		Protocolo.DISCONNECT:
			_cair("O servidor encerrou a conexão")
		Protocolo.PONG:
			var t := Protocolo.ler_u32(p)
			if t >= 0:
				ping_ms = (Time.get_ticks_msec() - t) & 0xFFFFFFFF
		Protocolo.ROOM_LIST:
			salas = Protocolo.ler_lista_salas(p)
			lista_salas_recebida.emit(salas)
		Protocolo.ROOM_STATE:
			var s := Protocolo.ler_estado_sala(p)
			if s.is_empty():
				return
			sala = s
			meu_slot = 1 if s.jogadores[0].presente and s.jogadores[0].id == meu_id else 2
			sala_atualizada.emit(sala)
		Protocolo.ERROR:
			erro_recebido.emit(Protocolo.texto_erro(p[0] if p.size() > 0 else 0))
		Protocolo.MATCH_START:
			var d := Protocolo.ler_match_start(p)
			if d.is_empty():
				return
			Partida.personagem_p1 = Protocolo.PERSONAGENS[d.p1]
			Partida.personagem_p2 = Protocolo.PERSONAGENS[d.p2]
			Partida.nova_luta()
			meu_slot = d.slot
			em_partida = true
			_historico_input.clear()
			trocar_cena(CENA_LUTA)
		Protocolo.SNAPSHOT:
			if em_partida:
				var s := Protocolo.ler_snapshot(p)
				if not s.is_empty():
					snapshot_recebido.emit(s)
		Protocolo.EVENT:
			var e := Protocolo.ler_evento(p)
			if not e.is_empty():
				evento_recebido.emit(e)
		Protocolo.MATCH_END:
			var d := Protocolo.ler_fim(p)
			if not d.is_empty():
				partida_encerrada.emit(d.vencedor, d.motivo)


func _atualizar_rotulo() -> void:
	if _rotulo_ping == null:
		return
	_rotulo_ping.visible = estado == Estado.CONECTADO
	if not _rotulo_ping.visible:
		return
	var texto := "Ping: %s" % ("..." if ping_ms < 0 else "%d ms" % ping_ms)
	if em_partida:
		var cliente: Node = get_tree().current_scene.get_node_or_null("ClientePartida") if get_tree().current_scene else null
		if cliente:
			texto += "  |  correções: %d (erro médio %.1f px)" % [cliente.correcoes, cliente.erro_medio]
	texto += "  |  reenvios: %d" % sessao.reenvios
	if hospedando():
		texto += "  |  servidor nesta máquina"
	_rotulo_ping.text = texto
