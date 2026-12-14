# Protocolo de rede do Ultimate DCC Fighting (versão 1)

Protocolo binário próprio sobre **UDP**, para partidas em rede local.
Implementação: `scripts/rede/protocolo.gd` (constantes e codificação),
`scripts/rede/sessao_udp.gd` (confiabilidade) e `scripts/rede/transporte_udp.gd` (socket).

- Todos os números são **little endian**.
- Textos (nomes) têm **16 bytes fixos**, em UTF-8, completados com zeros.
- `f32` = ponto flutuante de 32 bits (IEEE 754).

## 1. Arquitetura

```
 Cliente A (Godot)                  Servidor dedicado (Godot --headless)                 Cliente B
 teclado -> INPUT 60/s  ───UDP───>  porta 7777, 1 socket para todos            <───UDP───  INPUT 60/s
                                    sessão por IP:porta, salas, luta autoritativa
 desenha <- SNAPSHOT 30/s <──UDP──  simula a luta com os inputs recebidos      ───UDP──>  SNAPSHOT 30/s
```

- **Servidor autoritativo**: só o servidor decide posição, dano, vida, especial e K.O.
  O cliente nunca manda "acertei", só os botões apertados.
- **Portas**: o servidor faz `bind(7777)`. O cliente faz `bind(0)`, e o sistema escolhe uma porta livre.
  O servidor identifica cada jogador pelo par **IP:porta de origem** do primeiro `CONNECT`
  e responde para esse endereço. Pacotes de endereços sem sessão são ignorados, exceto `CONNECT`.

## 2. Cabeçalho (12 bytes, em todo pacote)

| Offset | Tamanho | Campo | Descrição |
|---:|---:|---|---|
| 0 | 2 | `magic` | `0xDCC1`. Pacote com outro valor é descartado |
| 2 | 1 | `opcode` | tipo da mensagem (tabela 4) |
| 3 | 1 | `flags` | bit 0 = `ACK_VALIDO`, bit 1 = `CONFIAVEL` |
| 4 | 2 | `seq` | número deste pacote (contador de 16 bits por sessão, volta a 0) |
| 6 | 2 | `ack` | maior `seq` já recebido do outro lado (só vale com `ACK_VALIDO`) |
| 8 | 4 | `ack_bits` | bit *i* = 1 se o pacote `ack - 1 - i` também chegou |
| 12 | 2 | `id_msg` | **só se `CONFIAVEL`**: id da mensagem confiável (contador próprio de 16 bits) |

Cabeçalho de mensagem não confiável: **12 bytes**. De mensagem confiável: **14 bytes**.

## 3. Confiabilidade (o "UDP adaptado")

1. **Confirmação seletiva.** Todo pacote, de qualquer tipo, leva `ack` + `ack_bits`.
   Cada pacote confirma até 33 pacotes do outro lado. Perder uma confirmação não atrapalha, porque a seguinte repete a informação.
2. **Reenvio.** Cada mensagem confiável fica numa fila de pendentes. O emissor guarda `seq → ids` dos pacotes enviados.
   Quando um `seq` aparece confirmado, as mensagens dele saem da fila. As que não forem confirmadas em
   `RTO = 1,5 × RTT + 20 ms` (limitado a 50–1000 ms) são reenviadas num pacote novo.
3. **RTT.** Medido a cada confirmação, com média móvel `RTT ← RTT + 0,1 × (amostra − RTT)`.
4. **Ordem e duplicatas.** O receptor entrega as mensagens confiáveis na ordem de `id_msg`.
   As que chegam adiantadas esperam num buffer. As repetidas (id já entregue) são descartadas, mas confirmadas de novo.
5. **Keepalive.** Se não houver outro tráfego em 100 ms, a sessão envia um `ACK` (cabeçalho puro, 12 bytes).
   Ao receber uma mensagem confiável, o `ACK` sai no frame seguinte.
6. **Queda.** A sessão é encerrada se ficar **5 s sem receber nada** ou se uma mensagem confiável não for
   confirmada depois de **30 tentativas**.

