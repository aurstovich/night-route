extends Control
## Меню паузы (Esc во время рейса).

signal resume_requested
signal settings_requested
signal menu_requested

var _resume_btn: Button
var _first_btn: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	UiKit.full_rect(self)
	_build()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.008, 0.012, 0.022, 0.72)
	add_child(dim)
	UiKit.full_rect(dim)

	var center := CenterContainer.new()
	add_child(center)
	UiKit.full_rect(center)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 20)
	center.add_child(vb)

	var title := UiKit.label("ПАУЗА", 48, Color(0.96, 0.94, 0.88), true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var sub := UiKit.label("Рейс приостановлен", 27, UiKit.TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)
	vb.add_child(_spacer(18))

	_resume_btn = UiKit.button("ПРОДОЛЖИТЬ", Vector2(620, 76), 22, HORIZONTAL_ALIGNMENT_CENTER)
	vb.add_child(_resume_btn)
	var settings_btn := UiKit.button("НАСТРОЙКИ", Vector2(620, 72), 21, HORIZONTAL_ALIGNMENT_CENTER)
	vb.add_child(settings_btn)
	var menu_btn := UiKit.button("В МЕНЮ", Vector2(620, 72), 21, HORIZONTAL_ALIGNMENT_CENTER)
	vb.add_child(menu_btn)

	_resume_btn.pressed.connect(func() -> void:
		UiKit.play_click(self)
		resume_requested.emit()
	)
	settings_btn.pressed.connect(func() -> void:
		UiKit.play_click(self)
		settings_requested.emit()
	)
	menu_btn.pressed.connect(func() -> void:
		UiKit.play_click(self)
		menu_requested.emit()
	)


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func open_menu() -> void:
	visible = true
	if _resume_btn != null:
		_resume_btn.grab_focus.call_deferred()
