class_name UiKit
extends RefCounted
## Общие элементы интерфейса: шрифты, цвета, кнопки, панели.

const AMBER := Color(1.0, 0.70, 0.36)
const AMBER_DIM := Color(0.80, 0.56, 0.30)
const TEXT := Color(0.93, 0.91, 0.86)
const TEXT_DIM := Color(0.64, 0.67, 0.70)
const DARK := Color(0.035, 0.045, 0.065)

static var _font_pixel: Font
static var _font_body: Font


static func font_pixel() -> Font:
	if _font_pixel == null:
		_font_pixel = load("res://assets/fonts/PressStart2P-Regular.ttf")
	return _font_pixel


static func font_body() -> Font:
	if _font_body == null:
		_font_body = load("res://assets/fonts/PTM55FT.ttf")
	return _font_body


static func clear_caches() -> void:
	_font_pixel = null
	_font_body = null


static func label(text: String, size: int, color: Color = TEXT, pixel: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font_pixel() if pixel else font_body())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func button(text: String, min_size: Vector2 = Vector2(560, 74), font_size: int = 22, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.alignment = align
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", font_pixel())
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.86, 0.60))
	b.add_theme_color_override("font_focus_color", Color(1.0, 0.86, 0.60))
	b.add_theme_color_override("font_pressed_color", AMBER)
	b.add_theme_color_override("font_hover_pressed_color", AMBER)
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.45, 0.45))
	b.add_theme_stylebox_override("normal", _button_sb(Color(0.055, 0.07, 0.095, 0.82), Color(0.36, 0.30, 0.22, 0.85), 2))
	b.add_theme_stylebox_override("hover", _button_sb(Color(0.16, 0.115, 0.07, 0.92), AMBER, 2))
	b.add_theme_stylebox_override("pressed", _button_sb(Color(0.26, 0.17, 0.08, 0.95), AMBER, 2))
	b.add_theme_stylebox_override("focus", _button_sb(Color(0.16, 0.115, 0.07, 0.92), AMBER, 3))
	b.add_theme_stylebox_override("disabled", _button_sb(Color(0.04, 0.045, 0.06, 0.6), Color(0.25, 0.25, 0.25, 0.6), 2))
	return b


static func _button_sb(bg: Color, border: Color, bw: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.content_margin_left = 30
	sb.content_margin_right = 30
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	return sb


static func panel_style(bg: Color = Color(0.035, 0.045, 0.065, 0.92), border: Color = Color(0.42, 0.34, 0.24, 0.9), border_w: int = 2, margin: int = 36) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin
	sb.content_margin_bottom = margin
	return sb


static func full_rect(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.offset_left = 0.0
	c.offset_top = 0.0
	c.offset_right = 0.0
	c.offset_bottom = 0.0


static func play_click(host: Node) -> void:
	var stream := AudioLib.sfx("ui_click.wav")
	if stream == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.bus = "SFX"
	p.volume_db = -2.0
	host.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)
