class_name World
extends Node3D
## Игровой мир «Ночного рейса»: координатор — сборка сцены (окружение, трасса,
## фургон, события, радио, камера меню), режимы (меню / рейс / финал), ввод и
## обзор, свет и погода. События рейса и диалоги — в RunDirector, пешая часть и
## переходы «вышел / сел» — в FootController, взаимодействия и подсказки — в
## InteractionController.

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
const SKY_SHADER := preload("res://src/fx/psx_sky.gdshader")

# --- пешая часть (константы живут в FootController; эти два имени — для тестов)
const FOOT_EYE := FootController.FOOT_EYE
const FOOT_CROUCH_EYE := FootController.FOOT_CROUCH_EYE

const TEXT_DISP_INTRO := "Двенадцатый, приём! Наконец-то! Ящики в фургоне — довезёшь до магазина в Нижних Соснах, и смена закрыта. До полуночи успей, понял? Ни пуха!"
const TEXT_DISP_ROAD := "Двенадцатый, как слышно? Дорога старая: фонарей нет, темень — хоть глаз выколи, снег метёт. Ты не гони, ладно? Мне тебя потом по частям собирать неохота."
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
var moon_light: DirectionalLight3D
var menu_key_light: SpotLight3D
var attract_cam: Camera3D
var _debug_cam: Camera3D
var snow_follow: Node3D

# --- компоненты мира
var director: RunDirector
var foot: FootController
var interactions: InteractionController

var crossing: TrainCrossing
var stalled: StalledCarEvent

var _wind: AudioStreamPlayer

# --- позиции событий на трассе
var _s_elk := 0.0
var _s_stalled := 0.0
var _s_crossing := 0.0
var _s_village := 0.0
var _s_dest := 0.0
var _dest_point := Vector3.ZERO

# --- положение фургона на трассе и служебные величины
var s_van := 0.0
var lateral_van := 0.0
var _last_prompt := "@@none@@"
var _time := 0.0
var _fade_value := 0.0

# --- камера меню
var _attract_base_pos := Vector3.ZERO
var _attract_look_pos := Vector3.ZERO

# --- доступ к пешему состоянию (как раньше: world.foot_cam, world._foot_pos, ...)
var foot_cam: Camera3D:
	get: return foot.cam if foot != null else null
var _foot_pos: Vector3:
	get: return foot.pos
	set(v): foot.pos = v
var _foot_vel: Vector3:
	get: return foot.vel
	set(v): foot.vel = v
var _foot_yaw: float:
	get: return foot.yaw
	set(v): foot.yaw = v
var _foot_pitch: float:
	get: return foot.pitch
	set(v): foot.pitch = v
var _foot_airborne: bool:
	get: return foot._airborne
var _foot_jump_y: float:
	get: return foot._jump_y
var _trans_c: Vector3:
	get: return foot.trans_c

# --- доступ к состоянию рейса (как раньше: world.ignition_started, world.branch, ...)
var run_time: float:
	get: return director.run_time
var ignition_started: bool:
	get: return director.ignition_started
	set(v): director.ignition_started = v
var run_finished_flag: bool:
	get: return director.run_finished_flag
var intro_played: bool:
	get: return director.intro_played
var road_check_played: bool:
	get: return director.road_check_played
var village_line_played: bool:
	get: return director.village_line_played
var odometer_run: float:
	get: return director.odometer_run
var stops_count: int:
	get: return director.stops_count
var branch: String:
	get: return director.branch
var dialog_active: bool:
	get: return director.dialog_active
var stalled_talked: bool:
	get: return director.stalled_talked
var _passed_branch: bool:
	get: return director._passed_branch


# ================================================================ СБОРКА
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	# компоненты: события рейса, пешая часть, взаимодействия
	director = RunDirector.new()
	director.name = "RunDirector"
	add_child(director)
	director.setup(self)
	foot = FootController.new()
	foot.name = "FootController"
	add_child(foot)
	foot.setup(self)
	interactions = InteractionController.new()
	interactions.setup(self)

	_build_environment()
	route = RouteData.new()
	var total := route.total_length
	_s_elk = RouteProfile.s_elk(total)
	_s_stalled = RouteProfile.s_stalled(total)
	_s_crossing = RouteProfile.s_crossing(total)
	_s_village = RouteProfile.s_village(total)
	_s_dest = RouteProfile.s_dest(total)
	_dest_point = route.sample_point_at(_s_dest, RouteProfile.road_half_width(_s_dest, total) - 1.5, 0.0)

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


