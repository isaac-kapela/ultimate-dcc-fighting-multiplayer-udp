class_name Protocolo
extends RefCounted
## Especificação do protocolo binário do Ultimate DCC Fighting (versão 1).
## A documentação completa, com o tamanho de cada pacote, está em docs/PROTOCOLO.md.
##
## Todos os números são little endian. Textos têm tamanho fixo (UTF-8, completados com zeros).

const MAGIC := 0xDCC1
const VERSAO := 1
const PORTA_PADRAO := 7777

# ---------------------------------------------------------------- cabeçalho
## [0-1] magic  [2] opcode  [3] flags  [4-5] seq  [6-7] ack  [8-11] ack_bits
## Se a flag CONFIAVEL estiver ligada, os 2 bytes seguintes são o id da mensagem.
const TAM_CABECALHO := 12
const TAM_ID_CONFIAVEL := 2
const FLAG_ACK_VALIDO := 0x01
const FLAG_CONFIAVEL := 0x02

# ----------------------------------------------------------------- opcodes
# Conexão
const CONNECT := 0x01      ## C→S  não confiável (repetido)  [versao u8][nome 16B]
const ACCEPT := 0x02       ## S→C  confiável                [id_jogador u8][tick_rate u8][snapshot_rate u8]
const REJECT := 0x03       ## S→C  não confiável            [codigo_erro u8]
const DISCONNECT := 0x04   ## C↔S  não confiável (3×)       []
const PING := 0x05         ## C→S  não confiável            [tempo_ms u32]
const PONG := 0x06         ## S→C  não confiável            [tempo_ms u32] (eco)
const ACK := 0x07          ## C↔S  não confiável            [] (só confirmação / keepalive)
# Lobby
const LIST_ROOMS := 0x10   ## C→S  confiável  []
const ROOM_LIST := 0x11    ## S→C  confiável  [n u8] n × [id u8][ocupantes u8][estado u8][nome 16B]
const CREATE_ROOM := 0x12  ## C→S  confiável  [nome 16B]
const JOIN_ROOM := 0x13    ## C→S  confiável  [id_sala u8]
const LEAVE_ROOM := 0x14   ## C→S  confiável  []
const ROOM_STATE := 0x15   ## S→C  confiável  [id u8][estado u8][nome 16B] + 2 × [presente u8][id_jogador u8][nome 16B][personagem u8][pronto u8]
const SELECT_CHAR := 0x16  ## C→S  confiável  [personagem u8][pronto u8]
const ERROR := 0x17        ## S→C  confiável  [codigo_erro u8]
# Partida
const MATCH_START := 0x20  ## S→C  confiável      [personagem_p1 u8][personagem_p2 u8][seu_slot u8]
const INPUT := 0x21        ## C→S  não confiável  [tick_ultimo u32][n u8][n × bits u8]
const SNAPSHOT := 0x22     ## S→C  não confiável  [tick u32] + 2 × lutador (19B) + [n u8] + n × projétil (11B)
const EVENT := 0x23        ## S→C  não confiável  [tipo u8][jogador u8][valor u8][valor2 u8]
const MATCH_END := 0x24    ## S→C  confiável      [vencedor u8][motivo u8]

const NOMES_OPCODES := {
	CONNECT: "CONNECT", ACCEPT: "ACCEPT", REJECT: "REJECT", DISCONNECT: "DISCONNECT",
	PING: "PING", PONG: "PONG", ACK: "ACK", LIST_ROOMS: "LIST_ROOMS", ROOM_LIST: "ROOM_LIST",
	CREATE_ROOM: "CREATE_ROOM", JOIN_ROOM: "JOIN_ROOM", LEAVE_ROOM: "LEAVE_ROOM",
	ROOM_STATE: "ROOM_STATE", SELECT_CHAR: "SELECT_CHAR", ERROR: "ERROR",
	MATCH_START: "MATCH_START", INPUT: "INPUT", SNAPSHOT: "SNAPSHOT", EVENT: "EVENT",
	MATCH_END: "MATCH_END",
}

