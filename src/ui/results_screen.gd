extends Control
## Экран результатов после завершения рейса.

signal menu_requested
signal quit_requested

var _time_val: Label
var _dist_val: Label
var _stops_val: Label
var _wave_val: Label
var _branch_val: Label
var _menu_btn: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	UiKit.full_rect(self)
	_build()
	visible = false


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.010, 0.014, 0.024, 1.0)
	add_child(bg)
	UiKit.full_rect(bg)

	var center := CenterContainer.new()
	add_child(center)
	UiKit.full_rect(center)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 16)
	vb.custom_minimum_size = Vector2(1180, 0)
	center.add_child(vb)

	var kicker := UiKit.label("СМЕНА ЗАКРЫТА  ·  НИЖНИЕ СОСНЫ", 16, UiKit.AMBER, true)
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(kicker)
	var title := UiKit.label("РЕЙС ВЫПОЛНЕН", 54, Color(0.96, 0.94, 0.88), true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var line := ColorRect.new()
	line.color = Color(0.82, 0.55, 0.28, 0.9)
	line.custom_minimum_size = Vector2(720, 3)
	line.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(line)
	vb.add_child(_spacer(10))

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.panel_style(Color(0.03, 0.04, 0.058, 0.92), Color(0.36, 0.30, 0.22, 0.8), 2, 38))
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.custom_minimum_size = Vector2(1020, 0)
	vb.add_child(panel)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 60)
	grid.add_theme_constant_override("v_separation", 18)
	panel.add_child(grid)
	_time_val = _add_row(grid, "Время в пути")
	_dist_val = _add_row(grid, "Пройдено по трассе")
	_stops_val = _add_row(grid, "Остановок в пути")
	_wave_val = _add_row(grid, "Любимая волна")
	_branch_val = _add_row(grid, "Незнакомец на обочине")

	vb.add_child(_spacer(6))
	var thanks := UiKit.label("Спасибо, что были за рулём.", 27, UiKit.TEXT_DIM)
	thanks.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(thanks)
	vb.add_child(_spacer(20))

	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 26)
	vb.add_child(hb)
	_menu_btn = UiKit.button("В МЕНЮ", Vector2(360, 72), 21, HORIZONTAL_ALIGNMENT_CENTER)
	hb.add_child(_menu_btn)
	var quit_btn := UiKit.button("ВЫХОД", Vector2(360, 72), 21, HORIZONTAL_ALIGNMENT_CENTER)
	hb.add_child(quit_btn)
	_menu_btn.pressed.connect(func() -> void:
		UiKit.play_click(self)
		menu_requested.emit()
	)
	quit_btn.pressed.connect(func() -> void:
		UiKit.play_click(self)
		quit_requested.emit()
	)


func _add_row(grid: GridContainer, caption: String) -> Label:
	var l := UiKit.label(caption, 28, UiKit.TEXT_DIM)
	l.custom_minimum_size = Vector2(500, 42)
	grid.add_child(l)
	var v := UiKit.label("—", 30, Color(0.96, 0.92, 0.82))
	v.custom_minimum_size = Vector2(360, 42)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grid.add_child(v)
	return v


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func show_results(results: Dictionary) -> void:
	_time_val.text = str(results.get("time_text", "—"))
	_dist_val.text = "%.1f км" % float(results.get("distance_km", 0.0))
	_stops_val.text = str(int(results.get("stops", 0)))
	_wave_val.text = str(results.get("wave", "—"))
	_branch_val.text = str(results.get("branch", "—"))
	visible = true
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.7)
	if _menu_btn != null:
		_menu_btn.grab_focus.call_deferred()