func _build_environment() -> void:
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	sky_mat.set_shader_parameter("zenith_color", Color(0.006, 0.010, 0.022))
	sky_mat.set_shader_parameter("horizon_color", Color(0.022, 0.034, 0.062))
	sky_mat.set_shader_parameter("ground_color", Color(0.008, 0.011, 0.018))
	sky_mat.set_shader_parameter("energy", 0.55)
	sky_mat.set_shader_parameter("star_density", 0.55)
	sky_mat.set_shader_parameter("star_brightness", 1.35)
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	environment.sky = sky

	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.16, 0.21, 0.38)
	environment.ambient_light_energy = 0.30
	environment.ambient_light_sky_contribution = 0.0

	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.15
	environment.tonemap_white = 1.0

	environment.glow_enabled = true
	environment.glow_intensity = 0.55
	environment.glow_strength = 1.0
	environment.glow_bloom = 0.06
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	environment.glow_hdr_threshold = 0.9
	environment.glow_hdr_scale = 2.0

	environment.fog_enabled = true
	environment.fog_light_color = Color(0.035, 0.050, 0.085)
	environment.fog_light_energy = 0.6
	environment.fog_density = 0.012
	environment.fog_sky_affect = 0.8
	environment.fog_aerial_perspective = 0.0
	environment.fog_sun_scatter = 0.0

	environment.volumetric_fog_enabled = Settings.volumetric_fog
	environment.volumetric_fog_density = 0.04
	environment.volumetric_fog_albedo = Color(0.72, 0.78, 0.88)
	environment.volumetric_fog_emission = Color(0.006, 0.009, 0.018)
	environment.volumetric_fog_emission_energy = 0.35
	environment.volumetric_fog_anisotropy = 0.68
	environment.volumetric_fog_length = 80.0
	environment.volumetric_fog_detail_spread = 2.0
	environment.volumetric_fog_ambient_inject = 0.15
	environment.volumetric_fog_sky_affect = 0.6
	environment.volumetric_fog_temporal_reprojection_enabled = true
	environment.volumetric_fog_temporal_reprojection_amount = 0.8

	world_env.environment = environment
	add_child(world_env)

	# Луна: слабый холодный свет сверху — даёт рельеф снегу, деревьям и кузову.
	moon_light = DirectionalLight3D.new()
	moon_light.name = "MoonLight"
	moon_light.light_color = Color(0.55, 0.68, 1.0)
	moon_light.light_energy = 0.30
	moon_light.rotation_degrees = Vector3(-38.0, -32.0, 0.0)
	moon_light.light_specular = 0.0
	moon_light.light_volumetric_fog_energy = 0.0
	moon_light.shadow_enabled = false
	moon_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(moon_light)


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
	van.engine_started.connect(director.on_engine_started)


func _build_events() -> void:
	# лось (визуал и анимация — в RunDirector)
	director.build_elk()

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
	# Мягкий холодный свет «луны» для кадра меню (в рейсе выключен, чтобы
	# единственным источником на дороге оставались фары).
	menu_key_light = SpotLight3D.new()
	menu_key_light.name = "MenuKeyLight"
	add_child(menu_key_light)
	menu_key_light.position = route.sample_point_at(1.5, -7.0, 5.0)
	menu_key_light.look_at(route.sample_point_at(15.0, 0.2, 1.4), Vector3.UP)
	menu_key_light.light_color = Color(0.58, 0.72, 1.0)
	menu_key_light.light_energy = 8.5
	menu_key_light.spot_range = 36.0
	menu_key_light.spot_angle = 30.0
	menu_key_light.spot_attenuation = 0.9
	menu_key_light.spot_angle_attenuation = 0.7
	menu_key_light.light_volumetric_fog_energy = 2.0
	menu_key_light.light_specular = 0.0
	menu_key_light.shadow_enabled = false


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


