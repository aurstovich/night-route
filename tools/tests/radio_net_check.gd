extends SceneTree
## Проверка интернет-радио без выхода в сеть (запуск: godot --headless --path . -s res://tools/tests/radio_net_check.gd):
##  1) локальный ogg-файл подаётся как «поток» через ffmpeg → PCM в очереди → ненулевые кадры;
##  2) переключение на другой поток убивает старый процесс ffmpeg, stop() останавливает всё;
##  3) отсутствующий ffmpeg даёт постоянную ошибку без падения;
##  4) RadioSystem: 7 волн (4 сюжетные + 3 интернет), названия, цикл переключения,
##     без питания интернет-поток не запускается.

func _initialize() -> void:
	_run.call_deferred()


func _pump_until_playing(s: InternetRadioStream, max_sec: float) -> float:
	var t := 0.0
	while t < max_sec:
		s.poll(0.02)
		if s.state == InternetRadioStream.State.PLAYING:
			return t
		if s.state == InternetRadioStream.State.ERROR and s._permanent:
			return t
		OS.delay_msec(15)
		t += 0.015
	return t


func _run() -> void:
	var ok := true
	var ff := InternetRadioStream.find_ffmpeg()
	print("[NET] ffmpeg='", ff, "'")
	if ff == "":
		print("[NET] FAIL: ffmpeg не найден")
		quit(1)
		return
	var local := ProjectSettings.globalize_path("res://assets/audio/music/radio_zarya.ogg")

	# 1) локальный ogg как поток
	var s := InternetRadioStream.new()
	s.start(local, ff)
	_pump_until_playing(s, 8.0)
	var playing := s.state == InternetRadioStream.State.PLAYING
	var frames := s.take_frames(4096)
	var peak := 0.0
	for v in frames:
		peak = maxf(peak, absf(v.x))
	var pid1 := s.pid()
	print("[NET] local: playing=%s buffered=%d frames=%d peak=%.3f pid=%d" % [str(playing), s.buffered_frames(), frames.size(), peak, pid1])
	ok = ok and playing and frames.size() == 4096 and peak > 0.001 and pid1 > 0

	# 2) перезапуск на другом потоке: старый процесс должен быть убит
	s.start(local, ff)
	_pump_until_playing(s, 8.0)
	var playing2 := s.state == InternetRadioStream.State.PLAYING
	var pid2 := s.pid()
	print("[NET] retune: playing=%s pid=%d old_alive=%s" % [str(playing2), pid2, str(OS.is_process_running(pid1))])
	ok = ok and playing2 and pid2 > 0 and pid2 != pid1 and not OS.is_process_running(pid1)
	s.stop()
	OS.delay_msec(150)
	var stopped := not s.is_active() and s.state == InternetRadioStream.State.IDLE and not OS.is_process_running(pid2)
	print("[NET] stop: active=%s state=%d old_alive=%s" % [str(s.is_active()), s.state, str(OS.is_process_running(pid2))])
	ok = ok and stopped

	# 3) отсутствующий ffmpeg — постоянная ошибка без падений
	var s2 := InternetRadioStream.new()
	s2.start(local, "Z:/definitely_no_ffmpeg/ffmpeg.exe")
	s2.poll(0.016)
	var missing_ok := s2.state == InternetRadioStream.State.ERROR and s2.error_text == "не найден ffmpeg" and s2._permanent
	print("[NET] missing_ffmpeg: state=%d err='%s' permanent=%s" % [s2.state, s2.error_text, str(s2._permanent)])
	ok = ok and missing_ok
	s2.stop()

	# 4) RadioSystem: 7 волн, названия, интернет-волны не стартуют без питания
	var radio := RadioSystem.new()
	root.add_child(radio)
	await process_frame
	var waves_ok := radio.total_waves() == RadioSystem.BASE_WAVE_COUNT + RadioSystem.INTERNET_STATIONS.size() and radio.total_waves() == 7
	var labels_ok := true
	for i in radio.total_waves():
		if radio.wave_label(i) == "":
			labels_ok = false
	radio.start_run()
	radio.set_wave(4)
	await process_frame
	await process_frame
	var st := radio.get_net_state()
	var not_started := int(st["station"]) == 0 and not bool(st["active"]) and int(st["state"]) == InternetRadioStream.State.IDLE
	print("[NET] radio: waves=%d label4='%s' station=%d active=%s" % [radio.total_waves(), radio.wave_label(4), int(st["station"]), str(st["active"])])
	ok = ok and waves_ok and labels_ok and not_started

	# цикл по всем волнам возвращается к служебной через 7 шагов
	radio.set_wave(2)
	var seen := {}
	for _i in radio.total_waves():
		radio.cycle_wave()
		seen[radio.wave] = true
	var cycle_ok := seen.size() == radio.total_waves() and radio.wave == 2
	print("[NET] cycle: unique=%d back_to=%d" % [seen.size(), radio.wave])
	ok = ok and cycle_ok

	# 5) интернет-радио выключено (страховка): волны-станции пропускаются,
	#    set_wave на них игнорируется, а текущая интернет-волна сменяется служебной
	radio.set_internet_enabled(false)
	radio.set_wave(1)
	radio.cycle_wave()          # 1 → 2 (без 4..6)
	var off_ok := radio.wave == 2
	radio.set_wave(4)           # игнорируется
	off_ok = off_ok and radio.wave == 2
	radio.set_wave(3)
	radio.cycle_wave()          # 3 → 0 (через служебную, без станций)
	off_ok = off_ok and radio.wave == 0
	radio.set_internet_enabled(true)
	radio.set_wave(3)
	radio.cycle_wave()          # 3 → 4 (интернет-волна снова доступна)
	off_ok = off_ok and radio.wave == 4
	radio.set_internet_enabled(false)   # текущая станция → служебная
	off_ok = off_ok and radio.wave == RadioSystem.START_WAVE
	print("[NET] internet_off: wave=%d enabled=%s ok=%s" % [radio.wave, str(radio.internet_enabled), str(off_ok)])
	ok = ok and off_ok
	radio.quiet()
	root.remove_child(radio)
	radio.free()

	print("[NET] RESULT ok=", ok)
	quit(0 if ok else 1)
