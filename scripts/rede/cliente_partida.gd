class_name ClientePartida
extends Node
## Lado do cliente numa luta online. Fica como filho do main_game.
##
## Cada tick (60/s):
##   1. lê o teclado (controles do P1: WASD, C, V, X) e envia o INPUT ao servidor;
##   2. o próprio lutador simula o movimento na hora (PREDIÇÃO), sem esperar o servidor;
## A cada SNAPSHOT (30/s):
##   3. vida, especial e K.O. vêm sempre do servidor (ele é a autoridade);
##   4. a posição prevista é comparada com a do servidor no mesmo tick de input
##      e corrigida aos poucos (RECONCILIAÇÃO);
## Todo frame:
##   5. o adversário é desenhado ATRASO_INTERP ticks no passado, interpolando entre
##      dois snapshots (INTERPOLAÇÃO), o que esconde a chegada irregular dos pacotes.

## Atraso da interpolação em ticks (4 ticks ≈ 67 ms ≈ 2 snapshots).
const ATRASO_INTERP := 4.0
## Erro (em pixels) a partir do qual a correção é imediata em vez de suave.
const ERRO_TELEPORTE := 64.0
const ERRO_MINIMO := 1.5
const FATOR_CORRECAO := 0.25
const ESTADOS_ATINGIDO := [FighterBase.State.HIT, FighterBase.State.AIR_HIT, FighterBase.State.DEAD]

var meu_slot := 1
var tick := 0
var correcoes := 0      ## quantas vezes a predição precisou ser corrigida
var erro_medio := 0.0   ## erro médio da predição, em pixels

var _lutadores: Array = []
var _local: FighterBase
var _entrada := EntradaTeclado.new("p1_")
var _historico_pos := {}      # tick de input -> posição prevista depois dele
var _snapshots: Array = []    # ordenados por tick
var _relogio := -1.0          # tick do servidor que está sendo desenhado
var _anim_seq_vista := [-1, -1]
var _ko := [false, false]
var _projeteis := {}          # id -> nó


func configurar(p1: FighterBase, p2: FighterBase, slot: int) -> void:
	_lutadores = [p1, p2]
	meu_slot = slot
	_local = _lutadores[slot - 1]
	var remoto: FighterBase = _lutadores[2 - slot]
	_local.modo_rede = FighterBase.ModoRede.PREDITO
	_local.entrada = _entrada
	_local.entrada_externa = true
	remoto.modo_rede = FighterBase.ModoRede.MARIONETE
	remoto.entrada = EntradaJogador.new()
	remoto.entrada_externa = true


func _ready() -> void:
	process_physics_priority = -10  # roda antes da física dos lutadores
	Rede.snapshot_recebido.connect(_on_snapshot)
	Rede.evento_recebido.connect(_on_evento)
	Rede.partida_encerrada.connect(_on_partida_encerrada)


func _physics_process(_delta: float) -> void:
	if _local == null:
		return
	# posição prevista depois do input do tick anterior
	_historico_pos[tick - 1] = _local.global_position
	_historico_pos.erase(tick - 120)
	_entrada.avancar()
	Rede.enviar_input(tick, _entrada.bits)
	tick += 1


func _process(delta: float) -> void:
	if _snapshots.is_empty():
		return
	# o relógio anda em tempo real (mesmo na câmera lenta do K.O.) e é puxado
	# devagar para ficar ATRASO_INTERP ticks atrás do snapshot mais novo
	var ideal: float = _snapshots[-1].tick - ATRASO_INTERP
	_relogio += delta / maxf(Engine.time_scale, 0.01) * Protocolo.TICK_RATE
	if absf(_relogio - ideal) > 15.0:
		_relogio = ideal
	else:
		_relogio = lerpf(_relogio, ideal, 0.05)

	var par := _snapshots_ao_redor(_relogio)
	var a: Dictionary = par[0]
	var b: Dictionary = par[1]
	var t := 0.0
	if b.tick > a.tick:
		t = clampf((_relogio - a.tick) / float(b.tick - a.tick), 0.0, 1.0)

	for i in 2:
		var l: FighterBase = _lutadores[i]
		if l.modo_rede != FighterBase.ModoRede.MARIONETE:
			continue
		var da: Dictionary = a.lutadores[i]
		var db: Dictionary = b.lutadores[i]
		l.global_position = Vector2(da.x, da.y).lerp(Vector2(db.x, db.y), t)
		_aplicar_visual(i, db if t >= 0.5 else da)
	_atualizar_projeteis(a, b, t)


# ------------------------------------------------------------ snapshots

func _on_snapshot(s: Dictionary) -> void:
	if not _snapshots.is_empty() and s.tick <= _snapshots[-1].tick:
		return  # atrasado ou repetido: a rede trocou a ordem
	_snapshots.append(s)
	if _snapshots.size() > 30:
		_snapshots.pop_front()
	if _relogio < 0.0:
		_relogio = s.tick - ATRASO_INTERP
	for i in 2:
		_aplicar_autoridade(i, s.lutadores[i])
	_reconciliar(s.lutadores[meu_slot - 1])


## Vida, especial e K.O.: sempre o valor do servidor.
func _aplicar_autoridade(i: int, d: Dictionary) -> void:
	var l: FighterBase = _lutadores[i]
	var vida: float = d.vida / 10.0
	if absf(l.health - vida) > 0.05:
		l.health = vida
		l.vida_mudou.emit(vida, l.max_health)
	var especial := float(d.especial)
	if absf(l.special_meter - especial) > 0.5:
		l.special_meter = especial
		l.especial_mudou.emit(especial, l.max_special)
	if d.estado == FighterBase.State.DEAD and not _ko[i]:
		_ko[i] = true
		l.modo_rede = FighterBase.ModoRede.MARIONETE
		l.current_state = FighterBase.State.DEAD
		l.derrotado.emit(l)


