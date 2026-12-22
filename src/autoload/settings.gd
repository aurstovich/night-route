extends Node
## Глобальные настройки игры: звук, управление, качество PS1-картинки.
## Сохраняются в user://settings.cfg и применяются сразу при изменении.

signal changed

const CONFIG_PATH := "user://settings.cfg"
const SETTINGS_VERSION := 2
const DEFAULT_QUALITY := 2  # по умолчанию — максимальное разрешение 960×540
const RES_OPTIONS: Array[Vector2i] = [Vector2i(480, 270), Vector2i(640, 360), Vector2i(960, 540)]
const RES_LABELS: Array[String] = ["480×270 · PS1", "640×360 · чётче", "960×540 · максимум"]
const WINDOWED_SIZE := Vector2i(1600, 900)

var master_volume: float = 0.85
var music_volume: float = 0.70
var sfx_volume: float = 0.85
var mouse_sensitivity: float = 1.0
var ps1_quality: int = DEFAULT_QUALITY
var volumetric_fog: bool = true
var fullscreen: bool = false
var internet_radio: bool = true   # интернет-волны (потоки сторонних станций через ffmpeg)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_buses()
	_register_input()
	_load()
	_apply_audio()
	if fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func get_virtual_size() -> Vector2i:
	return RES_OPTIONS[clampi(ps1_quality, 0, RES_OPTIONS.size() - 1)]


func set_value(key: String, value: Variant) -> void:
	match key:
		"master_volume":
			master_volume = clampf(float(value), 0.0, 1.0)
		"music_volume":
			music_volume = clampf(float(value), 0.0, 1.0)
		"sfx_volume":
			sfx_volume = clampf(float(value), 0.0, 1.0)
		"mouse_sensitivity":
			mouse_sensitivity = clampf(float(value), 0.3, 2.5)
		"ps1_quality":
			ps1_quality = clampi(int(value), 0, RES_OPTIONS.size() - 1)
		"volumetric_fog":
			volumetric_fog = bool(value)
		"fullscreen":
			fullscreen = bool(value)
		"internet_radio":
			internet_radio = bool(value)
		_:
			return
	_apply_one(key)
	_save()
	changed.emit()


func _apply_one(key: String) -> void:
	match key:
		"master_volume", "music_volume", "sfx_volume":
			_apply_audio()
		"fullscreen":
			_apply_fullscreen()


func _apply_audio() -> void:
	AudioServer.set_bus_volume_db(0, _to_db(master_volume))
	var music_idx := AudioServer.get_bus_index("Music")
	if music_idx >= 0:
		AudioServer.set_bus_volume_db(music_idx, _to_db(music_volume))
	var sfx_idx := AudioServer.get_bus_index("SFX")
	if sfx_idx >= 0:
		AudioServer.set_bus_volume_db(sfx_idx, _to_db(sfx_volume))


func _apply_fullscreen() -> void:
	if fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(WINDOWED_SIZE)
		var screen := DisplayServer.screen_get_size()
		DisplayServer.window_set_position(Vector2i(
			maxi(0, (screen.x - WINDOWED_SIZE.x) / 2),
			maxi(0, (screen.y - WINDOWED_SIZE.y) / 2)
		))


func _to_db(v: float) -> float:
	if v <= 0.001:
		return -80.0
	return linear_to_db(clampf(v, 0.001, 1.0))


func _ensure_buses() -> void:
	for bus_name in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx := AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


func _register_input() -> void:
	_add_action("accel", [KEY_W, KEY_UP])
	_add_action("brake", [KEY_S, KEY_DOWN])
	_add_action("steer_left", [KEY_A, KEY_LEFT])
	_add_action("steer_right", [KEY_D, KEY_RIGHT])
	_add_action("handbrake", [KEY_SPACE])
	_add_action("clutch", [KEY_SHIFT])
	_add_action("crouch", [KEY_CTRL])
	_add_action("jump", [KEY_SPACE])
	_add_action("gear_1", [KEY_1])
	_add_action("gear_2", [KEY_2])
	_add_action("gear_3", [KEY_3])
	_add_action("gear_4", [KEY_4])
	_add_action("gear_reverse", [KEY_Z])
	_add_action("gear_neutral", [KEY_N])
	_add_action("interact", [KEY_E])
	_add_action("exit_vehicle", [KEY_C])
	_add_action("lights", [KEY_F])
	_add_action("radio", [KEY_Q])
	_add_action("wipers", [KEY_R])
	_add_action("transfer_mode", [KEY_T])
	_add_action("choke", [KEY_X])
	_add_action("reset_vehicle", [KEY_BACKSPACE])
	_add_action("pause", [KEY_ESCAPE])


func _add_action(action_name: StringName, physical_keys: Array) -> void:
	if InputMap.has_action(action_name):
		InputMap.erase_action(action_name)
	InputMap.add_action(action_name, 0.2)
	for key in physical_keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		InputMap.action_add_event(action_name, ev)


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return
	var ver := int(cfg.get_value("meta", "version", 1))
	master_volume = clampf(float(cfg.get_value("audio", "master_volume", master_volume)), 0.0, 1.0)
	music_volume = clampf(float(cfg.get_value("audio", "music_volume", music_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", sfx_volume)), 0.0, 1.0)
	mouse_sensitivity = clampf(float(cfg.get_value("controls", "mouse_sensitivity", mouse_sensitivity)), 0.3, 2.5)
	volumetric_fog = bool(cfg.get_value("video", "volumetric_fog", volumetric_fog))
	fullscreen = bool(cfg.get_value("video", "fullscreen", fullscreen))
	internet_radio = bool(cfg.get_value("audio", "internet_radio", internet_radio))
	if ver >= SETTINGS_VERSION:
		ps1_quality = clampi(int(cfg.get_value("video", "ps1_quality", ps1_quality)), 0, RES_OPTIONS.size() - 1)
	else:
		# старые настройки: один раз переводим качество картинки на максимум по умолчанию
		ps1_quality = DEFAULT_QUALITY
		_save()


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", SETTINGS_VERSION)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("video", "ps1_quality", ps1_quality)
	cfg.set_value("video", "volumetric_fog", volumetric_fog)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("audio", "internet_radio", internet_radio)
	cfg.save(CONFIG_PATH)
