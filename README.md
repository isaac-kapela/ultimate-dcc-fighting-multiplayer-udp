# 🥊 Ultimate DCC Fighting

![Godot Engine](https://img.shields.io/badge/Godot-4.x-478CBF?style=for-the-badge&logo=godot-engine&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Linux-FCC624?style=for-the-badge&logo=linux&logoColor=black)
![Status](https://img.shields.io/badge/Status-Em%20Desenvolvimento-orange?style=for-the-badge)

Um jogo de luta 2D arcade inspirado em clássicos como **MUGEN** e **Street Fighter**, desenvolvido na **Godot Engine**. O elenco coloca os icônicos professores do **Departamento de Ciência da Computação (DCC)** em combates frenéticos, cada um equipado com habilidades especiais únicas e temáticas!

---

## 🎯 Objetivo do Trabalho

Este projeto é o **Trabalho 2** desenvolvido para a disciplina de desenvolvimento de jogos do DCC/UFJF. O objetivo é aplicar na prática os recursos da **Godot Engine** vistos em aula (cenas e nós, sinais, containers e temas de interface, animações, autoloads e física 2D) na construção de um jogo completo: menu inicial, seleção de personagens, combate entre dois jogadores no mesmo teclado, tela de fim de luta com revanche, instruções e créditos.

---

## 🎮 Elenco de Lutadores

Todos os personagens compartilham os movimentos básicos (andar, pular, soco e chute), mas possuem atributos balanceados individualmente e ataques especiais exclusivos:

| Professor | Especial | Estilo de Golpe |
| :--- | :--- | :--- |
| **Caniato** | 🤖 **Ataque Robótico** | Lança robô que voa em direção ao oponente. |
| **Stroele** | 🪑 **Cadeirada Brutal** | Arremessa um banco de dados brutal em seu oponente. |
| **Knop** | ⚡ **Feixe de Energia** | Dispara um /div na tentativa de prender o oponente em uma Position:Fixed. |
| **Gleiph** | ☕ **Java** | Arremessa uma caneca de café fresquinho da ilha Java. |

---

## ⚔️ Mecânicas de Combate

* **Sistema de Combos (Janela de `0.35s`):** Acertar golpes em sequência permite encadear finalizadores com multiplicador de **1.2x de dano**:
  * `Soco > Soco > Soco`: Sequência rápida com dano focado no último golpe.
  * `Soco > Soco > Chute`: Controle de espaço que aplica *knockback* e afasta o adversário.
* **Barra de Especial (Meter):** Enche progressivamente durante a luta e libera o ataque especial ao atingir **100%**. Para equilibrar a disputa, o lutador que recebe dano carrega a barra **1,1x (10%) mais rápido** do que quem está batendo.

---

## 🌐 Multiplayer em rede local (UDP)

Dois jogadores em computadores diferentes da mesma rede. Protocolo binário próprio sobre **UDP**,
com uma camada de confiabilidade implementada no projeto (sem ENet e sem o `MultiplayerAPI` da Godot).
Especificação completa: [`docs/PROTOCOLO.md`](docs/PROTOCOLO.md).

### Como jogar
1. Num computador: **Jogar Online → Criar servidor aqui**. O jogo abre um servidor dedicado em segundo plano
   (o mesmo executável, sem janela) na porta UDP 7777 e mostra os IPs da máquina.
2. No outro: **Jogar Online**, digitar o IP mostrado e **Conectar**.
3. Um cria a sala, o outro entra, os dois escolhem o personagem e apertam **PRONTO**.
4. Na luta, cada um usa os controles do Player 1 (**WASD**, **C** soco, **V** chute, **X** especial).
   O ping aparece no canto inferior direito.

Firewall: liberar a porta no computador do servidor (`sudo ufw allow 7777/udp` no Linux;
no Windows, permitir o jogo quando o aviso aparecer).

### Servidor dedicado (sem janela)
```bash
# pelo editor/projeto
godot --headless --path . -- --servidor --porta=7777
# pelo executável exportado
./build/ultimate_dcc_fighting_.x86_64 --headless -- --servidor --porta=7777
# simulando rede ruim, para testar a confiabilidade
godot --headless --path . -- --servidor --perda=0.2 --latencia=50
```

### Teste automático
Num clone novo, rode o `--import` antes. Se ele fechar com erro na primeira vez, rode de novo: o Godot às vezes
cai na primeira importação de um projeto, e na segunda termina normalmente.
```bash
godot --headless --path . --import          # só na primeira vez: registra as classes novas
godot --headless --path . -s res://testes/teste_rede.gd
godot --headless --path . -s res://testes/teste_cliente.gd
godot --headless --path . -s res://testes/teste_combate.gd
```
`teste_rede` testa a codificação de todas as mensagens, a entrega confiável de 100 mensagens com 30% de perda e uma
partida completa contra o servidor (conexão, sala, seleção, input aplicado, desconexão).

`teste_cliente` roda o cliente do jogo de verdade (autoload `Rede`, cena da luta, predição e interpolação) contra o
servidor com 40 ms de latência e 5% de perda: confere que o lutador local anda na hora, que a posição bate com a do
servidor, que o adversário se move sem tremer e que a desistência do outro jogador encerra a partida.

`teste_combate` testa a luta pela rede: socos tirando vida do adversário, especial enchendo, sons chegando por `EVENT`,
o lutador local seguindo o servidor enquanto está atordoado, o projétil do especial aparecendo na tela e o fim por K.O.

### Organização do código
| Papel | Arquivos |
|---|---|
| Protocolo e servidor | `scripts/rede/protocolo.gd`, `scripts/rede/sessao_udp.gd`, `scripts/rede/transporte_udp.gd`, `scripts/servidor/` |
| Cliente Godot | `scripts/rede/gerenciador_rede.gd` (autoload `Rede`), `scripts/rede/cliente_partida.gd` (predição e interpolação), `scripts/ui/rede/` e `scenes/rede/` (telas) |
| Gameplay | `scripts/entrada/` (input separado das ações), `scripts/fighter.gd` (modos LOCAL, SERVIDOR, PREDITO, MARIONETE), `scripts/main_game.gd` |

---

## 👥 Equipe

Nina Aguiar · Gustavo Bersan · Ítalo Fagundes · Arthur Marques

Agradecimentos aos professores Caniato, Gleiph, Victor e Igor.

---

## 🎵 Créditos

* **Músicas e efeitos sonoros:** [Pixabay](https://pixabay.com/pt/sound-effects/search/game%20menu%20mortal%20kombat/) (Licença Pixabay)
* **Fonte:** [Pixel Operator](https://www.dafont.com/pixel-operator.font), de Jayvee Enaguas (CC0)
