class_name World
extends Node3D
## Игровой мир «Ночного рейса»: сборка сцены, режимы (меню / рейс / финал),
## события маршрута, взаимодействие с фургоном, радио, свет и погода.

signal prompt_changed(text: String)
signal tutorial_requested(duration: float)
signal subtitle_requested(speaker: String, text: String, duration: float)
signal radio_toast_requested(text: String)
signal run_finished(results: Dictionary)

enum Mode { MENU, RUN, ENDING }

const DISPATCH_SPEAKER := "РАЦИЯ · ДИСПЕТЧЕР"
const STRANGER_SPEAKER := "НЕЗНАКОМЕЦ"

const TEXT_DISP_INTRO := "Двенадцатый, приём! Наконец-то! Ящики в фургоне — довезёшь до магазина в Нижних Соснах, и смена закрыта. До полуночи успей, понял? Ни пуха!"
const TEXT_DISP_ROAD := "Двенадцатый, как слышно? Дорога старая: фонари через один горят, снег метёт. Ты не гони, ладно? Мне тебя потом по частям собирать неохота."
const TEXT_DISP_PASSED := "Двенадцатый, аварийка на обочине — видел? Рядом никого? Понял... Ладно, я в дежурку стукну, пусть проверят. Ты езжай, не задерживайся."
const TEXT_DISP_VILLAGE := "Двенадцатый, видишь огни? Это Нижние Сосны. Магазин справа, у самой дороги, с вывеской. Притормози, не проскочи — потом по сугробам бегать!"
const TEXT_DISP_FINAL := "Двенадцатый, принял! Ящики на месте — смена закрыта. Всё, выдыхай. Доезжай спокойно, чайку горячего... Хорошей ночи!"
const STRANGER_LINES: Array[String] = [
	"Слышь, шеф! Спасибо, что тормознул! Ты на переезд? Там состав стоит, минут двадцать простоишь, не меньше — так что не гони.",
	"А я вот свою ласточку в кювет убрал — думал, проскочу. Слушай, а вытащишь меня? Трос у меня есть, крепкий, буксировочный!",
	"Зацепи за фаркопы, только трогайся плавно, без рывка. Я рядом постою, послежу. Вытащишь — с меня причитается!",
]
const STRANGER_FILES: Array[String] = ["stranger_1", "stranger_2", "stranger_3"]
# короткие реплики-реакции на буксировку (вне основного диалога)
const TEXT_STRANGER_HOOKED := "Во, вот так! Теперь потихоньку вперёд... Давай, родимая, вылезай!"
const TEXT_STRANGER_TOWED := "О-о, вылезла! Ну, шеф, спасибо! Выручил так выручил — век не забуду!"

var mode: int = Mode.MENU
var post_material: ShaderMaterial

var route: RouteData
var builder: RouteBuilder
var van: Van
var radio: RadioSystem
var environment: Environment
var world_env: WorldEnvironment
var attract_cam: Camera3D
var _debug_cam: Camera3D
var snow_follow: Node3D

var crossing: TrainCrossing
var stalled: StalledCarEvent
var _elk_holder: Node3D
var _elk_inner: Node3D
var _elk_legs: Array = []

var _wind: AudioStreamPlayer
var _buzz: AudioStreamPlayer3D

# --- позиции событий
var _s_elk := 0.0
var _s_stalled := 0.0
var _s_crossing := 0.0
var _s_village := 0.0
var _s_dest := 0.0
var _dest_point := Vector3.ZERO
var _stalled_point := Vector3.ZERO

# --- состояние рейса
var s_van := 0.0
var lateral_van := 0.0
var run_time := 0.0
var ignition_started := false
var run_finished_flag := false
var intro_played := false
var road_check_played := false
var village_line_played := false
var odometer_run := 0.0
var stops_count := 0
var _stop_accum := 0.0
var _stop_armed := true
var _moving_accum := 0.0
var branch := "none"
var dialog_active := false
var stalled_talked := false
var _passed_branch := false
var _tow_announced := false
var _helped_leave_checked := false
var _last_prompt := "@@none@@"
var _time := 0.0
var _fade_value := 0.0

