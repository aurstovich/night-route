extends Node
## Точка входа «Ночного рейса»: низкое 3D-разрешение в SubViewport, PS1-постобработка
## поверх, UI-слои, переключение состояний (меню / рейс / пауза / результаты).

const POST_SHADER := preload("res://src/fx/psx_post.gdshader")
const WORLD_SCRIPT := preload("res://src/world/world.gd")
const HUD_SCRIPT := preload("res://src/ui/hud.gd")
const MAIN_MENU_SCRIPT := preload("res://src/ui/main_menu.gd")
const PAUSE_MENU_SCRIPT := preload("res://src/ui/pause_menu.gd")
const SETTINGS_SCRIPT := preload("res://src/ui/settings_panel.gd")
const RESULTS_SCRIPT := preload("res://src/ui/results_screen.gd")

var subviewport: SubViewport
var world_view: TextureRect
var post_material: ShaderMaterial
var world: World
var ui_layer: CanvasLayer
var hud: Control
var main_menu: Control
var pause_menu: Control
var settings_panel: Control
var results_screen: Control

var state := "menu"  # menu / playing / paused / results
var _settings_from_pause := false
var _shot_plan := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_view()
	_build_ui()
	_connect_signals()
	Settings.changed.connect(_on_settings_changed)
	post_material.set_shader_parameter("fade", 1.0)
	var tw := create_tween()
	tw.tween_method(_set_post_fade, 1.0, 0.0, 1.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_enter_menu_state()
	_parse_args()


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--plan="):
			_shot_plan = arg.substr(7)
	if _shot_plan != "":
		_run_debug_plan.call_deferred()


# ================================================================ СЦЕНА
func _build_view() -> void:
	subviewport = SubViewport.new()
	subviewport.name = "WorldViewport"
	subviewport.size = Settings.get_virtual_size()
	subviewport.own_world_3d = true
	subviewport.transparent_bg = false
	subviewport.msaa_3d = Viewport.MSAA_DISABLED
	subviewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	subviewport.use_taa = false
	subviewport.use_debanding = false
	subviewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	subviewport.gui_disable_input = true
	subviewport.handle_input_locally = false
	subviewport.audio_listener_enable_3d = true
	add_child(subviewport)

	post_material = ShaderMaterial.new()
	post_material.shader = POST_SHADER
	post_material.set_shader_parameter("virtual_size", Vector2(subviewport.size))
	post_material.set_shader_parameter("fade", 0.0)
	post_material.set_shader_parameter("frost_strength", 0.0)

	world = WORLD_SCRIPT.new()
	world.name = "World"
	world.post_material = post_material
	subviewport.add_child(world)

	world_view = TextureRect.new()
	world_view.name = "WorldView"
	world_view.texture = subviewport.get_texture()
	world_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	world_view.stretch_mode = TextureRect.STRETCH_SCALE
	world_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	world_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	world_view.material = post_material
	add_child(world_view)
	UiKit.full_rect(world_view)
	post_material.set_shader_parameter("view_tex", subviewport.get_texture())


func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.name = "UILayer"
	ui_layer.layer = 10
	ui_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ui_layer)

	hud = HUD_SCRIPT.new()
	hud.name = "HUD"
	ui_layer.add_child(hud)
	hud.visible = false

	main_menu = MAIN_MENU_SCRIPT.new()
	main_menu.name = "MainMenu"
	ui_layer.add_child(main_menu)

	pause_menu = PAUSE_MENU_SCRIPT.new()
	pause_menu.name = "PauseMenu"
	ui_layer.add_child(pause_menu)
	pause_menu.visible = false

	settings_panel = SETTINGS_SCRIPT.new()
	settings_panel.name = "SettingsPanel"
	ui_layer.add_child(settings_panel)
	settings_panel.visible = false

	results_screen = RESULTS_SCRIPT.new()
	results_screen.name = "Results"
	ui_layer.add_child(results_screen)
	results_screen.visible = false


func _connect_signals() -> void:
	main_menu.start_requested.connect(_on_start_pressed)
	main_menu.settings_requested.connect(_open_settings_from_menu)
	main_menu.quit_requested.connect(_quit)
	pause_menu.resume_requested.connect(_resume)
	pause_menu.settings_requested.connect(_open_settings_from_pause)
	pause_menu.menu_requested.connect(_return_to_menu)
	settings_panel.closed.connect(_on_settings_closed)
	results_screen.menu_requested.connect(_return_to_menu)
	results_screen.quit_requested.connect(_quit)

	world.prompt_changed.connect(func(text: String) -> void: hud.set_prompt(text))
	world.van.warning.connect(func(text: String) -> void: hud.show_warning(text))
	world.tutorial_requested.connect(func(dur: float) -> void: hud.show_tutorial(dur))
	world.subtitle_requested.connect(func(speaker: String, text: String, dur: float) -> void: hud.show_subtitle(speaker, text, dur))
	world.radio_toast_requested.connect(func(text: String) -> void: hud.show_radio_toast(text))
	world.foot_hint_requested.connect(func(dur: float) -> void:
		if dur > 0.0:
			hud.show_foot_hint(dur)
		else:
			hud.hide_foot_hint())
	world.run_finished.connect(_on_run_finished)


# ================================================================ СОСТОЯНИЯ
func _enter_menu_state() -> void:
	state = "menu"
	hud.visible = false
	main_menu.visible = true
	pause_menu.visible = false
	settings_panel.visible = false
	results_screen.visible = false
	post_material.set_shader_parameter("frost_strength", 0.0)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	main_menu.grab_start_focus()


func _on_start_pressed() -> void:
	if state != "menu":
		return
	main_menu.visible = false
	hud.reset()
	hud.visible = true
	state = "playing"
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	post_material.set_shader_parameter("frost_strength", 0.22)
	world.begin_run()


func _pause() -> void:
	if state != "playing" or settings_panel.visible:
		return
	state = "paused"
	get_tree().paused = true
	_set_streams_paused(true)
	hud.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause_menu.open_menu()


func _resume() -> void:
	if state != "paused":
		return
	pause_menu.visible = false
	settings_panel.visible = false
	_settings_from_pause = false
	get_tree().paused = false
	_set_streams_paused(false)
	state = "playing"
	hud.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _open_settings_from_menu() -> void:
	_settings_from_pause = false
	settings_panel.open()


func _open_settings_from_pause() -> void:
	_settings_from_pause = true
	pause_menu.visible = false
	settings_panel.open()


func _on_settings_closed() -> void:
	if state == "paused":
		pause_menu.open_menu()
	elif state == "menu":
		main_menu.grab_start_focus()


func _on_run_finished(results: Dictionary) -> void:
	state = "results"
	hud.visible = false
	hud.reset()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	post_material.set_shader_parameter("frost_strength", 0.0)
	# Тихая финальная тема под экраном результатов
	var ending_stream := AudioLib.music("music_ending.ogg", false)
	if ending_stream != null:
		var ending_player := AudioStreamPlayer.new()
		ending_player.name = "EndingMusic"
		ending_player.bus = "Music"
		ending_player.stream = ending_stream
		ending_player.volume_db = -2.0
		add_child(ending_player)
		ending_player.play()
	results_screen.show_results(results)


func _return_to_menu() -> void:
	if get_tree().paused:
		get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().reload_current_scene()


func _quit() -> void:
	_exit_app(0)


func _exit_app(code: int = 0) -> void:
	## Аккуратный выход (в т.ч. из отладочных сценариев): останавливаем звук и чистим кэши.
	_exit_app_async(code)


func _exit_app_async(code: int = 0) -> void:
	_release_all_drive()
	if is_inside_tree() and get_tree().paused:
		get_tree().paused = false
	if is_inside_tree():
		for node in get_tree().get_nodes_in_group("pausable_audio"):
			if node is AudioStreamPlayer:
				(node as AudioStreamPlayer).stop()
			elif node is AudioStreamPlayer3D:
				(node as AudioStreamPlayer3D).stop()
		await get_tree().process_frame
		await get_tree().process_frame
	MatLib.clear_caches()
	UiKit.clear_caches()
	if is_inside_tree():
		await get_tree().process_frame
		get_tree().quit(code)


func _input(event: InputEvent) -> void:
	# Обзор мышью в кабине (мир в SubViewport, поэтому ввод идёт через Main).
	if state == "playing" and world != null and event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		world.apply_look((event as InputEventMouseMotion).relative)


func _unhandled_input(event: InputEvent) -> void:
	if state == "playing" and not settings_panel.visible and world != null:
		if world.handle_action_input(event):
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("pause"):
		if settings_panel.visible:
			return
		if state == "playing":
			get_viewport().set_input_as_handled()
			_pause()
		elif state == "paused":
			get_viewport().set_input_as_handled()
			_resume()


func _set_streams_paused(paused: bool) -> void:
	for node in get_tree().get_nodes_in_group("pausable_audio"):
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stream_paused = paused
		elif node is AudioStreamPlayer3D:
			(node as AudioStreamPlayer3D).stream_paused = paused


func _set_post_fade(v: float) -> void:
	if post_material != null:
		post_material.set_shader_parameter("fade", clampf(v, 0.0, 1.0))


func _process(_delta: float) -> void:
	if world != null and world.mode == World.Mode.RUN and hud.visible:
		if world.presence == World.Presence.IN_VAN:
			hud.set_vehicle_status(world.van.get_status())
		else:
			hud.hide_vehicle_status()


func _on_settings_changed() -> void:
	subviewport.size = Settings.get_virtual_size()
	post_material.set_shader_parameter("virtual_size", Vector2(subviewport.size))
	world.apply_settings()


# ================================================================ ОТЛАДОЧНЫЕ СКРИНШОТЫ
func _run_debug_plan() -> void:
	var dir := OS.get_user_data_dir() + "/shots" if OS.has_feature("template") else ProjectSettings.globalize_path("res://build/shots")
	DirAccess.make_dir_recursive_absolute(dir)
	if _shot_plan.begins_with("autoplay"):
		await _run_autoplay_plan()
		return
	if _shot_plan == "flowtest":
		await _run_flowtest()
		return
	if _shot_plan == "drivertest":
		await _run_drivertest()
		return
	if _shot_plan == "foottest":
		await _run_foottest()
		return
	if _shot_plan == "lubetest":
		await _run_lubetest()
		return
	if _shot_plan == "spectest":
		await _run_spectest()
		return
	if _shot_plan == "statetest":
		await _run_statetest()
		return
	if _shot_plan == "quittest":
		await _frames(20)
		main_menu.quit_requested.emit()
		return
	if _shot_plan == "menutest":
		await _run_menutest()
		return
	if _shot_plan == "netradio":
		await _run_netradio_plan()
		return
	if _shot_plan == "audiotest":
		var ok_audio := true
		for f in ["disp_intro", "disp_road", "disp_passed", "disp_village", "disp_final", "stranger_1", "stranger_2", "stranger_3"]:
			var st := AudioLib.voice(f + ".wav")
			print("[AUDIO] ", f, " len=", ("%.2f" % st.get_length()) if st != null else "NULL")
			ok_audio = ok_audio and st != null
		for f in ["radio_zarya.ogg", "radio_doroga.ogg", "radio_empty.ogg", "music_ending.ogg"]:
			var st2 := AudioLib.music(f, true)
			print("[AUDIO] ", f, " len=", ("%.2f" % st2.get_length()) if st2 != null else "NULL")
			ok_audio = ok_audio and st2 != null
		print("[AUDIO] result=", ok_audio)
		_exit_app(0 if ok_audio else 4)
		return
	await _frames(45)
	match _shot_plan:
		"menu":
			await _shot(dir, "menu")
		"world":
			await _shot(dir, "menu")
			await _run_world_shots(dir)
		"driver":
			await _run_driver_shots(dir)
		"foot":
			await _run_foot_shots(dir)
		"ui":
			await _shot(dir, "menu")
			settings_panel.open()
			await _frames(10)
			await _shot(dir, "settings")
			settings_panel.close()
			main_menu.visible = false
			post_material.set_shader_parameter("fade", 0.0)
			world.debug_teleport_run(520.0, 0.9, 1)
			world.ignition_started = false
			hud.visible = true
			hud.reset()
			hud.show_subtitle("РАЦИЯ · ДИСПЕТЧЕР", World.TEXT_DISP_INTRO, 30.0)
			hud.set_prompt("")
			hud.show_radio_toast("FM 88.4  «ЗАРЯ»")
			hud.show_tutorial(30.0)
			await _frames(30)
			await _shot(dir, "hud_cab")
			hud.show_tutorial(0.0)
			hud.reset()
			hud.show_subtitle("НЕЗНАКОМЕЦ", World.STRANGER_LINES[0], 30.0)
			hud.set_prompt("[E]  Открыть окно и поговорить")
			await _frames(10)
			await _shot(dir, "hud_prompt")
			hud.visible = false
			world.debug_teleport_run(RouteProfile.START_S, 0.0, 0)
			world.van.set_cab_mode(false)
			results_screen.show_results({
				"time_text": "12:41", "distance_km": 3.4, "stops": 3,
				"wave": "88.4 «Заря»", "branch": "остановился и поговорил",
			})
			await _wait(1.0)
			await _shot(dir, "results")
		_:
			await _shot(dir, "menu")
	_exit_app(0)


