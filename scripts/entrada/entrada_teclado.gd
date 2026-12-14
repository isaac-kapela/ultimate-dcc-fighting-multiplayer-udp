class_name EntradaTeclado
extends EntradaJogador
## Lê o teclado pelas ações do InputMap com um prefixo ("p1_" ou "p2_").

var prefixo := "p1_"


func _init(prefixo_acoes: String = "p1_") -> void:
	prefixo = prefixo_acoes


func avancar() -> void:
	definir(ler_bits(prefixo))


static func ler_bits(prefixo_acoes: String) -> int:
	var b := 0
	for i in Protocolo.ACOES.size():
		var acao: String = prefixo_acoes + Protocolo.ACOES[i]
		if InputMap.has_action(acao) and Input.is_action_pressed(acao):
			b |= 1 << i
	return b