# ------------------------------------------------------ tempos e limites
const TICK_RATE := 60             ## ticks de simulação por segundo (servidor e cliente)
const TICKS_POR_SNAPSHOT := 2     ## 30 snapshots por segundo
const JANELA_INPUT := 8           ## cada INPUT repete os últimos 8 ticks
const TIMEOUT_MS := 5000          ## sem receber nada por 5 s = conexão perdida
const INTERVALO_CONNECT_MS := 250
const INTERVALO_KEEPALIVE_MS := 100
const INTERVALO_PING_MS := 1000
const RTO_MIN_MS := 50
const RTO_MAX_MS := 1000
const MAX_TENTATIVAS := 30        ## reenvios de uma mensagem confiável antes de desistir
const MAX_JOGADORES := 32
const MAX_SALAS := 16
const TAM_NOME := 16

# ----------------------------------------------------------- erros
const ERRO_VERSAO := 1
const ERRO_SERVIDOR_CHEIO := 2
const ERRO_SALA_INEXISTENTE := 3
const ERRO_SALA_CHEIA := 4
const ERRO_SALA_EM_JOGO := 5
const ERRO_JA_EM_SALA := 6
const ERRO_PERSONAGEM_INVALIDO := 7
const ERRO_LIMITE_SALAS := 8

const TEXTOS_ERRO := {
	ERRO_VERSAO: "Versão do jogo diferente da do servidor",
	ERRO_SERVIDOR_CHEIO: "Servidor cheio",
	ERRO_SALA_INEXISTENTE: "A sala não existe mais",
	ERRO_SALA_CHEIA: "A sala já tem dois jogadores",
	ERRO_SALA_EM_JOGO: "A sala está no meio de uma luta",
	ERRO_JA_EM_SALA: "Você já está em uma sala",
	ERRO_PERSONAGEM_INVALIDO: "Personagem inválido",
	ERRO_LIMITE_SALAS: "Limite de salas do servidor atingido",
}

# ------------------------------------------------------ enums do jogo
const SALA_ESPERANDO := 0   ## só um jogador
const SALA_SELECAO := 1     ## dois jogadores escolhendo personagem
const SALA_LUTA := 2

const NOMES_ESTADO_SALA := ["Esperando", "Escolhendo", "Em luta"]

const MOTIVO_KO := 0
const MOTIVO_DESISTENCIA := 1   ## o outro jogador saiu ou caiu

const EVENTO_SOM := 1           ## valor = índice em SONS, valor2 = variação de tom × 100

const SEM_PERSONAGEM := 255
## Índice no protocolo -> id usado em Partida / main_game.
const PERSONAGENS := ["caniato", "gleiph", "knop", "stroele"]
const NOMES_PERSONAGENS := ["Caniato", "Gleiph", "Knop", "Stroele"]
## Índice -> nome da animação no AnimationPlayer do lutador.
const ANIMACOES := ["idle", "walk", "jump", "punch", "kick", "uppercut", "hit", "die", "special"]
const SONS := ["soco", "chute", "finalizador", "bloqueio", "pulo", "especial", "especial_pronto", "derrota", "ko"]

## Bits do input (um byte por tick).
const ACOES := ["left", "right", "up", "down", "punch", "kick", "special"]

const TAM_LUTADOR := 19
const TAM_PROJETIL := 11


## Lê "--nome=valor" da linha de comando (depois do "--").
static func argumento(nome: String, padrao: String) -> String:
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--%s=" % nome):
			return a.split("=", true, 1)[1]
	return padrao


static func texto_erro(codigo: int) -> String:
	return TEXTOS_ERRO.get(codigo, "Erro desconhecido (%d)" % codigo)


static func nome_opcode(op: int) -> String:
	return NOMES_OPCODES.get(op, "0x%02X" % op)


# ------------------------------------------------------------ textos

static func escrever_texto(buf: PackedByteArray, offset: int, texto: String, tamanho: int = TAM_NOME) -> void:
	var bytes := texto.to_utf8_buffer()
	for i in tamanho:
		buf[offset + i] = bytes[i] if i < bytes.size() else 0


static func ler_texto(buf: PackedByteArray, offset: int, tamanho: int = TAM_NOME) -> String:
	var bytes := buf.slice(offset, offset + tamanho)
	var fim := bytes.find(0)
	if fim >= 0:
		bytes = bytes.slice(0, fim)
	return bytes.get_string_from_utf8()


