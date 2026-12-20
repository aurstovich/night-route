class_name World
extends Node3D
## Игровой мир «Ночного рейса»: сборка сцены, режимы (меню / рейс / финал),
## события маршрута, взаимодействие с фургоном, радио, свет и погода.

signal prompt_changed(text: String)
signal tutorial_requested(duration: float)
signal subtitle_requested(speaker: String, text: String, duration: float)
signal radio_toast_requested(text: String)
signal foot_hint_requested(duration: float)
signal run_finished(results: Dictionary)

enum Mode { MENU, RUN, ENDING }
enum Presence { IN_VAN, EXITING, ON_FOOT, ENTERING }

const DISPATCH_SPEAKER := "РАЦИЯ · ДИСПЕТЧЕР"
const STRANGER_SPEAKER := "НЕЗНАКОМЕЦ"

# --- выход из фургона и пешая прогулка
const FOOT_EYE := 1.62                         # высота глаз стоящего человека
const DOOR_APERTURE_LOCAL := Vector3(-0.86, 1.47, -1.02)   # точка в проёме водительской двери (локально фургону)
const STAND_LOCAL := Vector3(-1.66, 0.0, -0.92)            # место снаружи у водительской двери (локально фургону)
const EXIT_DUR := 1.75
const ENTER_DUR := 1.42
const FOOT_WALK_SPEED := 1.85
const FOOT_RUN_SPEED := 3.3
const FOOT_CROUCH_EYE := 1.06                  # высота глаз в приседе (Ctrl)
const FOOT_CROUCH_SPEED := 1.05                # скорость шага в приседе, м/с
const FOOT_CROUCH_TIME := 0.16                 # время плавного приседания/вставания, с
const FOOT_JUMP_V := 4.7                       # начальная скорость прыжка вверх (Пробел), м/с
const FOOT_JUMP_G := 15.0                      # ускорение свободного падения в прыжке, м/с²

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
var presence: int = Presence.IN_VAN
var post_material: ShaderMaterial

var route: RouteData
var builder: RouteBuilder
var van: Van
var radio: RadioSystem
var environment: Environment
var world_env: WorldEnvironment
var attract_cam: Camera3D
var _debug_cam: Camera3D
var foot_cam: Camera3D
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

# --- игрок на ногах и переходы «вышел / сел в машину»
var _foot_pos := Vector3.ZERO      # точка опоры (ноги) на земле, мировые координаты
var _foot_vel := Vector3.ZERO
var _foot_yaw := 0.0
var _foot_pitch := 0.0
var _foot_s := 0.0
var _foot_bob_t := 0.0
var _foot_step_acc := 0.0
var _foot_crouch := 0.0             # 0 — стоим, 1 — присели (сглажено)
var _foot_jump_y := 0.0             # высота над землёй в прыжке
var _foot_jump_vy := 0.0            # вертикальная скорость в прыжке
var _foot_airborne := false
var _foot_land_dip := 0.0           # просадка камеры при приземлении (затухает)
var _trans_t := 0.0
var _trans_a := Vector3.ZERO       # старт перехода (глаза)
var _trans_b := Vector3.ZERO       # проём водительской двери
var _trans_c := Vector3.ZERO       # конец перехода (глаза)
var _trans_qs := Quaternion.IDENTITY
var _trans_qd := Quaternion.IDENTITY
var _trans_qe := Quaternion.IDENTITY
var _trans_yaw_end := 0.0
var _trans_step := 0
var _trans_door_done := false
var _step_players: Array[AudioStreamPlayer] = []
var _step_idx := 0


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
	_build_foot_cam()
	_build_step_audio()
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


func _build_foot_cam() -> void:
	foot_cam = Camera3D.new()
	foot_cam.name = "FootCamera"
	foot_cam.fov = 72.0
	foot_cam.near = 0.045
	foot_cam.far = 160.0
	foot_cam.current = false
	add_child(foot_cam)


