# 🥊 Ultimate DCC Fighting: multijogador em rede local com UDP

![Godot Engine](https://img.shields.io/badge/Godot-4.7-478CBF?style=for-the-badge&logo=godot-engine&logoColor=white)
![Protocolo](https://img.shields.io/badge/Protocolo-UDP-2E7D32?style=for-the-badge)
![Platform](https://img.shields.io/badge/Platform-Linux-FCC624?style=for-the-badge&logo=linux&logoColor=black)

**Trabalho Final** da disciplina de **Redes de Computadores** do DCC/UFJF.

Partimos do jogo de luta 2D **Ultimate DCC Fighting**, feito em Godot, que só permitia dois jogadores no mesmo
teclado. Neste trabalho, ele passou a ser jogado por **dois jogadores em computadores diferentes da mesma rede
local**. Para isso, criamos um **protocolo de aplicação próprio sobre UDP**, com uma camada de confiabilidade
implementada por nós. Não usamos ENet nem o `MultiplayerAPI` da Godot.

---

## 🎯 Objetivos do trabalho

| Tópico proposto | Como foi atendido |
| :--- | :--- |
| Implementar o protocolo UDP | Protocolo binário com cabeçalho de 12 bytes e 20 tipos de mensagem, enviado por sockets UDP (`PacketPeerUDP`). |
| Fazer a correta comunicação das portas | O servidor escuta na porta fixa 7777, cada cliente usa uma porta escolhida pelo sistema, e o servidor identifica cada jogador pelo par **IP:porta** de origem. |
| Adaptar o UDP para garantir confiabilidade | Confirmações seletivas, reenvio com tempo calculado pelo RTT, entrega em ordem, descarte de duplicatas e detecção de queda, aplicados só às mensagens importantes. |

A especificação completa do protocolo, com o formato byte a byte de cada mensagem, está em
[`docs/PROTOCOLO.md`](docs/PROTOCOLO.md).

O relatório do trabalho está em [`RELATORIO.pdf`](RELATORIO.pdf).

---

## 🏗️ Arquitetura

Usamos uma arquitetura **cliente-servidor com servidor autoritativo**: só o servidor simula a luta e decide
posição, acertos, dano, vida e K.O. Os clientes enviam apenas os botões pressionados e desenham o estado que
recebem. Assim os dois jogadores sempre veem a mesma luta e nenhum cliente consegue enviar um resultado falso.

```
 Cliente A                       Servidor dedicado (o próprio jogo, sem janela)            Cliente B
 porta escolhida                 porta UDP 7777, um socket para todos                      porta escolhida
 pelo sistema                    sessões por IP:porta · salas · luta autoritativa          pelo sistema

 teclado ── INPUT 60/s ──────►   aplica os comandos de cada jogador a cada quadro   ◄────── INPUT 60/s ── teclado
 tela   ◄── SNAPSHOT 30/s ────   envia o estado completo da luta                    ──── SNAPSHOT 30/s ──► tela
```

O servidor é o mesmo executável do jogo rodando com `--headless -- --servidor`, então a lógica de luta é
reaproveitada sem reescrever nada. Cada sala roda a sua luta num `SubViewport` com física própria, para que
salas diferentes não interfiram entre si.

### Protocolo

Todo pacote começa com este cabeçalho (números em little endian):

| Bytes | Campo | Função |
| :---: | :--- | :--- |
| 0–1 | `magic` | Valor fixo `0xDCC1`. Pacotes com outro valor são descartados. |
| 2 | `opcode` | Tipo da mensagem. |
| 3 | `flags` | Bit 0: `ack` válido. Bit 1: mensagem confiável. |
| 4–5 | `seq` | Número de sequência do pacote. |
| 6–7 | `ack` | Maior `seq` recebido do outro lado. |
| 8–11 | `ack_bits` | Quais dos 32 pacotes anteriores ao `ack` também chegaram. |
| 12–13 | `id_msg` | Só em mensagens confiáveis: número da mensagem. |

| Grupo | Mensagens | Entrega |
| :--- | :--- | :--- |
| Conexão | CONNECT, ACCEPT, REJECT, DISCONNECT, PING, PONG, ACK | ACCEPT confiável; CONNECT repetido até a resposta |
| Salas | LIST_ROOMS, ROOM_LIST, CREATE_ROOM, JOIN_ROOM, LEAVE_ROOM, ROOM_STATE, SELECT_CHAR, ERROR | Todas confiáveis |
| Luta | MATCH_START, INPUT, SNAPSHOT, EVENT, MATCH_END | Início e fim confiáveis; INPUT, SNAPSHOT e EVENT sem reenvio |

### Confiabilidade (o "UDP adaptado")

- **Confirmação seletiva:** todo pacote leva `ack` e `ack_bits` e confirma até 33 pacotes do outro lado.
- **Reenvio:** mensagens confiáveis não confirmadas a tempo são reenviadas. O tempo limite é
  `1,5 × RTT + 20 ms`, entre 50 e 1000 ms, com o RTT medido por média móvel.
- **Ordem e duplicatas:** as mensagens confiáveis são entregues na ordem; as repetidas são descartadas.
- **Keepalive e queda:** sem tráfego por 100 ms, a sessão envia um ACK. Depois de 5 s sem receber nada,
  ou de 30 tentativas sem confirmação, a conexão é encerrada.
- **Tempo real sem reenvio:** cada INPUT repete os comandos dos últimos 8 quadros, e cada SNAPSHOT traz o
  estado completo. Assim, um pacote perdido é coberto pelo seguinte sem esperar reenvio.

### Cliente: predição e interpolação

- **Predição:** o lutador do próprio jogador se move na hora, sem esperar o servidor.
- **Reconciliação:** cada SNAPSHOT diz qual foi o último comando aplicado e onde o lutador estava. A diferença
  para a posição prevista é corrigida aos poucos (25% por snapshot).
- **Interpolação:** o adversário é desenhado cerca de 67 ms no passado, entre dois snapshots, para o movimento
  ficar suave mesmo com pacotes chegando de forma irregular.

O consumo é de cerca de **3,2 KB/s** de envio e **2,5 KB/s** de recebimento por jogador.

---

## 🚀 Como executar

Requisitos: **Godot 4.7** e dois computadores na mesma rede (ou duas janelas do jogo no mesmo computador).

```bash
git clone https://github.com/isaac-kapela/ultimate-dcc-fighting-multiplayer-udp.git
cd ultimate-dcc-fighting-multiplayer-udp
godot --headless --path . --import
```

Se o `--import` fechar com erro na primeira vez, rode de novo: o Godot às vezes cai na primeira importação de um
projeto recém-clonado, e na segunda termina normalmente. Depois, abra o projeto no editor e execute (F5).

### Jogando em rede
1. Num computador: **Jogar Online → Criar servidor aqui**. O jogo abre o servidor em segundo plano na porta
   UDP 7777 e mostra os IPs da máquina.
2. No outro: **Jogar Online**, digite o IP mostrado e clique em **Conectar**.
3. Um jogador cria a sala, o outro entra, e os dois escolhem o personagem e clicam em **PRONTO**.
4. Na luta, os dois usam os controles do Player 1: **W A S D** para mover e pular, **C** soco, **V** chute e
   **X** especial. O ping aparece no canto inferior direito.

**Firewall:** libere a porta no computador do servidor (`sudo ufw allow 7777/udp` no Linux; no Windows, permita
o acesso quando o aviso aparecer).

### Servidor dedicado (sem janela)
```bash
godot --headless --path . -- --servidor --porta=7777
# simulando uma rede ruim, para testar a confiabilidade
godot --headless --path . -- --servidor --perda=0.2 --latencia=50
```

---

## 🧪 Testes automáticos

```bash
godot --headless --path . -s res://testes/teste_rede.gd
godot --headless --path . -s res://testes/teste_cliente.gd
godot --headless --path . -s res://testes/teste_combate.gd
```

| Teste | O que verifica |
| :--- | :--- |
| `teste_rede` | Codificação de todas as mensagens; 100 mensagens confiáveis entregues em ordem e sem duplicatas com 30% de perda; partida completa contra o servidor (conexão, sala, escolha de personagem, comandos aplicados, desistência). |
| `teste_cliente` | O jogo real conectado ao servidor com 40 ms de latência e 5% de perda: predição do lutador local, posição igual à do servidor e movimento suave do adversário. |
| `teste_combate` | Luta completa pela rede: dano, barra de especial, sons, lutador atordoado seguindo o servidor, projétil do especial e fim por K.O. |

### Medição da confiabilidade
```bash
godot --headless --path . -s res://testes/medir_confiabilidade.gd
```
Envia 150 mensagens com e sem a camada confiável para cada taxa de perda (0% a 50%) e grava o resultado em
[`docs/medicoes_confiabilidade.csv`](docs/medicoes_confiabilidade.csv). Com a camada, 100% das mensagens chegaram
em todas as taxas; sem ela, a entrega caiu para 49,3% com 50% de perda. O custo é o tempo de entrega, que subiu de
28 ms para 517 ms em média. Os gráficos estão no relatório.

---

## 📁 Organização do código

| Parte | Arquivos |
| :--- | :--- |
| Protocolo e transporte | `scripts/rede/protocolo.gd` (mensagens), `scripts/rede/sessao_udp.gd` (confiabilidade), `scripts/rede/transporte_udp.gd` (socket UDP) |
| Servidor | `scripts/servidor/servidor.gd` (sessões e salas), `scripts/servidor/sala_servidor.gd` (luta autoritativa) |
| Cliente | `scripts/rede/gerenciador_rede.gd` (autoload `Rede`), `scripts/rede/cliente_partida.gd` (predição e interpolação), `scripts/ui/rede/` e `scenes/rede/` (telas) |
| Adaptações no jogo | `scripts/entrada/` (comandos vindos do teclado ou da rede), `scripts/fighter.gd`, `scripts/main_game.gd` |
| Documentação e testes | `docs/PROTOCOLO.md`, `testes/` |

---

## 🎮 O jogo

Jogo de luta 2D em que os lutadores são professores do DCC, cada um com um ataque especial:

| Professor | Especial |
| :--- | :--- |
| **Caniato** | 🤖 Ataque Robótico |
| **Stroele** | 🪑 Cadeirada Brutal |
| **Knop** | ⚡ Feixe de Energia |
| **Gleiph** | ☕ Java |

Golpes em sequência formam combos com finalizador (1,2× de dano), e a barra de especial enche durante a luta.
O modo de dois jogadores no mesmo teclado continua disponível.

---

## 👥 Equipe

- **Isaac Kapela**
- **João Pinheiro Hara**
- **Arthur de Souza Marques**

---

## 🎵 Créditos

* **Jogo base:** Ultimate DCC Fighting, de Nina Aguiar, Gustavo Bersan, Ítalo Fagundes e Arthur Marques.
* **Músicas e efeitos sonoros:** [Pixabay](https://pixabay.com/pt/sound-effects/search/game%20menu%20mortal%20kombat/) (Licença Pixabay)
* **Fonte:** [Pixel Operator](https://www.dafont.com/pixel-operator.font), de Jayvee Enaguas (CC0)
