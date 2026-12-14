extends Control
const CENA_JOGAR := "res://scenes/ui/selecao_personagem.tscn"
const CENA_INSTRUCOES := "res://scenes/ui/instrucoes.tscn"
const CENA_CREDITOS := "res://scenes/ui/creditos.tscn"
const CENA_ONLINE := "res://scenes/rede/tela_conexao.tscn"

@onready var botoes: Array[Button] = [$Opcoes/Jogar, $Opcoes/Instrucoes, $Opcoes/Creditos, $Opcoes/Sair]

var _escolheu := false


func _ready() -> void:
	_criar_botao_online()
	botoes[0].grab_focus()
	GerenciadorCenas.tocar_musica_da_cena(scene_file_path)


## Cria "JOGAR ONLINE" logo abaixo de "JOGAR", com o mesmo visual (cópia sem os sinais).
func _criar_botao_online() -> void:
	var jogar: Button = botoes[0]
	var online: Button = jogar.duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS)
	online.name = "JogarOnline"
	online.text = "JOGAR ONLINE"
	jogar.get_parent().add_child(online)
	jogar.get_parent().move_child(online, jogar.get_index() + 1)
	online.pressed.connect(_on_jogar_online_pressed)
	botoes.insert(1, online)
	# navegação pelas setas: Jogar -> Jogar Online -> Instruções
	online.focus_neighbor_top = online.get_path_to(jogar)
	online.focus_neighbor_bottom = online.get_path_to(botoes[2])
	jogar.focus_neighbor_bottom = jogar.get_path_to(online)
	botoes[2].focus_neighbor_top = botoes[2].get_path_to(online)
	# um botão a mais: sobe o bloco de opções para continuar cabendo na tela
	var opcoes := jogar.get_parent() as Control
	opcoes.offset_top -= 90.0


func _on_jogar_online_pressed() -> void:
	if _pode_escolher():
		GerenciadorCenas.trocar_cena(CENA_ONLINE)


func _unhandled_input(event: InputEvent) -> void:
	if _escolheu:
		return
	if event.is_action_pressed("p1_up"):
		_mover_selecao(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("p1_down"):
		_mover_selecao(1)
		get_viewport().set_input_as_handled()


func _mover_selecao(direcao: int) -> void:
	var atual := botoes.find(get_viewport().gui_get_focus_owner())
	if atual == -1:
		atual = 0
	botoes[(atual + direcao + botoes.size()) % botoes.size()].grab_focus()


func _pode_escolher() -> bool:
	if _escolheu or GerenciadorCenas.em_transicao:
		return false
	_escolheu = true
	return true


func _on_jogar_pressed() -> void:
	if _pode_escolher():
		GerenciadorCenas.trocar_cena(CENA_JOGAR)


func _on_instrucoes_pressed() -> void:
	if _pode_escolher():
		GerenciadorCenas.trocar_cena(CENA_INSTRUCOES)


func _on_creditos_pressed() -> void:
	if _pode_escolher():
		GerenciadorCenas.trocar_cena(CENA_CREDITOS)


func _on_sair_pressed() -> void:
	if _pode_escolher():
		get_tree().quit()