func _build_step_audio() -> void:
	for i in 3:
		var p := AudioStreamPlayer.new()
		p.name = "Footstep%d" % (i + 1)
		p.bus = "SFX"
		p.stream = AudioLib.sfx("footstep_snow_%d.wav" % (i + 1))
		p.volume_db = -3.0
		add_child(p)
		p.add_to_group("pausable_audio")
		_step_players.append(p)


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
	_reset_presence_in_van()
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
	_reset_presence_in_van()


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
	if presence != Presence.IN_VAN and foot_cam != null and foot_cam.current:
		return foot_cam
	return van.cab_camera


func apply_look(relative: Vector2) -> void:
	## Обзор мышью: в кабине — камерой фургона, на ногах — своей (вызывается из Main).
	if mode != Mode.RUN:
		return
	if presence == Presence.IN_VAN:
		van.apply_look(relative)
	elif presence == Presence.ON_FOOT:
		var sens := Van.LOOK_SENS * Settings.mouse_sensitivity
		_foot_yaw = wrapf(_foot_yaw - relative.x * sens, -PI, PI)
		_foot_pitch = clampf(_foot_pitch - relative.y * sens, -1.05, 1.05)


# ================================================================ ВВОД
func handle_action_input(event: InputEvent) -> bool:
	## Обработка действий рейса; вызывается из Main (мир находится в SubViewport).
	if mode != Mode.RUN or dialog_active or run_finished_flag:
		return false
	if presence == Presence.EXITING or presence == Presence.ENTERING:
		return false
	if presence == Presence.ON_FOOT:
		if event.is_action_pressed("interact"):
			if _near_driver_door():
				_start_enter_van()
			return true
		if event.is_action_pressed("jump"):
			_foot_try_jump()
			return true
		return false
	if event.is_action_pressed("exit_vehicle"):
		_request_exit_van()
		return true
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
	if presence == Presence.EXITING:
		_update_transition(delta, true)
	elif presence == Presence.ENTERING:
		_update_transition(delta, false)
	elif presence == Presence.ON_FOOT:
		_update_foot(delta)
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
	if presence == Presence.EXITING or presence == Presence.ENTERING:
		return ""
	if presence == Presence.ON_FOOT:
		if _near_driver_door():
			return "[E]  Сесть за руль"
		return ""
	if not van.engine_on:
		if van.is_starting():
			return "Удерживайте [E] — стартер крутит…"
		match van.key_state:
			0:
				return "[E]  Взять ключи с панели     [C]  Выйти из машины"
			1:
				return "[E]  Вставить ключ в зажигание     [C]  Выйти из машины"
			_:
				return "[E]  Завести двигатель (удерживайте)     [C]  Выйти из машины"
	if _near_dest_for_finish():
		return "[E]  Завершить рейс"
	if _can_talk_to_stranger():
		return "[E]  Открыть окно и поговорить"
	if _can_tow_car():
		return "[E]  Взять машину на буксир"
	if stalled != null and stalled.is_rope_attached() and van.linear_velocity.length() < 0.5:
		return "[E]  Отцепить трос"
	if van.linear_velocity.length() < 0.35:
		return "[E]  Заглушить двигатель     [C]  Выйти из машины"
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


# ================================================================ ВЫХОД ИЗ МАШИНЫ / ПЕШКОМ
func _reset_foot_motion() -> void:
	## Сброс пешего состояния: скорость, шаги, присед, прыжок.
	_foot_vel = Vector3.ZERO
	_foot_bob_t = 0.0
	_foot_step_acc = 0.0
	_foot_crouch = 0.0
	_foot_jump_y = 0.0
	_foot_jump_vy = 0.0
	_foot_airborne = false
	_foot_land_dip = 0.0


