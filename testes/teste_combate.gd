extends SceneTree
## Teste de combate pela rede (sem janela):
##   godot --headless --path . -s res://testes/teste_combate.gd
##
## Cliente de verdade (P2) contra um bot (P1), com 40 ms de latência e 5% de perda.
## 1. o jogador anda até o bot e dá socos: a vida do bot cai no servidor e na
##    tela do cliente, e os sons dos golpes chegam como EVENT;
## 2. o bot bate no jogador: o lutador local passa a seguir o servidor enquanto
##    está atordoado e volta a ser previsto depois;
## 3. o bot enche o especial e solta o projétil: ele aparece na tela do cliente;
## 4. o bot bate até o K.O.: o cliente vê o K.O. e recebe MATCH_END por K.O.
##
## O script não usa os tipos FighterBase/ClientePartida de propósito: com -s ele é
## compilado antes dos autoloads existirem, e esses scripts dependem deles.

const PORTA := 7793

var falhas := 0
var bot := {}


func _initialize() -> void:
	_rodar.call_deferred()


func _rodar() -> void:
	var servidor: Node = load("res://scenes/rede/servidor.tscn").instantiate()
	servidor.set_meta("porta", PORTA)
	root.add_child(servidor)
	var rede: Node = root.get_node("Rede")

	# bot cria a sala
	var t := TransporteUDP.new()
	t.abrir(0)
	bot = {"transporte": t, "sessao": SessaoUDP.new(t, "127.0.0.1", PORTA), "msgs": []}
	bot.sessao.enviar(Protocolo.CONNECT, Protocolo.escrever_connect("Bot"), true)
	await _esperar_msg(Protocolo.ACCEPT)
	bot.sessao.enviar(Protocolo.CREATE_ROOM, Protocolo.escrever_nome("Sala bot"), true)
	var sala := Protocolo.ler_estado_sala(await _esperar_msg(Protocolo.ROOM_STATE))

	print("== 1. Conexão e sala")
	rede.conectar("127.0.0.1", PORTA, "Cliente")
	rede.transporte.latencia_simulada_ms = 40
	rede.transporte.perda_simulada = 0.05
	_checar(await _esperar(func(): return rede.estado == rede.Estado.CONECTADO, 5000), "cliente conectou")
	rede.entrar_sala(sala.id)
	_checar(await _esperar(func(): return rede.meu_slot == 2 and not rede.sala.is_empty(), 5000), "cliente entrou na sala como P2")

	rede.selecionar_personagem(0, true)  # Caniato
	bot.sessao.enviar(Protocolo.SELECT_CHAR, Protocolo.escrever_selecao(3, true), true)  # Stroele

	print("== 2. Início da luta")
	_checar(await _esperar(func(): return current_scene != null and current_scene.scene_file_path == rede.CENA_LUTA, 8000), "cena da luta aberta")
	await _esperar(func(): return current_scene.get_node_or_null("ClientePartida") != null, 3000)
	var cliente = current_scene.get_node_or_null("ClientePartida")
	_checar(cliente != null, "ClientePartida criado")
	if cliente == null:
		_fim()
		return
	var jogo = current_scene
	var eu = jogo.player2
	var ele = jogo.player1
	_checar(eu.modo_rede == eu.ModoRede.PREDITO and ele.modo_rede == ele.ModoRede.MARIONETE, "P2 é previsto e P1 é marionete")
	# espera a contagem / introdução e os primeiros snapshots
	await _rodar_frames(90)

	var sons: Array = []
	rede.evento_recebido.connect(func(e): sons.append(Protocolo.SONS[e.valor]))
	var fim := [false, 0, 0]
	rede.partida_encerrada.connect(func(v, m): fim[0] = true; fim[1] = v; fim[2] = m)

	print("== 3. Cliente ataca")
	Input.action_press("p1_left")
	await _esperar(func(): return absf(eu.global_position.x - ele.global_position.x) < 70.0, 5000)
	Input.action_release("p1_left")
	print("   distância: %.0f px" % absf(eu.global_position.x - ele.global_position.x))
	for i in 6:
		Input.action_press("p1_punch")
		await _rodar_frames(3)
		Input.action_release("p1_punch")
		await _rodar_frames(30)
	await _rodar_frames(20)
	_checar(ele.health < 100.0, "vida do bot caiu na tela do cliente (%.0f)" % ele.health)
	_checar(eu.special_meter > 0.0, "especial do cliente subiu (%.0f)" % eu.special_meter)
	_checar("soco" in sons or "finalizador" in sons, "sons dos golpes chegaram por EVENT (%s)" % ", ".join(sons.slice(0, 6)))

	print("== 4. Bot ataca")
	var vida_antes: float = eu.health
	var virou_marionete := false
	var voltou_previsto := false
	for i in 4:
		await _bot_soco()
		for f in 30:
			await _bot_frame(0)
			if eu.modo_rede == eu.ModoRede.MARIONETE:
				virou_marionete = true
			elif virou_marionete:
				voltou_previsto = true
	_checar(eu.health < vida_antes, "cliente levou dano (%.0f → %.0f)" % [vida_antes, eu.health])
	_checar(virou_marionete, "atingido: o lutador local passou a seguir o servidor")
	_checar(voltou_previsto, "recuperado: voltou a ser previsto")

	print("== 5. Especial do bot")
	var especial_bot: float = ele.special_meter
	var guarda := 0
	while ele.special_meter < 100.0 and guarda < 10:
		await _bot_soco()
		for f in 30:
			await _bot_frame(0)
		guarda += 1
	_checar(ele.special_meter >= 100.0, "especial do bot cheio (%.0f → %.0f)" % [especial_bot, ele.special_meter])
	# afasta um pouco para o projétil ter caminho
	for f in 20:
		await _bot_frame(1)  # esquerda
	var viu_projetil := false
	await _bot_frame(64)
	for f in 60:
		await _bot_frame(0)
		if not cliente._projeteis.is_empty():
			viu_projetil = true
	_checar(viu_projetil, "projétil do especial apareceu na tela do cliente")

	print("== 6. K.O.")
	for f in 20:
		await _bot_frame(2)  # direita, volta para perto
	var golpes := 0
	while not fim[0] and golpes < 40:
		await _bot_soco()
		for f in 25:
			await _bot_frame(0)
		golpes += 1
	_checar(eu.current_state == eu.State.DEAD, "cliente viu o próprio K.O. (vida %.0f)" % eu.health)
	_checar(fim[0] and fim[1] == 1 and fim[2] == Protocolo.MOTIVO_KO, "MATCH_END: P1 venceu por K.O. (depois de %d socos)" % golpes)
	_checar(rede.estado == rede.Estado.CONECTADO, "cliente continua conectado depois da luta")
	_fim()


