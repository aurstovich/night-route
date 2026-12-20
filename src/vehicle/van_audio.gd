class_name VanAudio
extends Node
## Звук фургона: лупы двигателя (основной тон + низкий «саб»), шины, скрип салона,
## стартер, дворники, ключи и двери. Создаёт плееры как свои дочерние узлы,
## проигрывает короткие события (ключ, стартер, дверь, дворники) и обновляет лупы
## по снимку состояния силовой установки, который Van передаёт раз в кадр.

var engine_loop: AudioStreamPlayer
var engine_sub: AudioStreamPlayer
var engine_start_sfx: AudioStreamPlayer
var engine_stop_sfx: AudioStreamPlayer
var tire_loop: AudioStreamPlayer
var cabin_loop: AudioStreamPlayer
var wiper_player: AudioStreamPlayer
var crank_player: AudioStreamPlayer
var key_player: AudioStreamPlayer
var door_open_sfx: AudioStreamPlayer
var door_close_sfx: AudioStreamPlayer
var _speed_smooth := 0.0


func setup() -> void:
	## Создать плееры (один раз при сборке фургона).
	engine_loop = _make_player(AudioLib.sfx("engine_loop.wav", true), "engine_loop")
	engine_sub = _make_player(AudioLib.sfx("engine_loop.wav", true), "engine_sub")
	engine_start_sfx = _make_player(AudioLib.sfx("engine_start.wav"), "engine_start")
	engine_stop_sfx = _make_player(AudioLib.sfx("engine_stop.wav"), "engine_stop")
	tire_loop = _make_player(AudioLib.sfx("tire_snow_loop.wav", true), "tire_snow")
	cabin_loop = _make_player(AudioLib.sfx("cabin_rattle_loop.wav", true), "cabin_rattle")
	wiper_player = _make_player(AudioLib.sfx("wiper_sweep.wav"), "wiper")
	crank_player = _make_player(AudioLib.sfx("engine_crank.wav", true), "engine_crank")
	key_player = _make_player(AudioLib.sfx("key_jingle.wav"), "key_jingle")
	door_open_sfx = _make_player(AudioLib.sfx("door_open.wav"), "door_open")
	door_close_sfx = _make_player(AudioLib.sfx("door_close.wav"), "door_close")
	for p in [engine_loop, engine_sub, tire_loop, cabin_loop]:
		if p != null and p.stream != null:
			p.volume_db = -60.0