func _run_driver_shots(dir: String) -> void:
	## Кадры тела водителя: руки на руле, взгляд вниз, поворот руля, переключение
	## передачи, педали и внешний вид через лобовое стекло.
	main_menu.visible = false
	hud.visible = false
	post_material.set_shader_parameter("fade", 0.0)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	world.debug_teleport_run(RouteProfile.START_S, 0.0, 0)
	world.ignition_started = false
	var van: Van = world.van

	# 1. вид от первого лица по умолчанию — кисти на ободе руля
	van.reset_look()
	await _frames(45)
	await _shot(dir, "driver_1_cab")

	# 2. взгляд вниз: обод, кисти, колени и стопы на педалях
	van._cam_yaw = 0.0
	van._cam_pitch = -0.56
	van._apply_cam_look()
	await _frames(8)
	await _shot(dir, "driver_2_look_down")

	# 3. руль выкручен влево — кисти повернулись вместе с ободом
	van._cam_pitch = -0.34
	van._apply_cam_look()
	Input.action_press("steer_left", 1.0)
	await _frames(30)
	await _shot(dir, "driver_3_steer_left")
	Input.action_release("steer_left")
	await _frames(75)

	# 4. переключение передачи: правая рука на шаре рычага КПП
	van._cam_yaw = -0.14
	van._cam_pitch = -0.50
	van._apply_cam_look()
	Input.action_press("clutch", 1.0)
	await _frames(4)
	van.shift_to(1)
	await _frames(16)
	await _shot(dir, "driver_4_shift")
	await _frames(36)

	# 4b. передача включена, рука снова на руле, взгляд чуть вниз (как в начале рейса):
	#     рычаги компактной связкой внизу справа, рукав проходит мимо них
	van._cam_yaw = 0.0
	van._cam_pitch = -0.30
	van._apply_cam_look()
	await _frames(6)
	await _shot(dir, "driver_2b_gear1_down")

	# 5. педали: сцепление + газ — взгляд вниз на ноги
	van._cam_yaw = -0.08
	van._cam_pitch = Van.CAM_PITCH_MIN
	van._apply_cam_look()
	Input.action_press("accel", 1.0)
	await _frames(24)
	await _shot(dir, "driver_5_pedals_gas")
	# 5b. тормоз — правая нога переходит на педаль тормоза
	Input.action_press("brake", 1.0)
	await _frames(24)
	await _shot(dir, "driver_5b_pedals_brake")
	Input.action_release("accel")
	Input.action_release("brake")
	Input.action_release("clutch")
	await _frames(10)

	# 6. снаружи: водитель виден за рулём через лобовое стекло и левое окно
	van.reset_look()
	van.set_cab_mode(false)
	world._reset_van_on_route(RouteProfile.START_S, 0.0)
	world.debug_make_camera(RouteProfile.START_S + 3.4, -2.7, 1.62, RouteProfile.START_S + 0.35, -0.55, 1.34, 44.0)
	await _frames(30)
	await _shot(dir, "driver_6_exterior")
	world.debug_make_camera(RouteProfile.START_S + 0.75, -2.9, 1.58, RouteProfile.START_S + 0.40, -0.42, 1.36, 40.0)
	await _frames(20)
	await _shot(dir, "driver_7_side")
	world.debug_clear_camera()


func _run_world_shots(dir: String) -> void:
	main_menu.visible = false
	hud.visible = false
	post_material.set_shader_parameter("fade", 0.0)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	var ss: float = world.route.total_length

	# 1. кабина на старте
	world.debug_teleport_run(RouteProfile.START_S, 0.0, 1)
	world.ignition_started = false
	await _frames(45)
	await _shot(dir, "01_cab_start")

	# 2. кабина на дороге
	world.debug_teleport_run(ss * 0.15, -0.6, 1)
	world.ignition_started = false
	await _frames(40)
	await _shot(dir, "02_cab_road")

	# 3. внешняя камера на дороге
	world.van.set_cab_mode(false)
	world.debug_make_camera(ss * 0.15 - 16.0, -2.2, 2.25, ss * 0.15 + 30.0, 1.2, 2.2, 60.0)
	await _frames(30)
	await _shot(dir, "03_ext_road")

	# 4. машина в кювете
	world.debug_teleport_run(world._s_stalled - 15.0, 0.9, 1)
	world.ignition_started = false
	world.van.set_cab_mode(false)
	world.debug_make_camera(world._s_stalled - 6.0, 1.7, 1.75, world._s_stalled + 0.2, -3.8, 1.2, 62.0)
	await _frames(35)
	await _shot(dir, "04_stalled_ext")
	world.van.set_cab_mode(true)
	world._debug_cam.current = false
	world.debug_teleport_run(world._s_stalled - 12.0, 0.8, 1)
	world.ignition_started = false
	await _frames(40)
	await _shot(dir, "05_stalled_cab")

	# 5. переезд с поездом
	world.debug_teleport_run(world._s_crossing - 15.0, 1.4, 2)
	world.ignition_started = false
	world.crossing.debug_place_train(-2.5)
	await _frames(52)
	await _shot(dir, "06_crossing_cab")
	world.van.set_cab_mode(false)
	world.debug_make_camera(world._s_crossing - 11.0, -1.6, 2.0, world._s_crossing + 0.2, 1.0, 2.2, 62.0)
	world.crossing.debug_place_train(1.0)
	await _frames(35)
	await _shot(dir, "07_crossing_ext")

	# 6. деревня
	world.debug_teleport_run(world._s_village + 120.0, 0.0, 1)
	world.ignition_started = false
	await _frames(40)
	await _shot(dir, "08_village_cab")
	world.van.set_cab_mode(false)
	world.debug_make_camera(world._s_village + 1.0, -1.8, 2.1, world._s_village + 48.0, 3.2, 2.2, 58.0)
	await _frames(30)
	await _shot(dir, "09_village_ext")

	# 7. магазин
	world.debug_teleport_run(world._s_dest - 15.0, 2.0, 1)
	world.ignition_started = false
	await _frames(40)
	await _shot(dir, "10_shop_cab")
	world.van.set_cab_mode(false)
	world.debug_make_camera(world._s_dest - 9.5, -2.2, 1.9, world._s_dest + 0.5, 10.5, 2.2, 56.0)
	await _frames(30)
	await _shot(dir, "11_shop_ext")


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


# ================================================================ АВТОПИЛОТ (СКВОЗНОЙ ПРОГОН)
func _drive_inputs(accel: float, brake: float, left: float, right: float, handbrake: bool, clutch: bool = false) -> void:
	if clutch:
		Input.action_press("clutch", 1.0)
	else:
		Input.action_release("clutch")
	if accel > 0.02:
		Input.action_press("accel", clampf(accel, 0.0, 1.0))
	else:
		Input.action_release("accel")
	if brake > 0.02:
		Input.action_press("brake", clampf(brake, 0.0, 1.0))
	else:
		Input.action_release("brake")
	if left > 0.02:
		Input.action_press("steer_left", clampf(left, 0.0, 1.0))
	else:
		Input.action_release("steer_left")
	if right > 0.02:
		Input.action_press("steer_right", clampf(right, 0.0, 1.0))
	else:
		Input.action_release("steer_right")
	if handbrake:
		Input.action_press("handbrake", 1.0)
	else:
		Input.action_release("handbrake")


func _release_all_drive() -> void:
	for a in ["accel", "brake", "steer_left", "steer_right", "handbrake", "clutch", "interact"]:
		Input.action_release(a)


func _hold_begin(action_name: String) -> void:
	## Нажать и удерживать действие (реальное событие + удержание в Input).
	var ev := InputEventAction.new()
	ev.action = action_name
	ev.pressed = true
	Input.parse_input_event(ev)
	Input.action_press(action_name, 1.0)
	await get_tree().process_frame


