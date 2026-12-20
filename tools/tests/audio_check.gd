extends SceneTree
## Проверка загрузки всех аудиоресурсов (запуск: godot --headless --path . -s res://tools/tests/audio_check.gd)

func _initialize() -> void:
	var has_error := false
	var dirs := {
		"res://assets/audio/sfx": ["engine_loop.wav", "engine_start.wav", "engine_stop.wav", "tire_snow_loop.wav", "wind_loop.wav", "radio_static_loop.wav", "radio_tune.wav", "roger_beep.wav", "hazard_tick.wav", "train_clatter_loop.wav", "train_horn.wav", "lamp_buzz_loop.wav", "ui_click.wav", "wiper_sweep.wav", "cabin_rattle_loop.wav", "engine_crank.wav", "key_jingle.wav", "footstep_snow_1.wav", "footstep_snow_2.wav", "footstep_snow_3.wav", "door_open.wav", "door_close.wav"],
		"res://assets/audio/music": ["radio_zarya.ogg", "radio_doroga.ogg", "radio_empty.ogg", "music_ending.ogg"],
		"res://assets/audio/voice": ["disp_intro.wav", "disp_road.wav", "disp_passed.wav", "disp_village.wav", "disp_final.wav", "stranger_1.wav", "stranger_2.wav", "stranger_3.wav", "stranger_4.wav", "stranger_5.wav"],
	}
	for dir_path in dirs.keys():
		for file_name in dirs[dir_path]:
			var path: String = dir_path + "/" + file_name
			var ok := ResourceLoader.exists(path)
			var stream: AudioStream = load(path) if ok else null
			var length := stream.get_length() if stream != null else -1.0
			if stream == null or length <= 0.0:
				has_error = true
				print("FAIL ", path)
			else:
				print("OK   ", file_name, " ", "%.2f" % length, "s")
	print("AUDIO_CHECK ", "FAIL" if has_error else "PASS")
	quit(1 if has_error else 0)
