extends Control
## Dentro da sala: cada jogador escolhe o próprio personagem e marca "pronto".
## Quando os dois estão prontos, o servidor manda MATCH_START e a luta abre.

var _titulo: Label
var _jogadores: Array[Label] = []
var _botoes_personagem: Array[Button] = []
var _pronto: Button
var _status: Label
var _escolha := Protocolo.SEM_PERSONAGEM


func _ready() -> void:
	if Rede.sala.is_empty():
		Rede.trocar_cena.call_deferred(Rede.CENA_SALAS)
		return
	var caixa := UiRede.montar_tela(self, 860)
	_titulo = UiRede.titulo(caixa, "")
	var l := UiRede.linha(caixa)
	for i in 2:
		var lbl := UiRede.rotulo(l, "", 26)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.custom_minimum_size.y = 90
		_jogadores.append(lbl)
	UiRede.rotulo(caixa, "Escolha seu personagem:", 24)
	var lp := UiRede.linha(caixa)
	for i in Protocolo.PERSONAGENS.size():
		var b := UiRede.botao(lp, Protocolo.NOMES_PERSONAGENS[i], _escolher.bind(i))
		b.toggle_mode = true
		_botoes_personagem.append(b)
	_pronto = UiRede.botao(caixa, "PRONTO!", _on_pronto, 32)
	_pronto.toggle_mode = true
	UiRede.botao(caixa, "Sair da sala", _on_sair)
	_status = UiRede.rotulo(caixa, "", 22)
	Rede.sala_atualizada.connect(_atualizar)
	Rede.erro_recebido.connect(func(m: String) -> void: UiRede.mostrar_status(_status, m, true))
	var eu: Dictionary = Rede.sala.jogadores[Rede.meu_slot - 1]
	_escolha = eu.personagem
	_atualizar(Rede.sala)


func _atualizar(sala: Dictionary) -> void:
	_titulo.text = "SALA #%d: %s" % [sala.id, sala.nome]
	for i in 2:
		var j: Dictionary = sala.jogadores[i]
		var texto := "P%d: " % (i + 1)
		if not j.presente:
			texto += "aguardando jogador..."
		else:
			texto += j.nome + (" (você)" if i == Rede.meu_slot - 1 else "")
			texto += "\n" + (Protocolo.NOMES_PERSONAGENS[j.personagem] if j.personagem < Protocolo.PERSONAGENS.size() else "escolhendo...")
			texto += "  ✔ PRONTO" if j.pronto else ""
		_jogadores[i].text = texto
	var eu: Dictionary = sala.jogadores[Rede.meu_slot - 1]
	_pronto.set_pressed_no_signal(eu.pronto)
	for i in _botoes_personagem.size():
		_botoes_personagem[i].set_pressed_no_signal(i == _escolha)
		_botoes_personagem[i].disabled = eu.pronto
	var completa: bool = sala.jogadores[0].presente and sala.jogadores[1].presente
	_pronto.disabled = not completa or _escolha == Protocolo.SEM_PERSONAGEM
	if not completa:
		UiRede.mostrar_status(_status, "Esperando o segundo jogador entrar na sala...")
	elif eu.pronto:
		UiRede.mostrar_status(_status, "Esperando o adversário ficar pronto...")
	else:
		UiRede.mostrar_status(_status, "Escolha o personagem e aperte PRONTO")


func _escolher(i: int) -> void:
	_escolha = i
	Rede.selecionar_personagem(i, false)
	_atualizar(Rede.sala)


func _on_pronto() -> void:
	Rede.selecionar_personagem(_escolha, _pronto.button_pressed)


func _on_sair() -> void:
	Rede.sair_sala()
	Rede.trocar_cena(Rede.CENA_SALAS)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_sair()
