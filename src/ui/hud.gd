extends Control
## Игровой HUD: контекстная подсказка, субтитры, уведомление о волне радио,
## памятка по управлению в начале рейса. Всё в координатах 1920×1080.

var _prompt_label: Label
var _sub_panel: PanelContainer
var _sub_speaker: Label
var _sub_text: Label
var _toast_panel: PanelContainer
var _toast_label: Label
var _tutorial_panel: PanelContainer
var _foot_hint_panel: PanelContainer
var _status_panel: PanelContainer
var _status_gear: Label
var _status_clutch: Label
var _status_engine: Label
var _status_transfer: Label
var _status_supply: Label
var _warn_label: Label

var _warn_timer := 0.0
var _sub_queue: Array[Dictionary] = []
var _sub_timer := 0.0
var _sub_active := false
var _toast_timer := 0.0
var _tutorial_timer := 0.0
var _foot_hint_timer := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full_rect(self)
	_build()


func _build() -> void:
	# --- контекстная подсказка внизу по центру
	_prompt_label = UiKit.label("", 32, Color(0.97, 0.92, 0.80))
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_label.anchor_left = 0.0
	_prompt_label.anchor_right = 1.0
	_prompt_label.anchor_top = 1.0
	_prompt_label.anchor_bottom = 1.0
	_prompt_label.offset_left = 0.0
	_prompt_label.offset_right = 0.0
	_prompt_label.offset_top = -112.0
	_prompt_label.offset_bottom = -54.0
	_prompt_label.add_theme_constant_override("outline_size", 9)
	_prompt_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.88))
	_prompt_label.visible = false
	add_child(_prompt_label)

	# --- субтитры над подсказкой
	_sub_panel = PanelContainer.new()
	_sub_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sub_panel.anchor_left = 0.5
	_sub_panel.anchor_right = 0.5
	_sub_panel.anchor_top = 1.0
	_sub_panel.anchor_bottom = 1.0
	_sub_panel.offset_left = -790.0
	_sub_panel.offset_right = 790.0
	_sub_panel.offset_top = -292.0
	_sub_panel.offset_bottom = -122.0
	_sub_panel.add_theme_stylebox_override("panel", UiKit.panel_style(Color(0.012, 0.018, 0.03, 0.80), Color(0.42, 0.34, 0.24, 0.55), 2, 20))
	add_child(_sub_panel)
	var sub_vb := VBoxContainer.new()
	sub_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	sub_vb.add_theme_constant_override("separation", 8)
	sub_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sub_panel.add_child(sub_vb)
	_sub_speaker = UiKit.label("", 15, UiKit.AMBER, true)
	_sub_speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_vb.add_child(_sub_speaker)
	_sub_text = UiKit.label("", 33, UiKit.TEXT)
	_sub_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub_text.custom_minimum_size = Vector2(1460.0, 0.0)
	sub_vb.add_child(_sub_text)
	_sub_panel.visible = false

	# --- уведомление о волне радио (сверху справа)
	_toast_panel = PanelContainer.new()
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.anchor_left = 1.0
	_toast_panel.anchor_right = 1.0
	_toast_panel.anchor_top = 0.0
	_toast_panel.anchor_bottom = 0.0
	_toast_panel.offset_left = -620.0
	_toast_panel.offset_right = -48.0
	_toast_panel.offset_top = 40.0
	_toast_panel.offset_bottom = 106.0
	_toast_panel.add_theme_stylebox_override("panel", UiKit.panel_style(Color(0.02, 0.028, 0.045, 0.84), Color(0.42, 0.34, 0.24, 0.75), 2, 18))
	add_child(_toast_panel)
	_toast_label = UiKit.label("", 15, UiKit.AMBER, true)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_panel.add_child(_toast_label)
	_toast_panel.visible = false

	# --- памятка по управлению (вверху слева, чтобы не пересекалась с субтитрами)
	_tutorial_panel = PanelContainer.new()
	_tutorial_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tutorial_panel.anchor_left = 0.0
	_tutorial_panel.anchor_right = 0.0
	_tutorial_panel.anchor_top = 0.0
	_tutorial_panel.anchor_bottom = 0.0
	_tutorial_panel.offset_left = 48.0
	_tutorial_panel.offset_right = 1160.0
	_tutorial_panel.offset_top = 36.0
	_tutorial_panel.offset_bottom = 330.0
	_tutorial_panel.add_theme_stylebox_override("panel", UiKit.panel_style(Color(0.015, 0.022, 0.035, 0.62), Color(0.42, 0.36, 0.28, 0.45), 1, 20))
	add_child(_tutorial_panel)
	var tvb := VBoxContainer.new()
	tvb.add_theme_constant_override("separation", 9)
	tvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tutorial_panel.add_child(tvb)
	for line in [
		"W / S — газ и тормоз     A / D — руль     Пробел — ручник     Backspace — вернуть на дорогу",
		"E — взять ключи · вставить в замок · завести · заглушить     F — свет     Q — радио     R — дворники",
		"Shift — сцепление (зажать)     1 – 4 — передачи     Z — задний ход     N — нейтраль",
		"T — раздатка 2H/4H/4L (на остановленном фургоне)     X — подсос карбюратора",
		"C — выйти из машины (когда фургон остановлен)     E у двери — сесть за руль",
		"Зимой двигатель заводится не сразу — прогрейте его, прежде чем ехать",
	]:
		var l := UiKit.label(line, 22, Color(0.82, 0.84, 0.86))
		tvb.add_child(l)
	_tutorial_panel.visible = false

	# --- памятка «на ногах» (появляется после выхода из машины)
	_foot_hint_panel = PanelContainer.new()
	_foot_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_foot_hint_panel.anchor_left = 0.0
	_foot_hint_panel.anchor_right = 0.0
	_foot_hint_panel.anchor_top = 0.0
	_foot_hint_panel.anchor_bottom = 0.0
	_foot_hint_panel.offset_left = 48.0
	_foot_hint_panel.offset_right = 1160.0
	_foot_hint_panel.offset_top = 36.0
	_foot_hint_panel.offset_bottom = 158.0
	_foot_hint_panel.add_theme_stylebox_override("panel", UiKit.panel_style(Color(0.015, 0.022, 0.035, 0.62), Color(0.42, 0.36, 0.28, 0.45), 1, 20))
	add_child(_foot_hint_panel)
	var fvb := VBoxContainer.new()
	fvb.add_theme_constant_override("separation", 9)
	fvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_foot_hint_panel.add_child(fvb)
	for line in [
		"W A S D — идти (Shift — бежать)     Ctrl — присесть     Пробел — прыжок",
		"мышь — осматриваться     E у водительской двери — сесть за руль",
	]:
		fvb.add_child(UiKit.label(line, 22, Color(0.82, 0.84, 0.86)))
	_foot_hint_panel.visible = false

	# --- статус машины (справа внизу): передача, сцепление, двигатель
	_status_panel = PanelContainer.new()
	_status_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_panel.anchor_left = 1.0
	_status_panel.anchor_right = 1.0
	_status_panel.anchor_top = 0.0
	_status_panel.anchor_bottom = 0.0
	_status_panel.offset_left = -560.0
	_status_panel.offset_right = -36.0
	_status_panel.offset_top = 118.0
	_status_panel.offset_bottom = 392.0
	_status_panel.add_theme_stylebox_override("panel", UiKit.panel_style(Color(0.012, 0.018, 0.03, 0.62), Color(0.42, 0.34, 0.24, 0.45), 1, 16))
	add_child(_status_panel)
	var svb := VBoxContainer.new()
	svb.add_theme_constant_override("separation", 7)
	svb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_panel.add_child(svb)
	_status_gear = UiKit.label("ПЕРЕДАЧА  N", 24, UiKit.AMBER, true)
	svb.add_child(_status_gear)
	_status_clutch = UiKit.label("СЦЕПЛЕНИЕ  отпущено", 21, Color(0.78, 0.80, 0.82))
	svb.add_child(_status_clutch)
	_status_engine = UiKit.label("ДВИГАТЕЛЬ  заглушен", 21, Color(0.78, 0.80, 0.82))
	svb.add_child(_status_engine)
	_status_transfer = UiKit.label("РАЗДАТКА  4H    ПОДСОС  выкл", 21, Color(0.72, 0.74, 0.76))
	svb.add_child(_status_transfer)
	_status_supply = UiKit.label("ТОПЛИВО  —    АКБ  —", 21, Color(0.72, 0.74, 0.76))
	svb.add_child(_status_supply)
	_status_panel.visible = false

	# --- предупреждение по центру над подсказкой
	_warn_label = UiKit.label("", 27, Color(1.0, 0.64, 0.30))
	_warn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warn_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_warn_label.anchor_left = 0.0
	_warn_label.anchor_right = 1.0
	_warn_label.anchor_top = 1.0
	_warn_label.anchor_bottom = 1.0
	_warn_label.offset_left = 0.0
	_warn_label.offset_right = 0.0
	_warn_label.offset_top = -178.0
	_warn_label.offset_bottom = -126.0
	_warn_label.add_theme_constant_override("outline_size", 9)
	_warn_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_warn_label.visible = false
	add_child(_warn_label)