# --- события
var _elk_active := false
var _elk_done := false
var _elk_t := 0.0

# --- камера меню
var _attract_base_pos := Vector3.ZERO
var _attract_look_pos := Vector3.ZERO


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_build_environment()
	route = RouteData.new()
	var total := route.total_length
	_s_elk = RouteProfile.s_elk(total)
	_s_stalled = RouteProfile.s_stalled(total)
	_s_crossing = RouteProfile.s_crossing(total)
	_s_village = RouteProfile.s_village(total)
	_s_dest = RouteProfile.s_dest(total)
	_dest_point = route.sample_point_at(_s_dest, RouteProfile.road_half_width(_s_dest, total) - 1.5, 0.0)
	_stalled_point = route.sample_point_at(_s_stalled, -(RouteProfile.road_half_width(_s_stalled, total) - 2.1), 0.0)

	builder = RouteBuilder.new()
	add_child(builder)
	builder.build(route)

	_build_snow()
	_build_van()
	_build_events()
	_build_attract_camera()
	_build_radio()
	_build_ambience()
	_enter_menu_mode()


# ================================================================ СБОРКА
func _build_environment() -> void:
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.018, 0.026, 0.048)
	sky_mat.sky_horizon_color = Color(0.085, 0.115, 0.170)
	sky_mat.sky_curve = 0.14
	sky_mat.ground_bottom_color = Color(0.025, 0.032, 0.045)
	sky_mat.ground_horizon_color = Color(0.085, 0.115, 0.170)
	sky_mat.ground_curve = 0.08
	sky_mat.sun_angle_max = 0.0
	sky_mat.sun_curve = 0.01
	sky_mat.energy_multiplier = 0.8
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	environment.sky = sky

	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.26, 0.32, 0.48)
	environment.ambient_light_energy = 0.85
	environment.ambient_light_sky_contribution = 0.0

	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.25
	environment.tonemap_white = 1.0

	environment.glow_enabled = true
	environment.glow_intensity = 0.68
	environment.glow_strength = 0.95
	environment.glow_bloom = 0.12
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	environment.glow_hdr_threshold = 0.9
	environment.glow_hdr_scale = 1.6

	environment.fog_enabled = true
	environment.fog_light_color = Color(0.11, 0.14, 0.20)
	environment.fog_light_energy = 0.85
	environment.fog_density = 0.009
	environment.fog_sky_affect = 0.85
	environment.fog_aerial_perspective = 0.0
	environment.fog_sun_scatter = 0.0

	environment.volumetric_fog_enabled = Settings.volumetric_fog
	environment.volumetric_fog_density = 0.032
	environment.volumetric_fog_albedo = Color(0.72, 0.78, 0.88)
	environment.volumetric_fog_emission = Color(0.02, 0.026, 0.04)
	environment.volumetric_fog_emission_energy = 0.6
	environment.volumetric_fog_anisotropy = 0.6
	environment.volumetric_fog_length = 76.0
	environment.volumetric_fog_detail_spread = 2.0
	environment.volumetric_fog_ambient_inject = 0.55
	environment.volumetric_fog_sky_affect = 0.7
	environment.volumetric_fog_temporal_reprojection_enabled = true
	environment.volumetric_fog_temporal_reprojection_amount = 0.8

	world_env.environment = environment
	add_child(world_env)


func _build_snow() -> void:
	snow_follow = Node3D.new()
	snow_follow.name = "SnowFollow"
	add_child(snow_follow)
	_add_snow_layer(snow_follow, "SnowFar", 600, Vector3(19, 6.5, 19), 1.1, 2.1, 0.024, 0.052, Color(0.58, 0.64, 0.78, 0.42), 6.5)
	_add_snow_layer(snow_follow, "SnowNear", 90, Vector3(5.5, 3.2, 5.5), 0.7, 1.4, 0.03, 0.06, Color(0.68, 0.73, 0.84, 0.45), 4.5)


