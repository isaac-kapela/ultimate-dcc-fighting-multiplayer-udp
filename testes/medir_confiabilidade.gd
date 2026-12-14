extends SceneTree
## Medição da camada de confiabilidade (sem janela):
##   godot --headless --path . -s res://testes/medir_confiabilidade.gd
##
## Para cada taxa de perda simulada (nos dois sentidos, com 20 ms de latência),
## envia 150 mensagens confiáveis e 150 não confiáveis, 20 por segundo, e mede:
## quantas chegaram, o tempo de entrega (envio até a entrega à aplicação, em ordem)
## e quantos reenvios foram necessários. O resultado vai para docs/medicoes_confiabilidade.csv.

const PERDAS := [0.0, 0.1, 0.2, 0.3, 0.4, 0.5]
const N := 150
const INTERVALO_MS := 50
const LATENCIA_MS := 20
const ESPERA_FINAL_MS := 15000

var linhas: Array = []


func _initialize() -> void:
	_rodar.call_deferred()


func _rodar() -> void:
	seed(12345)
	print("perda | confiáveis entregues | sem camada entregues | média ms | p95 ms | máx ms | reenvios/msg")
	for perda in PERDAS:
		var r: Dictionary = await _medir(perda)
		linhas.append(r)
		print("%4d%% | %5.1f%% | %5.1f%% | %6.1f | %6.1f | %6.1f | %.2f" % [
			int(perda * 100), r.entregues_conf, r.entregues_sem, r.media_ms, r.p95_ms, r.max_ms, r.reenvios_por_msg])
	var f := FileAccess.open("res://docs/medicoes_confiabilidade.csv", FileAccess.WRITE)
	f.store_line("perda_pct,entregues_confiaveis_pct,entregues_sem_camada_pct,tempo_medio_ms,tempo_p95_ms,tempo_max_ms,reenvios_por_msg")
	for r in linhas:
		f.store_line("%d,%.1f,%.1f,%.1f,%.1f,%.1f,%.2f" % [int(r.perda * 100), r.entregues_conf, r.entregues_sem, r.media_ms, r.p95_ms, r.max_ms, r.reenvios_por_msg])
	f.close()
	print("gravado em docs/medicoes_confiabilidade.csv")
	quit()


func _medir(perda: float) -> Dictionary:
	var ta := TransporteUDP.new()
	var tb := TransporteUDP.new()
	for t in [ta, tb]:
		t.perda_simulada = perda
		t.latencia_simulada_ms = LATENCIA_MS
		t.abrir(0)
	var a := SessaoUDP.new(ta, "127.0.0.1", tb.porta_local())
	var b := SessaoUDP.new(tb, "127.0.0.1", ta.porta_local())

	var enviado_em := {}      # índice -> ms
	var tempos: Array = []    # tempo de entrega das confiáveis
	var recebidas_sem := 0
	var recebidas_conf := 0
	var proximo := 0
	var proximo_envio := Time.get_ticks_msec()
	var inicio := Time.get_ticks_msec()

	while true:
		var agora := Time.get_ticks_msec()
		if proximo < N and agora >= proximo_envio:
			enviado_em[proximo] = agora
			var dado := Protocolo.escrever_evento(1, 0, proximo % 256, proximo / 256)
			a.enviar(Protocolo.EVENT, dado, true)   # confiável
			a.enviar(Protocolo.PONG, dado, false)   # mesma mensagem, sem a camada
			proximo += 1
			proximo_envio += INTERVALO_MS
		for r in tb.receber():
			for m in b.receber(r[0]):
				var e := Protocolo.ler_evento(m[1])
				var i: int = e.valor + e.valor2 * 256
				if m[0] == Protocolo.EVENT:
					recebidas_conf += 1
					tempos.append(Time.get_ticks_msec() - enviado_em[i])
				elif m[0] == Protocolo.PONG:
					recebidas_sem += 1
		for r in ta.receber():
			a.receber(r[0])
		a.atualizar()
		b.atualizar()
		if proximo >= N and recebidas_conf >= N:
			break
		if agora - inicio > N * INTERVALO_MS + ESPERA_FINAL_MS:
			break
		await process_frame

	tempos.sort()
	var soma := 0.0
	for t in tempos:
		soma += t
	var res := {
		"perda": perda,
		"entregues_conf": 100.0 * recebidas_conf / N,
		"entregues_sem": 100.0 * recebidas_sem / N,
		"media_ms": soma / maxf(tempos.size(), 1),
		"p95_ms": float(tempos[int(0.95 * (tempos.size() - 1))]) if tempos.size() > 0 else 0.0,
		"max_ms": float(tempos[-1]) if tempos.size() > 0 else 0.0,
		"reenvios_por_msg": float(a.reenvios) / N,
	}
	ta.fechar()
	tb.fechar()
	return res
