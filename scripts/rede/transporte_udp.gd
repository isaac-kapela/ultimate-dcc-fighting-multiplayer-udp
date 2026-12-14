class_name TransporteUDP
extends RefCounted
## Socket UDP (PacketPeerUDP) usado pelo servidor e pelo cliente.
## Também simula perda e latência, para testar a camada confiável.

## Fração dos pacotes recebidos que é descartada de propósito (0.0 a 1.0).
var perda_simulada := 0.0
## Atraso artificial aplicado a cada pacote enviado.
var latencia_simulada_ms := 0

var bytes_enviados := 0
var bytes_recebidos := 0
var pacotes_enviados := 0
var pacotes_recebidos := 0
var pacotes_descartados := 0

var _udp := PacketPeerUDP.new()
var _fila_atraso: Array = []   # [[liberar_em_ms, pacote, ip, porta], ...]


## porta 0 = o sistema escolhe uma porta livre (usado pelo cliente).
func abrir(porta: int) -> Error:
	fechar()
	return _udp.bind(porta)


func fechar() -> void:
	_udp.close()
	_fila_atraso.clear()


func esta_aberto() -> bool:
	return _udp.is_bound()


func porta_local() -> int:
	return _udp.get_local_port()


func enviar(pacote: PackedByteArray, ip: String, porta: int) -> void:
	if latencia_simulada_ms > 0:
		_fila_atraso.append([Time.get_ticks_msec() + latencia_simulada_ms, pacote, ip, porta])
	else:
		_colocar(pacote, ip, porta)


## Devolve [[pacote, ip, porta], ...] com tudo o que chegou desde a última chamada.
func receber() -> Array:
	var agora := Time.get_ticks_msec()
	while not _fila_atraso.is_empty() and _fila_atraso[0][0] <= agora:
		var item: Array = _fila_atraso.pop_front()
		_colocar(item[1], item[2], item[3])
	var r := []
	while _udp.is_bound() and _udp.get_available_packet_count() > 0:
		var pacote := _udp.get_packet()
		var ip := _udp.get_packet_ip()
		var porta := _udp.get_packet_port()
		if perda_simulada > 0.0 and randf() < perda_simulada:
			pacotes_descartados += 1
			continue
		pacotes_recebidos += 1
		bytes_recebidos += pacote.size()
		r.append([pacote, ip, porta])
	return r


func _colocar(pacote: PackedByteArray, ip: String, porta: int) -> void:
	if not _udp.is_bound():
		return
	_udp.set_dest_address(ip, porta)
	_udp.put_packet(pacote)
	pacotes_enviados += 1
	bytes_enviados += pacote.size()


## IPs IPv4 desta máquina na rede local (para mostrar ao host).
static func ips_locais() -> PackedStringArray:
	var r := PackedStringArray()
	for ip in IP.get_local_addresses():
		if ip.is_valid_ip_address() and not ip.contains(":") and not ip.begins_with("127."):
			r.append(ip)
	return r