var _tick_bot := 0

func _bot_frame(bits: int) -> void:
	bot.sessao.enviar(Protocolo.INPUT, Protocolo.escrever_input(_tick_bot, [bits]))
	_tick_bot += 1
	await physics_frame
	_pump()


func _bot_soco() -> void:
	for f in 3:
		await _bot_frame(16)


func _fim() -> void:
	print("RESULTADO: %s" % ("PASSOU" if falhas == 0 else "FALHOU (%d)" % falhas))
	quit(0 if falhas == 0 else 1)


func _rodar_frames(n: int) -> void:
	for i in n:
		await physics_frame
		_pump()


func _pump() -> void:
	for r in bot.transporte.receber():
		for m in bot.sessao.receber(r[0]):
			bot.msgs.append(m)
	bot.sessao.atualizar()


func _esperar_msg(op: int, timeout_ms: int = 5000) -> PackedByteArray:
	var inicio := Time.get_ticks_msec()
	while Time.get_ticks_msec() - inicio < timeout_ms:
		for i in bot.msgs.size():
			if bot.msgs[i][0] == op:
				var p: PackedByteArray = bot.msgs[i][1]
				bot.msgs = bot.msgs.slice(i + 1)
				return p
		await process_frame
		_pump()
	print("   (tempo esgotado esperando %s)" % Protocolo.nome_opcode(op))
	return PackedByteArray()


func _esperar(condicao: Callable, timeout_ms: int) -> bool:
	var inicio := Time.get_ticks_msec()
	while Time.get_ticks_msec() - inicio < timeout_ms:
		if condicao.call():
			return true
		await process_frame
		_pump()
	return condicao.call()


func _checar(ok: bool, texto: String) -> void:
	print(("   OK    " if ok else "   FALHA ") + texto)
	if not ok:
		falhas += 1
