class_name EntradaRede
extends EntradaJogador
## Input de um jogador remoto, usado pelo servidor.
##
## Os pacotes INPUT trazem os últimos ticks do cliente (com repetição), então
## o mesmo tick pode chegar várias vezes: só o primeiro conta. A cada tick do
## servidor é aplicado o próximo tick do cliente, em ordem. Se ele ainda não
## chegou, o último input é mantido. Se acumular atraso, os ticks extras são
## consumidos juntos, sem perder nenhum "apertou" (as bordas são somadas).

const MAX_ACUMULADO := 4

var ultimo_tick_aplicado := 0   ## vai no snapshot, para o cliente corrigir a predição
var ticks_sem_input := 0

var _fila := {}         # tick do cliente -> bits
var _proximo := -1


func receber(tick_ultimo: int, lista_bits: Array) -> void:
	var n := lista_bits.size()
	for i in n:
		var t := tick_ultimo - n + 1 + i
		if t < 0:
			continue
		if _proximo < 0:
			_proximo = t
		if t >= _proximo and not _fila.has(t):
			_fila[t] = lista_bits[i]


func avancar() -> void:
	if _fila.is_empty():
		ticks_sem_input += 1
		bordas = 0
		return
	if not _fila.has(_proximo):
		# esse tick se perdeu em todas as cópias: pula para o próximo que existe
		_proximo = _fila.keys().min()
	var anterior := bits
	var novos: int = _consumir()
	var bordas_somadas := novos & ~anterior
	while _fila.size() > MAX_ACUMULADO and _fila.has(_proximo):
		var seguinte: int = _consumir()
		bordas_somadas |= seguinte & ~novos
		novos = seguinte
	bits = novos
	bordas = bordas_somadas


func _consumir() -> int:
	var b: int = _fila[_proximo]
	_fila.erase(_proximo)
	ultimo_tick_aplicado = _proximo
	_proximo += 1
	return b