Mensagens **não confiáveis** (inputs, snapshots, sons, ping) não são reenviadas, porque um dado atrasado já não serve.
- **INPUT** tem redundância: cada pacote repete os últimos 8 ticks, então só se perde um tick se 8 pacotes seguidos se perderem.
- **SNAPSHOT** é sempre o estado completo, então o próximo substitui o que se perdeu.

## 4. Tabela de opcodes

Tamanho total = cabeçalho (12, ou 14 se confiável) + payload. Não inclui os 28 bytes de IP + UDP.

| Opcode | Nome | Sentido | Entrega | Payload | Payload (B) | Total (B) |
|---|---|---|---|---|---:|---:|
| `0x01` | CONNECT | C→S | não confiável, repetido a cada 250 ms | `versao u8` `nome 16B` | 17 | 29 |
| `0x02` | ACCEPT | S→C | confiável | `id_jogador u8` `tick_rate u8` `snapshot_rate u8` | 3 | 17 |
| `0x03` | REJECT | S→C | não confiável | `codigo_erro u8` | 1 | 13 |
| `0x04` | DISCONNECT | C↔S | não confiável, enviado 3× | (vazio) | 0 | 12 |
| `0x05` | PING | C→S | não confiável, 1/s | `tempo_ms u32` | 4 | 16 |
| `0x06` | PONG | S→C | não confiável | `tempo_ms u32` (eco do PING) | 4 | 16 |
| `0x07` | ACK | C↔S | não confiável | (vazio): só confirmação / keepalive | 0 | 12 |
| `0x10` | LIST_ROOMS | C→S | confiável | (vazio) | 0 | 14 |
| `0x11` | ROOM_LIST | S→C | confiável | `n u8` + n × (`id u8` `ocupantes u8` `estado u8` `nome 16B`) | 1 + 19n | 15 + 19n |
| `0x12` | CREATE_ROOM | C→S | confiável | `nome 16B` | 16 | 30 |
| `0x13` | JOIN_ROOM | C→S | confiável | `id_sala u8` | 1 | 15 |
| `0x14` | LEAVE_ROOM | C→S | confiável | (vazio) | 0 | 14 |
| `0x15` | ROOM_STATE | S→C | confiável | `id u8` `estado u8` `nome 16B` + 2 × jogador (20 B) | 58 | 72 |
| `0x16` | SELECT_CHAR | C→S | confiável | `personagem u8` `pronto u8` | 2 | 16 |
| `0x17` | ERROR | S→C | confiável | `codigo_erro u8` | 1 | 15 |
| `0x20` | MATCH_START | S→C | confiável | `personagem_p1 u8` `personagem_p2 u8` `seu_slot u8` | 3 | 17 |
| `0x21` | INPUT | C→S | não confiável, 60/s | `tick_ultimo u32` `n u8` + n × `bits u8` (n = 8) | 5 + n = 13 | 25 |
| `0x22` | SNAPSHOT | S→C | não confiável, 30/s | `tick u32` + 2 × lutador (19 B) + `n u8` + n × projétil (11 B) | 43 + 11n | 55 + 11n |
| `0x23` | EVENT | S→C | não confiável | `tipo u8` `jogador u8` `valor u8` `valor2 u8` | 4 | 16 |
| `0x24` | MATCH_END | S→C | confiável | `vencedor u8` `motivo u8` | 2 | 16 |

### Estruturas

**Jogador em ROOM_STATE (20 bytes):** `presente u8` · `id_jogador u8` · `nome 16B` · `personagem u8` (255 = nenhum) · `pronto u8`

**Lutador em SNAPSHOT (19 bytes):**

| Offset | Tam. | Campo |
|---:|---:|---|
| 0 | 4 | `x f32` |
| 4 | 4 | `y f32` |
| 8 | 1 | `estado` (0 IDLE, 1 WALK, 2 JUMP, 3 ATTACK, 4 AIR_ATTACK, 5 HIT, 6 AIR_HIT, 7 DEAD) |
| 9 | 1 | `anim` (índice: idle, walk, jump, punch, kick, uppercut, hit, die, special) |
| 10 | 1 | `anim_seq` (sobe a cada vez que uma animação recomeça) |
| 11 | 1 | `flags` (bit 0 = virado para a esquerda, bit 1 = invencível) |
| 12 | 2 | `vida u16` (vida × 10) |
| 14 | 1 | `especial u8` (0–100) |
| 15 | 4 | `ack_tick u32`: último tick de INPUT do dono deste lutador já aplicado pelo servidor |