func _hold_end(action_name: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action_name
	ev.pressed = false
	Input.parse_input_event(ev)
	Input.action_release(action_name)
	await get_tree().process_frame
	await get_tree().process_frame


func _tap_action(action_name: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action_name
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().process_frame
	await get_tree().process_frame
	var ev2 := InputEventAction.new()
	ev2.action = action_name
	ev2.pressed = false
	Input.parse_input_event(ev2)
	await get_tree().process_frame


func _run_flowtest() -> void:
	await _frames(10)
	var ok := true
	var cfg_q0: int = Settings.ps1_quality
	var cfg_fog0: bool = Settings.volumetric_fog
	var cfg_net0: bool = Settings.internet_radio
	main_menu.visible = false
	main_menu.start_requested.emit()
	await _frames(5)
	print("[FLOW] started state=", state, " menu_hidden=", not main_menu.visible, " hud=", hud.visible)
	ok = ok and state == "playing" and not main_menu.visible
	var van: Van = world.van
	# --- ключи -> замок зажигания -> стартер (заводится не сразу)
	await _tap_action("interact")
	await _frames(3)
	print("[FLOW] keys taken=", van.key_state == 1, " engine_on=", van.engine_on)
	ok = ok and van.key_state == 1 and not van.engine_on
	await _tap_action("interact")
	await _frames(3)
	print("[FLOW] key inserted=", van.key_state == 2, " engine_on=", van.engine_on)
	ok = ok and van.key_state == 2 and not van.engine_on
	await _hold_begin("interact")
	await _frames(20)
	print("[FLOW] cranking=", van.is_starting(), " engine_on=", van.engine_on)
	ok = ok and van.is_starting() and not van.engine_on
	await _hold_end("interact")
	await _frames(6)
	print("[FLOW] released E: cranking=", van.is_starting(), " engine_on=", van.engine_on)
	ok = ok and not van.is_starting() and not van.engine_on
	await _hold_begin("interact")
	await _frames(145)
	await _hold_end("interact")
	await _frames(3)
	print("[FLOW] engine_started_on=", van.engine_on, " ignition=", world.ignition_started, " cold=", van.is_cold(), " temp=%.3f" % van.coolant_temp)
	ok = ok and van.engine_on and world.ignition_started and van.is_cold()
	# --- прогрев: на холостых температура растёт
	var t0: float = van.coolant_temp
	await _frames(90)
	print("[FLOW] warmup temp %.3f -> %.3f" % [t0, van.coolant_temp])
	ok = ok and van.coolant_temp > t0 + 0.02
	# --- сцепление и передачи
	await _tap_action("gear_1")
	await _frames(2)
	print("[FLOW] gear without clutch=", van.gear)
	ok = ok and van.gear == 0
	Input.action_press("clutch", 1.0)
	await _frames(3)
	await _tap_action("gear_1")
	await _frames(3)
	print("[FLOW] gear with clutch=", van.gear, " clutch_pressed=", van.clutch_pressed)
	ok = ok and van.gear == 1 and van.clutch_pressed
	# бросили сцепление без газа на передаче — двигатель глохнет
	Input.action_release("clutch")
	await _frames(50)
	print("[FLOW] stall: engine_on=", van.engine_on, " gear=", van.gear)
	ok = ok and not van.engine_on and not van.is_starting()
	# на передаче без выжатого сцепления стартер не крутит
	await _tap_action("interact")
	await _frames(5)
	print("[FLOW] restart in gear w/o clutch: starting=", van.is_starting(), " engine_on=", van.engine_on)
	ok = ok and not van.is_starting() and not van.engine_on
	Input.action_press("clutch", 1.0)
	await _frames(3)
	await _tap_action("gear_neutral")
	await _frames(3)
	ok = ok and van.gear == 0
	await _hold_begin("interact")
	await _frames(145)
	await _hold_end("interact")
	await _frames(3)
	print("[FLOW] restarted engine_on=", van.engine_on, " key=", van.key_state)
	ok = ok and van.engine_on
	Input.action_release("clutch")
	await _frames(3)
	# ждём полного прогрева (на холостых ~14 с)
	var guard := 0
	while van.is_cold() and guard < 1500:
		await _frames(10)
		guard += 10
	print("[FLOW] warmed_up=", not van.is_cold(), " temp=%.3f" % van.coolant_temp, " extra_frames=", guard)
	ok = ok and not van.is_cold()
	# трогаемся на первой передаче
	Input.action_press("clutch", 1.0)
	await _frames(2)
	await _tap_action("gear_1")
	await _frames(2)
	Input.action_press("accel", 0.7)
	await _frames(2)
	Input.action_release("clutch")
	await _frames(75)
	var v1: float = van.speed_kmh
	Input.action_release("accel")
	Input.action_press("brake", 0.8)
	Input.action_press("clutch", 1.0)
	await _frames(70)
	Input.action_release("brake")
	Input.action_release("clutch")
	await _frames(4)
	print("[FLOW] drive: speed=%.1f km/h, after brake=%.1f, engine_on=%s" % [v1, van.speed_kmh, str(van.engine_on)])
	ok = ok and v1 > 6.0 and van.engine_on
	Input.action_press("clutch", 1.0)
	await _frames(2)
	await _tap_action("gear_neutral")
	await _frames(2)
	Input.action_release("clutch")
	await _frames(4)
	# 2b. дворники: R выключает и снова включает
	var wip0: bool = world.van.wipers_on
	await _tap_action("wipers")
	await _frames(4)
	var wip1: bool = world.van.wipers_on
	await _frames(60)
	var wip_off_rot: float = world.van._wiper_pivots[0].rotation.z if world.van._wiper_pivots.size() > 0 else 0.0
	await _tap_action("wipers")
	await _frames(4)
	var wip2: bool = world.van.wipers_on
	print("[FLOW] wipers ", wip0, "->", wip1, "->", wip2, " parked_rot=%.2f" % wip_off_rot)
	ok = ok and wip0 and not wip1 and wip2 and absf(wip_off_rot - 1.42) < 0.03
	await _tap_action("pause")
	await _frames(3)
	print("[FLOW] paused=", get_tree().paused, " state=", state, " pause_visible=", pause_menu.visible, " hud_hidden=", not hud.visible)
	ok = ok and get_tree().paused and state == "paused" and pause_menu.visible
	await _tap_action("pause")
	await _frames(3)
	print("[FLOW] resumed paused=", get_tree().paused, " state=", state, " hud=", hud.visible)
	ok = ok and not get_tree().paused and state == "playing" and hud.visible
	await _tap_action("pause")
	await _frames(3)
	pause_menu.settings_requested.emit()
	await _frames(3)
	print("[FLOW] settings_open=", settings_panel.visible, " pause_hidden=", not pause_menu.visible)
	ok = ok and settings_panel.visible and not pause_menu.visible
	Settings.set_value("ps1_quality", 1)
	await _frames(4)
	print("[FLOW] ps1=1 vp=", subviewport.size)
	ok = ok and subviewport.size == Vector2i(640, 360)
	Settings.set_value("ps1_quality", 0)
	await _frames(4)
	ok = ok and subviewport.size == Vector2i(480, 270)
	Settings.set_value("volumetric_fog", false)
	await _frames(2)
	var fog_off := not world.environment.volumetric_fog_enabled
	Settings.set_value("volumetric_fog", true)
	await _frames(2)
	print("[FLOW] fog_toggle_off=", fog_off, " fog_on=", world.environment.volumetric_fog_enabled)
	ok = ok and fog_off and world.environment.volumetric_fog_enabled
	Settings.set_value("internet_radio", false)
	await _frames(2)
	var net_off := not world.radio.internet_enabled
	Settings.set_value("internet_radio", true)
	await _frames(2)
	var net_on := world.radio.internet_enabled
	print("[FLOW] internet_radio toggle off=", net_off, " on=", net_on)
	ok = ok and net_off and net_on
	var cfg_ok := FileAccess.file_exists("user://settings.cfg")
	await _tap_action("pause")
	await _frames(3)
	print("[FLOW] settings_closed_by_esc=", not settings_panel.visible, " pause_back=", pause_menu.visible, " cfg=", cfg_ok)
	ok = ok and not settings_panel.visible and pause_menu.visible and cfg_ok
	await _tap_action("pause")
	await _frames(3)
	ok = ok and state == "playing" and not get_tree().paused
	var w0: int = world.radio.wave
	await _tap_action("radio")
	await _frames(2)
	var w1: int = world.radio.wave
	var l0: int = world.van.lights_mode
	await _tap_action("lights")
	await _frames(2)
	var l1: int = world.van.lights_mode
	print("[FLOW] radio wave ", w0, "->", w1, " lights ", l0, "->", l1)
	ok = ok and w1 != w0 and l0 == 1 and l1 == 2
	world._reset_van_on_route(120.0, 0.0)
	await _frames(3)
	await _tap_action("reset_vehicle")
	await _frames(4)
	print("[FLOW] reset_vehicle s_van=", snappedf(world.s_van, 0.1), " engine_on=", world.van.engine_on)
	ok = ok and world.van.engine_on
	Settings.set_value("ps1_quality", cfg_q0)
	Settings.set_value("volumetric_fog", cfg_fog0)
	Settings.set_value("internet_radio", cfg_net0)
	await _frames(3)
	print("[FLOW] RESULT ok=", ok)
	_exit_app(0 if ok else 3)


func _run_foottest() -> void:
	## Проверка выхода из фургона и посадки обратно (headless):
	##  - C при остановленном фургоне запускает анимированный выход (дверь открывается,
	##    камера едет из-за руля через проём двери наружу, дверь закрывается);
	##  - фургон остаётся на стояночном тормозе с нейтралью, водитель в кабине скрыт;
	##  - на ногах: ходьба WASD, присед (Ctrl) и прыжок (Пробел), сквозь фургон не пройти, E у двери сажает обратно;
	##  - посадка тоже анимирована (камера через проём на место водителя), после неё
	##    возвращаются кабина, органы управления и водитель; на ходу выйти нельзя.
	main_menu.visible = false
	main_menu.start_requested.emit()
	await _frames(5)
	hud.visible = false
	world.debug_teleport_run(RouteProfile.START_S, 0.0, 1)
	world.ignition_started = true
	var ok := true
	var van: Van = world.van
	await _frames(30)
	var settle := 0
	while van.linear_velocity.length() > 0.12 and settle < 240:
		await _frames(5)
		settle += 5
	print("[FOOT] start presence=%d cab_cam=%s prompt='%s' settle=%d" % [world.presence, str(van.cab_camera.current), world._compute_prompt(), settle])
	ok = ok and world.presence == World.Presence.IN_VAN and van.cab_camera.current and world._compute_prompt().find("[C]") >= 0
	Input.action_press("clutch", 1.0)
	await _frames(3)
	var err: String = van.shift_to(1)
	await _frames(20)
	ok = ok and err == "" and van.gear == 1
	var seat_eye: Vector3 = van.to_global(Van.CAM_EYE)
	await _tap_action("exit_vehicle")
	await _frames(2)
	print("[FOOT] exit_started presence=%d controls=%s gear=%d brake=%s driver_visible=%s foot_cam=%s" % [world.presence, str(van.controls_enabled), van.gear, str(van.parking_brake), str(van.is_driver_visible()), str(world.foot_cam.current)])
	ok = ok and world.presence == World.Presence.EXITING and not van.controls_enabled and van.gear == 0 and van.parking_brake and not van.is_driver_visible()
	ok = ok and world.foot_cam.current and not van.cab_camera.current
	var mid_ok := false
	var door_mid := -1.0
	for k in 110:
		await _frames(1)
		if world.presence != World.Presence.EXITING:
			break
		var d_open: float = van.get_door_open()
		if door_mid < 0.0 and d_open > 0.25 and d_open < 0.85:
			door_mid = d_open
		var cam_p: Vector3 = world.foot_cam.global_position
		if cam_p.distance_to(seat_eye) > 0.15 and cam_p.distance_to(world._trans_c) > 0.15:
			mid_ok = true
	print("[FOOT] exit_mid moved_mid=%s door_mid=%.2f presence=%d" % [str(mid_ok), door_mid, world.presence])
	ok = ok and mid_ok and door_mid > 0.25 and world.presence == World.Presence.ON_FOOT
	await _frames(20)
	var prompt_on_foot: String = world._compute_prompt()
	print("[FOOT] on_foot presence=%d door=%.2f prompt='%s' foot=%s" % [world.presence, van.get_door_open(), prompt_on_foot, str(world._foot_pos.snapped(Vector3(0.01, 0.01, 0.01)))])
	ok = ok and world.foot_cam.current and van.get_door_open() < 0.02 and prompt_on_foot == "[E]  Сесть за руль"
	ok = ok and world._near_driver_door()
	var stand_pos: Vector3 = world._foot_pos
	var lp0: Vector3 = van.to_local(stand_pos)
	var eye_ok: bool = absf((world.foot_cam.global_position.y - stand_pos.y) - World.FOOT_EYE) < 0.08
	print("[FOOT] stand local_x=%.2f eye_ok=%s" % [lp0.x, str(eye_ok)])
	ok = ok and lp0.x < -1.3 and eye_ok
	# ходьба вперёд (W) — остаёмся в пределах длины фургона
	Input.action_press("accel", 1.0)
	await _frames(20)
	Input.action_release("accel")
	await _frames(10)
	var walked: float = world._foot_pos.distance_to(stand_pos)
	var lp_walk: Vector3 = van.to_local(world._foot_pos)
	print("[FOOT] walked_forward dist=%.2f local=(%.2f, %.2f) vel=%.2f" % [walked, lp_walk.x, lp_walk.z, world._foot_vel.length()])
	ok = ok and walked > 0.4 and lp_walk.z > -2.5
	# упор в борт фургона: вправо (к машине) — внутрь коробки не пускает
	Input.action_press("steer_right", 1.0)
	await _frames(70)
	Input.action_release("steer_right")
	await _frames(8)
	var lp1: Vector3 = van.to_local(world._foot_pos)
	print("[FOOT] van_block local_x=%.2f" % lp1.x)
	ok = ok and lp1.x <= -1.30
	# отойти назад далеко от двери: подсказки нет, E не сажает
	Input.action_press("brake", 1.0)
	await _frames(120)
	Input.action_release("brake")
	await _frames(10)
	var far_ok: bool = not world._near_driver_door()
	var far_prompt: String = world._compute_prompt()
	await _tap_action("interact")
	await _frames(3)
	print("[FOOT] far_from_door near=%s prompt='%s' presence=%d" % [str(not far_ok), far_prompt, world.presence])
	ok = ok and far_ok and far_prompt == "" and world.presence == World.Presence.ON_FOOT
	# вернуться к двери
	var guard := 0
	while not world._near_driver_door() and guard < 300:
		Input.action_press("accel", 1.0)
		await _frames(4)
		guard += 4
	Input.action_release("accel")
	await _frames(15)
	print("[FOOT] back_to_door near=%s prompt='%s' frames=%d" % [str(world._near_driver_door()), world._compute_prompt(), guard])
	ok = ok and world._near_driver_door() and world._compute_prompt() == "[E]  Сесть за руль"
	# присед (Ctrl): камера плавно опускается, шаг в приседе медленнее; отпустили — встаём
	var eye_stand: float = world.foot_cam.global_position.y - world._foot_pos.y
	Input.action_press("crouch", 1.0)
	await _frames(24)
	var eye_crouch: float = world.foot_cam.global_position.y - world._foot_pos.y
	var crouch_ok: bool = absf(eye_crouch - World.FOOT_CROUCH_EYE) < 0.06 and eye_stand - eye_crouch > 0.45
	var p_before: Vector3 = world._foot_pos
	Input.action_press("accel", 1.0)
	await _frames(30)
	Input.action_release("accel")
	await _frames(6)
	var crouch_step: float = world._foot_pos.distance_to(p_before)
	Input.action_release("crouch")
	await _frames(24)
	var eye_back: float = world.foot_cam.global_position.y - world._foot_pos.y
	print("[FOOT] crouch eye_stand=%.2f eye_crouch=%.2f eye_back=%.2f step=%.2f near=%s" % [eye_stand, eye_crouch, eye_back, crouch_step, str(world._near_driver_door())])
	ok = ok and crouch_ok and absf(eye_back - World.FOOT_EYE) < 0.06 and crouch_step > 0.2 and crouch_step < 0.62
	# прыжок (Пробел): камера взлетает и приземляется обратно, персонаж остаётся у двери
	var apex := 0.0
	var jump_started := false
	await _tap_action("jump")
	for k in 90:
		await _frames(1)
		if world._foot_airborne:
			jump_started = true
		apex = maxf(apex, world._foot_jump_y)
		if jump_started and not world._foot_airborne:
			break
	await _frames(30)
	var eye_after: float = world.foot_cam.global_position.y - world._foot_pos.y
	print("[FOOT] jump started=%s apex=%.2f airborne=%s jump_y=%.3f eye_after=%.2f near=%s" % [str(jump_started), apex, str(world._foot_airborne), world._foot_jump_y, eye_after, str(world._near_driver_door())])
	ok = ok and jump_started and apex > 0.5 and not world._foot_airborne and world._foot_jump_y < 0.001 and absf(eye_after - World.FOOT_EYE) < 0.06
	ok = ok and world._near_driver_door() and world._compute_prompt() == "[E]  Сесть за руль"
	# посадка: E → анимация → снова за рулём
	var stand_eye: Vector3 = world.foot_cam.global_position
	await _tap_action("interact")
	await _frames(2)
	print("[FOOT] enter_started presence=%d controls=%s driver_visible=%s" % [world.presence, str(van.controls_enabled), str(van.is_driver_visible())])
	ok = ok and world.presence == World.Presence.ENTERING and not van.controls_enabled and not van.is_driver_visible()
	var enter_mid_ok := false
	var seat_eye2: Vector3 = van.to_global(Van.CAM_EYE)
	for k in 120:
		await _frames(1)
		if world.presence != World.Presence.ENTERING:
			break
		var cp: Vector3 = world.foot_cam.global_position
		if cp.distance_to(stand_eye) > 0.15 and cp.distance_to(seat_eye2) > 0.12:
			enter_mid_ok = true
	print("[FOOT] enter_mid moved_mid=%s presence=%d" % [str(enter_mid_ok), world.presence])
	ok = ok and enter_mid_ok and world.presence == World.Presence.IN_VAN
	await _frames(40)
	var prompt_in_van: String = world._compute_prompt()
	print("[FOOT] in_van cab_cam=%s controls=%s look=%s driver_visible=%s brake=%s door=%.2f prompt='%s'" % [str(van.cab_camera.current), str(van.controls_enabled), str(van.look_enabled), str(van.is_driver_visible()), str(van.parking_brake), van.get_door_open(), prompt_in_van])
	ok = ok and van.cab_camera.current and not world.foot_cam.current and van.controls_enabled and van.look_enabled and van.is_driver_visible() and not van.parking_brake
	ok = ok and van.get_door_open() < 0.02 and prompt_in_van.find("[C]") >= 0
	# управление снова работает: сцепление + 1-я передача
	Input.action_press("clutch", 1.0)
	await _frames(3)
	await _tap_action("gear_1")
	await _frames(5)
	print("[FOOT] controls_restored gear=%d" % van.gear)
	ok = ok and van.gear == 1
	# на ходу выйти нельзя
	Input.action_press("accel", 0.8)
	await _frames(4)
	Input.action_release("clutch")
	await _frames(70)
	var spd := van.linear_velocity.length()
	await _tap_action("exit_vehicle")
	await _frames(4)
	print("[FOOT] exit_while_moving speed=%.2f presence=%d controls=%s" % [spd, world.presence, str(van.controls_enabled)])
	ok = ok and spd > 1.0 and world.presence == World.Presence.IN_VAN and van.controls_enabled
	Input.action_release("accel")
	Input.action_press("brake", 1.0)
	Input.action_press("clutch", 1.0)
	await _frames(80)
	Input.action_release("brake")
	Input.action_release("clutch")
	print("[FOOT] RESULT ok=", ok)
	_exit_app(0 if ok else 7)


func _run_lubetest() -> void:
	## Проверка связки системы смазки с Van (headless):
	##  - prepare_cold_start() сбрасывает уровень, температуру, давление и лампу;
	##  - при включённом зажигании и заглушенном двигателе лампа горит, без зажигания — нет;
	##  - после запуска двигателя появляется давление, лампа гаснет, состояние NORMAL;
	##  - при критически низком уровне давление падает, лампа загорается (и на щитке);
	##  - debug_set_running() даёт прогретое масло и нормальное давление;
	##  - get_status() отдаёт поля смазки.
	main_menu.visible = false
	main_menu.start_requested.emit()
	await _frames(10)
	hud.visible = false
	var van: Van = world.van
	var ok := true
	# 1. сброс при старте рейса
	var cold: bool = van.oil_level_l == VanLubrication.OIL_CAPACITY_L and van.oil_pressure_bar == 0.0 \
		and not van.oil_lamp_on and van.lubrication_state == VanLubrication.State.OFF and not van._oil_lamp_shown
	print("[LUBE-VAN] cold: level=%.2f p=%.2f lamp=%s state=%d visual=%s" % [van.oil_level_l, van.oil_pressure_bar, str(van.oil_lamp_on), van.lubrication_state, str(van._oil_lamp_shown)])
	ok = ok and cold
	# 2. ключи на торпедо / в замке зажигания
	await _tap_action("interact")
	await _frames(3)
	var keys_taken: bool = van.key_state == 1 and not van.oil_lamp_on
	await _tap_action("interact")
	await _frames(4)
	var ign_lamp: bool = van.key_state == 2 and van.oil_lamp_on and van.lubrication_state == VanLubrication.State.OFF
	await _frames(2)
	var ign_visual: bool = van._oil_lamp_shown and van._oil_lamp_halo != null and van._oil_lamp_halo.visible
	print("[LUBE-VAN] ignition: keys_taken=%s lamp_on=%s visual=%s" % [str(keys_taken), str(ign_lamp), str(ign_visual)])
	ok = ok and keys_taken and ign_lamp and ign_visual
	# 3. прокрутка стартером и запуск: давление появляется, лампа гаснет
	await _hold_begin("interact")
	await _frames(20)
	var crank_lamp: bool = van.is_starting() and van.oil_lamp_on
	await _frames(125)
	await _hold_end("interact")
	await _frames(30)
	var running: bool = van.engine_on and van.oil_pressure_bar > 1.0 and van.oil_pressure_bar < VanLubrication.PRESSURE_MAX_BAR \
		and not van.oil_lamp_on and van.lubrication_state == VanLubrication.State.NORMAL and not van._oil_lamp_shown \
		and van._oil_lamp_halo != null and not van._oil_lamp_halo.visible
	print("[LUBE-VAN] run: crank_lamp=%s engine_on=%s p=%.2f temp=%.1f lamp=%s state=%d visual=%s" % [str(crank_lamp), str(van.engine_on), van.oil_pressure_bar, van.oil_temp_c, str(van.oil_lamp_on), van.lubrication_state, str(van._oil_lamp_shown)])
	ok = ok and crank_lamp and running
	# 4. критически низкий уровень: давление падает, лампа загорается на щитке
	van.oil_level_l = 0.5
	await _frames(70)
	var low: bool = van.oil_pressure_bar < 0.1 and van.oil_lamp_on and van.lubrication_state == VanLubrication.State.CRITICAL
	await _frames(2)
	var low_visual: bool = van._oil_lamp_shown and van._oil_lamp_halo.visible
	print("[LUBE-VAN] low_level: p=%.2f lamp=%s state=%d visual=%s" % [van.oil_pressure_bar, str(van.oil_lamp_on), van.lubrication_state, str(low_visual)])
	ok = ok and low and low_visual
	# 5. сброс состояния
	van.prepare_cold_start()
	await _frames(4)
	var reset_ok: bool = van.oil_level_l == VanLubrication.OIL_CAPACITY_L and van.oil_pressure_bar == 0.0 \
		and not van.oil_lamp_on and van.lubrication_state == VanLubrication.State.OFF and not van._oil_lamp_shown \
		and van._oil_lamp_halo != null and not van._oil_lamp_halo.visible
	print("[LUBE-VAN] reset: level=%.2f p=%.2f lamp=%s state=%d visual=%s" % [van.oil_level_l, van.oil_pressure_bar, str(van.oil_lamp_on), van.lubrication_state, str(van._oil_lamp_shown)])
	ok = ok and reset_ok
	# 6. debug_set_running() и get_status()
	van.debug_set_running()
	await _frames(4)
	var dbg: bool = van.engine_on and van.oil_pressure_bar > 0.9 and van.oil_pressure_bar < 1.2 \
		and is_equal_approx(van.oil_temp_c, VanLubrication.OIL_TEMP_OPERATING_C) and not van.oil_lamp_on \
		and van.lubrication_state == VanLubrication.State.NORMAL
	var st: Dictionary = van.get_status()
	var st_ok: bool = st.has("oil_pressure") and st.has("oil_lamp") and st.has("oil_temp") and st.has("oil_level") \
		and float(st["oil_pressure"]) > 0.9 and not bool(st["oil_lamp"])
	print("[LUBE-VAN] debug_running=%s status=%s p=%.2f temp=%.1f" % [str(dbg), str(st_ok), van.oil_pressure_bar, van.oil_temp_c])
	ok = ok and dbg and st_ok
	print("[LUBE-VAN] RESULT ok=", ok)
	_exit_app(0 if ok else 9)


func _run_spectest() -> void:
	## Проверка подключения VehicleSpec к Van (headless):
	##  - у Van по умолчанию базовая конфигурация src/vehicle/specs/uaz_3741_base.tres;
	##  - ресурс доступен через van.spec и van.get_spec(), присвоение null даёт базовую;
	##  - подмена спецификации на заведомо другую не влияет на физику и поведение Van.
	main_menu.visible = false
	main_menu.start_requested.emit()
	await _frames(10)
	hud.visible = false
	var van: Van = world.van
	var ok := true
	var base: VehicleSpec = van.spec
	var base_ok: bool = base != null and base is VehicleSpec \
		and base.resource_path == "res://src/vehicle/specs/uaz_3741_base.tres" \
		and van.get_spec() == base \
		and base.vehicle_model == "УАЗ-3741" and base.engine_model == "УМЗ-4178.10" \
		and base.gearbox_gear_ratios.size() == 4 and base.drive_modes.size() == 3 \
		and base.engine_idle_rpm == 800.0 and base.engine_redline_rpm == 4200.0 \
		and base.engine_torque_curve_rpm.size() == 3 and base.engine_torque_curve_nm.size() == 3 \
		and is_equal_approx(base.wheel_radius_m, 0.36) and is_equal_approx(base.curb_weight_kg, 1500.0) \
		and base.transfer_mode_ratios.size() == 3 and base.transfer_front_modes.size() == 2 \
		and base.get_confidence("engine_model") == VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION
	print("[SPEC-VAN] default: path=%s model='%s' engine='%s' same_getter=%s" % [base.resource_path if base != null else "<null>", base.vehicle_model if base != null else "", base.engine_model if base != null else "", str(van.get_spec() == base)])
	ok = ok and base_ok
	var pt: VanPowertrain = van.get_powertrain()
	var pt_spec_ok: bool = pt != null and pt.spec == base and pt.get_spec() == base \
		and pt.get_idle_rpm() == 800.0 and pt.get_redline_rpm() == 4200.0
	print("[SPEC-VAN] powertrain: spec_same=%s idle=%.0f redline=%.0f" % [str(pt != null and pt.spec == base), pt.get_idle_rpm() if pt != null else 0.0, pt.get_redline_rpm() if pt != null else 0.0])
	ok = ok and pt_spec_ok
	# Распределение суммарной тяги по колёсам: 4H — 50/50, 2H — только задние колёса
	pt.set_transfer_mode("4H")
	van._apply_drive_to_wheels(4000.0)
	var dist_4h: bool = absf(van._wheels[0].engine_force + 1000.0) < 0.01 \
		and absf(van._wheels[1].engine_force + 1000.0) < 0.01 \
		and absf(van._wheels[2].engine_force + 1000.0) < 0.01 \
		and absf(van._wheels[3].engine_force + 1000.0) < 0.01 \
		and van.engine_force == 0.0
	pt.set_transfer_mode("2H")
	van._apply_drive_to_wheels(4000.0)
	var dist_2h: bool = absf(van._wheels[0].engine_force) < 0.001 \
		and absf(van._wheels[1].engine_force) < 0.001 \
		and absf(van._wheels[2].engine_force + 2000.0) < 0.01 \
		and absf(van._wheels[3].engine_force + 2000.0) < 0.01 \
		and van.engine_force == 0.0
	pt.set_transfer_mode("4H")
	van._apply_drive_to_wheels(0.0)
	var dist_ok: bool = dist_4h and dist_2h
	print("[SPEC-VAN] drive_split: 4H=%s 2H=%s" % [str(dist_4h), str(dist_2h)])
	ok = ok and dist_ok
	# Распределение тормозов по осям через VehicleWheel3D.brake
	pt.brake_front_force = 44.0
	pt.brake_rear_force = 22.0
	van._apply_brakes_to_wheels()
	var brake_split_ok: bool = absf(van._wheels[0].brake - 44.0) < 0.01 \
		and absf(van._wheels[1].brake - 44.0) < 0.01 \
		and absf(van._wheels[2].brake - 22.0) < 0.01 \
		and absf(van._wheels[3].brake - 22.0) < 0.01 \
		and van.brake == 0.0
	pt.brake_front_force = 0.0
	pt.brake_rear_force = 0.0
	van._apply_brakes_to_wheels()
	print("[SPEC-VAN] brake_split: %s" % str(brake_split_ok))
	ok = ok and brake_split_ok
	# null → базовая конфигурация
	van.spec = null
	var fallback_ok: bool = van.spec == base and van.get_spec() == base \
		and pt.spec == base and pt.get_idle_rpm() == 800.0 and pt.get_redline_rpm() == 4200.0
	van.spec = base
	print("[SPEC-VAN] fallback_null=%s" % str(fallback_ok))
	ok = ok and fallback_ok
	# Подмена спецификации на заведомо другую не должна менять физику и поведение
	var custom := VehicleSpec.new()
	custom.resource_name = "Проверка независимости"
	custom.vehicle_model = "Несуществующая модель"
	custom.engine_power_hp = 999.0
	custom.engine_torque_nm = 999.0
	custom.curb_weight_kg = 5000.0
	custom.engine_idle_rpm = 950.0
	custom.engine_redline_rpm = 5000.0
	custom.set_confidence("engine_idle_rpm", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	custom.set_confidence("engine_redline_rpm", VehicleSpec.Confidence.GAMEPLAY_ASSUMPTION)
	custom.gearbox_forward_gears = 2
	custom.gearbox_gear_ratios = PackedFloat32Array([9.0, 8.0])
	custom.transfer_ratios = PackedFloat32Array([7.0, 6.0])
	custom.front_final_drive_ratio = 12.0
	custom.rear_final_drive_ratio = 12.0
	custom.brake_circuits = 7
	van.spec = custom
	var custom_pt_ok: bool = pt.spec == custom and pt.get_idle_rpm() == 950.0 and pt.get_redline_rpm() == 5000.0
	print("[SPEC-VAN] powertrain_custom: spec_same=%s idle=%.0f redline=%.0f" % [str(pt.spec == custom), pt.get_idle_rpm(), pt.get_redline_rpm()])
	ok = ok and custom_pt_ok
	# Для проверки неизменности физики в custom остаются только неиспользуемые поля:
	# известные idle/redline снимаем, чтобы действовал fallback, как у базовой конфигурации.
	custom.set_confidence("engine_idle_rpm", VehicleSpec.Confidence.UNKNOWN)
	custom.set_confidence("engine_redline_rpm", VehicleSpec.Confidence.UNKNOWN)
	van.spec = base
	var a: Dictionary = await _spec_drive_probe(van, base)
	var b: Dictionary = await _spec_drive_probe(van, custom)
	var invariant: bool = a["gear"] == b["gear"] and a["mass"] == b["mass"] and a["wheel_r"] == b["wheel_r"] \
		and a["spec_is_custom"] == false and b["spec_is_custom"] == true \
		and absf(a["speed"] - b["speed"]) < 0.001 and absf(a["rpm"] - b["rpm"]) < 0.001 \
		and (a["pos"] as Vector3).distance_to(b["pos"] as Vector3) < 0.001 \
		and absf(a["oil"] - b["oil"]) < 0.001 and absf(a["temp"] - b["temp"]) < 0.001
	print("[SPEC-VAN] probe: base(speed=%.3f rpm=%.2f pos=%s oil=%.3f) custom(speed=%.3f rpm=%.2f pos=%s oil=%.3f) invariant=%s" % [a["speed"], a["rpm"], str(a["pos"]), a["oil"], b["speed"], b["rpm"], str(b["pos"]), b["oil"], str(invariant)])
	ok = ok and invariant
	van.spec = base
	print("[SPEC-VAN] RESULT ok=", ok)
	_exit_app(0 if ok else 10)


func _spec_drive_probe(van: Van, spec: VehicleSpec) -> Dictionary:
	## Короткий одинаковый заезд с заданной спецификацией: возвращает срез состояния.
	van.spec = spec
	world.debug_teleport_run(520.0, 0.9, 1)
	van.prepare_cold_start()
	van.debug_set_running()
	van.controls_enabled = true
	Input.action_press("clutch", 1.0)
	await _frames(2)
	van.shift_to(1)
	await _frames(2)
	Input.action_press("accel", 0.6)
	await _frames(2)
	Input.action_release("clutch")
	await _frames(90)
	var res := {
		"speed": van.speed_kmh,
		"rpm": van.rpm,
		"pos": van.global_position,
		"oil": van.oil_pressure_bar,
		"temp": van.oil_temp_c,
		"gear": van.gear,
		"mass": van.mass,
		"wheel_r": van._wheels[0].wheel_radius if van._wheels.size() > 0 else 0.0,
		"spec_is_custom": van.spec == spec and van.spec != Van.DEFAULT_SPEC,
	}
	Input.action_release("accel")
	Input.action_release("clutch")
	Input.action_release("brake")
	await _frames(2)
	return res


func _run_statetest() -> void:
	## Проверка связки VehicleState с Van (headless):
	##  - у Van один экземпляр VehicleState, get_state() возвращает его же;
	##  - state.spec — тот же VehicleSpec, что van.spec, и синхронизируется при смене;
	##  - Van.odometer — совместимый фасад к state.odometer_m;
	##  - prepare_cold_start() вызывает reset_trip() и не сбрасывает пробег;
	##  - reset_new_vehicle()/reset_trip()/from_dict() состояния не трогают
	##    VanPowertrain и VanLubrication.
	main_menu.visible = false
	main_menu.start_requested.emit()
	await _frames(10)
	hud.visible = false
	var van: Van = world.van
	var st: VehicleState = van.get_state()
	var base: VehicleSpec = van.spec
	var ok := true
	var same_ok: bool = st != null and st is VehicleState and st == van.get_state() \
		and st.spec == van.spec and st.spec == van.get_spec()
	print("[STATE-VAN] same: state=%s same_spec=%s" % [str(st == van.get_state()), str(st != null and st.spec == van.spec)])
	ok = ok and same_ok
	# смена спецификации обновляет ссылку в том же экземпляре состояния
	var custom := VehicleSpec.new()
	custom.vehicle_model = "Проверка состояния"
	van.spec = custom
	var spec_ok: bool = st.spec == custom and van.get_spec() == custom
	van.spec = null
	spec_ok = spec_ok and st.spec == base and van.spec == base
	van.spec = base
	spec_ok = spec_ok and st.spec == base
	print("[STATE-VAN] spec_sync: %s" % str(spec_ok))
	ok = ok and spec_ok
	# Van.odometer — фасад к state.odometer_m; prepare_cold_start не сбрасывает пробег
	st.odometer_m = 500.0
	var odo_ok: bool = van.odometer == 500.0
	van.odometer = 650.0
	odo_ok = odo_ok and st.odometer_m == 650.0
	van.prepare_cold_start()
	odo_ok = odo_ok and van.odometer == 650.0 and st.odometer_m == 650.0 \
		and not van.engine_on and van.key_state == 0
	print("[STATE-VAN] odometer/cold_start: odo=%.1f engine_on=%s key=%d" % [van.odometer, str(van.engine_on), van.key_state])
	ok = ok and odo_ok
	# «грязные» подсистемы: операции состояния не должны их менять
	van.debug_set_running()
	van.oil_level_l = 3.25
	van.oil_leak_rate = 0.004
	var lub: VanLubrication = van.get_lubrication()
	lub.condition = 0.42
	lub.oil_temp_c = 67.5
	lub.oil_pressure_bar = 2.25
	var before_status: Dictionary = van.get_status()
	var before_level: float = van.oil_level_l
	var before_leak: float = van.oil_leak_rate
	var before_cond: float = lub.condition
	var before_temp: float = lub.oil_temp_c
	var before_pressure: float = lub.oil_pressure_bar
	var before_lub_state: int = lub.state
	st.reset_trip()
	st.reset_new_vehicle()
	var reset_ok: bool = van.odometer == 0.0
	var load_ok: bool = st.from_dict({"version": 1, "odometer_m": 12.0})
	var bad_ok: bool = not st.from_dict({"version": 99, "odometer_m": 1.0})
	var after_status: Dictionary = van.get_status()
	var status_same := true
	for key in before_status.keys():
		if after_status.get(key) != before_status[key]:
			status_same = false
	var untouched: bool = status_same and van.oil_level_l == before_level and van.oil_leak_rate == before_leak \
		and is_equal_approx(lub.condition, before_cond) and is_equal_approx(lub.oil_temp_c, before_temp) \
		and is_equal_approx(lub.oil_pressure_bar, before_pressure) and lub.state == before_lub_state
	print("[STATE-VAN] untouched: status=%s oil=%.2f leak=%.3f cond=%.2f state_odo=%.1f" % [str(untouched), lub.oil_level_l, lub.leak_rate_l_per_s, lub.condition, st.odometer_m])
	ok = ok and reset_ok and load_ok and bad_ok and untouched and st.odometer_m == 12.0
	# prepare_cold_start() по-прежнему сбрасывает подсистемы как раньше
	van.prepare_cold_start()
	var cold_ok: bool = not van.engine_on and van.oil_level_l == VanLubrication.OIL_CAPACITY_L \
		and van.oil_leak_rate == 0.0 and is_equal_approx(lub.condition, 1.0) \
		and van.oil_pressure_bar == 0.0 and van.key_state == 0 \
		and van.odometer == 12.0 and st.odometer_m == 12.0
	print("[STATE-VAN] cold_start_subsystems: engine_on=%s oil=%.2f leak=%.3f cond=%.2f odo=%.1f" % [str(van.engine_on), lub.oil_level_l, lub.leak_rate_l_per_s, lub.condition, van.odometer])
	ok = ok and cold_ok
	# Этап 9: топливо, электрика, подсос, раздатка, HUD и блокировка пуска
	var fuel: VanFuel = van.get_fuel()
	var el: VanElectrical = van.get_electrical()
	var st9: Dictionary = van.get_status()
	var systems_ok: bool = fuel != null and el != null \
		and is_equal_approx(fuel.tank_capacity_l, 42.0) and is_equal_approx(el.battery_capacity_ah, 60.0) \
		and st9.has("transfer_mode") and st9.has("choke") and st9.has("fuel_level") \
		and st9.has("battery_voltage") and st9.has("battery_percent")
	van.get_powertrain().set_transfer_mode("4H")
	var modes_ok: bool = van.cycle_transfer_mode() and van.transfer_mode == "4L" \
		and van.cycle_transfer_mode() and van.transfer_mode == "2H" \
		and van.cycle_transfer_mode() and van.transfer_mode == "4H"
	var choke_off0: bool = not van.choke_on
	var choke1: bool = van.toggle_choke() and van.choke_on
	var choke2: bool = not van.toggle_choke() and not van.choke_on
	van.prepare_cold_start()
	van.take_keys()
	van.insert_key()
	fuel.set_level(0.0)
	var no_fuel_block: bool = not van.start_engine()
	fuel.reset_full()
	el.battery_charge_ah = 0.0
	var low_batt_block: bool = not van.start_engine()
	el.reset_full()
	var start_ok: bool = van.start_engine() and van.is_starting()
	van.stop_engine()
	# Ввод через InteractionController: T — раздатка, X — подсос
	van.reset_motion()
	van.get_powertrain().set_transfer_mode("4H")
	var ev_t := InputEventAction.new()
	ev_t.action = "transfer_mode"
	ev_t.pressed = true
	var input_ok: bool = world.handle_action_input(ev_t) and van.transfer_mode == "4L"
	van.get_powertrain().set_transfer_mode("4H")
	var ev_x := InputEventAction.new()
	ev_x.action = "choke"
	ev_x.pressed = true
	input_ok = input_ok and world.handle_action_input(ev_x) and van.choke_on
	van.toggle_choke()
	hud.set_vehicle_status(van.get_status())
	var hud9_ok: bool = hud._status_transfer.text.contains("4H") \
		and hud._status_supply.text.contains("ТОПЛИВО") and hud._status_supply.text.contains("АКБ")
	hud.hide_vehicle_status()
	var stage9_ok: bool = systems_ok and modes_ok and choke_off0 and choke1 and choke2 \
		and no_fuel_block and low_batt_block and start_ok and input_ok and hud9_ok
	print("[STATE-VAN] stage9: systems=%s modes=%s choke=%s no_fuel=%s low_batt=%s start=%s input=%s hud=%s" % [str(systems_ok), str(modes_ok), str(choke1 and choke2), str(no_fuel_block), str(low_batt_block), str(start_ok), str(input_ok), str(hud9_ok)])
	ok = ok and stage9_ok
	print("[STATE-VAN] RESULT ok=", ok)
	_exit_app(0 if ok else 11)


func _run_foot_shots(dir: String) -> void:
	## Кадры выхода из фургона и пешей прогулки: начало выхода, открытая дверь снаружи,
	## вид на фургон с улицы, вид с дороги на ногах, посадка обратно.
	main_menu.visible = false
	hud.visible = false
	post_material.set_shader_parameter("fade", 0.0)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	world.debug_teleport_run(RouteProfile.START_S, 0.0, 1)
	var van: Van = world.van
	await _frames(40)
	# 1. выход: камера повернулась к открывающейся двери
	world._start_exit_van()
	await _frames(22)
	await _shot(dir, "foot_1_exit_start")
	# 1b. камера в проёме двери: шаг наружу
	await _frames(18)
	await _shot(dir, "foot_1b_exit_doorway")
	# 2. снаружи: дверь открыта, камера выходит через проём
	await _frames(8)
	world.debug_make_camera(RouteProfile.START_S + 1.4, -4.0, 1.55, RouteProfile.START_S + 0.0, -0.85, 1.18, 50.0)
	world.foot_cam.current = false
	await _frames(2)
	await _shot(dir, "foot_2_door_open_ext")
	world.debug_clear_camera()
	world.foot_cam.current = true
	while world.presence == World.Presence.EXITING:
		await _frames(1)
	await _frames(25)
	# 3. на ногах: обернуться к фургону
	world._foot_yaw = van.global_transform.basis.get_euler().y - 1.15
	world._foot_pitch = 0.0
	await _frames(6)
	await _shot(dir, "foot_3_on_foot")
	# 4. вид с дороги на ногах (вперёд по маршруту)
	world._foot_yaw = van.global_transform.basis.get_euler().y
	world._foot_pitch = -0.05
	await _frames(6)
	await _shot(dir, "foot_4_walk_view")
	# 5. посадка обратно: E у двери, камера поворачивается к двери и входит
	world._foot_yaw = van.global_transform.basis.get_euler().y - 1.25
	await _frames(4)
	world._start_enter_van()
	await _frames(21)
	await _shot(dir, "foot_5_enter")
	while world.presence == World.Presence.ENTERING:
		await _frames(1)
	await _frames(30)


func _run_drivertest() -> void:
	## Проверка тела водителя в кабине (headless):
	##  - руки закреплены на ободе руля и вращаются вместе с ним;
	##  - при переключении передачи правая рука уходит на шар рычага КПП и возвращается;
	##  - стопы нажимают педали вместе с педалями (сцепление, газ, тормоз);
	##  - в виде от первого лица голова скрыта, снаружи — видна.
	main_menu.visible = false
	main_menu.start_requested.emit()
	await _frames(5)
	hud.visible = false
	world.debug_teleport_run(RouteProfile.START_S, 0.0, 1)
	world.ignition_started = false
	var ok := true
	var van: Van = world.van
	await _frames(45)

	# --- 1. покой: кисти на ободе «10 и 2 часа», голова скрыта от первого лица
	var st: Dictionary = van.get_driver_debug()
	var wheel_xf: Transform3D = van._steer_outer.transform * van._steer_spin.transform
	var exp_l: Vector3 = wheel_xf * DriverBody.HAND_ANCHOR_L
	var exp_r: Vector3 = wheel_xf * DriverBody.HAND_ANCHOR_R
	var dl: float = st["hand_l"].origin.distance_to(exp_l)
	var dr: float = st["hand_r"].origin.distance_to(exp_r)
	var align_l: float = st["hand_l"].basis.y.dot(wheel_xf.basis.y)
	var clear_r0: float = st["lever_clear_r"]
	var clear_l0: float = st["lever_clear_l"]
	print("[DRIVER] hands_on_wheel_rest dL=%.4f dR=%.4f alignY=%.3f lever_clear=%.3f/%.3f" % [dl, dr, align_l, clear_r0, clear_l0])
	ok = ok and dl < 0.002 and dr < 0.002 and align_l > 0.999 and clear_r0 > 0.004 and clear_l0 > 0.004
	print("[DRIVER] head hidden_in_cab=", not bool(st["head_visible"]))
	ok = ok and not bool(st["head_visible"])
	van.set_cab_mode(false)
	await _frames(2)
	var head_ext := bool(van.get_driver_debug()["head_visible"])
	van.set_cab_mode(true)
	await _frames(2)
	print("[DRIVER] head visible_in_exterior=", head_ext)
	ok = ok and head_ext
	var rest_l: Vector3 = van.get_driver_debug()["hand_l"].origin

	# --- 2. поворот руля: кисти жёстко вращаются вместе с ободом
	Input.action_press("steer_left", 1.0)
	await _frames(30)
	wheel_xf = van._steer_outer.transform * van._steer_spin.transform
	st = van.get_driver_debug()
	var ang: float = van._steer_spin.rotation.y
	var d_turn_l: float = st["hand_l"].origin.distance_to(wheel_xf * DriverBody.HAND_ANCHOR_L)
	var d_turn_r: float = st["hand_r"].origin.distance_to(wheel_xf * DriverBody.HAND_ANCHOR_R)
	var moved_l: float = rest_l.distance_to(st["hand_l"].origin)
	print("[DRIVER] hands_rotate_with_wheel wheel=%.3f rad dL=%.4f dR=%.4f moved=%.3f" % [ang, d_turn_l, d_turn_r, moved_l])
	ok = ok and ang > 1.5 and d_turn_l < 0.002 and d_turn_r < 0.002 and moved_l > 0.05
	Input.action_release("steer_left")
	await _frames(75)
	st = van.get_driver_debug()
	var back_l: float = rest_l.distance_to(st["hand_l"].origin)
	print("[DRIVER] hands_back_on_wheel dRest=%.4f wheel=%.3f" % [back_l, van._steer_spin.rotation.y])
	ok = ok and back_l < 0.003 and absf(van._steer_spin.rotation.y) < 0.01

	# --- 3. педали: стопы на педалях и нажимают их вместе с педалями
	await _frames(15)
	st = van.get_driver_debug()
	var ball_l: Vector3 = st["foot_l"] * DriverBody.BALL_LOCAL
	var ball_r: Vector3 = st["foot_r"] * DriverBody.BALL_LOCAL
	var c_contact: Vector3 = van._pedal_clutch.transform * DriverBody.PEDAL_CONTACT_LOCAL
	var g_contact: Vector3 = van._pedal_gas.transform * DriverBody.PEDAL_CONTACT_LOCAL
	var foot_r_rest_x: float = st["foot_r"].origin.x
	print("[DRIVER] feet_on_pedals_rest dClutch=%.4f dGas=%.4f footRx=%.3f" % [ball_l.distance_to(c_contact), ball_r.distance_to(g_contact), foot_r_rest_x])
	ok = ok and ball_l.distance_to(c_contact) < 0.003 and ball_r.distance_to(g_contact) < 0.003

	Input.action_press("accel", 1.0)
	await _frames(18)
	st = van.get_driver_debug()
	ball_r = st["foot_r"] * DriverBody.BALL_LOCAL
	g_contact = van._pedal_gas.transform * DriverBody.PEDAL_CONTACT_LOCAL
	print("[DRIVER] foot_presses_gas pedal_rx=%.3f dFoot=%.4f" % [van._pedal_gas.rotation.x, ball_r.distance_to(g_contact)])
	ok = ok and van._pedal_gas.rotation.x > 0.46 and ball_r.distance_to(g_contact) < 0.003
	Input.action_release("accel")
	await _frames(25)

	Input.action_press("brake", 1.0)
	await _frames(22)
	st = van.get_driver_debug()
	ball_r = st["foot_r"] * DriverBody.BALL_LOCAL
	var b_contact: Vector3 = van._pedal_brake.transform * DriverBody.PEDAL_CONTACT_LOCAL
	print("[DRIVER] foot_moves_to_brake pedal_rx=%.3f dFoot=%.4f foot_x=%.3f" % [van._pedal_brake.rotation.x, ball_r.distance_to(b_contact), st["foot_r"].origin.x])
	ok = ok and van._pedal_brake.rotation.x > 0.48 and ball_r.distance_to(b_contact) < 0.004 \
		and st["foot_r"].origin.x < foot_r_rest_x - 0.08
	Input.action_press("clutch", 1.0)
	await _frames(16)
	st = van.get_driver_debug()
	ball_l = st["foot_l"] * DriverBody.BALL_LOCAL
	c_contact = van._pedal_clutch.transform * DriverBody.PEDAL_CONTACT_LOCAL
	print("[DRIVER] foot_presses_clutch pedal_rx=%.3f dFoot=%.4f" % [van._pedal_clutch.rotation.x, ball_l.distance_to(c_contact)])
	ok = ok and van._pedal_clutch.rotation.x > 0.52 and ball_l.distance_to(c_contact) < 0.003
	Input.action_release("brake")
	Input.action_release("clutch")
	await _frames(30)

	# --- 4. переключение передачи: правая рука на рычаге КПП и обратно на руль
	Input.action_press("clutch", 1.0)
	await _frames(3)
	var err: String = van.shift_to(1)
	st = van.get_driver_debug()
	print("[DRIVER] shift_started err='%s' gear=%d active=%s" % [err, van.gear, str(st["shift_active"])])
	ok = ok and err == "" and van.gear == 1 and bool(st["shift_active"])
	await _frames(16)
	st = van.get_driver_debug()
	wheel_xf = van._steer_outer.transform * van._steer_spin.transform
	var knob_d: float = st["hand_r"].origin.distance_to(st["knob"].origin)
	var left_wheel_d: float = st["hand_l"].origin.distance_to(wheel_xf * DriverBody.HAND_ANCHOR_L)
	var clear_knob: float = st["lever_clear_r"]
	print("[DRIVER] hand_on_gear_knob dHandKnob=%.4f leftOnWheel=%.4f lever_rx=%.3f lever_clear=%.3f" % [knob_d, left_wheel_d, van._gear_pivot.rotation.x, clear_knob])
	ok = ok and knob_d < 0.01 and left_wheel_d < 0.002 and clear_knob > 0.004
	await _frames(32)
	st = van.get_driver_debug()
	wheel_xf = van._steer_outer.transform * van._steer_spin.transform
	var back_r: float = st["hand_r"].origin.distance_to(wheel_xf * DriverBody.HAND_ANCHOR_R)
	var lever_err: float = Vector2(van._gear_pivot.rotation.x, van._gear_pivot.rotation.z).distance_to(Vector2(-0.10, 0.085))
	print("[DRIVER] hand_returns_to_wheel active=%s dWheel=%.4f leverErr=%.4f" % [str(st["shift_active"]), back_r, lever_err])
	ok = ok and not bool(st["shift_active"]) and back_r < 0.002 and lever_err < 0.003
	van.shift_to(2)
	await _frames(18)
	st = van.get_driver_debug()
	var knob_d2: float = st["hand_r"].origin.distance_to(st["knob"].origin)
	print("[DRIVER] second_shift_follows_knob gear=%d dHandKnob=%.4f" % [van.gear, knob_d2])
	ok = ok and van.gear == 2 and knob_d2 < 0.01
	await _frames(35)

	# --- 5. руль в крайних положениях (1-я передача, сцепление выжато): рычаги КПП
	#        не пересекаются ни рукой, ни кистями; кисти по-прежнему на ободе
	Input.action_press("clutch", 1.0)
	await _frames(2)
	van.shift_to(1)
	await _frames(46)
	var min_clear := 9.0
	var min_clear_dir := ""
	var max_stretch := 0.0
	for dir_name in ["steer_right", "steer_left"]:
		Input.action_press(dir_name, 1.0)
		for k in 40:
			await _frames(1)
			var ds: Dictionary = van.get_driver_debug()
			var cr: float = ds["lever_clear_r"]
			var cl: float = ds["lever_clear_l"]
			if cr < min_clear:
				min_clear = cr
				min_clear_dir = dir_name + " R"
			if cl < min_clear:
				min_clear = cl
				min_clear_dir = dir_name + " L"
			max_stretch = maxf(max_stretch, float(ds["arm_stretch_r"]))
		Input.action_release(dir_name)
		wheel_xf = van._steer_outer.transform * van._steer_spin.transform
		st = van.get_driver_debug()
		var hold_l: float = st["hand_l"].origin.distance_to(wheel_xf * DriverBody.HAND_ANCHOR_L)
		var hold_r: float = st["hand_r"].origin.distance_to(wheel_xf * DriverBody.HAND_ANCHOR_R)
		print("[DRIVER] %s lock: wheel=%.2f rad hands_hold=%.4f/%.4f lever_clear=%.3f/%.3f" % [dir_name, van._steer_spin.rotation.y, hold_l, hold_r, st["lever_clear_r"], st["lever_clear_l"]])
		ok = ok and hold_l < 0.002 and hold_r < 0.002 and absf(van._steer_spin.rotation.y) > 1.8
		await _frames(75)
	print("[DRIVER] lever_sweep_min_clear=%.3f (%s) max_arm_stretch=%.3f" % [min_clear, min_clear_dir, max_stretch])
	ok = ok and min_clear > 0.001 and max_stretch < 1.3
	await _frames(20)
	Input.action_release("clutch")
	await _frames(3)
	var quiet: bool = not bool(van.get_driver_debug()["shift_active"])
	print("[DRIVER] quiet_after_shifts=", quiet)
	ok = ok and quiet

	print("[DRIVER] RESULT ok=", ok)
	_exit_app(0 if ok else 6)


func _run_menutest() -> void:
	if bool(GameState.get_meta("menu_reload", false)):
		await _frames(10)
		var ok := state == "menu" and world.mode == World.Mode.MENU and not get_tree().paused and main_menu.visible and hud.visible == false
		print("[FLOW2] reloaded state=", state, " world_mode=", world.mode, " paused=", get_tree().paused, " menu_visible=", main_menu.visible, " hud_visible=", hud.visible, " ok=", ok)
		_exit_app(0 if ok else 5)
		return
	await _frames(10)
	main_menu.start_requested.emit()
	await _frames(10)
	await _tap_action("pause")
	await _frames(3)
	GameState.set_meta("menu_reload", true)
	pause_menu.menu_requested.emit()


func _run_netradio_plan() -> void:
	## Проверка интернет-радио (нужны сеть и ffmpeg; в run_all не входит):
	##   godot --path . -- --plan=netradio
	## Настраивается на каждую новую волну, ждёт захвата эфира, снимает HUD.
	var dir := OS.get_user_data_dir() + "/shots" if OS.has_feature("template") else ProjectSettings.globalize_path("res://build/shots")
	DirAccess.make_dir_recursive_absolute(dir)
	main_menu.visible = false
	hud.visible = true
	hud.reset()
	post_material.set_shader_parameter("fade", 0.0)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	world.debug_teleport_run(RouteProfile.START_S, 0.0, 1)
	world.ignition_started = false
	world.radio.start_run()
	await _frames(30)
	print("[NETRADIO] ffmpeg=", world.radio.get_net_state()["ffmpeg"], " powered=", world.radio.powered, " run_active=", world.radio._run_active)
	var results: Array[bool] = []
	for idx in RadioSystem.INTERNET_STATIONS.size():
		var w := RadioSystem.BASE_WAVE_COUNT + idx
		world.radio.set_wave(w)
		var t0 := Time.get_ticks_msec()
		var last_state := -1
		var ok := false
		while Time.get_ticks_msec() - t0 < 14000:
			var st: Dictionary = world.radio.get_net_state()
			if int(st["state"]) != last_state:
				last_state = int(st["state"])
				print("[NETRADIO] station=", idx, " state=", st)
			if int(st["state"]) == InternetRadioStream.State.PLAYING:
				ok = true
				break
			await _frames(1)
		await _frames(36)
		var fin: Dictionary = world.radio.get_net_state()
		print("[NETRADIO] ", str(RadioSystem.INTERNET_STATIONS[idx]["short"]), " ok=", ok, " buffered=", fin["buffered"], " state=", fin["state"], " t_ms=", Time.get_ticks_msec() - t0)
		await _shot(dir, "netradio_%d" % idx)
		results.append(ok)
	var all_ok := not results.has(false)
	print("[NETRADIO] waves=", world.radio.total_waves(), " stats=", world.radio.get_wave_stats())
	print("[NETRADIO] RESULT ok=", all_ok)
	_exit_app(0 if all_ok else 3)


func _run_autoplay_plan() -> void:
	var real_start := Time.get_ticks_msec()
	var skip_stalled := (_shot_plan == "autoplay_pass")
	_on_start_pressed()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var w := world
	var van := w.van
	var route := w.route
	var total_len := route.total_length
	await _frames(12)
	_release_all_drive()
	# ключи → замок зажигания → стартер
	w._on_interact()
	await _frames(8)
	w._on_interact()
	await _frames(8)
	Input.action_press("interact", 1.0)
	w._on_interact()
	var start_guard := 0
	while not w.ignition_started and start_guard < 420:
		await get_tree().process_frame
		start_guard += 1
	Input.action_release("interact")
	# прогрев на холостых с лёгким газом
	Input.action_press("accel", 0.35)
	var warm_guard := 0
	while van.is_cold() and warm_guard < 2400:
		await get_tree().process_frame
		warm_guard += 1
	_release_all_drive()
	await _frames(4)
	print("[AUTO] startup: engine=%s ignition=%s warm=%.1fs temp=%.2f" % [str(van.engine_on), str(w.ignition_started), warm_guard / 60.0, van.coolant_temp])
	var game_t := 0.0
	var last_log := -100.0
	var stalled_cd := 0.0
	var finish_sent := false
	var wave_cycled := 0
	var lights_toggled := false
	var frames := 0
	var switches := {"stalled_stop": 0.0, "crossing_wait": 0.0, "dialog": 0.0}
	var prev_phase := "start"

	while game_t < 60.0 * 24.0:
		await get_tree().process_frame
		frames += 1
		var delta := 1.0 / 60.0
		game_t += delta
		if state == "results":
			break
		if not w.ignition_started:
			_drive_inputs(0, 0, 0, 0, true, true)
			continue
		if w.ignition_started and not van.engine_on:
			_drive_inputs(0, 0, 0, 0, true, true)
			Input.action_press("interact", 1.0)
			if not van.is_starting():
				w._on_interact()
			continue
		if finish_sent or w.run_finished_flag:
			_drive_inputs(0, 0, 0, 0, true, true)
			continue
		Input.action_release("interact")
		var s := w.s_van
		var lat := w.lateral_van
		var spd := van.linear_velocity.length() * 3.6
		var fwd_van := -van.global_transform.basis.z
		var fr := route.sample_frame(s)
		var right: Vector3 = fr["right"]
		var right_comp := fwd_van.dot(right)
		stalled_cd = maxf(0.0, stalled_cd - delta)

		# радио и свет — переключаем сюжетные волны (интернет-волны в тесте не трогаем,
		# чтобы автопилот не зависел от сети и ffmpeg)
		if game_t > 5.5 and wave_cycled == 0:
			wave_cycled = 1
			w.radio.cycle_wave()  # служебная → пустая частота
		if game_t > 6.6 and wave_cycled == 1:
			wave_cycled = 2
			w.radio.set_wave(0)   # → «Заря»
		if game_t > 8.0 and wave_cycled == 2:
			wave_cycled = 3
			w.radio.set_wave(1)   # → «Дорога»
		if game_t > 9.5 and wave_cycled == 3:
			wave_cycled = 4
			w.radio.set_wave(2)   # → служебная
		if game_t > 10.5 and wave_cycled == 4:
			wave_cycled = 5
			w.radio.cycle_wave()  # служебная → пустая частота
		if game_t > 11.5 and wave_cycled == 5:
			wave_cycled = 6
			w.radio.set_wave(0)   # → «Заря» (остаёмся на ней)
		if game_t > 14.0 and not lights_toggled:
			lights_toggled = true
			van.toggle_lights()
			van.toggle_lights()

		# режим остановки
		var stop_for := ""
		if not skip_stalled and not w.stalled_talked and not w._passed_branch and s > w._s_stalled - 34.0 and s < w._s_stalled + 12.0:
			stop_for = "stalled"
		elif not w.crossing.finished and s > w._s_crossing - 36.0 and s < w._s_crossing + 14.0:
			stop_for = "crossing"
		elif s > w._s_dest - 30.0:
			stop_for = "dest"

		if w.dialog_active:
			switches["dialog"] += delta
			_drive_inputs(0, 0, 0, 0, true, true)
			continue

		var target_kmh := 26.0
		var handbrake := false
		if stop_for == "stalled":
			var dman := Vector2(van.global_position.x - w.stalled.man_world_pos.x, van.global_position.z - w.stalled.man_world_pos.z).length()
			if w._can_talk_to_stranger() and stalled_cd <= 0.0:
				_drive_inputs(0, 0, 0, 0, true, true)
				w._on_interact()
				stalled_cd = 1.5
				if prev_phase != "dialog":
					print("[AUTO] t=%.1f: остановились у машины (s=%.1f, dist=%.1f), говорим" % [game_t, s, dman])
					prev_phase = "dialog"
				continue
			if w.stalled_talked:
				stop_for = ""
			else:
				target_kmh = 0.0 if dman <= 12.5 else 9.0
				handbrake = dman <= 12.5
		# буксировка: после разговора цепляем трос и вытягиваем машину на дорогу
		if not skip_stalled and w.stalled_talked and not w.stalled.tow_finished and stop_for == "" and s > w._s_stalled - 45.0 and s < w._s_stalled + 45.0:
			if w.stalled.is_rope_attached():
				stop_for = "stalled_pull"
			else:
				stop_for = "stalled_tow"
		if stop_for == "crossing":
			var stop_line := w._s_crossing - 11.5
			var dist_line := stop_line - s
			if w.crossing.finished:
				stop_for = ""
			else:
				switches["crossing_wait"] += delta
				target_kmh = 0.0 if dist_line <= 1.6 else 13.0
				handbrake = dist_line <= 1.6
		if stop_for == "dest":
			var dp := Vector2(van.global_position.x - w._dest_point.x, van.global_position.z - w._dest_point.z).length()
			if w._near_dest_for_finish() and not finish_sent and stalled_cd <= 0.0:
				_drive_inputs(0, 0, 0, 0, true, true)
				w._on_interact()
				finish_sent = true
				stalled_cd = 5.0
				print("[AUTO] t=%.1f: финиш у магазина (s=%.1f, dist=%.1f)" % [game_t, s, dp])
				continue
			if finish_sent:
				_drive_inputs(0, 0, 0, 0, true, true)
				continue
			target_kmh = 0.0 if dp <= 6.0 else 12.0
			handbrake = dp <= 6.0
		if stop_for == "stalled_tow":
			if w._can_tow_car() and stalled_cd <= 0.0:
				_drive_inputs(0, 0, 0, 0, true, true)
				w._on_interact()
				stalled_cd = 1.5
				print("[AUTO] t=%.1f: цепляем трос (s=%.1f, dist=%.1f)" % [game_t, s, w.stalled.tow_hook_distance(van)])
				continue
			target_kmh = 0.0
			handbrake = true
		elif stop_for == "stalled_pull":
			pass  # едем вперёд — машина вытягивается следом

		# желаемая боковая позиция (не заезжаем на сугроб, пока дорога не расширилась)
		var w_dest := RouteProfile.road_half_width(w._s_dest, total_len)
		var cur_w: float = fr["width"]
		var max_lat := maxf(cur_w - 2.0, 0.8)
		var desired_lat := 1.1
		if s > w._s_stalled - 90.0 and s < w._s_stalled + 70.0:
			desired_lat = 1.8
		if s > w._s_crossing - 90.0 and s < w._s_crossing + 45.0:
			desired_lat = 0.9
		if s > w._s_dest - 140.0:
			var kk := smoothstep(w._s_dest - 120.0, w._s_dest - 42.0, s)
			desired_lat = lerpf(1.1, w_dest - 2.0, kk)
		desired_lat = minf(desired_lat, max_lat)
		var steer_cmd := clampf((lat - desired_lat) * 0.15 + right_comp * 2.5, -0.8, 0.8)

		var accel := 0.0
		var brake := 0.0
		if target_kmh <= 0.1:
			accel = 0.0
			brake = 0.0
			handbrake = true
		else:
			if spd < target_kmh - 1.5:
				accel = clampf((target_kmh - spd) * 0.085, 0.22, 0.85)
			elif spd > target_kmh + 3.5:
				brake = clampf((spd - target_kmh) * 0.045, 0.15, 0.55)
			else:
				accel = 0.14
		# авто-КПП для тестового автопилота: сцепление + передачи по скорости
		var want_gear: int = van.gear
		if want_gear <= 0:
			want_gear = 1
		elif want_gear == 1 and spd > 13.5:
			want_gear = 2
		elif want_gear == 2:
			if spd > 24.5:
				want_gear = 3
			elif spd < 8.0:
				want_gear = 1
		elif want_gear == 3:
			if spd > 38.0:
				want_gear = 4
			elif spd < 19.0:
				want_gear = 2
		elif want_gear == 4 and spd < 31.0:
			want_gear = 3
		if target_kmh <= 0.1:
			want_gear = 1
		var hold_clutch: bool = handbrake or target_kmh <= 0.1 or brake > 0.05
		if spd < 4.0 and accel < 0.25:
			hold_clutch = true
		if van.gear != want_gear:
			hold_clutch = true
		if van.engine_on and not van.is_starting() and van.gear != want_gear:
			_drive_inputs(accel, brake, maxf(steer_cmd, 0.0), maxf(-steer_cmd, 0.0), handbrake, true)
			await get_tree().process_frame
			van.shift_to(want_gear)
			continue
		_drive_inputs(accel, brake, maxf(steer_cmd, 0.0), maxf(-steer_cmd, 0.0), handbrake, hold_clutch)

		if game_t - last_log >= 25.0:
			last_log = game_t
			print("[AUTO] t=%.0f s=%.0f (%.0f%%) lat=%.2f v=%.1f target=%.0f stop=%s branch=%s talk=%s crossT=%s crossDone=%s" % [
				game_t, s, s / total_len * 100.0, lat, spd, target_kmh, stop_for, w.branch,
				str(w.stalled_talked), str(w.crossing.triggered), str(w.crossing.finished)])

	_release_all_drive()
	var real_elapsed := (Time.get_ticks_msec() - real_start) / 1000.0
	print("[AUTO] === ИТОГ === frames=%d game_time=%.1f s real=%.1f s finished=%s state=%s" % [frames, game_t, real_elapsed, str(w.run_finished_flag), state])
	print("[AUTO] results=", GameState.last_results)
	print("[AUTO] stops=%.1f crossing_wait=%.1f dialog=%.1f distance_km=%.2f odometer=%.1f" % [switches["stalled_stop"], switches["crossing_wait"], switches["dialog"], w.odometer_run / 1000.0, van.odometer])
	print("[AUTO] waves=", w.radio.get_wave_stats())
	print("[AUTO] crossing: triggered=%s finished=%s train_stopped=%s" % [str(w.crossing.triggered), str(w.crossing.finished), str(w.crossing._train_stopped)])
	print("[AUTO] stalled: talked=%s towed=%s man_mode=%s hazard_on=%s car_pos=%s" % [str(w.stalled_talked), str(w.stalled.tow_finished), w.stalled._man_mode, str(w.stalled._hazard_on), str(w.stalled._car.global_position.snapped(Vector3(0.1, 0.1, 0.1)))])
	print("[AUTO] intro=%s road=%s village=%s" % [str(w.intro_played), str(w.road_check_played), str(w.village_line_played)])
	if state != "results" or GameState.last_results.is_empty():
		print("[AUTO] FAIL: рейс не завершён или результаты не показаны")
		_exit_app(2)
		return
	await _frames(30)
	print("[AUTO] OK: экран результатов показан=", results_screen.visible, " сложность_проверки=пройдено")
	_exit_app(0)


func _shot(dir: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir + "/" + name + ".png")
	print("SHOT ", name, " ", img.get_size())
