extends SceneTree
## Teste automático da rede, sem janela:
##   godot --headless --path . -s res://testes/teste_rede.gd
##
## 1. codificação e decodificação de todas as mensagens do protocolo;
## 2. camada confiável: 100 mensagens com 30% de perda nos dois sentidos chegam
##    todas, sem duplicata e em ordem;
## 3. partida completa contra o servidor real (mesmo processo), com dois "bots":
##    conectar, criar sala, entrar, escolher personagem, lutar (o P1 anda para a
##    direita e o snapshot tem que mostrar isso) e desconexão do P2 (vitória do P1).

const PORTA := 7791

var falhas := 0
var bots: Array = []


func _initialize() -> void:
	_rodar()


func _rodar() -> void:
	print("== 1. Protocolo")
	_testar_codigos()

	print("== 2. Camada confiável com 30% de perda e 20 ms de latência")
	await _testar_confiavel()

	print("== 3. Partida contra o servidor dedicado")
	await _testar_partida()

	print("RESULTADO: %s" % ("PASSOU" if falhas == 0 else "FALHOU (%d)" % falhas))
	quit(0 if falhas == 0 else 1)


# ---------------------------------------------------------------- 1

func _testar_codigos() -> void:
	var c := Protocolo.ler_connect(Protocolo.escrever_connect("Ítalo"))
	_checar(c.versao == Protocolo.VERSAO and c.nome == "Ítalo", "CONNECT (%d bytes)" % Protocolo.escrever_connect("x").size())
	var longo := Protocolo.ler_connect(Protocolo.escrever_connect("um nome bem comprido demais"))
	_checar(longo.nome.length() <= Protocolo.TAM_NOME, "nome cortado em 16 bytes")
	var salas := [{"id": 3, "nome": "Sala A", "ocupantes": 1, "estado": 0}, {"id": 9, "nome": "B", "ocupantes": 2, "estado": 2}]
	var ls := Protocolo.ler_lista_salas(Protocolo.escrever_lista_salas(salas))
	_checar(ls.size() == 2 and ls[1].id == 9 and ls[1].estado == 2 and ls[0].nome == "Sala A", "ROOM_LIST")
	var sala := {"id": 4, "estado": 1, "nome": "x", "jogadores": [
		{"presente": true, "id": 7, "nome": "Ana", "personagem": 2, "pronto": true},
		{"presente": false, "id": 0, "nome": "", "personagem": 255, "pronto": false}]}
	var es := Protocolo.ler_estado_sala(Protocolo.escrever_estado_sala(sala))
	_checar(es.jogadores[0].nome == "Ana" and es.jogadores[0].pronto and not es.jogadores[1].presente, "ROOM_STATE (%d bytes)" % Protocolo.escrever_estado_sala(sala).size())
	var inp := Protocolo.ler_input(Protocolo.escrever_input(1000, [1, 2, 3]))
	_checar(inp.tick == 1000 and inp.bits == [1, 2, 3], "INPUT")
	var l := {"x": 480.5, "y": 500.0, "estado": 3, "anim": 4, "anim_seq": 300, "flags": 1, "vida": 955, "especial": 100, "ack_tick": 77}
	var snap_bytes := Protocolo.escrever_snapshot(42, [l, l], [{"id": 5, "x": 10.0, "y": 20.0, "flags": 3}])
	var sn := Protocolo.ler_snapshot(snap_bytes)
	_checar(sn.tick == 42 and sn.lutadores[1].vida == 955 and sn.lutadores[0].anim_seq == 300 % 256
		and is_equal_approx(sn.lutadores[0].x, 480.5) and sn.projeteis[0].flags == 3, "SNAPSHOT (%d bytes com 1 projétil)" % snap_bytes.size())
	_checar(Protocolo.ler_snapshot(snap_bytes.slice(0, 20)).is_empty(), "SNAPSHOT truncado é rejeitado")


# ---------------------------------------------------------------- 2

func _testar_confiavel() -> void:
	var a := _novo_bot(0.3, 20)
	var b := _novo_bot(0.3, 20)
	a.sessao = SessaoUDP.new(a.transporte, "127.0.0.1", b.transporte.porta_local())
	b.sessao = SessaoUDP.new(b.transporte, "127.0.0.1", a.transporte.porta_local())
	for i in 100:
		a.sessao.enviar(Protocolo.EVENT, Protocolo.escrever_evento(1, 0, i % 256, i / 256), true)
	var ok: bool = await _esperar(func() -> bool: return b.msgs.size() >= 100, 20000)
	var em_ordem := true
	for i in mini(b.msgs.size(), 100):
		var e := Protocolo.ler_evento(b.msgs[i][1])
		if e.valor + e.valor2 * 256 != i:
			em_ordem = false
	_checar(ok and b.msgs.size() == 100, "100 de 100 mensagens entregues, sem duplicatas")
	_checar(em_ordem, "na ordem em que foram enviadas")
	print("   reenvios: %d | duplicados descartados: %d | descartados pela simulação: %d" % [
		a.sessao.reenvios, b.sessao.duplicados, a.transporte.pacotes_descartados + b.transporte.pacotes_descartados])
	bots.clear()


# ---------------------------------------------------------------- 3

