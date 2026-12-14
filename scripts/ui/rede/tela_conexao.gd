extends Control
## Tela de conexão: nome, IP e porta do servidor, ou criar um servidor nesta máquina.

const CENA_MENU := "res://scenes/ui/menu_principal.tscn"
const ARQUIVO_PREFERENCIAS := "user://rede.cfg"

var _nome: LineEdit
var _ip: LineEdit
var _porta: LineEdit
var _status: Label
var _botoes: Array[Button] = []
var _saindo := false


func _ready() -> void:
	var caixa := UiRede.montar_tela(self)
	UiRede.titulo(caixa, "JOGAR EM REDE LOCAL")
	var cfg := ConfigFile.new()
	cfg.load(ARQUIVO_PREFERENCIAS)
	_nome = UiRede.campo(caixa, "Seu nome:", cfg.get_value("rede", "nome", "Jogador"), "até 16 letras")
	_nome.max_length = Protocolo.TAM_NOME
	_ip = UiRede.campo(caixa, "IP do servidor:", cfg.get_value("rede", "ip", "127.0.0.1"), "ex.: 192.168.0.10")
	_porta = UiRede.campo(caixa, "Porta UDP:", str(cfg.get_value("rede", "porta", Protocolo.PORTA_PADRAO)))
	var ips := TransporteUDP.ips_locais()
	UiRede.rotulo(caixa, "IPs desta máquina: " + (", ".join(ips) if not ips.is_empty() else "nenhum encontrado"), 20)
	var l := UiRede.linha(caixa)
	_botoes.append(UiRede.botao(l, "Conectar", _on_conectar))
	_botoes.append(UiRede.botao(l, "Criar servidor aqui", _on_hospedar))
	_botoes.append(UiRede.botao(caixa, "Voltar ao menu", _on_voltar))
	_status = UiRede.rotulo(caixa, "", 22)
	if Rede.mensagem_erro != "":
		UiRede.mostrar_status(_status, Rede.mensagem_erro, true)
		Rede.mensagem_erro = ""
	Rede.conectado.connect(_on_conectado)
	Rede.desconectado.connect(_on_desconectado)
	_botoes[0].grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_voltar()


func _on_conectar() -> void:
	_salvar()
	var err := Rede.conectar(_ip.text, _porta_valor(), _nome.text)
	_depois_de_iniciar(err, "Conectando a %s:%d..." % [_ip.text.strip_edges(), _porta_valor()])


func _on_hospedar() -> void:
	_salvar()
	var err := Rede.hospedar(_porta_valor(), _nome.text)
	_depois_de_iniciar(err, "Abrindo servidor na porta UDP %d e conectando..." % _porta_valor())


func _depois_de_iniciar(err: Error, mensagem: String) -> void:
	if err != OK:
		UiRede.mostrar_status(_status, "Erro: %s" % error_string(err), true)
		return
	UiRede.mostrar_status(_status, mensagem)
	for b in _botoes.slice(0, 2):
		b.disabled = true


func _on_conectado() -> void:
	UiRede.mostrar_status(_status, "Conectado!")
	Rede.trocar_cena(Rede.CENA_SALAS)


func _on_desconectado(motivo: String) -> void:
	UiRede.mostrar_status(_status, motivo, true)
	for b in _botoes:
		b.disabled = false


func _on_voltar() -> void:
	if _saindo or GerenciadorCenas.em_transicao:
		return
	_saindo = true
	Rede.desconectar()
	GerenciadorCenas.trocar_cena(CENA_MENU)


func _porta_valor() -> int:
	var p := _porta.text.to_int()
	return p if p > 0 and p < 65536 else Protocolo.PORTA_PADRAO


func _salvar() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("rede", "nome", _nome.text.strip_edges())
	cfg.set_value("rede", "ip", _ip.text.strip_edges())
	cfg.set_value("rede", "porta", _porta_valor())
	cfg.save(ARQUIVO_PREFERENCIAS)
