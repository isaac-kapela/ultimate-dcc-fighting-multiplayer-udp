extends CharacterBody2D
class_name FighterBase

signal derrotado(lutador: FighterBase)
signal vida_mudou(atual: float, maximo: float)
signal especial_mudou(atual: float, maximo: float)
## Só no modo SERVIDOR: avisa que um som deve tocar nos clientes.
signal som_tocado(nome: String, variacao: float)

## LOCAL: jogo no mesmo teclado (comportamento original).
## SERVIDOR: simulação autoritativa no servidor; input vem da rede; sons viram eventos.
## PREDITO: lutador do próprio jogador no cliente; simula o movimento na hora (predição),
##          mas não causa nem recebe dano (quem decide é o servidor).
## MARIONETE: lutador que só mostra o estado recebido do servidor (sem simulação).
enum ModoRede { LOCAL, SERVIDOR, PREDITO, MARIONETE }

@export var player_prefix: String = "p1_"
@export var opponent: Node2D

@export var max_health: float = 100.0
@export var speed: float = 200.0
@export var jump_force: float = -600.0
@export var gravity: float = 980.0
@export var base_damage: float = 10.0
@export var hit_cooldown: float = 0.3 

# Especial (Projétil)
@export var projectile_scene: PackedScene
@export var special_damage: float = 25.0

var is_current_attack_finisher: bool = false
var is_invincible: bool = false
var health: float = max_health

# Barra de Especial[cite: 1]
var special_meter: float = 0.0
var max_special: float = 100.0
@export var base_special_gain: float = 15.0

enum State { IDLE, WALK, JUMP, ATTACK, AIR_ATTACK, HIT, AIR_HIT, DEAD }
var current_state: State = State.IDLE

var combo_step: int = 0

var modo_rede: ModoRede = ModoRede.LOCAL
## De onde vem o input. Se ninguém definir, o lutador lê o teclado com player_prefix.
var entrada: EntradaJogador = null
## true = quem criou a entrada chama entrada.avancar() antes da física (rede).
var entrada_externa := false
## Animação atual e contador de reinícios (vão no snapshot para os clientes).
var anim_atual := "idle"
var anim_seq := 0
@onready var combo_timer = $Timers/Combo_Timer
@onready var anim_player = $AnimationPlayer

func _ready():
	health = max_health
	vida_mudou.emit(health, max_health)
	especial_mudou.emit(special_meter, max_special)
	combo_timer.wait_time = 0.35
	combo_timer.one_shot = true
	combo_timer.timeout.connect(_on_combo_timer_timeout)
	collision_layer = 2 
	collision_mask = 1

func _physics_process(delta: float) -> void:
	if modo_rede == ModoRede.MARIONETE:
		return
	if entrada == null:
		entrada = EntradaTeclado.new(player_prefix)
	if not entrada_externa:
		entrada.avancar()

	if not is_on_floor():
		velocity.y += gravity * delta
		if current_state not in [State.ATTACK, State.AIR_ATTACK, State.HIT, State.AIR_HIT, State.DEAD]:
			current_state = State.JUMP
	elif current_state == State.JUMP:
		current_state = State.IDLE

	if current_state == State.DEAD:
		if is_on_floor():
			velocity.x = move_toward(velocity.x, 0, speed * delta * 4)
		move_and_slide()
		global_position.x = clamp(global_position.x, 45.0, 1331.0)
		return

	if current_state not in [State.HIT, State.AIR_HIT]:
		update_facing()

	match current_state:
		State.IDLE, State.WALK, State.JUMP:
			handle_movement()
			handle_combat_input()
		State.ATTACK, State.AIR_ATTACK:
			if is_on_floor():
				velocity.x = move_toward(velocity.x, 0, speed * delta * 4)
		State.HIT, State.AIR_HIT:
			if is_on_floor():
				velocity.x = move_toward(velocity.x, 0, speed * delta * 2)

	move_and_slide()
	global_position.x = clamp(global_position.x, 45.0, 1331.0)

func update_facing():
	if opponent and is_instance_valid(opponent):
		var diff_x = opponent.global_position.x - global_position.x
		if abs(diff_x) > 5.0:
			var facing = sign(diff_x)
			$Sprite2D.scale.x = abs($Sprite2D.scale.x) * facing
			$HitBoxes.scale.x = abs($HitBoxes.scale.x) * facing

func handle_movement():
	if not is_on_floor(): return
	
	if entrada.acabou_de_apertar("up"):
		velocity.y = jump_force
		current_state = State.JUMP
		_animar("jump")
		_som("pulo", 0.05)
		return

	var direction = entrada.eixo()
	if direction:
		velocity.x = direction * speed
		current_state = State.WALK
		if not opponent:
			var facing = sign(direction)
			$Sprite2D.scale.x = abs($Sprite2D.scale.x) * facing
			$HitBoxes.scale.x = abs($HitBoxes.scale.x) * facing
		_animar("walk")
	else:
		velocity.x = move_toward(velocity.x, 0, speed)
		current_state = State.IDLE
		_animar("idle")

func handle_combat_input():
	if entrada.acabou_de_apertar("punch"):
		execute_attack("soco")
	elif entrada.acabou_de_apertar("kick"):
		execute_attack("chute")
	elif entrada.acabou_de_apertar("special") and special_meter >= max_special:
		execute_special()