func _on_radio_subtitle(speaker: String, text: String, duration: float) -> void:
	subtitle_requested.emit(speaker, text, duration)


func _on_radio_toast(text: String) -> void:
	radio_toast_requested.emit(text)


# ================================================================ РЕЖИМЫ
func _enter_menu_mode() -> void:
	mode = Mode.MENU
	if menu_key_light != null:
		menu_key_light.visible = true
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
	if menu_key_light != null:
		menu_key_light.visible = false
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
	director.reset()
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
	if presence != Presence.IN_VAN and foot != null and foot.cam != null and foot.cam.current:
		return foot.cam
	return van.cab_camera


func apply_look(relative: Vector2) -> void:
	## Обзор мышью: в кабине — камерой фургона, на ногах — своей (вызывается из Main).
	if mode != Mode.RUN:
		return
	if presence == Presence.IN_VAN:
		van.apply_look(relative)
	elif presence == Presence.ON_FOOT:
		foot.apply_look(relative)


# ================================================================ ВЗАИМОДЕЙСТВИЯ (делегирование)
func handle_action_input(event: InputEvent) -> bool:
	## Обработка действий рейса; вызывается из Main (мир находится в SubViewport).
	return interactions.handle_action_input(event)


func _on_interact() -> void:
	interactions.on_interact()


func _near_dest_for_finish() -> bool:
	return interactions.near_dest_for_finish()


func _can_tow_car() -> bool:
	return interactions.can_tow_car()


func _can_talk_to_stranger() -> bool:
	return interactions.can_talk_to_stranger()


func _compute_prompt() -> String:
	return interactions.compute_prompt()


# ================================================================ ВЫХОД ИЗ МАШИНЫ / ПЕШКОМ
func _reset_presence_in_van() -> void:
	presence = Presence.IN_VAN
	if foot != null:
		foot.reset_for_van()
	if van != null:
		van.set_driver_visible(true)
		van.parking_brake = false
		van.set_driver_door(false)
		van.snap_driver_door()


func _on_exit_finished() -> void:
	## Переход «вышел из машины» завершён (вызывает FootController).
	presence = Presence.ON_FOOT
	foot_hint_requested.emit(8.0)
	_emit_prompt(_compute_prompt())


func _on_enter_finished() -> void:
	## Переход «сел в машину» завершён (вызывает FootController).
	presence = Presence.IN_VAN
	foot.cam.current = false
	van.set_driver_visible(true)
	van.set_cab_mode(true)
	van.reset_look()
	van.parking_brake = false
	van.controls_enabled = true
	van.look_enabled = true
	_emit_prompt(_compute_prompt())


func _start_exit_van() -> void:
	## Начать выход из-за руля (для тестов и отладочных кадров; в игре — по C).
	foot.start_exit()


func _start_enter_van() -> void:
	## Начать посадку в фургон (для тестов и отладочных кадров; в игре — по E у двери).
	foot.start_enter()


func _near_driver_door() -> bool:
	return foot.near_driver_door()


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


# ================================================================ ПРОЦЕСС
func _process(delta: float) -> void:
	_time += delta
	if menu_key_light != null:
		menu_key_light.visible = mode == Mode.MENU
	if mode == Mode.MENU:
		_update_attract_camera()
	else:
		_update_run(delta)
		if mode == Mode.RUN:
			var radio_on := (van.engine_on or (van.key_state >= 2 and not van.is_starting())) and not director.run_finished_flag
			radio.set_powered(radio_on)
			if crossing != null:
				radio.set_interference(1.0 if crossing.is_interference_active() else 0.0)
		elif mode == Mode.ENDING:
			radio.set_powered(false)
	_update_snow()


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
		foot.update_transition(delta, true)
	elif presence == Presence.ENTERING:
		foot.update_transition(delta, false)
	elif presence == Presence.ON_FOOT:
		foot.update(delta)
	if director.ignition_started and not director.run_finished_flag:
		director.update(delta)
	_emit_prompt(_compute_prompt())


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