func reset() -> void:
	_sub_queue.clear()
	_sub_active = false
	_sub_timer = 0.0
	if _sub_panel != null:
		_sub_panel.visible = false
	_toast_timer = 0.0
	if _toast_panel != null:
		_toast_panel.visible = false
	_tutorial_timer = 0.0
	if _tutorial_panel != null:
		_tutorial_panel.visible = false
	_warn_timer = 0.0
	if _warn_label != null:
		_warn_label.visible = false
	if _status_panel != null:
		_status_panel.visible = false
	if _foot_hint_panel != null:
		_foot_hint_panel.visible = false
	_foot_hint_timer = 0.0
	_set_prompt("")


func set_prompt(text: String) -> void:
	_set_prompt(text)


func _set_prompt(text: String) -> void:
	if _prompt_label == null:
		return
	_prompt_label.text = text
	_prompt_label.visible = text != ""


func show_warning(text: String, duration: float = 2.4) -> void:
	if _warn_label == null:
		return
	_warn_label.text = text
	_warn_label.visible = true
	_warn_timer = duration


func hide_vehicle_status() -> void:
	if _status_panel != null:
		_status_panel.visible = false


func show_foot_hint(duration: float = 7.0) -> void:
	if _foot_hint_panel == null:
		return
	_foot_hint_timer = duration
	_foot_hint_panel.visible = true
	_foot_hint_panel.modulate.a = 1.0


