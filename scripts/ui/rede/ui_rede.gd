class_name UiRede
extends RefCounted
## Peças de interface comuns às telas de rede (mesmo tema e cores do menu).

const TEMA := preload("res://assets/ui/tema_ui.tres")
const FUNDO := preload("res://assets/ui/menu/fundo_ice.png")
const COR_OURO := Color(1.0, 0.82, 0.30)
const COR_TEXTO := Color(1.0, 0.95, 0.75)
const COR_ERRO := Color(1.0, 0.45, 0.4)
const COR_OK := Color(0.55, 0.95, 0.55)


## Monta fundo + painel central e devolve o VBoxContainer onde vai o conteúdo.
static func montar_tela(raiz: Control, largura: float = 760.0) -> VBoxContainer:
	raiz.theme = TEMA
	var fundo := TextureRect.new()
	fundo.texture = FUNDO
	fundo.set_anchors_preset(Control.PRESET_FULL_RECT)
	fundo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fundo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	raiz.add_child(fundo)
	var escurecer := ColorRect.new()
	escurecer.color = Color(0, 0, 0, 0.55)
	escurecer.set_anchors_preset(Control.PRESET_FULL_RECT)
	raiz.add_child(escurecer)
	var centro := CenterContainer.new()
	centro.set_anchors_preset(Control.PRESET_FULL_RECT)
	raiz.add_child(centro)
	var painel := PanelContainer.new()
	painel.custom_minimum_size.x = largura
	var estilo := StyleBoxFlat.new()
	estilo.bg_color = Color(0.08, 0.07, 0.12, 0.92)
	estilo.border_color = COR_OURO
	estilo.set_border_width_all(3)
	estilo.set_content_margin_all(28)
	painel.add_theme_stylebox_override("panel", estilo)
	centro.add_child(painel)
	var caixa := VBoxContainer.new()
	caixa.add_theme_constant_override("separation", 14)
	painel.add_child(caixa)
	return caixa


static func titulo(pai: Node, texto: String) -> Label:
	var l := rotulo(pai, texto, 44, COR_OURO)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


static func rotulo(pai: Node, texto: String, tamanho: int = 24, cor: Color = COR_TEXTO) -> Label:
	var l := Label.new()
	l.text = texto
	l.add_theme_font_size_override("font_size", tamanho)
	l.add_theme_color_override("font_color", cor)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pai.add_child(l)
	return l


static func botao(pai: Node, texto: String, acao: Callable, tamanho: int = 26) -> Button:
	var b := Button.new()
	b.text = texto
	b.add_theme_font_size_override("font_size", tamanho)
	b.custom_minimum_size.y = 48
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(acao)
	pai.add_child(b)
	return b


static func campo(pai: Node, rotulo_texto: String, valor: String, dica: String = "") -> LineEdit:
	var linha := HBoxContainer.new()
	pai.add_child(linha)
	var l := rotulo(linha, rotulo_texto, 24)
	l.custom_minimum_size.x = 190
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	var e := LineEdit.new()
	e.text = valor
	e.placeholder_text = dica
	e.add_theme_font_size_override("font_size", 24)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	linha.add_child(e)
	return e


static func linha(pai: Node) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	pai.add_child(h)
	return h


static func mostrar_status(l: Label, texto: String, erro: bool = false) -> void:
	l.text = texto
	l.add_theme_color_override("font_color", COR_ERRO if erro else COR_OK)
