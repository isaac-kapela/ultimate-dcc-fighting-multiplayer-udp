class_name ServidorJogo
extends Node
## Servidor dedicado: roda sem janela, com o mesmo executável do jogo.
##   godot --headless --path . -- --servidor [--porta=7777] [--perda=0.2] [--latencia=50]
##
## Um único socket UDP atende todos os jogadores; cada um é identificado pelo
## par IP:porta de origem e tem sua própria SessaoUDP (sequência, ACKs, reenvios).
## Gerencia sessões, salas e desconexões; a luta de cada sala roda em SalaServidor.

## Jogador conectado (uma sessão).
class Jogador extends RefCounted:
	var id := 0
	var nome := ""
	var sessao: SessaoUDP
	var sala = null   # SalaServidor ou null
	var slot := 0     # 1 ou 2 dentro da sala

	func enviar(op: int, payload: PackedByteArray = PackedByteArray(), confiavel: bool = false) -> void:
		sessao.enviar(op, payload, confiavel)


var porta := Protocolo.PORTA_PADRAO
var transporte := TransporteUDP.new()
var jogadores := {}   # "ip:porta" -> Jogador
var salas := {}       # id -> SalaServidor

var _proximo_id_jogador := 1
var _proximo_id_sala := 1
var _ultimo_relatorio_ms := 0


func _ready() -> void:
	porta = int(Protocolo.argumento("porta", str(porta)))
	porta = int(get_meta("porta", porta))
	transporte.perda_simulada = float(Protocolo.argumento("perda", "0"))
	transporte.latencia_simulada_ms = int(Protocolo.argumento("latencia", "0"))
	var err := transporte.abrir(porta)
	if err != OK:
		printerr("Servidor: não foi possível abrir a porta UDP %d (%s)" % [porta, error_string(err)])
		get_tree().quit(1)
		return
	Engine.max_fps = 120
	_log("ouvindo na porta UDP %d | IPs: %s | protocolo v%d" % [porta, ", ".join(TransporteUDP.ips_locais()), Protocolo.VERSAO])
	if transporte.perda_simulada > 0 or transporte.latencia_simulada_ms > 0:
		_log("simulando %d%% de perda e %d ms de latência" % [int(transporte.perda_simulada * 100), transporte.latencia_simulada_ms])


func _process(_delta: float) -> void:
	for r in transporte.receber():
		_tratar_pacote(r[0], r[1], r[2])
	for chave in jogadores.keys():
		var j: Jogador = jogadores.get(chave)
		if j and not j.sessao.atualizar():
			_remover(j, j.sessao.motivo_queda)
	var agora := Time.get_ticks_msec()
	if agora - _ultimo_relatorio_ms > 10000 and not jogadores.is_empty():
		_ultimo_relatorio_ms = agora
		_log("%d jogador(es), %d sala(s) | enviados %d pacotes (%d KB) | recebidos %d (%d KB) | descartados %d" % [
			jogadores.size(), salas.size(), transporte.pacotes_enviados, transporte.bytes_enviados / 1024,
			transporte.pacotes_recebidos, transporte.bytes_recebidos / 1024, transporte.pacotes_descartados])


func _tratar_pacote(pacote: PackedByteArray, ip: String, porta_origem: int) -> void:
	var chave := "%s:%d" % [ip, porta_origem]
	var j: Jogador = jogadores.get(chave)
	if j == null:
		if SessaoUDP.opcode_de(pacote) == Protocolo.CONNECT:
			_nova_conexao(pacote, ip, porta_origem)
		return  # pacote de quem não está conectado: ignora
	for m in j.sessao.receber(pacote):
		_tratar_mensagem(j, m[0], m[1])
		if not jogadores.has(chave):
			return


func _nova_conexao(pacote: PackedByteArray, ip: String, porta_origem: int) -> void:
	var sessao := SessaoUDP.new(transporte, ip, porta_origem)
	var msgs := sessao.receber(pacote)
	if msgs.is_empty():
		return
	var d := Protocolo.ler_connect(msgs[0][1])
	var erro := 0
	if d.is_empty() or d.versao != Protocolo.VERSAO:
		erro = Protocolo.ERRO_VERSAO
	elif jogadores.size() >= Protocolo.MAX_JOGADORES:
		erro = Protocolo.ERRO_SERVIDOR_CHEIO
	if erro != 0:
		sessao.enviar(Protocolo.REJECT, PackedByteArray([erro]))
		_log("recusou %s: %s" % [sessao.chave(), Protocolo.texto_erro(erro)])
		return
	var j := Jogador.new()
	j.id = _novo_id_jogador()
	j.nome = d.nome if d.nome.strip_edges() != "" else "Jogador %d" % j.id
	j.sessao = sessao
	jogadores[sessao.chave()] = j
	j.enviar(Protocolo.ACCEPT, Protocolo.escrever_accept(j.id), true)
	_enviar_lista(j)
	_log("%s (id %d) conectou de %s" % [j.nome, j.id, sessao.chave()])


