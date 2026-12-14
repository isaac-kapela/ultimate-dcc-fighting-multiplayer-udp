class_name SessaoUDP
extends RefCounted
## Estado de uma conexão com UM outro computador: é aqui que o UDP é "adaptado".
##
## - Todo pacote tem um número de sequência (seq) e confirma os pacotes recebidos
##   com ack + ack_bits (os 33 últimos), então um pacote de confirmação perdido
##   não atrapalha: o próximo confirma de novo.
## - Mensagens confiáveis recebem um id, ficam numa fila e são reenviadas até que o
##   pacote que as levou seja confirmado. O tempo de espera (RTO) acompanha o RTT medido.
## - Do lado de quem recebe, as mensagens confiáveis são entregues em ordem e sem
##   duplicatas (as que chegam adiantadas esperam num buffer).
## - Mensagens não confiáveis (inputs, snapshots) são entregues na hora, sem reenvio.
##
## O servidor tem uma SessaoUDP por jogador; o cliente tem uma, com o servidor.

var ip: String
var porta: int
var rtt_ms := 100.0
var ultimo_recebido_ms := 0
var reenvios := 0
var duplicados := 0
var motivo_queda := ""

var _transporte: TransporteUDP
var _seq_local := 0
var _ack_remoto := -1
var _ack_bits := 0
var _enviados := {}           # seq -> {"t": ms, "msgs": [ids confiáveis]}
var _proximo_id := 0
var _pendentes := {}          # id -> {"op", "payload", "ultimo", "tentativas"}
var _proximo_id_esperado := 0
var _fora_de_ordem := {}      # id -> [opcode, payload]
var _deve_ack := false
var _ultimo_enviado_ms := 0
var _ultima_limpeza_ms := 0


func _init(transporte: TransporteUDP, ip_destino: String, porta_destino: int) -> void:
	_transporte = transporte
	ip = ip_destino
	porta = porta_destino
	ultimo_recebido_ms = Time.get_ticks_msec()


func chave() -> String:
	return "%s:%d" % [ip, porta]


func pendentes() -> int:
	return _pendentes.size()


## Envia uma mensagem. Com confiavel = true ela chega com certeza e em ordem.
func enviar(opcode: int, payload: PackedByteArray = PackedByteArray(), confiavel: bool = false) -> void:
	if not confiavel:
		_enviar_pacote(opcode, payload, -1)
		return
	var id := _proximo_id
	_proximo_id = (_proximo_id + 1) & 0xFFFF
	_pendentes[id] = {"op": opcode, "payload": payload, "ultimo": 0, "tentativas": 0}
	_transmitir(id, Time.get_ticks_msec())


## Processa um pacote vindo deste endereço. Devolve as mensagens prontas para o
## jogo, como [[opcode, payload], ...] (pode ser vazio, ou ter várias quando uma
## mensagem confiável que faltava libera as que estavam esperando).
func receber(pacote: PackedByteArray) -> Array:
	if not pacote_valido(pacote):
		return []
	var agora := Time.get_ticks_msec()
	ultimo_recebido_ms = agora
	var opcode := pacote[2]
	var flags := pacote[3]
	_registrar_seq_remota(pacote.decode_u16(4))
	if flags & Protocolo.FLAG_ACK_VALIDO:
		_processar_acks(pacote.decode_u16(6), pacote.decode_u32(8), agora)
	if opcode == Protocolo.ACK:
		return []
	if not (flags & Protocolo.FLAG_CONFIAVEL):
		return [[opcode, pacote.slice(Protocolo.TAM_CABECALHO)]]

	# Confiável: confirma sempre (mesmo duplicado) e entrega em ordem.
	_deve_ack = true
	if pacote.size() < Protocolo.TAM_CABECALHO + Protocolo.TAM_ID_CONFIAVEL:
		return []
	var id := pacote.decode_u16(Protocolo.TAM_CABECALHO)
	if _dif(id, _proximo_id_esperado) >= 32768 or _fora_de_ordem.has(id):
		duplicados += 1
		return []
	_fora_de_ordem[id] = [opcode, pacote.slice(Protocolo.TAM_CABECALHO + Protocolo.TAM_ID_CONFIAVEL)]
	var prontas := []
	while _fora_de_ordem.has(_proximo_id_esperado):
		prontas.append(_fora_de_ordem[_proximo_id_esperado])
		_fora_de_ordem.erase(_proximo_id_esperado)
		_proximo_id_esperado = (_proximo_id_esperado + 1) & 0xFFFF
	return prontas