static func _novo(tamanho: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(tamanho)
	b.fill(0)
	return b


# ------------------------------------------------------------- conexão

static func escrever_connect(nome: String) -> PackedByteArray:
	var b := _novo(1 + TAM_NOME)
	b[0] = VERSAO
	escrever_texto(b, 1, nome)
	return b


static func ler_connect(p: PackedByteArray) -> Dictionary:
	if p.size() < 1 + TAM_NOME:
		return {}
	return {"versao": p[0], "nome": ler_texto(p, 1)}


static func escrever_accept(id_jogador: int) -> PackedByteArray:
	return PackedByteArray([id_jogador, TICK_RATE, TICK_RATE / TICKS_POR_SNAPSHOT])


static func ler_accept(p: PackedByteArray) -> Dictionary:
	if p.size() < 3:
		return {}
	return {"id": p[0], "tick_rate": p[1], "snapshot_rate": p[2]}


static func escrever_u32(valor: int) -> PackedByteArray:
	var b := _novo(4)
	b.encode_u32(0, valor & 0xFFFFFFFF)
	return b


static func ler_u32(p: PackedByteArray) -> int:
	return p.decode_u32(0) if p.size() >= 4 else -1


# --------------------------------------------------------------- lobby

## salas: Array de {"id", "nome", "ocupantes", "estado"}
static func escrever_lista_salas(salas: Array) -> PackedByteArray:
	var n := mini(salas.size(), 255)
	var b := _novo(1 + n * (3 + TAM_NOME))
	b[0] = n
	for i in n:
		var o := 1 + i * (3 + TAM_NOME)
		b[o] = salas[i].id
		b[o + 1] = salas[i].ocupantes
		b[o + 2] = salas[i].estado
		escrever_texto(b, o + 3, salas[i].nome)
	return b


static func ler_lista_salas(p: PackedByteArray) -> Array:
	var r := []
	if p.size() < 1:
		return r
	var n := p[0]
	if p.size() < 1 + n * (3 + TAM_NOME):
		return r
	for i in n:
		var o := 1 + i * (3 + TAM_NOME)
		r.append({"id": p[o], "ocupantes": p[o + 1], "estado": p[o + 2], "nome": ler_texto(p, o + 3)})
	return r


static func escrever_nome(nome: String) -> PackedByteArray:
	var b := _novo(TAM_NOME)
	escrever_texto(b, 0, nome)
	return b


## sala: {"id", "estado", "nome", "jogadores": [2 × {"presente", "id", "nome", "personagem", "pronto"}]}
static func escrever_estado_sala(sala: Dictionary) -> PackedByteArray:
	var b := _novo(2 + TAM_NOME + 2 * (4 + TAM_NOME))
	b[0] = sala.id
	b[1] = sala.estado
	escrever_texto(b, 2, sala.nome)
	for i in 2:
		var j: Dictionary = sala.jogadores[i]
		var o := 2 + TAM_NOME + i * (4 + TAM_NOME)
		b[o] = 1 if j.presente else 0
		b[o + 1] = j.id
		escrever_texto(b, o + 2, j.nome)
		b[o + 2 + TAM_NOME] = j.personagem
		b[o + 3 + TAM_NOME] = 1 if j.pronto else 0
	return b


static func ler_estado_sala(p: PackedByteArray) -> Dictionary:
	if p.size() < 2 + TAM_NOME + 2 * (4 + TAM_NOME):
		return {}
	var jogadores := []
	for i in 2:
		var o := 2 + TAM_NOME + i * (4 + TAM_NOME)
		jogadores.append({
			"presente": p[o] == 1, "id": p[o + 1], "nome": ler_texto(p, o + 2),
			"personagem": p[o + 2 + TAM_NOME], "pronto": p[o + 3 + TAM_NOME] == 1,
		})
	return {"id": p[0], "estado": p[1], "nome": ler_texto(p, 2), "jogadores": jogadores}


static func escrever_selecao(personagem: int, pronto: bool) -> PackedByteArray:
	return PackedByteArray([personagem, 1 if pronto else 0])


static func ler_selecao(p: PackedByteArray) -> Dictionary:
	if p.size() < 2:
		return {}
	return {"personagem": p[0], "pronto": p[1] == 1}


# ------------------------------------------------------------- partida

static func escrever_match_start(p1: int, p2: int, slot: int) -> PackedByteArray:
	return PackedByteArray([p1, p2, slot])


static func ler_match_start(p: PackedByteArray) -> Dictionary:
	if p.size() < 3:
		return {}
	return {"p1": p[0], "p2": p[1], "slot": p[2]}


## bits[i] é o input do tick (tick_ultimo - bits.size() + 1 + i).
static func escrever_input(tick_ultimo: int, bits: Array) -> PackedByteArray:
	var n := bits.size()
	var b := _novo(5 + n)
	b.encode_u32(0, tick_ultimo)
	b[4] = n
	for i in n:
		b[5 + i] = bits[i]
	return b


static func ler_input(p: PackedByteArray) -> Dictionary:
	if p.size() < 5:
		return {}
	var n := p[4]
	if n == 0 or p.size() < 5 + n:
		return {}
	var bits := []
	for i in n:
		bits.append(p[5 + i])
	return {"tick": p.decode_u32(0), "bits": bits}


## lutador: {"x", "y", "estado", "anim", "anim_seq", "flags", "vida", "especial", "ack_tick"}
## projétil: {"id", "x", "y", "flags"}
static func escrever_snapshot(tick: int, lutadores: Array, projeteis: Array) -> PackedByteArray:
	var n := mini(projeteis.size(), 255)
	var b := _novo(4 + 2 * TAM_LUTADOR + 1 + n * TAM_PROJETIL)
	b.encode_u32(0, tick)
	for i in 2:
		var l: Dictionary = lutadores[i]
		var o := 4 + i * TAM_LUTADOR
		b.encode_float(o, l.x)
		b.encode_float(o + 4, l.y)
		b[o + 8] = l.estado
		b[o + 9] = l.anim
		b[o + 10] = l.anim_seq & 0xFF
		b[o + 11] = l.flags
		b.encode_u16(o + 12, clampi(l.vida, 0, 0xFFFF))
		b[o + 14] = clampi(l.especial, 0, 255)
		b.encode_u32(o + 15, l.ack_tick & 0xFFFFFFFF)
	var base := 4 + 2 * TAM_LUTADOR
	b[base] = n
	for i in n:
		var pr: Dictionary = projeteis[i]
		var o := base + 1 + i * TAM_PROJETIL
		b.encode_u16(o, pr.id & 0xFFFF)
		b.encode_float(o + 2, pr.x)
		b.encode_float(o + 6, pr.y)
		b[o + 10] = pr.flags
	return b


static func ler_snapshot(p: PackedByteArray) -> Dictionary:
	var base := 4 + 2 * TAM_LUTADOR
	if p.size() < base + 1:
		return {}
	var lutadores := []
	for i in 2:
		var o := 4 + i * TAM_LUTADOR
		lutadores.append({
			"x": p.decode_float(o), "y": p.decode_float(o + 4), "estado": p[o + 8],
			"anim": p[o + 9], "anim_seq": p[o + 10], "flags": p[o + 11],
			"vida": p.decode_u16(o + 12), "especial": p[o + 14], "ack_tick": p.decode_u32(o + 15),
		})
	var n := p[base]
	if p.size() < base + 1 + n * TAM_PROJETIL:
		return {}
	var projeteis := []
	for i in n:
		var o := base + 1 + i * TAM_PROJETIL
		projeteis.append({"id": p.decode_u16(o), "x": p.decode_float(o + 2), "y": p.decode_float(o + 6), "flags": p[o + 10]})
	return {"tick": p.decode_u32(0), "lutadores": lutadores, "projeteis": projeteis}


static func escrever_evento(tipo: int, jogador: int, valor: int, valor2: int = 0) -> PackedByteArray:
	return PackedByteArray([tipo, jogador, valor, valor2])


static func ler_evento(p: PackedByteArray) -> Dictionary:
	if p.size() < 4:
		return {}
	return {"tipo": p[0], "jogador": p[1], "valor": p[2], "valor2": p[3]}


static func escrever_fim(vencedor: int, motivo: int) -> PackedByteArray:
	return PackedByteArray([vencedor, motivo])


static func ler_fim(p: PackedByteArray) -> Dictionary:
	if p.size() < 2:
		return {}
	return {"vencedor": p[0], "motivo": p[1]}