func _reset_presence_in_van() -> void:
	presence = Presence.IN_VAN
	_reset_foot_motion()
	_trans_t = 0.0
	_trans_step = 0
	_trans_door_done = false
	if foot_cam != null:
		foot_cam.current = false
	if van != null:
		van.set_driver_visible(true)
		van.parking_brake = false
		van.set_driver_door(false)
		van.snap_driver_door()


func _request_exit_van() -> void:
	if presence != Presence.IN_VAN or dialog_active or run_finished_flag:
		return
	if van.linear_velocity.length() > 0.8:
		van.warning.emit("Остановите фургон, чтобы выйти")
		return
	_start_exit_van()


func _start_exit_van() -> void:
	## Начало выхода: дверь открывается, камера едет из-за руля через проём двери
	## наружу (анимация — в _update_transition).
	presence = Presence.EXITING
	_trans_t = 0.0
	_trans_step = 0
	_trans_door_done = false
	van.force_neutral()
	van.parking_brake = true
	van.controls_enabled = false
	van.look_enabled = false
	van.set_driver_visible(false)
	van.set_driver_door(true)
	van.set_cab_mode(false)
	# место снаружи у водительской двери (с привязкой к рельефу и обочине)
	var stand_w: Vector3 = van.to_global(STAND_LOCAL)
	var s := route.nearest_s(stand_w, s_van, 25.0)
	var w := RouteProfile.road_half_width(s, route.total_length)
	var lat := clampf(route.lateral_offset(stand_w, s), -(w + 0.9), w + 0.9)
	var gp := _ground_point(s, lat)
	_foot_pos = gp
	_foot_s = s
	_reset_foot_motion()
	var yaw0: float = van.global_transform.basis.get_euler().y
	_foot_yaw = yaw0
	_foot_pitch = 0.0
	_trans_yaw_end = yaw0
	_trans_a = van.to_global(Van.CAM_EYE)
	_trans_b = van.to_global(DOOR_APERTURE_LOCAL)
	_trans_c = gp + Vector3(0.0, FOOT_EYE, 0.0)
	_trans_qs = (van.global_transform.basis.orthonormalized() * Basis.from_euler(Vector3(Van.CAM_BASE_PITCH, 0.0, 0.0))).get_rotation_quaternion()
	# смотрим наружу сквозь проём двери (чуть вниз, на дорогу у подножки), а не на петлю двери
	var look_out: Vector3 = van.to_global(Vector3(-3.0, 1.20, -0.95))
	_trans_qd = Basis.looking_at(look_out - _trans_a, Vector3.UP).get_rotation_quaternion()
	_trans_qe = Basis.from_euler(Vector3(0.0, yaw0, 0.0)).get_rotation_quaternion()
	foot_cam.current = true
	foot_cam.global_transform = Transform3D(Basis(_trans_qs), _trans_a)
	_emit_prompt("")


func _near_driver_door() -> bool:
	if presence != Presence.ON_FOOT:
		return false
	var lp := van.to_local(_foot_pos)
	return lp.x < -0.7 and lp.x > -3.2 and lp.z > -2.5 and lp.z < 0.35


func _start_enter_van() -> void:
	## Начало посадки: дверь открывается, камера с улицы через проём едет на место
	## водителя, дверь закрывается (анимация — в _update_transition).
	if presence != Presence.ON_FOOT:
		return
	presence = Presence.ENTERING
	_trans_t = 0.0
	_trans_step = 0
	_trans_door_done = false
	van.set_driver_door(true)
	var yaw0: float = van.global_transform.basis.get_euler().y
	_trans_yaw_end = yaw0
	# старт посадки — с текущей высоты глаз (в приседе или в прыжке), затем сбрасываем
	_trans_a = _foot_pos + Vector3(0.0, _foot_eye_height() + _foot_jump_y - _foot_land_dip, 0.0)
	_reset_foot_motion()
	_trans_b = van.to_global(DOOR_APERTURE_LOCAL)
	_trans_c = van.to_global(Van.CAM_EYE)
	_trans_qs = Basis.from_euler(Vector3(_foot_pitch, _foot_yaw, 0.0)).get_rotation_quaternion()
	_trans_qd = Basis.looking_at(_trans_b - _trans_a, Vector3.UP).get_rotation_quaternion()
	_trans_qe = (van.global_transform.basis.orthonormalized() * Basis.from_euler(Vector3(Van.CAM_BASE_PITCH, 0.0, 0.0))).get_rotation_quaternion()
	foot_hint_requested.emit(0.0)
	_emit_prompt("")