func _make_player(stream: AudioStream, node_name: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = node_name
	p.bus = "SFX"
	p.stream = stream
	p.volume_db = 0.0
	add_child(p)
	p.add_to_group("pausable_audio")
	return p


# ================================================================ КОРОТКИЕ ЗВУКИ
func play_crank() -> void:
	if crank_player != null and crank_player.stream != null:
		crank_player.play()


func stop_crank() -> void:
	if crank_player != null:
		crank_player.stop()


func play_engine_stop() -> void:
	if engine_stop_sfx != null and engine_stop_sfx.stream != null:
		engine_stop_sfx.play()


func play_key(pitch: float) -> void:
	if key_player != null and key_player.stream != null:
		key_player.pitch_scale = pitch
		key_player.play()


func play_door(open: bool) -> void:
	var p := door_open_sfx if open else door_close_sfx
	if p != null and p.stream != null:
		p.play()


func play_wiper() -> void:
	if wiper_player != null and wiper_player.stream != null:
		wiper_player.play()


func stop_wiper() -> void:
	if wiper_player != null:
		wiper_player.stop()


func stop_all_for_cold_start() -> void:
	## Сброс в «холодную машину»: тишина во всех контурах, включая стартер и дворники.
	for p in [engine_loop, engine_sub, tire_loop, cabin_loop, wiper_player, crank_player]:
		if p != null:
			p.stop()


func stop_running_loops() -> void:
	## Заглушить двигатель: останавливает рабочие лупы (стартер и звук остановки — отдельно).
	for p in [engine_loop, engine_sub, tire_loop, cabin_loop, wiper_player]:
		if p != null:
			p.stop()


func on_stall() -> void:
	## Двигатель заглох: рабочие лупы смолкают, играет звук остановки.
	for p in [engine_loop, engine_sub, tire_loop, cabin_loop]:
		if p != null:
			p.stop()
	play_engine_stop()


# ================================================================ ЛУПЫ
func update(delta: float, t: float, engine_on: bool, starting: bool, rpm: float, throttle_input: float,
		cold: bool, forward_speed: float, steer_input: float) -> void:
	## Обновление лупов по состоянию двигателя и движения (раз в кадр).
	## t — накопленное время кабины (для дрожания тона на холодную).
	_speed_smooth = lerpf(_speed_smooth, absf(forward_speed), 1.0 - exp(-4.0 * delta))
	if crank_player != null and crank_player.stream != null:
		if starting:
			if not crank_player.playing:
				crank_player.play()
		elif crank_player.playing:
			crank_player.stop()
	if engine_loop != null and engine_loop.stream != null:
		if engine_on:
			if not engine_loop.playing:
				engine_loop.play()
			if engine_sub != null and engine_sub.stream != null and not engine_sub.playing:
				engine_sub.play()
			var rn := clampf(rpm / VanPowertrain.REDLINE_RPM, 0.0, 1.0)
			var pitch := 0.62 + rn * 1.05 + throttle_input * 0.05
			if cold and rpm < 1400.0:
				pitch += sin(t * 17.0) * 0.012
			engine_loop.pitch_scale = clampf(pitch, 0.55, 1.85)
			var vol := lerpf(-16.0, -5.5, clampf(rn * 0.7 + throttle_input * 0.4, 0.0, 1.0))
			if cold:
				vol -= 1.5
			engine_loop.volume_db = lerpf(engine_loop.volume_db, vol, 1.0 - exp(-8.0 * delta))
			if engine_sub != null and engine_sub.stream != null:
				engine_sub.pitch_scale = engine_loop.pitch_scale * 0.5
				engine_sub.volume_db = lerpf(engine_sub.volume_db, vol - 7.0, 1.0 - exp(-8.0 * delta))
		else:
			engine_loop.volume_db = lerpf(engine_loop.volume_db, -50.0, 1.0 - exp(-10.0 * delta))
			if engine_loop.volume_db < -45.0 and engine_loop.playing:
				engine_loop.stop()
			if engine_sub != null:
				engine_sub.volume_db = lerpf(engine_sub.volume_db, -50.0, 1.0 - exp(-10.0 * delta))
				if engine_sub.volume_db < -45.0 and engine_sub.playing:
					engine_sub.stop()
	if tire_loop != null and tire_loop.stream != null:
		if engine_on and _speed_smooth > 1.0:
			if not tire_loop.playing:
				tire_loop.play()
			var k := clampf(_speed_smooth / 16.0, 0.0, 1.0)
			tire_loop.volume_db = lerpf(tire_loop.volume_db, lerpf(-26.0, -11.0, k), 1.0 - exp(-6.0 * delta))
			tire_loop.pitch_scale = 0.85 + 0.3 * k
		elif tire_loop.playing:
			tire_loop.volume_db = lerpf(tire_loop.volume_db, -50.0, 1.0 - exp(-8.0 * delta))
			if tire_loop.volume_db < -45.0:
				tire_loop.stop()
	# Тихий скрип пластика салона на ходу
	if cabin_loop != null and cabin_loop.stream != null:
		if engine_on and _speed_smooth > 1.5:
			if not cabin_loop.playing:
				cabin_loop.play()
			var ck := clampf(_speed_smooth / 14.0, 0.0, 1.0)
			var cvol := lerpf(-31.0, -19.0, ck) + absf(steer_input) * 1.5
			cabin_loop.volume_db = lerpf(cabin_loop.volume_db, cvol, 1.0 - exp(-5.0 * delta))
			cabin_loop.pitch_scale = 0.88 + 0.28 * ck
		elif cabin_loop.playing:
			cabin_loop.volume_db = lerpf(cabin_loop.volume_db, -52.0, 1.0 - exp(-8.0 * delta))
			if cabin_loop.volume_db < -46.0:
				cabin_loop.stop()