func hide_foot_hint() -> void:
	_foot_hint_timer = 0.0
	if _foot_hint_panel != null:
		_foot_hint_panel.visible = false


func set_vehicle_status(st: Dictionary) -> void:
	if _status_panel == null:
		return
	_status_panel.visible = true
	var g: int = int(st.get("gear", 0))
	var gname := "N"
	if g == -1:
		gname = "R"
	elif g > 0:
		gname = "%d" % g
	_status_gear.text = "ПЕРЕДАЧА  " + gname
	var cl: bool = bool(st.get("clutch_pressed", false))
	_status_clutch.text = "СЦЕПЛЕНИЕ  " + ("ВЫЖАТО" if cl else "отпущено")
	_status_clutch.add_theme_color_override("font_color", UiKit.AMBER if cl else Color(0.72, 0.74, 0.76))
	var running: bool = bool(st.get("engine_on", false))
	var cranking: bool = bool(st.get("cranking", false))
	if cranking:
		_status_engine.text = "ДВИГАТЕЛЬ  стартер…"
		_status_engine.add_theme_color_override("font_color", UiKit.AMBER)
	elif not running:
		_status_engine.text = "ДВИГАТЕЛЬ  заглушен"
		_status_engine.add_theme_color_override("font_color", Color(0.72, 0.74, 0.76))
	elif bool(st.get("cold", false)):
		var t: float = float(st.get("temp", 0.0))
		var pct := int(clampf((t - 0.10) / (0.40 - 0.10), 0.0, 1.0) * 100.0)
		_status_engine.text = "ДВИГАТЕЛЬ  холодный · прогрев %d%%" % pct
		_status_engine.add_theme_color_override("font_color", Color(0.96, 0.68, 0.34))
	else:
		_status_engine.text = "ДВИГАТЕЛЬ  прогрет"
		_status_engine.add_theme_color_override("font_color", Color(0.68, 0.88, 0.62))
	# Раздатка, подсос, топливо и АКБ
	var tm: String = str(st.get("transfer_mode", "4H"))
	var ch: bool = bool(st.get("choke", false))
	_status_transfer.text = "РАЗДАТКА  %s    ПОДСОС  %s" % [tm, "вкл" if ch else "выкл"]
	_status_transfer.add_theme_color_override("font_color", UiKit.AMBER if ch else Color(0.72, 0.74, 0.76))
	var fl: float = float(st.get("fuel_level", 0.0))
	var fc: float = float(st.get("fuel_capacity", 0.0))
	var bv: float = float(st.get("battery_voltage", 0.0))
	var bp: int = int(round(float(st.get("battery_percent", 0.0))))
	_status_supply.text = "ТОПЛИВО  %.1f / %.0f л    АКБ  %.1f В (%d%%)" % [fl, fc, bv, bp]
	var supply_warn: bool = (fc > 0.0 and fl < fc * 0.15) or bp < 30
	_status_supply.add_theme_color_override("font_color", UiKit.AMBER if supply_warn else Color(0.72, 0.74, 0.76))