func _update_transition(delta: float, is_exit: bool) -> void:
	_trans_t += delta
	var t := _trans_t
	var dur := EXIT_DUR if is_exit else ENTER_DUR
	var door_close_t := 0.98 if is_exit else 1.06
	var step1_t := 0.80 if is_exit else 0.46
	var step2_t := 1.14 if is_exit else 0.74
	var move1_start := 0.06 if is_exit else 0.32
	var move1_end := 0.72 if is_exit else 0.80
	var move2_end := 1.26 if is_exit else 1.36
	var turn1_start := 0.04 if is_exit else 0.0
	var turn1_end := 0.52 if is_exit else 0.42
	var turn2_start := 0.98 if is_exit else 0.80
	var turn2_end := 1.58 if is_exit else 1.40
	var pos: Vector3
	if t <= move1_end:
		pos = _trans_a.lerp(_trans_b, smoothstep(move1_start, move1_end, t))
	else:
		pos = _trans_b.lerp(_trans_c, smoothstep(move1_end, move2_end, t))
	var q := _trans_qs.slerp(_trans_qd, smoothstep(turn1_start, turn1_end, t))
	q = q.slerp(_trans_qe, smoothstep(turn2_start, turn2_end, t))
	foot_cam.global_transform = Transform3D(Basis(q.normalized()), pos)
	if not _trans_door_done and t >= door_close_t:
		_trans_door_done = true
		van.set_driver_door(false)
	if _trans_step == 0 and t >= step1_t:
		_trans_step = 1
		_play_footstep(-2.0)
	if _trans_step == 1 and t >= step2_t:
		_trans_step = 2
		_play_footstep(-1.0)
	if t >= dur:
		if is_exit:
			presence = Presence.ON_FOOT
			_foot_yaw = _trans_yaw_end
			_foot_pitch = 0.0
			_reset_foot_motion()
			_update_foot_cam(0.0)
			foot_hint_requested.emit(8.0)
		else:
			presence = Presence.IN_VAN
			foot_cam.current = false
			van.set_driver_visible(true)
			van.set_cab_mode(true)
			van.reset_look()
			van.parking_brake = false
			van.controls_enabled = true
			van.look_enabled = true
		_emit_prompt(_compute_prompt())


func _ground_point(s: float, lat: float) -> Vector3:
	var p := route.sample_point_at(s, lat, 0.0)
	p.y = route.sample_pos(s).y + _ground_rise(s, lat)
	return p


func _ground_rise(s: float, lateral: float) -> float:
	## Превышение поверхности над уровнем осевой: дорожное полотно с уклоном к краям,
	## за кромкой — снежный рельеф (как у меша рельефа), у переезда — расчищенная полоса.
	var w := RouteProfile.road_half_width(s, route.total_length)
	var d := absf(lateral)
	if d <= w:
		var t := clampf(lateral / w, -1.0, 1.0)
		return 0.05 * (1.0 - t * t)
	var y := builder.terrain_rise(s, lateral)
	var cf := builder._corridor_factor(s)
	if cf > 0.0:
		y = lerpf(y, builder.CROSS_CORRIDOR_Y, cf)
	var k := clampf((d - w) / 0.45, 0.0, 1.0)
	return lerpf(0.0, y, k)


func _foot_eye_height() -> float:
	## Текущая высота глаз над землёй: плавно опускается в приседе.
	return lerpf(FOOT_EYE, FOOT_CROUCH_EYE, _foot_crouch)


