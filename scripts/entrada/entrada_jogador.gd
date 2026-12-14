class_name EntradaJogador
extends RefCounted
## Input de um lutador num tick, separado de onde ele vem (teclado, rede...).
## O lutador só pergunta "está apertado?" / "acabou de apertar?" / "eixo".
##
## bits: um bit por ação (ordem em Protocolo.ACOES). bordas: ações que passaram
## de solto para apertado neste tick (o equivalente a is_action_just_pressed).

var bits := 0
var bordas := 0


## Avança um tick. A entrada base não lê nada: quem é dono dela chama definir().
func avancar() -> void:
	definir(bits)


func definir(novos_bits: int) -> void:
	bordas = novos_bits & ~bits
	bits = novos_bits


func pressionado(acao: String) -> bool:
	return (bits & mascara(acao)) != 0


func acabou_de_apertar(acao: String) -> bool:
	return (bordas & mascara(acao)) != 0


## -1 (esquerda), 0 ou 1 (direita), como Input.get_axis.
func eixo() -> float:
	return float(pressionado("right")) - float(pressionado("left"))


static func mascara(acao: String) -> int:
	var i := Protocolo.ACOES.find(acao)
	return 0 if i < 0 else 1 << i