func execute_attack(attack_type: String):
	current_state = State.AIR_ATTACK if not is_on_floor() else State.ATTACK
	
	if combo_timer.is_stopped():
		combo_step = 1
	else:
		combo_step += 1
		
	anim_player.stop()
		
	if combo_step < 3:
		is_current_attack_finisher = false
		_animar("punch" if attack_type == "soco" else "kick")
		
	elif combo_step >= 3:
		is_current_attack_finisher = true 
		if attack_type == "soco":
			if entrada.pressionado("down"):
				_animar("uppercut")
				velocity.y = jump_force 
				current_state = State.AIR_ATTACK
			else:
				_animar("punch") 
				
		elif attack_type == "chute":
			_animar("kick") 
			
		combo_step = 0 
		
	await anim_player.animation_finished
	combo_timer.start()
	if current_state not in [State.HIT, State.AIR_HIT, State.DEAD]:
		current_state = State.IDLE if is_on_floor() else State.JUMP

func on_hitbox_connected(enemy, is_finisher: bool, attack_type: String):
	if eh_cliente_rede():
		return  # no cliente, quem decide se o golpe acertou é o servidor
	add_special_meter(base_special_gain) 
	
	if is_finisher:
		_som("finalizador", 0.05)
	else:
		_som("chute" if attack_type == "kick" else "soco", 0.1)

	var damage = base_damage * (1.2 if is_finisher else 1.0) 
	var knockback_force = Vector2.ZERO
	
	if is_finisher and attack_type == "kick":
		knockback_force = Vector2(300 * sign($Sprite2D.scale.x), 0)
	elif is_finisher and attack_type == "uppercut":
		knockback_force = Vector2(0, jump_force)
		
	enemy.take_damage(damage, knockback_force)

func is_blocking() -> bool:
	if not is_on_floor() or current_state not in [State.IDLE, State.WALK]:
		return false
		
	var facing = sign($Sprite2D.scale.x)
	var input_dir = entrada.eixo() if entrada else 0.0
	
	return input_dir != 0 and sign(input_dir) != facing

func take_damage(amount: float, knockback: Vector2):
	if eh_cliente_rede():
		return  # vida e dano chegam do servidor pelo snapshot
	if current_state == State.DEAD or is_invincible:
		return

	var blocked = is_blocking()
	var final_damage = amount * 0.25 if blocked else amount
	
	health -= final_damage
	vida_mudou.emit(health, max_health)
	add_special_meter(base_special_gain * 1.1)

	if health <= 0:
		current_state = State.DEAD
		_animar("die")
		_som("derrota")
		derrotado.emit(self)
		return

	if blocked:
		_som("bloqueio", 0.05)

	is_invincible = true
	
	if blocked:
		velocity = Vector2(knockback.x * 0.5, 0)
		current_state = State.HIT
		_animar("hit")
	else:
		velocity = knockback
		if knockback.y < 0 or not is_on_floor():
			current_state = State.AIR_HIT
		else:
			current_state = State.HIT
		_animar("hit")

	await get_tree().create_timer(hit_cooldown).timeout
	
	is_invincible = false
	if current_state != State.DEAD:
		current_state = State.IDLE if is_on_floor() else State.JUMP

## 1 para o Player 1, 2 para o Player 2 (a partir do player_prefix).
func numero_jogador() -> int:
	return 2 if player_prefix == "p2_" else 1

func add_special_meter(amount: float):
	var estava_cheio := special_meter >= max_special
	special_meter = clamp(special_meter + amount, 0.0, max_special)
	especial_mudou.emit(special_meter, max_special)
	if special_meter >= max_special and not estava_cheio:
		_som("especial_pronto")

func _on_combo_timer_timeout():
	combo_step = 0

func execute_special():
	special_meter = 0.0
	especial_mudou.emit(special_meter, max_special)
	current_state = State.ATTACK
	_animar("special")
	_som("especial")
	if not eh_cliente_rede():
		spawn_projectile()  # no cliente o projétil aparece pelo snapshot
	await anim_player.animation_finished
	if current_state not in [State.HIT, State.AIR_HIT, State.DEAD]:
		current_state = State.IDLE

func spawn_projectile():
	if projectile_scene:
		var proj = projectile_scene.instantiate()
		get_parent().add_child(proj)
		proj.global_position = $HitBoxes/ProjeteisSpawnPoint.global_position
		var facing = sign($Sprite2D.scale.x)
		proj.setup(facing, self, special_damage)


## Toca uma animação e registra para a rede. O contador só sobe quando a animação
## realmente começa de novo (play() com a mesma animação em andamento não reinicia).
func _animar(nome: String) -> void:
	if not anim_player.has_animation(nome):
		# "uppercut" não existe no AnimationPlayer: sem isto o lutador ficava preso
		# esperando animation_finished de uma animação que nunca começou.
		nome = "punch"
	if anim_player.current_animation != nome or not anim_player.is_playing():
		anim_seq = (anim_seq + 1) & 0xFF
	anim_atual = nome
	anim_player.play(nome)


## Toca um efeito sonoro. No servidor vira evento de rede; no cliente os sons chegam do servidor.
func _som(nome: String, variacao := 0.0) -> void:
	match modo_rede:
		ModoRede.LOCAL:
			Audio.tocar_sfx(nome, variacao)
		ModoRede.SERVIDOR:
			som_tocado.emit(nome, variacao)


func eh_cliente_rede() -> bool:
	return modo_rede == ModoRede.PREDITO or modo_rede == ModoRede.MARIONETE
