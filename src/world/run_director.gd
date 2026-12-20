class_name RunDirector
extends Node
## Координатор событий рейса: ведёт состояние смены (время, пробег, остановки,
## флаги событий и развилки), запускает сюжетные события по мере продвижения по
## трассе (радиореплики диспетчера, лось, машина в кювете, переезд, деревня),
## проигрывает диалог с незнакомцем и завершает рейс (финальная реплика,
## затемнение, результаты). World предоставляет доступ к состоянию рейса и
## управляет режимами (меню / рейс / финал).

var world: World

# --- состояние рейса
var run_time := 0.0
var ignition_started := false
var run_finished_flag := false
var intro_played := false
var road_check_played := false
var village_line_played := false
var odometer_run := 0.0
var stops_count := 0
var branch := "none"           # none / helped / towed / passed
var dialog_active := false
var stalled_talked := false

var _stop_accum := 0.0
var _stop_armed := true
var _moving_accum := 0.0
var _passed_branch := false
var _tow_announced := false
var _helped_leave_checked := false

# --- лось (появляется на дороге, если ехать быстро)
var _elk_holder: Node3D
var _elk_inner: Node3D
var _elk_legs: Array = []
var _elk_active := false
var _elk_done := false
var _elk_t := 0.0


func setup(w: World) -> void:
	world = w


func build_elk() -> void:
	## Собрать лося у обочины (стоит скрытым до срабатывания события).
	_elk_holder = Node3D.new()
	_elk_holder.name = "ElkHolder"
	_elk_holder.transform = Transform3D(world.route.ground_basis(world._s_elk), world.route.sample_pos(world._s_elk))
	add_child(_elk_holder)
	_elk_inner = Node3D.new()
	_elk_holder.add_child(_elk_inner)
	var elk_data := Models.add_elk(_elk_inner)
	_elk_legs = elk_data["legs"]
	_elk_holder.visible = false


func reset() -> void:
	## Сброс состояния рейса перед новой сменой.
	run_time = 0.0
	ignition_started = false
	run_finished_flag = false
	intro_played = false
	road_check_played = false
	village_line_played = false
	odometer_run = 0.0
	stops_count = 0
	_stop_accum = 0.0
	_stop_armed = true
	_moving_accum = 0.0
	branch = "none"
	dialog_active = false
	stalled_talked = false
	_passed_branch = false
	_helped_leave_checked = false
	_tow_announced = false
	_elk_active = false
	_elk_done = false
	_elk_t = 0.0
	if _elk_holder != null:
		_elk_holder.visible = false


# ================================================================ ХОД РЕЙСА
func update(delta: float) -> void:
	## Шаг рейса (пока двигатель заведён и финал не наступил).
	run_time += delta
	odometer_run = world.van.odometer
	update_stop_stats(delta)
	update_events(delta)


func update_stop_stats(delta: float) -> void:
	if odometer_run < 40.0:
		return
	var spd := world.van.linear_velocity.length()
	if spd < 0.7:
		_stop_accum += delta
		_moving_accum = 0.0
		if _stop_accum > 1.4 and _stop_armed:
			stops_count += 1
			_stop_armed = false
	elif spd > 2.6:
		_stop_accum = 0.0
		_moving_accum += delta
		if _moving_accum > 1.5:
			_stop_armed = true


func update_events(delta: float) -> void:
	var van := world.van
	var radio := world.radio
	var stalled := world.stalled
	var s_van := world.s_van
	# Радио-реплика на старой дороге
	if intro_played and not road_check_played and not dialog_active and s_van > 270.0 and s_van < world._s_stalled - 15.0:
		road_check_played = true
		radio.request_dispatch("disp_road", World.TEXT_DISP_ROAD)

	# Лось
	if not _elk_done and not _elk_active and van.forward_speed > 3.5 and s_van > world._s_elk - 112.0 and s_van < world._s_elk - 25.0:
		_elk_active = true
		_elk_t = 0.0
		_elk_holder.visible = true

	# Машину вытащили на дорогу
	if stalled != null and stalled.tow_finished and not _tow_announced:
		_tow_announced = true
		branch = "towed"
		world.radio_toast_requested.emit("МАШИНА НА ДОРОГЕ")
		radio.request_voice("stranger_5", World.STRANGER_SPEAKER, World.TEXT_STRANGER_TOWED, 0.2)
	# Машина в кювете: если проехали мимо
	if not stalled_talked and not _passed_branch and not dialog_active and s_van > world._s_stalled + 46.0:
		_passed_branch = true
		branch = "passed"
		stalled.dismiss()
		radio.request_dispatch("disp_passed", World.TEXT_DISP_PASSED)
	# Если помогли и уехали — аварийка гаснет
	if stalled_talked and not _helped_leave_checked and s_van > world._s_stalled + 60.0:
		_helped_leave_checked = true
		stalled.set_hazards(false)

	# Переезд
	if world.crossing != null and not world.crossing.triggered and s_van > world._s_crossing - 58.0 and s_van < world._s_crossing - 6.0:
		world.crossing.start_sequence()

	# Деревня
	if not village_line_played and not dialog_active and s_van > world._s_village + 26.0:
		village_line_played = true
		radio.request_dispatch("disp_village", World.TEXT_DISP_VILLAGE)

	# Анимация лося
	if _elk_active:
		_elk_t += delta
		var x := -12.0 + 5.0 * _elk_t
		_elk_inner.position.x = x
		_elk_inner.position.y = 0.03 * absf(sin(_elk_t * 9.0))
		for i in _elk_legs.size():
			var leg: Node3D = _elk_legs[i]
			var ph := _elk_t * 9.0 + (PI if i % 2 == 0 else 0.0) + (PI * 0.5 if i >= 2 else 0.0)
			leg.rotation.z = sin(ph) * 0.42
		if _elk_t > 5.4:
			_elk_active = false
			_elk_done = true
			_elk_holder.visible = false


