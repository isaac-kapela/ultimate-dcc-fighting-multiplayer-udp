class_name SalaServidor
extends Node
## Uma sala do servidor: dois lugares, seleção de personagem e a luta autoritativa.
##
## A luta é a mesma cena main_game.tscn do jogo, em modo SERVIDOR, dentro de uma
## SubViewport. Cada SubViewport tem seu próprio World2D, então as lutas de salas
## diferentes não colidem entre si.
##
## A cada tick (60/s): manda snapshot (a cada 2 ticks) e aplica o próximo input de
## cada jogador. Esta sala vem antes da luta na árvore, então roda antes da física
## dos lutadores.

const CENA_LUTA := preload("res://scenes/main_game.tscn")
const MainGame := preload("res://scripts/main_game.gd")

var id := 0
var nome_sala := ""
var estado := Protocolo.SALA_ESPERANDO
var slots: Array = [null, null]          # ServidorJogo.Jogador
var personagens := [Protocolo.SEM_PERSONAGEM, Protocolo.SEM_PERSONAGEM]
var prontos := [false, false]

var _viewport: SubViewport = null
var _luta: Node2D = null
var _entradas: Array = []
var _tick := 0
var _encerrada := false


func ocupantes() -> int:
	return int(slots[0] != null) + int(slots[1] != null)


func vazia() -> bool:
	return ocupantes() == 0


func entrar(j) -> bool:
	var i := slots.find(null)
	if i < 0 or estado == Protocolo.SALA_LUTA:
		return false
	slots[i] = j
	j.sala = self
	j.slot = i + 1
	personagens[i] = Protocolo.SEM_PERSONAGEM
	prontos[i] = false
	_atualizar_estado()
	return true


func sair(j) -> void:
	var i := slots.find(j)
	if i < 0:
		return
	slots[i] = null
	j.sala = null
	j.slot = 0
	personagens[i] = Protocolo.SEM_PERSONAGEM
	prontos = [false, false]
	if estado == Protocolo.SALA_LUTA:
		# quem ficou vence por desistência
		_encerrar_luta(2 - i, Protocolo.MOTIVO_DESISTENCIA)
	_atualizar_estado()


func selecionar(j, personagem: int, pronto: bool) -> void:
	if estado != Protocolo.SALA_SELECAO:
		return
	var i := slots.find(j)
	if i < 0:
		return
	personagens[i] = personagem
	prontos[i] = pronto and personagem != Protocolo.SEM_PERSONAGEM
	if prontos[0] and prontos[1]:
		_iniciar_luta()
	else:
		_enviar_estado()


func receber_input(j, tick: int, bits: Array) -> void:
	if estado != Protocolo.SALA_LUTA:
		return
	var i := slots.find(j)
	if i >= 0:
		_entradas[i].receber(tick, bits)


# ------------------------------------------------------------- luta

func _iniciar_luta() -> void:
	estado = Protocolo.SALA_LUTA
	_tick = 0
	_encerrada = false
	_entradas = [EntradaRede.new(), EntradaRede.new()]
	_viewport = SubViewport.new()
	_viewport.disable_3d = true
	_viewport.size = Vector2i(1376, 736)
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	_luta = CENA_LUTA.instantiate()
	_luta.modo = MainGame.Modo.SERVIDOR
	_luta.ids_personagens = [Protocolo.PERSONAGENS[personagens[0]], Protocolo.PERSONAGENS[personagens[1]]]
	_luta.entradas_rede = _entradas
	_luta.luta_encerrada.connect(func(vencedor: int) -> void: _encerrar_luta(vencedor, Protocolo.MOTIVO_KO))
	_luta.som_tocado.connect(_on_som)
	_viewport.add_child(_luta)
	for i in 2:
		slots[i].enviar(Protocolo.MATCH_START, Protocolo.escrever_match_start(personagens[0], personagens[1], i + 1), true)
	_enviar_estado()
	print("[sala %d] luta começou: %s x %s" % [id, _luta.ids_personagens[0], _luta.ids_personagens[1]])


func _physics_process(_delta: float) -> void:
	if estado != Protocolo.SALA_LUTA or _luta == null:
		return
	if _tick % Protocolo.TICKS_POR_SNAPSHOT == 0:
		_enviar_snapshot()
	for e in _entradas:
		e.avancar()
	_tick += 1


func _enviar_snapshot() -> void:
	var p1: FighterBase = _luta.player1
	var p2: FighterBase = _luta.player2
	if p1 == null or p2 == null:
		return
	var lutadores := [_dados_lutador(p1, _entradas[0]), _dados_lutador(p2, _entradas[1])]
	var projeteis := []
	for pr in _luta.projeteis():
		var flags := (1 if pr.direction < 0 else 0) | (2 if pr.shooter == p2 else 0)
		projeteis.append({"id": pr.get_meta("id_rede", 0), "x": pr.global_position.x, "y": pr.global_position.y, "flags": flags})
	var payload := Protocolo.escrever_snapshot(_tick, lutadores, projeteis)
	_para_todos(Protocolo.SNAPSHOT, payload, false)


func _dados_lutador(l: FighterBase, entrada: EntradaRede) -> Dictionary:
	var sprite: Node2D = l.get_node("Sprite2D")
	var flags := (1 if sprite.scale.x < 0 else 0) | (2 if l.is_invincible else 0)
	return {
		"x": l.global_position.x, "y": l.global_position.y,
		"estado": l.current_state, "anim": maxi(Protocolo.ANIMACOES.find(l.anim_atual), 0),
		"anim_seq": l.anim_seq, "flags": flags,
		"vida": int(round(maxf(l.health, 0.0) * 10.0)),
		"especial": int(floor(l.special_meter)),
		"ack_tick": entrada.ultimo_tick_aplicado,
	}


func _on_som(jogador: int, nome: String, variacao: float) -> void:
	var indice := Protocolo.SONS.find(nome)
	if indice >= 0:
		_para_todos(Protocolo.EVENT, Protocolo.escrever_evento(Protocolo.EVENTO_SOM, jogador, indice, int(variacao * 100)), false)


func _encerrar_luta(vencedor: int, motivo: int) -> void:
	if _encerrada:
		return
	_encerrada = true
	_para_todos(Protocolo.MATCH_END, Protocolo.escrever_fim(vencedor, motivo), true)
	print("[sala %d] luta acabou: P%d venceu (%s)" % [id, vencedor, "K.O." if motivo == Protocolo.MOTIVO_KO else "desistência"])
	if _viewport:
		_viewport.queue_free()
	_viewport = null
	_luta = null
	_entradas = []
	prontos = [false, false]
	estado = Protocolo.SALA_ESPERANDO  # recalculado abaixo
	_atualizar_estado()


# ------------------------------------------------------------- estado

func _atualizar_estado() -> void:
	if estado != Protocolo.SALA_LUTA:
		estado = Protocolo.SALA_SELECAO if ocupantes() == 2 else Protocolo.SALA_ESPERANDO
	_enviar_estado()


func _enviar_estado() -> void:
	var jogadores := []
	for i in 2:
		var j = slots[i]
		jogadores.append({
			"presente": j != null, "id": j.id if j else 0, "nome": j.nome if j else "",
			"personagem": personagens[i], "pronto": prontos[i],
		})
	var payload := Protocolo.escrever_estado_sala({"id": id, "estado": estado, "nome": nome_sala, "jogadores": jogadores})
	_para_todos(Protocolo.ROOM_STATE, payload, true)


func _para_todos(op: int, payload: PackedByteArray, confiavel: bool) -> void:
	for j in slots:
		if j:
			j.enviar(op, payload, confiavel)