func _foot_try_jump() -> void:
	## Прыжок с места или с хода (Пробел на ногах); в воздухе не срабатывает.
	if presence != Presence.ON_FOOT or _foot_airborne:
		return
	_foot_airborne = true
	_foot_jump_vy = FOOT_JUMP_V
	_foot_jump_y = 0.0001
	_foot_land_dip = 0.0


func _update_foot_cam(bob: float) -> void:
	if foot_cam == null:
		return
	var eye_h := _foot_eye_height() + _foot_jump_y - _foot_land_dip
	var eye := _foot_pos + Vector3(0.0, eye_h + bob, 0.0)
	foot_cam.global_transform = Transform3D(Basis.from_euler(Vector3(_foot_pitch, _foot_yaw, 0.0)), eye)


func _update_foot(delta: float) -> void:
	var ix := Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	var iz := Input.get_action_strength("accel") - Input.get_action_strength("brake")
	# присед (Ctrl): в воздухе не приседаем, при прыжке из приседа плавно встаём
	var want_crouch := Input.is_action_pressed("crouch") and not _foot_airborne
	if want_crouch:
		_foot_crouch = minf(1.0, _foot_crouch + delta / FOOT_CROUCH_TIME)
	else:
		_foot_crouch = maxf(0.0, _foot_crouch - delta / FOOT_CROUCH_TIME)
	var crouching := _foot_crouch > 0.5
	var running := Input.is_action_pressed("clutch") and not crouching and not _foot_airborne
	var max_spd := FOOT_WALK_SPEED
	if _foot_airborne:
		max_spd = FOOT_RUN_SPEED if Input.is_action_pressed("clutch") else FOOT_WALK_SPEED
	elif crouching:
		max_spd = FOOT_CROUCH_SPEED
	elif running:
		max_spd = FOOT_RUN_SPEED
	var fwd := Vector3(-sin(_foot_yaw), 0.0, -cos(_foot_yaw))
	var right := Vector3(cos(_foot_yaw), 0.0, -sin(_foot_yaw))
	var wish := fwd * iz + right * ix
	if wish.length() > 1.0:
		wish = wish.normalized()
	var target_vel := wish * max_spd
	# в воздухе управление слабее — горизонтальный разбег сохраняется в прыжке
	var accel_k := 2.2 if _foot_airborne else 11.0
	_foot_vel = _foot_vel.lerp(target_vel, 1.0 - exp(-accel_k * delta))
	if _foot_vel.length() < 0.02 and wish.length() < 0.01 and not _foot_airborne:
		_foot_vel = Vector3.ZERO
	var prev := _foot_pos
	var new_pos := _constrain_foot(_foot_pos + _foot_vel * delta)
	var moved := new_pos - prev
	_foot_pos = new_pos
	var spd := moved.length() / maxf(delta, 0.0001)
	var bob := 0.0
	if _foot_airborne:
		# прыжок: подъём, затем падение; при приземлении — короткая просадка камеры
		_foot_jump_vy -= FOOT_JUMP_G * delta
		_foot_jump_y += _foot_jump_vy * delta
		_foot_step_acc = minf(_foot_step_acc, 0.6)
		if _foot_jump_y <= 0.0 and _foot_jump_vy < 0.0:
			var impact := -_foot_jump_vy
			_foot_jump_y = 0.0
			_foot_jump_vy = 0.0
			_foot_airborne = false
			_foot_land_dip = clampf(impact * 0.014, 0.03, 0.085)
			_play_footstep(-2.0)
	else:
		_foot_land_dip = maxf(0.0, _foot_land_dip - delta * 0.30)
		if spd > 0.2:
			var cf := _foot_crouch
			_foot_bob_t += delta * (5.2 + 5.0 * clampf(spd / FOOT_RUN_SPEED, 0.0, 1.0)) * lerpf(1.0, 0.78, cf)
			bob = sin(_foot_bob_t) * lerpf(0.03, 0.016, cf) * clampf(spd / FOOT_WALK_SPEED, 0.0, 1.25)
			_foot_step_acc += moved.length()
			var step_len := lerpf(1.45 if running else 0.9, 0.62, cf)
			if _foot_step_acc >= step_len:
				_foot_step_acc = 0.0
				if cf > 0.5:
					_play_footstep(-9.0)
				else:
					_play_footstep(-2.5 if running else -4.0)
		else:
			_foot_step_acc = minf(_foot_step_acc, 0.6)
	_update_foot_cam(bob)