func _add_snow_layer(parent: Node3D, node_name: String, count: int, extents: Vector3, v_min: float, v_max: float, s_min: float, s_max: float, color: Color, lifetime: float) -> void:
	var p := GPUParticles3D.new()
	p.name = node_name
	p.amount = count
	p.lifetime = lifetime
	p.preprocess = lifetime
	p.randomness = 0.85
	p.local_coords = true
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = extents
	pm.direction = Vector3(0.12, -1.0, 0.06)
	pm.spread = 14.0
	pm.initial_velocity_min = v_min
	pm.initial_velocity_max = v_max
	pm.gravity = Vector3(0.25, -0.35, 0.10)
	pm.scale_min = s_min
	pm.scale_max = s_max
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.5
	pm.turbulence_noise_scale = 2.6
	pm.turbulence_influence_min = 0.04
	pm.turbulence_influence_max = 0.13
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	quad.material = MatLib.snow_particle_material(color)
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(-extents - Vector3(6, 6, 6), extents * 2.0 + Vector3(12, 12, 12))
	parent.add_child(p)


func _build_van() -> void:
	van = Van.new()
	van.name = "Van"
	add_child(van)
	van.engine_started.connect(_on_engine_started)
	van.engine_stopped.connect(_on_engine_stopped)


func _build_events() -> void:
	# лось
	_elk_holder = Node3D.new()
	_elk_holder.name = "ElkHolder"
	_elk_holder.transform = Transform3D(route.ground_basis(_s_elk), route.sample_pos(_s_elk))
	add_child(_elk_holder)
	_elk_inner = Node3D.new()
	_elk_holder.add_child(_elk_inner)
	var elk_data := Models.add_elk(_elk_inner)
	_elk_legs = elk_data["legs"]
	_elk_holder.visible = false

	# машина в кювете
	stalled = StalledCarEvent.new()
	stalled.name = "StalledCarEvent"
	add_child(stalled)
	stalled.setup(route, _s_stalled)
	stalled.van_ref = van

	# переезд
	crossing = TrainCrossing.new()
	crossing.name = "TrainCrossing"
	add_child(crossing)
	crossing.setup(route, _s_crossing)


func _build_attract_camera() -> void:
	attract_cam = Camera3D.new()
	attract_cam.name = "AttractCamera"
	attract_cam.fov = 54.0
	attract_cam.near = 0.05
	attract_cam.far = 160.0
	add_child(attract_cam)
	_attract_base_pos = route.sample_point_at(2.7, -4.7, 1.74)
	_attract_look_pos = route.sample_point_at(15.0, 0.35, 1.16)
	attract_cam.position = _attract_base_pos
	attract_cam.look_at(_attract_look_pos, Vector3.UP)


func _build_radio() -> void:
	radio = RadioSystem.new()
	add_child(radio)
	radio.subtitle_requested.connect(_on_radio_subtitle)
	radio.toast_requested.connect(_on_radio_toast)
	radio.set_internet_enabled(Settings.internet_radio)


func _build_ambience() -> void:
	_wind = AudioStreamPlayer.new()
	_wind.name = "Wind"
	_wind.bus = "SFX"
	_wind.stream = AudioLib.sfx("wind_loop.wav", true)
	_wind.volume_db = -11.0
	add_child(_wind)
	_wind.add_to_group("pausable_audio")
	if _wind.stream != null:
		_wind.play()
	if not builder.lamps.is_empty():
		_buzz = AudioStreamPlayer3D.new()
		_buzz.name = "LampBuzz"
		_buzz.bus = "SFX"
		_buzz.stream = AudioLib.sfx("lamp_buzz_loop.wav", true)
		_buzz.position = (builder.lamps[0]["pos"] as Vector3) + Vector3(0, -0.35, 0)
		_buzz.volume_db = 0.0
		_buzz.unit_size = 5.5
		_buzz.max_distance = 26.0
		add_child(_buzz)
		_buzz.add_to_group("pausable_audio")
		if _buzz.stream != null:
			_buzz.play()


func _on_radio_subtitle(speaker: String, text: String, duration: float) -> void:
	subtitle_requested.emit(speaker, text, duration)


func _on_radio_toast(text: String) -> void:
	radio_toast_requested.emit(text)