func show_subtitle(speaker: String, text: String, duration: float) -> void:
	_sub_queue.append({"speaker": speaker, "text": text, "duration": maxf(duration, 1.4)})
	if not _sub_active:
		_next_subtitle()


func _next_subtitle() -> void:
	if _sub_queue.is_empty():
		_sub_active = false
		_sub_panel.visible = false
		return
	var item: Dictionary = _sub_queue.pop_front()
	var speaker: String = item["speaker"]
	_sub_speaker.text = speaker
	_sub_speaker.visible = speaker != ""
	_sub_text.text = str(item["text"])
	_sub_panel.visible = true
	_sub_timer = float(item["duration"])
	_sub_active = true


func show_radio_toast(text: String) -> void:
	if _toast_panel == null:
		return
	_toast_label.text = text
	_toast_panel.visible = true
	_toast_panel.modulate.a = 1.0
	_toast_timer = 2.6


func show_tutorial(duration: float) -> void:
	if _tutorial_panel == null:
		return
	if duration <= 0.0:
		_tutorial_timer = 0.0
		_tutorial_panel.visible = false
		return
	_tutorial_timer = duration
	_tutorial_panel.visible = true
	_tutorial_panel.modulate.a = 1.0


func _process(delta: float) -> void:
	if _sub_active:
		_sub_timer -= delta
		if _sub_timer <= 0.0:
			_next_subtitle()
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_panel != null:
			_toast_panel.modulate.a = clampf(_toast_timer / 0.45, 0.0, 1.0)
			if _toast_timer <= 0.0:
				_toast_panel.visible = false
	if _tutorial_timer > 0.0:
		_tutorial_timer -= delta
		if _tutorial_panel != null:
			_tutorial_panel.modulate.a = clampf(_tutorial_timer / 0.9, 0.0, 1.0)
			if _tutorial_timer <= 0.0:
				_tutorial_panel.visible = false
	if _foot_hint_timer > 0.0:
		_foot_hint_timer -= delta
		if _foot_hint_panel != null:
			_foot_hint_panel.modulate.a = clampf(_foot_hint_timer / 0.9, 0.0, 1.0)
			if _foot_hint_timer <= 0.0:
				_foot_hint_panel.visible = false
	if _warn_timer > 0.0:
		_warn_timer -= delta
		if _warn_timer <= 0.0 and _warn_label != null:
			_warn_label.visible = false
