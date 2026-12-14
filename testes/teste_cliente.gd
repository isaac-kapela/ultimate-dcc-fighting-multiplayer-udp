extends SceneTree
## Teste do cliente do jogo (sem janela):
##   godot --headless --path . -s res://testes/teste_cliente.gd
##
## Usa o cliente de verdade (autoload Rede, troca de cenas, main_game em modo
## CLIENTE com predição e interpolação) contra o servidor dedicado, com 40 ms de
## latência e 5% de perda simuladas. O adversário é um bot de protocolo.
##
## 1. o cliente conecta e entra na sala criada pelo bot (vira o P2);
## 2. MATCH_START abre a cena da luta com o ClientePartida;
## 3. o jogador segura "esquerda": o lutador local anda na hora (predição) e a
##    posição do servidor confirma, com erro pequeno;
## 4. o bot anda para a direita: o lutador remoto se move na tela (interpolação);
## 5. o bot sai: o cliente recebe o fim da partida por desistência.
##
## O script não usa os tipos FighterBase/ClientePartida de propósito: com -s ele é
## compilado antes dos autoloads existirem, e esses scripts dependem deles.

const PORTA := 7792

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

	print("== 3. Predição")
	var x_local0: float = eu.global_position.x
	Input.action_press("p1_left")
	await _rodar_frames(3)
	_checar(eu.global_position.x < x_local0 - 1.0, "lutador local andou antes da resposta do servidor (%.1f → %.1f)" % [x_local0, eu.global_position.x])
	await _rodar_frames(60)
	Input.action_release("p1_left")
	await _rodar_frames(30)
	var x_srv: float = cliente._snapshots[-1].lutadores[1].x
	_checar(eu.global_position.x < x_local0 - 60.0, "andou %.0f px para a esquerda" % (x_local0 - eu.global_position.x))
	_checar(absf(eu.global_position.x - x_srv) < 8.0, "posição local bate com o servidor (local %.1f, servidor %.1f)" % [eu.global_position.x, x_srv])
	print("   correções: %d | erro médio: %.2f px | ping: %d ms" % [cliente.correcoes, cliente.erro_medio, rede.ping_ms])

	print("== 4. Interpolação do adversário")
	var x_remoto0: float = ele.global_position.x
	var posicoes: Array = []
	var tick := 0
	var inicio := Time.get_ticks_msec()
	while Time.get_ticks_msec() - inicio < 1000:
		bot.sessao.enviar(Protocolo.INPUT, Protocolo.escrever_input(tick, [2]))  # direita
		tick += 1
		await physics_frame
		_pump()
		posicoes.append(ele.global_position.x)
	_checar(ele.global_position.x > x_remoto0 + 40.0, "adversário andou na tela (%.0f → %.0f)" % [x_remoto0, ele.global_position.x])
	var recuos := 0
	for i in range(1, posicoes.size()):
		if posicoes[i] < posicoes[i - 1] - 0.5:
			recuos += 1
	_checar(recuos == 0, "movimento do adversário sem tremer para trás (%d recuos)" % recuos)

	print("== 5. Desistência do adversário")
	var fim_recebido := [false, 0]
	rede.partida_encerrada.connect(func(v, _m): fim_recebido[0] = true; fim_recebido[1] = v)
	for i in 3:
		bot.sessao.enviar(Protocolo.DISCONNECT)
	_checar(await _esperar(func(): return fim_recebido[0], 5000), "cliente recebeu MATCH_END")
	_checar(fim_recebido[1] == 2, "vencedor é o P2 (o cliente)")
	_fim()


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