func _testar_partida() -> void:
	var servidor: Node = load("res://scenes/rede/servidor.tscn").instantiate()
	servidor.set_meta("porta", PORTA)
	root.add_child(servidor)

	var p1 := _novo_bot()
	var p2 := _novo_bot()
	_checar(await _conectar(p1, "Bot1"), "P1 conectou (ACCEPT)")
	_checar(await _conectar(p2, "Bot2"), "P2 conectou (ACCEPT)")

	p1.sessao.enviar(Protocolo.CREATE_ROOM, Protocolo.escrever_nome("Sala teste"), true)
	var estado: PackedByteArray = await _esperar_msg(p1, Protocolo.ROOM_STATE)
	var sala := Protocolo.ler_estado_sala(estado)
	_checar(not sala.is_empty() and sala.nome == "Sala teste", "P1 criou a sala #%s" % str(sala.get("id")))
	if sala.is_empty():
		return

	p2.sessao.enviar(Protocolo.JOIN_ROOM, PackedByteArray([sala.id]), true)
	estado = await _esperar_msg(p2, Protocolo.ROOM_STATE)
	sala = Protocolo.ler_estado_sala(estado)
	_checar(not sala.is_empty() and sala.jogadores[1].presente and sala.estado == Protocolo.SALA_SELECAO, "P2 entrou e a sala foi para a seleção")

	p1.sessao.enviar(Protocolo.SELECT_CHAR, Protocolo.escrever_selecao(2, true), true)  # Knop
	p2.sessao.enviar(Protocolo.SELECT_CHAR, Protocolo.escrever_selecao(1, true), true)  # Gleiph
	var ms1 := Protocolo.ler_match_start(await _esperar_msg(p1, Protocolo.MATCH_START))
	var ms2 := Protocolo.ler_match_start(await _esperar_msg(p2, Protocolo.MATCH_START))
	_checar(ms1.get("slot") == 1 and ms2.get("slot") == 2 and ms1.get("p1") == 2 and ms1.get("p2") == 1, "MATCH_START com slots e personagens certos")

	var primeiro := Protocolo.ler_snapshot(await _esperar_msg(p1, Protocolo.SNAPSHOT))
	_checar(not primeiro.is_empty(), "snapshots chegando")
	if primeiro.is_empty():
		return
	var x0: float = primeiro.lutadores[0].x
	# P1 segura "direita" (bit 1); P2 fica parado
	var ultimo := primeiro
	var tick := 0
	var inicio := Time.get_ticks_msec()
	while Time.get_ticks_msec() - inicio < 5000:
		p1.sessao.enviar(Protocolo.INPUT, Protocolo.escrever_input(tick, [2]))
		p2.sessao.enviar(Protocolo.INPUT, Protocolo.escrever_input(tick, [0]))
		tick += 1
		await physics_frame
		_pump()
		for m in p1.msgs:
			if m[0] == Protocolo.SNAPSHOT:
				ultimo = Protocolo.ler_snapshot(m[1])
		p1.msgs.clear()
		if ultimo.lutadores[0].x > x0 + 60.0:
			break
	_checar(ultimo.lutadores[0].x > x0 + 60.0, "servidor aplicou o input: P1 andou de x=%.0f para x=%.0f" % [x0, ultimo.lutadores[0].x])
	_checar(ultimo.lutadores[0].ack_tick > 0, "snapshot confirma o último input aplicado (tick %d de %d enviados)" % [ultimo.lutadores[0].ack_tick, tick])
	_checar(ultimo.lutadores[0].anim == Protocolo.ANIMACOES.find("walk"), "animação do P1 no snapshot é \"walk\"")

	for i in 3:
		p2.sessao.enviar(Protocolo.DISCONNECT)
	var fim := Protocolo.ler_fim(await _esperar_msg(p1, Protocolo.MATCH_END))
	_checar(fim.get("vencedor") == 1 and fim.get("motivo") == Protocolo.MOTIVO_DESISTENCIA, "P2 saiu: P1 vence por desistência")
	var depois := Protocolo.ler_estado_sala(await _esperar_msg(p1, Protocolo.ROOM_STATE))
	_checar(depois.get("estado") == Protocolo.SALA_ESPERANDO, "sala voltou a esperar jogador")
	servidor.queue_free()


# ------------------------------------------------------------ auxiliares

func _novo_bot(perda: float = 0.0, latencia: int = 0) -> Dictionary:
	var t := TransporteUDP.new()
	t.perda_simulada = perda
	t.latencia_simulada_ms = latencia
	t.abrir(0)
	var bot := {"transporte": t, "sessao": null, "msgs": []}
	bots.append(bot)
	return bot


func _conectar(bot: Dictionary, nome: String) -> bool:
	bot.sessao = SessaoUDP.new(bot.transporte, "127.0.0.1", PORTA)
	var inicio := Time.get_ticks_msec()
	var ultimo := -1000
	while Time.get_ticks_msec() - inicio < 5000:
		if Time.get_ticks_msec() - ultimo > Protocolo.INTERVALO_CONNECT_MS:
			ultimo = Time.get_ticks_msec()
			bot.sessao.enviar(Protocolo.CONNECT, Protocolo.escrever_connect(nome))
		await process_frame
		_pump()
		for m in bot.msgs:
			if m[0] == Protocolo.ACCEPT:
				return true
	return false


## Espera uma mensagem com o opcode e devolve o payload (vazio se não chegar).
func _esperar_msg(bot: Dictionary, op: int, timeout_ms: int = 5000) -> PackedByteArray:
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


## Recebe e processa os pacotes de todos os bots.
func _pump() -> void:
	for bot in bots:
		if bot.sessao == null:
			continue
		for r in bot.transporte.receber():
			for m in bot.sessao.receber(r[0]):
				bot.msgs.append(m)
		bot.sessao.atualizar()


func _checar(ok: bool, texto: String) -> void:
	print(("   OK    " if ok else "   FALHA ") + texto)
	if not ok:
		falhas += 1