**Projétil em SNAPSHOT (11 bytes):** `id u16` · `x f32` · `y f32` · `flags u8` (bit 0 = indo para a esquerda, bit 1 = dono é o P2)

**Bits do INPUT (1 byte por tick):** bit 0 esquerda · 1 direita · 2 pulo · 3 baixo · 4 soco · 5 chute · 6 especial.
`bits[i]` é o input do tick `tick_ultimo − n + 1 + i`.

### Códigos

| Personagem | 0 Caniato · 1 Gleiph · 2 Knop · 3 Stroele · 255 nenhum |
|---|---|
| Estado da sala | 0 esperando jogador · 1 escolhendo personagem · 2 em luta |
| Motivo do fim | 0 K.O. · 1 desistência (o adversário saiu ou caiu) |
| Evento | 1 SOM: `valor` = índice do som (soco, chute, finalizador, bloqueio, pulo, especial, especial_pronto, derrota, ko), `valor2` = variação de tom × 100 |
| Erro | 1 versão diferente · 2 servidor cheio · 3 sala não existe · 4 sala cheia · 5 sala em luta · 6 já está em sala · 7 personagem inválido · 8 limite de salas |

## 5. Fluxos

**Conexão**
```
C → S  CONNECT (repete a cada 250 ms)      S: cria sessão para IP:porta
S → C  ACCEPT (confiável) + ROOM_LIST      C: CONECTADO
       (versão errada ou servidor cheio → REJECT)
```

**Sala e início da luta**
```
A → S  CREATE_ROOM "Sala do A"    S → A  ROOM_STATE (estado 0)       S → lobby  ROOM_LIST
B → S  JOIN_ROOM 1                S → A,B ROOM_STATE (estado 1)
A → S  SELECT_CHAR (2, pronto)    S → A,B ROOM_STATE
B → S  SELECT_CHAR (1, pronto)    S → A  MATCH_START (2, 1, slot 1)
                                  S → B  MATCH_START (2, 1, slot 2)
```

**Durante a luta (a cada tick de 1/60 s)**
```
C → S  INPUT (tick, últimos 8 inputs)
S      aplica o próximo input de cada jogador e simula
S → C  SNAPSHOT (a cada 2 ticks) e EVENT (sons)
```

**Fim**: `MATCH_END` (confiável) e a sala volta para a seleção (`ROOM_STATE` estado 1).
Se um jogador sai (`LEAVE_ROOM`, `DISCONNECT` ou 5 s sem pacotes), o outro recebe `MATCH_END` com motivo 1.

## 6. Sincronização no cliente

- **Predição local**: o lutador do próprio jogador se move na hora com o teclado, sem esperar o servidor.
  O cliente guarda a posição prevista de cada tick.
- **Reconciliação**: o snapshot traz `ack_tick` e a posição real depois desse tick. A diferença para a posição
  prevista no mesmo tick é corrigida 25% por snapshot (ou na hora, se passar de 64 px).
  Quando o servidor diz que o lutador levou um golpe (HIT/AIR_HIT/DEAD), o cliente para de prever até ele se recuperar.
- **Interpolação**: o adversário e os projéteis são desenhados 4 ticks (~67 ms) no passado, interpolando
  linearmente entre os dois snapshots ao redor desse instante. Isso esconde a chegada irregular dos pacotes.
- **Input no servidor**: cada tick do servidor aplica o próximo tick de input do cliente, em ordem. Se não chegou,
  repete o último. Se acumular mais de 4, consome os extras de uma vez, somando os "apertou" para não perder golpes.

## 7. Banda (por jogador, sem projéteis)

| Sentido | Pacote | Frequência | Bytes/s (com 28 B de IP+UDP) |
|---|---|---:|---:|
| Cliente → servidor | INPUT 25 B | 60/s | (25 + 28) × 60 ≈ **3,2 KB/s** |
| Servidor → cliente | SNAPSHOT 55 B | 30/s | (55 + 28) × 30 ≈ **2,5 KB/s** |
