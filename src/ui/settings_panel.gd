extends Control
## Панель настроек (открывается из главного меню и с паузы).

signal closed

var _sliders: Dictionary = {}
var _checks: Dictionary = {}
var _quality_opt: OptionButton
var _back_btn: Button
var _updating := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	UiKit.full_rect(self)
	_build()
	visible = false


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.008, 0.012, 0.022, 0.78)
	add_child(dim)
	UiKit.full_rect(dim)

	var center := CenterContainer.new()
	add_child(center)
	UiKit.full_rect(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.panel_style(Color(0.035, 0.046, 0.066, 0.97), Color(0.48, 0.38, 0.26, 0.9), 2, 44))
	panel.custom_minimum_size = Vector2(1200, 0)
	center.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 18)
	panel.add_child(vb)

	var title := UiKit.label("НАСТРОЙКИ", 30, UiKit.AMBER, true)
	vb.add_child(title)
	var sep := ColorRect.new()
	sep.color = Color(0.42, 0.34, 0.24, 0.8)
	sep.custom_minimum_size = Vector2(0, 2)
	vb.add_child(sep)

	_add_slider_row(vb, "Громкость общая", 0.0, 1.0, 0.05, "master_volume", true)
	_add_slider_row(vb, "Громкость музыки", 0.0, 1.0, 0.05, "music_volume", true)
	_add_slider_row(vb, "Громкость звуков", 0.0, 1.0, 0.05, "sfx_volume", true)
	_add_slider_row(vb, "Чувствительность мыши", 0.3, 2.5, 0.05, "mouse_sensitivity", false)

	# качество картинки
	var qrow := HBoxContainer.new()
	qrow.add_theme_constant_override("separation", 24)
	var qlbl := UiKit.label("Качество картинки", 28, UiKit.TEXT)
	qlbl.custom_minimum_size = Vector2(470, 44)
	qrow.add_child(qlbl)
	_quality_opt = OptionButton.new()
	_quality_opt.custom_minimum_size = Vector2(430, 46)
	_quality_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quality_opt.add_theme_font_override("font", UiKit.font_body())
	_quality_opt.add_theme_font_size_override("font_size", 26)
	_quality_opt.add_theme_color_override("font_color", UiKit.TEXT)
	_quality_opt.add_theme_color_override("font_hover_color", UiKit.AMBER)
	for l in Settings.RES_LABELS:
		_quality_opt.add_item(l)
	var pop := _quality_opt.get_popup()
	pop.add_theme_font_override("font", UiKit.font_body())
	pop.add_theme_font_size_override("font_size", 26)
	_quality_opt.item_selected.connect(func(idx: int) -> void:
		if _updating:
			return
		Settings.set_value("ps1_quality", idx)
	)
	qrow.add_child(_quality_opt)
	var qhint := UiKit.label("низкое разрешение = PS1-стиль", 21, UiKit.TEXT_DIM)
	qhint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qrow.add_child(qhint)
	vb.add_child(qrow)

	_add_check_row(vb, "Объёмный туман (свет фар в снегу)", "volumetric_fog")
	_add_check_row(vb, "Полноэкранный режим", "fullscreen")
	_add_check_row(vb, "Интернет-радио (потоки станций)", "internet_radio")
	var net_hint := UiKit.label("Интернет-волны воспроизводят общедоступные потоки сторонних радиостанций.\nПрава на эфир и названия принадлежат их владельцам.\nИгра не связана со станциями и не записывает эфир.", 19, UiKit.TEXT_DIM)
	net_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	net_hint.custom_minimum_size = Vector2(1100, 0)
	vb.add_child(net_hint)

	var sep2 := ColorRect.new()
	sep2.color = Color(0.42, 0.34, 0.24, 0.45)
	sep2.custom_minimum_size = Vector2(0, 1)
	vb.add_child(sep2)

	_back_btn = UiKit.button("НАЗАД", Vector2(380, 72), 21, HORIZONTAL_ALIGNMENT_CENTER)
	_back_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_back_btn.pressed.connect(func() -> void:
		UiKit.play_click(self)
		close()
	)
	vb.add_child(_back_btn)


func _add_slider_row(parent: VBoxContainer, text: String, min_v: float, max_v: float, step: float, key: String, percent: bool) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	var lbl := UiKit.label(text, 28, UiKit.TEXT)
	lbl.custom_minimum_size = Vector2(470, 44)
	row.add_child(lbl)
	var sl := HSlider.new()
	sl.min_value = min_v
	sl.max_value = max_v
	sl.step = step
	sl.value = float(Settings.get(key))
	sl.custom_minimum_size = Vector2(430, 44)
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sl)
	var val := UiKit.label("", 26, UiKit.AMBER)
	val.custom_minimum_size = Vector2(130, 44)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)
	parent.add_child(row)
	_sliders[key] = {"slider": sl, "value_label": val, "percent": percent}
	sl.value_changed.connect(func(v: float) -> void:
		if _updating:
			return
		Settings.set_value(key, v)
		_update_value_label(key)
	)
	_update_value_label(key)


func _update_value_label(key: String) -> void:
	if not _sliders.has(key):
		return
	var d: Dictionary = _sliders[key]
	var sl: HSlider = d["slider"]
	var val: Label = d["value_label"]
	if bool(d["percent"]):
		val.text = "%d%%" % int(round(sl.value * 100.0))
	else:
		val.text = "%.1f×" % sl.value


func _add_check_row(parent: VBoxContainer, text: String, key: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	var lbl := UiKit.label(text, 28, UiKit.TEXT)
	lbl.custom_minimum_size = Vector2(470, 44)
	row.add_child(lbl)
	var chk := CheckButton.new()
	chk.button_pressed = bool(Settings.get(key))
	chk.custom_minimum_size = Vector2(70, 44)
	chk.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	chk.add_theme_font_override("font", UiKit.font_body())
	chk.add_theme_font_size_override("font_size", 25)
	chk.add_theme_color_override("font_color", UiKit.AMBER)
	chk.add_theme_color_override("font_pressed_color", UiKit.TEXT)
	chk.add_theme_color_override("font_hover_color", Color(1.0, 0.86, 0.60))
	chk.add_theme_color_override("font_focus_color", Color(1.0, 0.86, 0.60))
	chk.text = "вкл" if chk.button_pressed else "выкл"
	chk.toggled.connect(func(on: bool) -> void:
		chk.text = "вкл" if on else "выкл"
		if _updating:
			return
		Settings.set_value(key, on)
	)
	row.add_child(chk)
	parent.add_child(row)
	_checks[key] = chk


func _sync_from_settings() -> void:
	_updating = true
	for key in _sliders.keys():
		var d: Dictionary = _sliders[key]
		(d["slider"] as HSlider).value = float(Settings.get(key))
		_update_value_label(key)
	for key in _checks.keys():
		var cbtn := _checks[key] as CheckButton
		cbtn.button_pressed = bool(Settings.get(key))
		cbtn.text = "вкл" if cbtn.button_pressed else "выкл"
	if _quality_opt != null:
		_quality_opt.selected = Settings.ps1_quality
	_updating = false


func open() -> void:
	_sync_from_settings()
	visible = true
	if _back_btn != null:
		_back_btn.grab_focus.call_deferred()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		UiKit.play_click(self)
		close()