func _reconciliar(d: Dictionary) -> void:
	var servidor := Vector2(d.x, d.y)
	var atingido: bool = d.estado in ESTADOS_ATINGIDO
	if _ko[meu_slot - 1]:
		return
	if atingido and _local.modo_rede == FighterBase.ModoRede.PREDITO:
		# levou um golpe: o servidor controla o lutador até ele se recuperar
		_local.modo_rede = FighterBase.ModoRede.MARIONETE
		return
	if not atingido and _local.modo_rede == FighterBase.ModoRede.MARIONETE:
		# recuperou: volta a prever a partir da posição do servidor
		_local.modo_rede = FighterBase.ModoRede.PREDITO
		_local.global_position = servidor
		_local.velocity = Vector2.ZERO
		_local.current_state = d.estado as FighterBase.State
		_historico_pos.clear()
		return
	if _local.modo_rede != FighterBase.ModoRede.PREDITO or not _historico_pos.has(d.ack_tick):
		return
	# onde eu achava que estaria depois do input ack_tick × onde o servidor diz que estou
	var erro: Vector2 = servidor - _historico_pos[d.ack_tick]
	erro_medio = lerpf(erro_medio, erro.length(), 0.1)
	if erro.length() < ERRO_MINIMO:
		return
	correcoes += 1
	var correcao := erro if erro.length() > ERRO_TELEPORTE else erro * FATOR_CORRECAO
	_local.global_position += correcao
	for t in _historico_pos:
		_historico_pos[t] += correcao


## Estado, animação e lado para onde o lutador olha (só para quem é marionete).
func _aplicar_visual(i: int, d: Dictionary) -> void:
	var l: FighterBase = _lutadores[i]
	l.current_state = d.estado as FighterBase.State
	var sprite: Node2D = l.get_node("Sprite2D")
	var lado := -1.0 if d.flags & 1 else 1.0
	sprite.scale.x = absf(sprite.scale.x) * lado
	var nome: String = Protocolo.ANIMACOES[d.anim] if d.anim < Protocolo.ANIMACOES.size() else "idle"
	if d.anim_seq != _anim_seq_vista[i]:
		_anim_seq_vista[i] = d.anim_seq
		if l.anim_player.has_animation(nome):
			l.anim_player.stop()
			l.anim_player.play(nome)


# ------------------------------------------------------------ projéteis

func _atualizar_projeteis(a: Dictionary, b: Dictionary, t: float) -> void:
	var em_a := {}
	for p in a.projeteis:
		em_a[p.id] = p
	var vistos := {}
	for p in b.projeteis:
		vistos[p.id] = true
		var no := _projetil(p)
		if no == null:
			continue
		var destino := Vector2(p.x, p.y)
		no.global_position = Vector2(em_a[p.id].x, em_a[p.id].y).lerp(destino, t) if em_a.has(p.id) else destino
	for id in _projeteis.keys():
		if not vistos.has(id):
			if is_instance_valid(_projeteis[id]):
				_projeteis[id].queue_free()
			_projeteis.erase(id)


func _projetil(p: Dictionary) -> Node2D:
	if _projeteis.has(p.id):
		return _projeteis[p.id] if is_instance_valid(_projeteis[p.id]) else null
	var dono: FighterBase = _lutadores[(p.flags >> 1) & 1]
	if dono.projectile_scene == null:
		return null
	var no: Area2D = dono.projectile_scene.instantiate()
	get_parent().add_child(no)
	# só desenho: a posição vem do servidor (desligado depois do add_child,
	# porque ao entrar na árvore a Godot liga a física de quem tem _physics_process)
	no.set_physics_process(false)
	no.set_deferred("monitoring", false)
	no.set_deferred("monitorable", false)
	var sprite: Node2D = no.get_node("Sprite2D")
	sprite.scale.x = absf(sprite.scale.x) * (-1.0 if p.flags & 1 else 1.0)
	_projeteis[p.id] = no
	return no


# ------------------------------------------------------------ eventos

func _on_evento(e: Dictionary) -> void:
	if e.tipo == Protocolo.EVENTO_SOM and e.valor < Protocolo.SONS.size():
		Audio.tocar_sfx(Protocolo.SONS[e.valor], e.valor2 / 100.0)


func _on_partida_encerrada(vencedor: int, _motivo: int) -> void:
	# K.O. normal: o HUD já mostrou o resultado quando o snapshot trouxe DEAD.
	# Desistência (ou K.O. que não chegou a aparecer): mostra agora.
	if _ko[0] or _ko[1]:
		return
	var hud: HudCombate = get_parent().hud
	if hud:
		hud.mostrar_fim(vencedor)


## Devolve [a, b] com a.tick <= tick <= b.tick (ou os extremos).
func _snapshots_ao_redor(tick_alvo: float) -> Array:
	if tick_alvo <= _snapshots[0].tick:
		return [_snapshots[0], _snapshots[0]]
	for i in range(_snapshots.size() - 1, -1, -1):
		if _snapshots[i].tick <= tick_alvo:
			var prox: Dictionary = _snapshots[mini(i + 1, _snapshots.size() - 1)]
			return [_snapshots[i], prox]
	return [_snapshots[-1], _snapshots[-1]]
