extends Control
## Главное меню поверх «живой» сцены гаража.

signal start_requested
signal settings_requested
signal quit_requested

var _start_btn: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	UiKit.full_rect(self)
	_build()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.008, 0.012, 0.022, 0.12)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	UiKit.full_rect(dim)

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.46, 1.0])
	grad.colors = PackedColorArray([
		Color(0.008, 0.012, 0.024, 0.86),
		Color(0.008, 0.012, 0.024, 0.40),
		Color(0.008, 0.012, 0.024, 0.0),
	])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 256
	gt.height = 8
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	var grad_rect := TextureRect.new()
	grad_rect.texture = gt
	grad_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	grad_rect.stretch_mode = TextureRect.STRETCH_SCALE
	grad_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(grad_rect)
	UiKit.full_rect(grad_rect)

	var bottom := ColorRect.new()
	bottom.color = Color(0.006, 0.010, 0.018, 0.42)
	bottom.anchor_left = 0.0
	bottom.anchor_right = 1.0
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.offset_top = -110.0
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bottom)

	var box := VBoxContainer.new()
	box.anchor_left = 0.0
	box.anchor_top = 0.0
	box.anchor_right = 0.0
	box.anchor_bottom = 0.0
	box.offset_left = 136.0
	box.offset_top = 138.0
	box.offset_right = 1420.0
	box.offset_bottom = 1010.0
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)

	var kicker := UiKit.label("ЗИМА  ·  НОЧЬ  ·  ТРАССА", 16, UiKit.AMBER, true)
	box.add_child(kicker)
	box.add_child(_spacer(40))
	var title := UiKit.label("НОЧНОЙ РЕЙС", 78, Color(0.96, 0.94, 0.88), true)
	title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.72))
	title.add_theme_constant_override("shadow_offset_x", 6)
	title.add_theme_constant_override("shadow_offset_y", 6)
	box.add_child(title)
	box.add_child(_spacer(26))
	var line := ColorRect.new()
	line.color = Color(0.82, 0.55, 0.28, 0.95)
	line.custom_minimum_size = Vector2(640, 4)
	line.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(line)
	box.add_child(_spacer(26))
	var sub := UiKit.label("Последний ночной рейс на старом фургоне.\nДовезти ящики в Нижние Сосны и успеть до полуночи.", 31, Color(0.78, 0.80, 0.84))
	sub.add_theme_constant_override("line_spacing", 8)
	box.add_child(sub)
	box.add_child(_spacer(52))

	var btns := VBoxContainer.new()
	btns.add_theme_constant_override("separation", 18)
	btns.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	btns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(btns)
	_start_btn = UiKit.button("НАЧАТЬ РЕЙС", Vector2(580, 78), 22)
	btns.add_child(_start_btn)
	var settings_btn := UiKit.button("НАСТРОЙКИ", Vector2(580, 74), 21)
	btns.add_child(settings_btn)
	var quit_btn := UiKit.button("ВЫХОД", Vector2(580, 74), 21)
	btns.add_child(quit_btn)
	_start_btn.pressed.connect(func() -> void:
		UiKit.play_click(self)
		start_requested.emit()
	)
	settings_btn.pressed.connect(func() -> void:
		UiKit.play_click(self)
		settings_requested.emit()
	)
	quit_btn.pressed.connect(func() -> void:
		UiKit.play_click(self)
		quit_requested.emit()
	)

	var foot_l := UiKit.label("W A S D — управление  ·  мышь — осмотреться  ·  E — действие  ·  Esc — пауза", 22, Color(0.63, 0.66, 0.70))
	foot_l.anchor_left = 0.0
	foot_l.anchor_right = 0.0
	foot_l.anchor_top = 1.0
	foot_l.anchor_bottom = 1.0
	foot_l.offset_left = 52.0
	foot_l.offset_right = 1500.0
	foot_l.offset_top = -72.0
	foot_l.offset_bottom = -36.0
	add_child(foot_l)
	var foot_r := UiKit.label("вертикальный срез  ·  v1.0", 20, Color(0.55, 0.58, 0.62))
	foot_r.anchor_left = 1.0
	foot_r.anchor_right = 1.0
	foot_r.anchor_top = 1.0
	foot_r.anchor_bottom = 1.0
	foot_r.offset_left = -620.0
	foot_r.offset_right = -48.0
	foot_r.offset_top = -72.0
	foot_r.offset_bottom = -36.0
	foot_r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(foot_r)


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func grab_start_focus() -> void:
	if _start_btn != null:
		_start_btn.grab_focus.call_deferred()