# ================================================================ ЗАПУСК И ДИАЛОГ
func on_engine_started() -> void:
	## Двигатель схватился: старт смены (свет, подсказка, вводная диспетчера).
	if world.mode != World.Mode.RUN:
		return
	ignition_started = true
	if world.van.lights_mode == 0:
		world.van.set_lights(1)
	world.tutorial_requested.emit(26.0)
	_delayed_intro()


func _delayed_intro() -> void:
	await get_tree().create_timer(1.5, false).timeout
	if not is_inside_tree() or world.mode != World.Mode.RUN:
		return
	if intro_played:
		return
	intro_played = true
	world.radio.request_dispatch("disp_intro", World.TEXT_DISP_INTRO)


func start_stranger_dialog() -> void:
	## Разговор с водителем в кювете: реплики незнакомца, затем он уходит к машине.
	if dialog_active or stalled_talked:
		return
	dialog_active = true
	stalled_talked = true
	branch = "helped"
	var stalled := world.stalled
	var radio := world.radio
	stalled.start_dialog_anim()
	for i in World.STRANGER_LINES.size():
		var gap := 0.0 if i == 0 else 0.45
		radio.request_voice(World.STRANGER_FILES[i], World.STRANGER_SPEAKER, World.STRANGER_LINES[i], gap)
	await radio.wait_voices_done()
	if not is_inside_tree():
		return
	await get_tree().create_timer(0.35, false).timeout
	if not is_inside_tree():
		return
	stalled.start_walk_away()
	await get_tree().create_timer(0.8, false).timeout
	dialog_active = false


# ================================================================ ФИНАЛ РЕЙСА
func finish_run() -> void:
	## Финал: заглушить фургон, финальная реплика диспетчера, затемнение, результаты.
	if run_finished_flag:
		return
	run_finished_flag = true
	world.mode = World.Mode.ENDING
	dialog_active = false
	world._emit_prompt("")
	world.van.controls_enabled = false
	world.van.stop_engine()
	world.radio.set_interference(0.0)
	await get_tree().create_timer(1.0, false).timeout
	if not is_inside_tree():
		return
	world.radio.request_dispatch("disp_final", World.TEXT_DISP_FINAL)
	await world.radio.wait_voices_done()
	if not is_inside_tree():
		return
	await get_tree().create_timer(0.9, false).timeout
	if not is_inside_tree():
		return
	world.radio.quiet()
	var tw := create_tween()
	tw.tween_method(world._set_fade, world._fade_value, 1.0, 1.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished
	if not is_inside_tree():
		return
	var results := build_results()
	GameState.last_results = results
	await get_tree().create_timer(0.35, false).timeout
	if not is_inside_tree():
		return
	world.run_finished.emit(results)


func build_results() -> Dictionary:
	var radio := world.radio
	var waves: Dictionary = radio.get_wave_stats()
	var best_key: String = radio.favorite_wave_key()
	var best_time: float = waves.get(best_key, 0.0)
	var wave_text := "—"
	if best_time > 1.0:
		match best_key:
			"zarya":
				wave_text = "88.4 «Заря»"
			"doroga":
				wave_text = "103.7 «Дорога»"
			"sluzhba":
				wave_text = "Служебная волна"
			"shum":
				wave_text = "96.6 · Пустая частота"
			"net_dorozhnoe":
				wave_text = "Дорожное радио · интернет"
			"net_retro":
				wave_text = "Ретро FM · интернет"
			"net_shanson":
				wave_text = "Радио Шансон · интернет"
			_:
				wave_text = "96.6 · Пустая частота"
	var branch_text := "проехал мимо"
	if branch == "towed":
		branch_text = "вытащил машину из кювета"
	elif branch == "helped":
		branch_text = "остановился и поговорил"
	return {
		"time_text": _format_time(run_time),
		"time_seconds": run_time,
		"stops": stops_count,
		"wave": wave_text,
		"branch": branch_text,
		"distance_km": odometer_run / 1000.0,
	}


func _format_time(sec: float) -> String:
	var total := int(round(sec))
	return "%02d:%02d" % [total / 60, total % 60]