## Chamar todo frame. Reenvia o que não foi confirmado e manda keepalive.
## Devolve false se a conexão caiu (motivo em motivo_queda).
func atualizar() -> bool:
	var agora := Time.get_ticks_msec()
	if agora - ultimo_recebido_ms > Protocolo.TIMEOUT_MS:
		motivo_queda = "tempo esgotado (%d s sem resposta)" % (Protocolo.TIMEOUT_MS / 1000)
		return false
	var rto := clampi(int(rtt_ms * 1.5) + 20, Protocolo.RTO_MIN_MS, Protocolo.RTO_MAX_MS)
	for id in _pendentes.keys():
		var m: Dictionary = _pendentes[id]
		if agora - m.ultimo >= rto:
			if m.tentativas >= Protocolo.MAX_TENTATIVAS:
				motivo_queda = "mensagem %s não confirmada após %d tentativas" % [Protocolo.nome_opcode(m.op), m.tentativas]
				return false
			reenvios += 1
			_transmitir(id, agora)
	if _deve_ack or agora - _ultimo_enviado_ms >= Protocolo.INTERVALO_KEEPALIVE_MS:
		_enviar_pacote(Protocolo.ACK, PackedByteArray(), -1)
	if agora - _ultima_limpeza_ms > 1000:
		_ultima_limpeza_ms = agora
		for seq in _enviados.keys():
			if agora - _enviados[seq].t > 5000:
				_enviados.erase(seq)
	return true


static func pacote_valido(pacote: PackedByteArray) -> bool:
	return pacote.size() >= Protocolo.TAM_CABECALHO and pacote.decode_u16(0) == Protocolo.MAGIC


## Opcode de um pacote ainda sem sessão (o servidor usa para ver se é CONNECT).
static func opcode_de(pacote: PackedByteArray) -> int:
	return pacote[2] if pacote_valido(pacote) else -1


# ------------------------------------------------------------ interno

func _transmitir(id: int, agora: int) -> void:
	var m: Dictionary = _pendentes[id]
	m.tentativas += 1
	m.ultimo = agora
	var seq := _enviar_pacote(m.op, m.payload, id)
	_enviados[seq].msgs.append(id)


func _enviar_pacote(opcode: int, payload: PackedByteArray, id_confiavel: int) -> int:
	var seq := _seq_local
	_seq_local = (_seq_local + 1) & 0xFFFF
	var extra := Protocolo.TAM_ID_CONFIAVEL if id_confiavel >= 0 else 0
	var pkt := PackedByteArray()
	pkt.resize(Protocolo.TAM_CABECALHO + extra)
	var flags := 0
	if _ack_remoto >= 0:
		flags |= Protocolo.FLAG_ACK_VALIDO
	if id_confiavel >= 0:
		flags |= Protocolo.FLAG_CONFIAVEL
		pkt.encode_u16(Protocolo.TAM_CABECALHO, id_confiavel)
	pkt.encode_u16(0, Protocolo.MAGIC)
	pkt[2] = opcode
	pkt[3] = flags
	pkt.encode_u16(4, seq)
	pkt.encode_u16(6, maxi(_ack_remoto, 0))
	pkt.encode_u32(8, _ack_bits)
	pkt.append_array(payload)
	var agora := Time.get_ticks_msec()
	_enviados[seq] = {"t": agora, "msgs": []}
	_ultimo_enviado_ms = agora
	_deve_ack = false
	_transporte.enviar(pkt, ip, porta)
	return seq


func _registrar_seq_remota(seq: int) -> void:
	if _ack_remoto < 0:
		_ack_remoto = seq
		_ack_bits = 0
	elif _seq_mais_novo(seq, _ack_remoto):
		var d := _dif(seq, _ack_remoto)
		_ack_bits = 0 if d > 32 else ((_ack_bits << d) | (1 << (d - 1))) & 0xFFFFFFFF
		_ack_remoto = seq
	else:
		var d := _dif(_ack_remoto, seq)
		if d >= 1 and d <= 32:
			_ack_bits |= 1 << (d - 1)


func _processar_acks(ack: int, bits: int, agora: int) -> void:
	_confirmar(ack, agora)
	for i in 32:
		if bits & (1 << i):
			_confirmar((ack - 1 - i) & 0xFFFF, agora)


func _confirmar(seq: int, agora: int) -> void:
	if not _enviados.has(seq):
		return
	var info: Dictionary = _enviados[seq]
	_enviados.erase(seq)
	rtt_ms = lerpf(rtt_ms, float(agora - info.t), 0.1)
	for id in info.msgs:
		_pendentes.erase(id)


## a é mais novo que b, considerando a volta do contador de 16 bits.
static func _seq_mais_novo(a: int, b: int) -> bool:
	return (a > b and a - b <= 32768) or (a < b and b - a > 32768)


static func _dif(a: int, b: int) -> int:
	return (a - b) & 0xFFFF