func _constrain_foot(p: Vector3) -> Vector3:
	# столкновение с фургоном (коробка в его локальных координатах)
	var lp := van.to_local(p)
	const VX := 1.32
	const VZ0 := -2.64
	const VZ1 := 2.49
	if lp.x > -VX and lp.x < VX and lp.z > VZ0 and lp.z < VZ1:
		var push_l := VX + lp.x
		var push_r := VX - lp.x
		var push_f := lp.z - VZ0
		var push_b := VZ1 - lp.z
		var m := minf(minf(push_l, push_r), minf(push_f, push_b))
		if m == push_l:
			lp.x = -VX
		elif m == push_r:
			lp.x = VX
		elif m == push_f:
			lp.z = VZ0
		else:
			lp.z = VZ1
		p = van.to_global(lp)
	# столкновение с машиной незнакомца
	if stalled != null and stalled._car != null and is_instance_valid(stalled._car) and stalled._car.visible and not stalled._car_gone:
		var cp: Vector3 = stalled._car.global_position
		if Vector2(p.x - cp.x, p.z - cp.z).length() < 4.5:
			var cl: Vector3 = stalled._car.to_local(p)
			const CX := 1.28
			const CZ := 2.42
			if absf(cl.x) < CX and absf(cl.z) < CZ:
				var pl := CX + cl.x
				var pr := CX - cl.x
				var pf := cl.z + CZ
				var pb := CZ - cl.z
				var mm := minf(minf(pl, pr), minf(pf, pb))
				if mm == pl:
					cl.x = -CX
				elif mm == pr:
					cl.x = CX
				elif mm == pf:
					cl.z = -CZ
				else:
					cl.z = CZ
				p = stalled._car.to_global(cl)
	# не дальше 30 м от фургона
	var dv := p - van.global_position
	if dv.length() > 30.0:
		p = van.global_position + dv.normalized() * 30.0
	# в пределах дороги и обочины (до сугробов)
	var s := route.nearest_s(p, _foot_s, 30.0)
	var w := RouteProfile.road_half_width(s, route.total_length)
	var lat := route.lateral_offset(p, s)
	var lat_lim := w + 0.9
	if absf(lat) > lat_lim:
		lat = clampf(lat, -lat_lim, lat_lim)
		var fr := route.sample_frame(s)
		p = (fr["pos"] as Vector3) + (fr["right"] as Vector3) * lat
	s = clampf(s, 1.0, route.total_length - 1.0)
	_foot_s = s
	lat = clampf(route.lateral_offset(p, s), -lat_lim, lat_lim)
	p.y = route.sample_pos(s).y + _ground_rise(s, lat)
	return p


func _play_footstep(vol_db: float = -3.0) -> void:
	if _step_players.is_empty():
		return
	_step_idx = (_step_idx + 1) % _step_players.size()
	var p := _step_players[_step_idx]
	if p != null and p.stream != null:
		p.pitch_scale = randf_range(0.92, 1.08)
		p.volume_db = vol_db
		p.play()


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
	_reset_presence_in_van()
	van.set_cab_mode(true)
	attract_cam.current = false
	if _debug_cam != null:
		_debug_cam.current = false
	mode = Mode.RUN
	_set_fade(0.0)
