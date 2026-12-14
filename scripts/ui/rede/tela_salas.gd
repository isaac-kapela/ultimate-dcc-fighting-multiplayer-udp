extends Control
## Lobby: lista de salas do servidor, criar sala ou entrar numa existente.

var _lista: ItemList
var _nome_sala: LineEdit
var _status: Label
var _ids: Array = []
var _saindo := false


func _ready() -> void:
	var caixa := UiRede.montar_tela(self, 820)
	UiRede.titulo(caixa, "SALAS")
	UiRede.rotulo(caixa, "Conectado como %s em %s:%d" % [Rede.meu_nome, Rede.ip_servidor, Rede.porta_servidor], 20)
	_lista = ItemList.new()
	_lista.custom_minimum_size.y = 260
	_lista.add_theme_font_size_override("font_size", 24)
	_lista.item_activated.connect(func(_i: int) -> void: _on_entrar())
	caixa.add_child(_lista)
	var l1 := UiRede.linha(caixa)
	UiRede.botao(l1, "Entrar na sala", _on_entrar)
	UiRede.botao(l1, "Atualizar", Rede.pedir_salas)
	_nome_sala = UiRede.campo(caixa, "Nova sala:", "", "nome da sala (opcional)")
	_nome_sala.max_length = Protocolo.TAM_NOME
	_nome_sala.text_submitted.connect(func(_t: String) -> void: _on_criar())
	var l2 := UiRede.linha(caixa)
	UiRede.botao(l2, "Criar sala", _on_criar)
	UiRede.botao(l2, "Desconectar", _on_desconectar)
	_status = UiRede.rotulo(caixa, "", 22)
	Rede.lista_salas_recebida.connect(_preencher)
	Rede.sala_atualizada.connect(_on_sala)
	Rede.erro_recebido.connect(func(m: String) -> void: UiRede.mostrar_status(_status, m, true))
	if not Rede.sala.is_empty():
		Rede.sair_sala()
	_preencher(Rede.salas)
	Rede.pedir_salas()


func _preencher(salas: Array) -> void:
	_lista.clear()
	_ids.clear()
	for s in salas:
		_lista.add_item("#%d  %s   (%d/2)  %s" % [s.id, s.nome, s.ocupantes, Protocolo.NOMES_ESTADO_SALA[s.estado]])
		_ids.append(s.id)
		if s.ocupantes >= 2 or s.estado == Protocolo.SALA_LUTA:
			_lista.set_item_disabled(_lista.item_count - 1, true)
	if salas.is_empty():
		UiRede.mostrar_status(_status, "Nenhuma sala ainda. Crie uma!")


func _on_entrar() -> void:
	var sel := _lista.get_selected_items()
	if sel.is_empty():
		UiRede.mostrar_status(_status, "Escolha uma sala na lista", true)
		return
	Rede.entrar_sala(_ids[sel[0]])


func _on_criar() -> void:
	Rede.criar_sala(_nome_sala.text)


func _on_sala(_sala: Dictionary) -> void:
	if _saindo:
		return  # vários ROOM_STATE seguidos: troca de cena uma vez só
	_saindo = true
	Rede.trocar_cena(Rede.CENA_SALA)


func _on_desconectar() -> void:
	Rede.desconectar()
	Rede.trocar_cena(Rede.CENA_CONEXAO)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_desconectar()