# ================================================================ РЕЖИМЫ
func _enter_menu_mode() -> void:
	mode = Mode.MENU
	_reset_van_on_route(RouteProfile.START_S, 0.0)
	van.set_cab_mode(false)
	van.set_lights(0)
	van.controls_enabled = false
	van.look_enabled = false
	attract_cam.current = true
	if _wind != null:
		_wind.volume_db = -11.0
	if radio != null:
		radio.quiet()


func begin_run() -> void:
	if mode != Mode.MENU:
		return
	mode = Mode.RUN
	_reset_run_state()
	attract_cam.current = false
	van.set_cab_mode(true)
	van.reset_look()
	van.controls_enabled = true
	van.look_enabled = true
	van.prepare_cold_start()
	radio.start_run()
	if _wind != null:
		_wind.volume_db = -14.0
	_fade_value = 1.0
	_set_fade(1.0)
	var tw := create_tween()
	tw.tween_method(_set_fade, 1.0, 0.0, 1.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_emit_prompt("[E]  Взять ключи с панели")


func _reset_run_state() -> void:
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
	_elk_holder.visible = false
	_last_prompt = "@@none@@"
	s_van = RouteProfile.START_S
	lateral_van = 0.0


func _set_fade(v: float) -> void:
	_fade_value = v
	if post_material != null:
		post_material.set_shader_parameter("fade", clampf(v, 0.0, 1.0))


func apply_settings() -> void:
	if environment != null:
		environment.volumetric_fog_enabled = Settings.volumetric_fog
	if radio != null:
		radio.set_internet_enabled(Settings.internet_radio)


func _active_camera() -> Camera3D:
	if mode == Mode.MENU:
		return attract_cam
	if _debug_cam != null and _debug_cam.current:
		return _debug_cam
	return van.cab_camera


# ================================================================ ВВОД
func handle_action_input(event: InputEvent) -> bool:
	## Обработка действий рейса; вызывается из Main (мир находится в SubViewport).
	if mode != Mode.RUN or dialog_active or run_finished_flag:
		return false
	if event.is_action_pressed("interact"):
		_on_interact()
		return true
	elif event.is_action_pressed("gear_1"):
		_try_gear(1)
		return true
	elif event.is_action_pressed("gear_2"):
		_try_gear(2)
		return true
	elif event.is_action_pressed("gear_3"):
		_try_gear(3)
		return true
	elif event.is_action_pressed("gear_4"):
		_try_gear(4)
		return true
	elif event.is_action_pressed("gear_reverse"):
		_try_gear(-1)
		return true
	elif event.is_action_pressed("gear_neutral"):
		_try_gear(0)
		return true
	elif event.is_action_pressed("lights"):
		if van.engine_on:
			van.toggle_lights()
		return true
	elif event.is_action_pressed("radio"):
		if van.engine_on or van.key_state >= 2:
			radio.cycle_wave()
		return true
	elif event.is_action_pressed("wipers"):
		if van.engine_on:
			van.toggle_wipers()
		return true
	elif event.is_action_pressed("reset_vehicle"):
		_reset_van_from_stuck()
		return true
	return false


func _try_gear(g: int) -> void:
	if not van.controls_enabled:
		return
	van.shift_to(g)


func _on_interact() -> void:
	if van.is_starting():
		return
	if not van.engine_on:
		match van.key_state:
			0:
				van.take_keys()
			1:
				van.insert_key()
			_:
				van.start_engine()
		return
	if _near_dest_for_finish():
		_finish_run()
		return
	if _can_talk_to_stranger():
		_start_stranger_dialog()
		return
	if _can_tow_car():
		stalled.attach_tow(van)
		if stalled.is_rope_attached():
			radio.request_voice("stranger_4", STRANGER_SPEAKER, TEXT_STRANGER_HOOKED, 0.25)
		return
	if stalled != null and stalled.is_rope_attached() and van.linear_velocity.length() < 0.5:
		stalled.detach_tow()
		return
	if van.linear_velocity.length() < 0.7:
		van.stop_engine()
		van.controls_enabled = true


func _near_dest_for_finish() -> bool:
	if not ignition_started:
		return false
	var d := Vector2(van.global_position.x - _dest_point.x, van.global_position.z - _dest_point.z).length()
	if d > 9.5:
		return false
	return van.linear_velocity.length() < 0.95


func _can_tow_car() -> bool:
	## Взять легковушку на буксир можно после разговора с водителем, стоя рядом с ней.
	if stalled == null or not stalled_talked or dialog_active or _passed_branch or run_finished_flag:
		return false
	if not stalled.is_inside_tree() or stalled.tow_finished or stalled.is_rope_attached():
		return false
	if van.linear_velocity.length() > 0.9:
		return false
	return stalled.can_attach_tow(van)


func _can_talk_to_stranger() -> bool:
	if stalled == null or stalled_talked or _passed_branch or dialog_active:
		return false
	if not stalled.is_inside_tree():
		return false
	var d := Vector2(van.global_position.x - stalled.man_world_pos.x, van.global_position.z - stalled.man_world_pos.z).length()
	if d > 15.0:
		return false
	if s_van < _s_stalled - 30.0 or s_van > _s_stalled + 40.0:
		return false
	return van.linear_velocity.length() < 1.0


func _reset_van_on_route(s: float, lateral: float) -> void:
	var p := route.sample_point_at(s, lateral, 0.30)
	var basis := Basis(Vector3.UP, route.yaw_at(s))
	van.teleport(Transform3D(basis, p))
	s_van = s


func _reset_van_from_stuck() -> void:
	if dialog_active:
		return
	var s := route.nearest_s(van.global_position, s_van, 70.0)
	var w := RouteProfile.road_half_width(s, route.total_length)
	var lat := clampf(route.lateral_offset(van.global_position, s), -(w - 1.5), w - 1.5)
	var p := route.sample_point_at(s, lat, 0.30)
	van.teleport(Transform3D(Basis(Vector3.UP, route.yaw_at(s)), p))
	s_van = s
	lateral_van = lat


# ================================================================ ДВИГАТЕЛЬ И СОБЫТИЯ
func _on_engine_started() -> void:
	if mode != Mode.RUN:
		return
	ignition_started = true
	if van.lights_mode == 0:
		van.set_lights(1)
	tutorial_requested.emit(26.0)
	_delayed_intro()


func _on_engine_stopped() -> void:
	pass


func _delayed_intro() -> void:
	await get_tree().create_timer(1.5, false).timeout
	if not is_inside_tree() or mode != Mode.RUN:
		return
	if intro_played:
		return
	intro_played = true
	radio.request_dispatch("disp_intro", TEXT_DISP_INTRO)


func _start_stranger_dialog() -> void:
	if dialog_active or stalled_talked:
		return
	dialog_active = true
	stalled_talked = true
	branch = "helped"
	stalled.start_dialog_anim()
	for i in STRANGER_LINES.size():
		var gap := 0.0 if i == 0 else 0.45
		radio.request_voice(STRANGER_FILES[i], STRANGER_SPEAKER, STRANGER_LINES[i], gap)
	await radio.wait_voices_done()
	if not is_inside_tree():
		return
	await get_tree().create_timer(0.35, false).timeout
	if not is_inside_tree():
		return
	stalled.start_walk_away()
	await get_tree().create_timer(0.8, false).timeout
	dialog_active = false


func _finish_run() -> void:
	if run_finished_flag:
		return
	run_finished_flag = true
	mode = Mode.ENDING
	dialog_active = false
	_emit_prompt("")
	van.controls_enabled = false
	van.stop_engine()
	radio.set_interference(0.0)
	await get_tree().create_timer(1.0, false).timeout
	if not is_inside_tree():
		return
	radio.request_dispatch("disp_final", TEXT_DISP_FINAL)
	await radio.wait_voices_done()
	if not is_inside_tree():
		return
	await get_tree().create_timer(0.9, false).timeout
	if not is_inside_tree():
		return
	radio.quiet()
	var tw := create_tween()
	tw.tween_method(_set_fade, _fade_value, 1.0, 1.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished
	if not is_inside_tree():
		return
	var results := _build_results()
	GameState.last_results = results
	await get_tree().create_timer(0.35, false).timeout
	if not is_inside_tree():
		return
	run_finished.emit(results)


func _build_results() -> Dictionary:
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


# ================================================================ ПРОЦЕСС
func _process(delta: float) -> void:
	_time += delta
	if mode == Mode.MENU:
		_update_attract_camera()
	else:
		_update_run(delta)
		if mode == Mode.RUN:
			var radio_on := (van.engine_on or (van.key_state >= 2 and not van.is_starting())) and not run_finished_flag
			radio.set_powered(radio_on)
			if crossing != null:
				radio.set_interference(1.0 if crossing.is_interference_active() else 0.0)
		elif mode == Mode.ENDING:
			radio.set_powered(false)
	_update_snow()
	_update_lamps()
	_update_buzz()


func _update_buzz() -> void:
	## Гудение фонаря следует за ближайшим горящим фонарём (позиционный звук).
	if _buzz == null or builder == null:
		return
	var cam := _active_camera()
	if cam == null:
		return
	var cam_pos := cam.global_position
	var best_pos := Vector3.ZERO
	var best_d2 := INF
	for lm in builder.lamps:
		var lp: Vector3 = lm["pos"]
		if lp.distance_squared_to(cam_pos) < best_d2:
			best_d2 = lp.distance_squared_to(cam_pos)
			best_pos = lp
	_buzz.global_position = best_pos + Vector3(0, -0.4, 0)


func _update_attract_camera() -> void:
	var t := _time
	var off := Vector3(sin(t * 0.21) * 0.12, sin(t * 0.33 + 0.7) * 0.05, cos(t * 0.17) * 0.10)
	var look_off := Vector3(sin(t * 0.13 + 1.1) * 0.16, sin(t * 0.27) * 0.08, cos(t * 0.19) * 0.12)
	attract_cam.position = _attract_base_pos + off
	attract_cam.look_at(_attract_look_pos + look_off, Vector3.UP)


func _update_run(delta: float) -> void:
	s_van = route.nearest_s(van.global_position, s_van, 45.0)
	lateral_van = route.lateral_offset(van.global_position, s_van)
	if mode != Mode.RUN:
		_emit_prompt("")
		return
	if ignition_started and not run_finished_flag:
		run_time += delta
		odometer_run = van.odometer
		_update_stop_stats(delta)
		_update_events(delta)
	_emit_prompt(_compute_prompt())


func _update_stop_stats(delta: float) -> void:
	if odometer_run < 40.0:
		return
	var spd := van.linear_velocity.length()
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


func _update_events(delta: float) -> void:
	# Радио-реплика на старой дороге
	if intro_played and not road_check_played and not dialog_active and s_van > 270.0 and s_van < _s_stalled - 15.0:
		road_check_played = true
		radio.request_dispatch("disp_road", TEXT_DISP_ROAD)

	# Лось
	if not _elk_done and not _elk_active and van.forward_speed > 3.5 and s_van > _s_elk - 112.0 and s_van < _s_elk - 25.0:
		_elk_active = true
		_elk_t = 0.0
		_elk_holder.visible = true

	# Машину вытащили на дорогу
	if stalled != null and stalled.tow_finished and not _tow_announced:
		_tow_announced = true
		branch = "towed"
		radio_toast_requested.emit("МАШИНА НА ДОРОГЕ")
		radio.request_voice("stranger_5", STRANGER_SPEAKER, TEXT_STRANGER_TOWED, 0.2)
	# Машина в кювете: если проехали мимо
	if not stalled_talked and not _passed_branch and not dialog_active and s_van > _s_stalled + 46.0:
		_passed_branch = true
		branch = "passed"
		stalled.dismiss()
		radio.request_dispatch("disp_passed", TEXT_DISP_PASSED)
	# Если помогли и уехали — аварийка гаснет
	if stalled_talked and not _helped_leave_checked and s_van > _s_stalled + 60.0:
		_helped_leave_checked = true
		stalled.set_hazards(false)

	# Переезд
	if crossing != null and not crossing.triggered and s_van > _s_crossing - 58.0 and s_van < _s_crossing - 6.0:
		crossing.start_sequence()

	# Деревня
	if not village_line_played and not dialog_active and s_van > _s_village + 26.0:
		village_line_played = true
		radio.request_dispatch("disp_village", TEXT_DISP_VILLAGE)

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


func _compute_prompt() -> String:
	if dialog_active or run_finished_flag or mode != Mode.RUN:
		return ""
	if not van.engine_on:
		if van.is_starting():
			return "Удерживайте [E] — стартер крутит…"
		match van.key_state:
			0:
				return "[E]  Взять ключи с панели"
			1:
				return "[E]  Вставить ключ в зажигание"
			_:
				return "[E]  Завести двигатель (удерживайте)"
	if _near_dest_for_finish():
		return "[E]  Завершить рейс"
	if _can_talk_to_stranger():
		return "[E]  Открыть окно и поговорить"
	if _can_tow_car():
		return "[E]  Взять машину на буксир"
	if stalled != null and stalled.is_rope_attached() and van.linear_velocity.length() < 0.5:
		return "[E]  Отцепить трос"
	if van.linear_velocity.length() < 0.35:
		return "[E]  Заглушить двигатель"
	return ""


func _emit_prompt(text: String) -> void:
	if text == _last_prompt:
		return
	_last_prompt = text
	prompt_changed.emit(text)


func _update_snow() -> void:
	if snow_follow == null:
		return
	var cam := _active_camera()
	if cam == null:
		return
	var fwd := -cam.global_transform.basis.z
	snow_follow.global_position = cam.global_position + Vector3(0, 2.2, 0) + fwd * 4.0


func _update_lamps() -> void:
	if builder == null:
		return
	var cam := _active_camera()
	if cam == null:
		return
	var cam_pos := cam.global_position
	var max_on := 6
	var candidates: Array = []
	for i in builder.lamps.size():
		var lm: Dictionary = builder.lamps[i]
		var d2 := cam_pos.distance_squared_to(lm["pos"] as Vector3)
		if d2 < 100.0 * 100.0:
			candidates.append([d2, i])
	candidates.sort_custom(func(a, b): return a[0] < b[0])
	var on_set := {}
	for k in mini(max_on, candidates.size()):
		on_set[int(candidates[k][1])] = float(candidates[k][0])
	for i in builder.lamps.size():
		var lm: Dictionary = builder.lamps[i]
		var light: OmniLight3D = lm["light"]
		var should := on_set.has(i)
		light.visible = should
		if should:
			var d := sqrt(float(on_set[i]))
			var fade := clampf(1.0 - (d - 66.0) / 34.0, 0.0, 1.0)
			var energy: float = float(lm["base_energy"]) * (0.4 + 0.6 * fade)
			if bool(lm["flicker"]):
				var t := Time.get_ticks_msec() * 0.001 + float(lm["phase"])
				var f := 0.74 + 0.2 * sin(t * 37.0) + 0.08 * sin(t * 11.3)
				if sin(t * 2.7 + float(lm["phase"])) > 0.93:
					f *= 0.22
				energy *= clampf(f, 0.1, 1.1)
			light.light_energy = energy


# ================================================================ ОТЛАДКА / СКРИНШОТЫ
func debug_make_camera(s: float, lateral: float, up: float, target_s: float, target_lateral: float, target_up: float, fov: float = 60.0) -> Camera3D:
	if _debug_cam == null:
		_debug_cam = Camera3D.new()
		_debug_cam.name = "DebugCamera"
		_debug_cam.near = 0.05
		_debug_cam.far = 180.0
		add_child(_debug_cam)
	_debug_cam.fov = fov
	_debug_cam.position = route.sample_point_at(s, lateral, up)
	_debug_cam.look_at(route.sample_point_at(target_s, target_lateral, target_up), Vector3.UP)
	_debug_cam.current = true
	return _debug_cam


func debug_clear_camera() -> void:
	if _debug_cam != null:
		_debug_cam.current = false


func debug_teleport_run(s: float, lateral: float = 0.0, lights: int = 1) -> void:
	_reset_van_on_route(s, lateral)
	ignition_started = true
	van.debug_set_running()
	van.controls_enabled = true
	van.look_enabled = true
	van.set_lights(lights)
	van.set_cab_mode(true)
	attract_cam.current = false
	if _debug_cam != null:
		_debug_cam.current = false
	mode = Mode.RUN
	_set_fade(0.0)