func _tratar_mensagem(j: Jogador, op: int, p: PackedByteArray) -> void:
	match op:
		Protocolo.DISCONNECT:
			_remover(j, "saiu")
		Protocolo.PING:
			j.enviar(Protocolo.PONG, p)
		Protocolo.LIST_ROOMS:
			_enviar_lista(j)
		Protocolo.CREATE_ROOM:
			if j.sala:
				j.enviar(Protocolo.ERROR, PackedByteArray([Protocolo.ERRO_JA_EM_SALA]), true)
			elif salas.size() >= Protocolo.MAX_SALAS:
				j.enviar(Protocolo.ERROR, PackedByteArray([Protocolo.ERRO_LIMITE_SALAS]), true)
			else:
				var nome := Protocolo.ler_texto(p, 0) if p.size() >= Protocolo.TAM_NOME else ""
				var sala := SalaServidor.new()
				sala.id = _novo_id_sala()
				sala.nome_sala = nome if nome.strip_edges() != "" else "Sala de %s" % j.nome
				sala.name = "Sala%d" % sala.id
				salas[sala.id] = sala
				add_child(sala)
				sala.entrar(j)
				_log("%s criou a sala #%d \"%s\"" % [j.nome, sala.id, sala.nome_sala])
				_divulgar_lista()
		Protocolo.JOIN_ROOM:
			if p.size() < 1:
				return
			var sala: SalaServidor = salas.get(p[0])
			var erro := 0
			if j.sala:
				erro = Protocolo.ERRO_JA_EM_SALA
			elif sala == null:
				erro = Protocolo.ERRO_SALA_INEXISTENTE
			elif sala.estado == Protocolo.SALA_LUTA:
				erro = Protocolo.ERRO_SALA_EM_JOGO
			elif not sala.entrar(j):
				erro = Protocolo.ERRO_SALA_CHEIA
			if erro != 0:
				j.enviar(Protocolo.ERROR, PackedByteArray([erro]), true)
				_enviar_lista(j)
			else:
				_log("%s entrou na sala #%d" % [j.nome, sala.id])
				_divulgar_lista()
		Protocolo.LEAVE_ROOM:
			_sair_da_sala(j)
			_enviar_lista(j)
		Protocolo.SELECT_CHAR:
			var d := Protocolo.ler_selecao(p)
			if j.sala and not d.is_empty():
				if d.personagem != Protocolo.SEM_PERSONAGEM and d.personagem >= Protocolo.PERSONAGENS.size():
					j.enviar(Protocolo.ERROR, PackedByteArray([Protocolo.ERRO_PERSONAGEM_INVALIDO]), true)
				else:
					j.sala.selecionar(j, d.personagem, d.pronto)
		Protocolo.INPUT:
			if j.sala:
				var d := Protocolo.ler_input(p)
				if not d.is_empty():
					j.sala.receber_input(j, d.tick, d.bits)


func _sair_da_sala(j: Jogador) -> void:
	var sala: SalaServidor = j.sala
	if sala == null:
		return
	sala.sair(j)
	_log("%s saiu da sala #%d" % [j.nome, sala.id])
	if sala.vazia():
		salas.erase(sala.id)
		sala.queue_free()
		_log("sala #%d fechada" % sala.id)
	_divulgar_lista()


func _remover(j: Jogador, motivo: String) -> void:
	var chave := j.sessao.chave()
	if not jogadores.has(chave):
		return
	_log("%s (id %d) desconectou: %s" % [j.nome, j.id, motivo])
	jogadores.erase(chave)
	_sair_da_sala(j)


func _lista_salas() -> Array:
	var r := []
	for id in salas:
		var s: SalaServidor = salas[id]
		r.append({"id": id, "nome": s.nome_sala, "ocupantes": s.ocupantes(), "estado": s.estado})
	return r


func _enviar_lista(j: Jogador) -> void:
	j.enviar(Protocolo.ROOM_LIST, Protocolo.escrever_lista_salas(_lista_salas()), true)


## Manda a lista atualizada para quem está no lobby (fora de sala).
func _divulgar_lista() -> void:
	var payload := Protocolo.escrever_lista_salas(_lista_salas())
	for chave in jogadores:
		var j: Jogador = jogadores[chave]
		if j.sala == null:
			j.enviar(Protocolo.ROOM_LIST, payload, true)


func _novo_id_jogador() -> int:
	var ids := {}
	for chave in jogadores:
		ids[jogadores[chave].id] = true
	while ids.has(_proximo_id_jogador) or _proximo_id_jogador == 0:
		_proximo_id_jogador = (_proximo_id_jogador % 255) + 1
	var id := _proximo_id_jogador
	_proximo_id_jogador = (_proximo_id_jogador % 255) + 1
	return id


func _novo_id_sala() -> int:
	while salas.has(_proximo_id_sala) or _proximo_id_sala == 0:
		_proximo_id_sala = (_proximo_id_sala % 255) + 1
	var id := _proximo_id_sala
	_proximo_id_sala = (_proximo_id_sala % 255) + 1
	return id


func _log(texto: String) -> void:
	print("[servidor %s] %s" % [Time.get_time_string_from_system(), texto])
