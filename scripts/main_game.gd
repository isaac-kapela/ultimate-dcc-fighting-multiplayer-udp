extends Node2D
## Cena da luta. Funciona em três modos:
##   LOCAL: dois jogadores no mesmo teclado (original).
##   SERVIDOR: dentro de uma sala do servidor dedicado; inputs chegam da rede e
##             nada de tela/som/troca de cena acontece aqui.
##   CLIENTE: partida online; o estado vem do servidor (ver ClientePartida).

signal luta_encerrada(vencedor: int)
signal som_tocado(jogador: int, nome: String, variacao: float)

enum Modo { LOCAL, SERVIDOR, CLIENTE }

@export var fighters_scenes: Dictionary = {
	&"caniato": preload("res://scenes/Caniato.tscn"),
	&"gleiph": preload("res://scenes/Gleiph.tscn"),
	&"knop": preload("res://scenes/Knop.tscn"),
	&"victor": preload("res://scenes/Stroele.tscn"),
	&"stroele": preload("res://scenes/Stroele.tscn"),
}

const CENA_FIM := "res://scenes/ui/fim_luta.tscn"
@export var duracao_ko := 1.5
@export_range(0.05, 1.0) var camera_lenta := 0.35
@export_file("*.mp3", "*.ogg", "*.wav") var musica_arena := "res://assets/sons/lutaPrincipal.mp3"
@export_range(-40.0, 6.0, 0.5, "suffix:dB") var volume_musica_db := 0.0

@onready var spawn_p1: Marker2D = $SpawnP1
@onready var spawn_p2: Marker2D = $SpawnP2
@onready var camera: DynamicCamera = $Camera2D

var player1: FighterBase
var player2: FighterBase
var _luta_encerrada := false

var modo: Modo = Modo.LOCAL
## Servidor: ids dos personagens ["knop", "gleiph"] (no lugar de Partida) e as entradas da rede.
var ids_personagens: Array = []
var entradas_rede: Array = []
var hud: HudCombate = null
var _proximo_id_projetil := 1


func _ready() -> void:
	if modo == Modo.LOCAL and Rede.em_partida:
		modo = Modo.CLIENTE
	if modo == Modo.SERVIDOR:
		child_entered_tree.connect(_numerar_projetil)
	_instanciate_fighters()


func _instanciate_fighters() -> void:
	var origem: Array = ids_personagens if modo == Modo.SERVIDOR else [Partida.personagem_p1, Partida.personagem_p2]
	var id_p1 := StringName(str(origem[0]).to_lower().strip_edges())
	var id_p2 := StringName(str(origem[1]).to_lower().strip_edges())

	print("Spawnando -> P1: ", id_p1, " | P2: ", id_p2)

	var scene_p1: PackedScene = fighters_scenes.get(id_p1)
	var scene_p2: PackedScene = fighters_scenes.get(id_p2)

	if scene_p1:
		player1 = scene_p1.instantiate() as FighterBase
		add_child(player1)
		player1.global_position = spawn_p1.global_position
		player1.player_prefix = "p1_"
	else:
		push_warning("Cena não encontrada para P1: " + str(id_p1))

	if scene_p2:
		player2 = scene_p2.instantiate() as FighterBase
		add_child(player2)
		player2.global_position = spawn_p2.global_position
		player2.player_prefix = "p2_"
	else:
		push_warning("Cena não encontrada para P2: " + str(id_p2))

	if player1 and player2:
		player1.opponent = player2
		player2.opponent = player1
		
		player1.derrotado.connect(_on_lutador_derrotado)
		player2.derrotado.connect(_on_lutador_derrotado)

		if modo == Modo.SERVIDOR:
			_configurar_servidor()
			camera.player1 = player1
			camera.player2 = player2
			return  # servidor: sem HUD e sem música

		hud = HudCombate.new()
		add_child(hud)
		hud.configurar(player1, player2)
		print("MainGame: HUD criado")

		if modo == Modo.CLIENTE:
			var cliente := ClientePartida.new()
			cliente.name = "ClientePartida"
			add_child(cliente)
			cliente.configurar(player1, player2, Rede.meu_slot)

	# Trilha sonora
	print("MainGame: tocando música -> ", musica_arena)
	Audio.tocar_musica(musica_arena, 0.8, volume_musica_db)
		
	camera.player1 = player1
	camera.player2 = player2


func _configurar_servidor() -> void:
	var lutadores := [player1, player2]
	for i in 2:
		var l: FighterBase = lutadores[i]
		l.modo_rede = FighterBase.ModoRede.SERVIDOR
		l.entrada = entradas_rede[i]
		l.entrada_externa = true  # a sala avança as entradas antes da física
		l.som_tocado.connect(func(nome: String, variacao: float) -> void: som_tocado.emit(i + 1, nome, variacao))


## Servidor: dá um id de rede a cada projétil criado, para os snapshots.
func _numerar_projetil(no: Node) -> void:
	if no is ProjetilBase:
		no.set_meta("id_rede", _proximo_id_projetil)
		_proximo_id_projetil = (_proximo_id_projetil + 1) & 0xFFFF


func projeteis() -> Array:
	var r := []
	for no in get_children():
		if no is ProjetilBase and not no.is_queued_for_deletion():
			r.append(no)
	return r


func _on_lutador_derrotado(perdedor: FighterBase) -> void:
	if _luta_encerrada:
		return  
	_luta_encerrada = true
	if modo == Modo.SERVIDOR:
		# espera a animação de derrota e avisa a sala (sem câmera lenta: o
		# Engine.time_scale valeria para todas as salas do servidor)
		await get_tree().create_timer(duracao_ko).timeout
		luta_encerrada.emit(2 if perdedor.numero_jogador() == 1 else 1)
		return
	if modo == Modo.CLIENTE:
		# o resultado vem do servidor; aqui só o efeito. O HUD mostra o botão de voltar à sala.
		Audio.tocar_sfx("ko")
		Audio.parar_musica(1.0)
		Engine.time_scale = camera_lenta
		await get_tree().create_timer(duracao_ko, true, false, true).timeout
		Engine.time_scale = 1.0
		return
	Partida.registrar_derrota(perdedor.numero_jogador())
	Audio.tocar_sfx("ko")
	Audio.parar_musica(1.0)

	Engine.time_scale = camera_lenta
	await get_tree().create_timer(duracao_ko, true, false, true).timeout
	Engine.time_scale = 1.0
	GerenciadorCenas.trocar_cena(CENA_FIM)


func _exit_tree() -> void:
	Engine.time_scale = 1.0  
