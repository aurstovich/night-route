class_name RadioSystem
extends Node
## Автомагнитола «Ночного рейса» в духе России 2000-х: семь положений переключателя.
##   0 — FM 88.4 «Заря»     : поп-музыка 2000-х, ведущая Алина, джинглы, реклама магазина «Продукты»
##   1 — FM 103.7 «Дорога»  : дорожная волна, шансон, ведущий, шиномонтаж «Колесо», сводка с переезда
##   2 — служебная волна    : диспетчер (приоритетные вызовы перебивают эфир)
##   3 — 96.6 «Пустая частота»: шум, гудение несущей, обрывки чисел
##   4 — интернет «Дорожное радио» : реальный поток через ffmpeg (AudioStreamGenerator)
##   5 — интернет «Ретро FM»       : реальный поток
##   6 — интернет «Радио Шансон»   : реальный поток
## Эфиры 0–3 — готовые зацикленные записи; диспетчер и незнакомец идут через очередь реплик.
## Интернет-станции добавляются к сюжетным волнам и не заменяют их: при отсутствии сети
## или ffmpeg вместо эфира слышен шум настройки/помехи.

signal subtitle_requested(speaker: String, text: String, duration: float)
signal toast_requested(text: String)

const WAVE_LABELS: Array[String] = [
	"FM 88.4  «ЗАРЯ»",
	"FM 103.7  «ДОРОГА»",
	"СЛУЖЕБНАЯ ВОЛНА",
	"96.6  ПУСТАЯ ЧАСТОТА",
]
const BASE_WAVE_COUNT := 4
const INTERNET_STATIONS: Array[Dictionary] = [
	{
		"key": "net_dorozhnoe",
		"label": "ИНТЕРНЕТ · «ДОРОЖНОЕ РАДИО»",
		"short": "«Дорожное радио»",
		"url": "http://dorognoe.hostingradio.ru:8000/dorognoe",
	},
	{
		"key": "net_retro",
		"label": "ИНТЕРНЕТ · «РЕТРО FM»",
		"short": "«Ретро FM»",
		"url": "http://retroserver.streamr.ru:8043/retro256.mp3",
	},
	{
		"key": "net_shanson",
		"label": "ИНТЕРНЕТ · «РАДИО ШАНСОН»",
		"short": "«Радио Шансон»",
		"url": "http://chanson.hostingradio.ru:8041/chanson256.mp3",
	},
]
const WAVE_KEYS: Array[String] = ["zarya", "doroga", "sluzhba", "shum", "net_dorozhnoe", "net_retro", "net_shanson"]
const DISPATCH_SPEAKER := "РАЦИЯ · ДИСПЕТЧЕР"
const START_WAVE := 2
const BROADCAST_VOLUME_DB := -5.0
const EMPTY_VOLUME_DB := -4.0
const NET_VOLUME_DB := -4.0
const NET_STATIC_TUNE_DB := -16.0   # шум настройки/ожидания эфира на интернет-волне

var wave := START_WAVE
var powered := false
var interference_target := 0.0
var internet_enabled := true   # можно отключить в настройках (тогда остаются 4 сюжетные волны)

var _interference := 0.0
var _duck := 0.0
var _duck_target := 0.0
var _queue: Array[Dictionary] = []
var _worker_active := false
var _run_active := false
var _wave_seconds := {}

var _zarya_player: AudioStreamPlayer
var _doroga_player: AudioStreamPlayer
var _empty_player: AudioStreamPlayer
var _static_player: AudioStreamPlayer
var _voice_player: AudioStreamPlayer
var _beep_player: AudioStreamPlayer
var _tune_player: AudioStreamPlayer
var _beep_stream: AudioStream

# --- интернет-радио
var _net_player: AudioStreamPlayer
var _net_playback: AudioStreamGeneratorPlayback
var _net_stream: InternetRadioStream
var _net_station := -1      # индекс последней выбранной интернет-станции (-1 — не выбирали)
var _net_current := -1      # станция, реально загруженная в поток
var _net_error_notified := false
var _ffmpeg_path := ""


func _ready() -> void:
	name = "RadioSystem"
	_wave_seconds = {}
	for k in WAVE_KEYS:
		_wave_seconds[k] = 0.0
	_zarya_player = _make("ZaryaBroadcast", "Music", AudioLib.music("radio_zarya.ogg", true))
	_doroga_player = _make("DorogaBroadcast", "Music", AudioLib.music("radio_doroga.ogg", true))
	_empty_player = _make("EmptyFrequency", "SFX", AudioLib.music("radio_empty.ogg", true))
	_static_player = _make("StaticPlayer", "SFX", AudioLib.sfx("radio_static_loop.wav", true))
	_voice_player = _make("VoicePlayer", "SFX", null)
	_beep_player = _make("BeepPlayer", "SFX", null)
	_tune_player = _make("TunePlayer", "SFX", null)
	_beep_stream = AudioLib.sfx("roger_beep.wav")
	_beep_player.stream = _beep_stream
	_tune_player.stream = AudioLib.sfx("radio_tune.wav")
	for p in [_zarya_player, _doroga_player, _empty_player, _static_player]:
		if p != null:
			p.volume_db = -60.0
	# потоковый плеер интернет-радио (звук приходит из AudioStreamGenerator)
	_net_player = _make("InternetRadio", "Music", null)
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = float(InternetRadioStream.SAMPLE_RATE)
	gen.buffer_length = 0.36
	_net_player.stream = gen
	_net_player.volume_db = -60.0
	_net_stream = InternetRadioStream.new()
	_ffmpeg_path = InternetRadioStream.find_ffmpeg()


func _exit_tree() -> void:
	if _net_stream != null:
		_net_stream.stop()
	if _net_player != null:
		_net_player.stop()


func _make(node_name: String, bus: String, stream: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = node_name
	p.bus = bus
	p.stream = stream
	add_child(p)
	p.add_to_group("pausable_audio")
	return p


# ================================================================ УПРАВЛЕНИЕ
func start_run() -> void:
	wave = START_WAVE
	powered = false
	_run_active = true
	_queue.clear()
	_duck = 0.0
	_duck_target = 0.0
	_interference = 0.0
	interference_target = 0.0
	for k in WAVE_KEYS:
		_wave_seconds[k] = 0.0
	_net_station = -1
	_net_current = -1
	_net_error_notified = false
	_net_playback = null
	if _net_stream != null:
		_net_stream.stop()
	if _net_player != null:
		_net_player.stop()
		_net_player.volume_db = -60.0
	if _voice_player != null:
		_voice_player.stop()
	for p in [_zarya_player, _doroga_player, _empty_player, _static_player]:
		if p != null:
			p.stop()
			p.volume_db = -60.0


func quiet() -> void:
	powered = false
	_run_active = false
	interference_target = 0.0
	_net_station = -1
	_net_current = -1
	_net_error_notified = false
	_net_playback = null
	if _net_stream != null:
		_net_stream.stop()
	if _net_player != null:
		_net_player.stop()
		_net_player.volume_db = -60.0
	for p in [_zarya_player, _doroga_player, _empty_player, _static_player]:
		if p != null:
			p.stop()
			p.volume_db = -60.0


func set_powered(on: bool) -> void:
	powered = on


func set_interference(value: float) -> void:
	interference_target = clampf(value, 0.0, 1.0)


func set_internet_enabled(on: bool) -> void:
	## Страховка: при отключённом интернет-радио волны-станции пропадают из тюнера,
	## ffmpeg не запускается, а текущая интернет-волна сменяется служебной.
	if internet_enabled == on:
		return
	internet_enabled = on
	if not on:
		if _net_stream != null:
			_net_stream.stop()
		_net_current = -1
		_net_station = -1
		_net_playback = null
		_net_error_notified = false
		if _net_player != null:
			_net_player.stop()
			_net_player.volume_db = -60.0
		if wave >= BASE_WAVE_COUNT and is_inside_tree():
			set_wave(START_WAVE)


func total_waves() -> int:
	return WAVE_KEYS.size()


func is_internet_wave(w: int) -> bool:
	return w >= BASE_WAVE_COUNT


func wave_label(w: int) -> String:
	if w >= 0 and w < BASE_WAVE_COUNT:
		return WAVE_LABELS[w]
	var idx := w - BASE_WAVE_COUNT
	if idx >= 0 and idx < INTERNET_STATIONS.size():
		return str(INTERNET_STATIONS[idx]["label"])
	return ""


func cycle_wave() -> void:
	## Порядок переключения: служебная → пустая частота → «Заря» → «Дорога» →
	## «Дорожное радио» → «Ретро FM» → «Радио Шансон» → служебная…
	## Если интернет-радио выключено в настройках, крутятся только 4 сюжетные волны.
	var count := WAVE_KEYS.size() if internet_enabled else BASE_WAVE_COUNT
	set_wave((wave + 1) % count)


func set_wave(w: int) -> void:
	if not internet_enabled and w >= BASE_WAVE_COUNT:
		return
	var nw := clampi(w, 0, WAVE_KEYS.size() - 1)
	if nw == wave:
		return
	wave = nw
	if wave >= BASE_WAVE_COUNT:
		_net_station = wave - BASE_WAVE_COUNT
		_net_error_notified = false
	if _tune_player != null and _tune_player.stream != null:
		_tune_player.play()
	toast_requested.emit(wave_label(wave))


func get_wave_stats() -> Dictionary:
	return _wave_seconds.duplicate()


func get_net_state() -> Dictionary:
	## Для отладки/тестов: состояние интернет-потока.
	var st := _net_stream.state if _net_stream != null else InternetRadioStream.State.IDLE
	return {
		"station": _net_station,
		"current": _net_current,
		"active": _net_stream.is_active() if _net_stream != null else false,
		"state": st,
		"buffered": _net_stream.buffered_frames() if _net_stream != null else 0,
		"error": _net_stream.error_text if _net_stream != null else "",
		"ffmpeg": _ffmpeg_path,
		"enabled": internet_enabled,
		"playing": _net_player.playing if _net_player != null else false,
		"generator": _net_playback != null,
	}


func favorite_wave_key() -> String:
	var best := "zarya"
	var best_v := -1.0
	for k in WAVE_KEYS:
		var v: float = _wave_seconds.get(k, 0.0)
		if v > best_v:
			best_v = v
			best = k
	return best


# ================================================================ ОЧЕРЕДЬ РЕПЛИК
func request_dispatch(key: String, text: String) -> void:
	_queue.append({"type": "dispatch", "key": key, "text": text, "gap": 0.0})
	_process_queue()


func request_voice(key: String, speaker: String, text: String, gap_before: float = 0.45) -> void:
	_queue.append({"type": "voice", "key": key, "speaker": speaker, "text": text, "gap": gap_before})
	_process_queue()


func wait_voices_done() -> void:
	await get_tree().process_frame
	while (_worker_active or not _queue.is_empty()) and is_inside_tree():
		await get_tree().process_frame
	if is_inside_tree():
		await get_tree().create_timer(0.15, false).timeout


func _process_queue() -> void:
	if _worker_active:
		return
	_worker_active = true
	while not _queue.is_empty() and is_inside_tree():
		var job: Dictionary = _queue.pop_front()
		await _execute_job(job)
	_worker_active = false


func _execute_job(job: Dictionary) -> void:
	var kind: String = job["type"]
	var gap: float = float(job.get("gap", 0.0))
	if gap > 0.0 and is_inside_tree():
		await get_tree().create_timer(gap, false).timeout
	if not is_inside_tree():
		return
	match kind:
		"dispatch":
			var stream := AudioLib.voice(str(job["key"]) + ".wav")
			var text: String = job["text"]
			var fallback := maxf(2.8, text.length() * 0.062)
			var dur: float = stream.get_length() if stream != null else fallback
			_duck_target = 1.0
			if stream != null and _voice_player != null:
				_voice_player.stream = stream
				_voice_player.play()
			subtitle_requested.emit(DISPATCH_SPEAKER, text, maxf(dur + 0.9, text.length() * 0.072 + 0.9))
			await get_tree().create_timer(dur + 0.08, false).timeout
			if not is_inside_tree():
				return
			if _beep_player != null and _beep_stream != null:
				_beep_player.play()
			await get_tree().create_timer(0.3, false).timeout
			_duck_target = 0.0
		"voice":
			var stream := AudioLib.voice(str(job["key"]) + ".wav")
			var text: String = job["text"]
			var fallback := maxf(2.4, text.length() * 0.068)
			var dur: float = stream.get_length() if stream != null else fallback
			_duck_target = 1.0
			if stream != null and _voice_player != null:
				_voice_player.stream = stream
				_voice_player.play()
			subtitle_requested.emit(str(job["speaker"]), text, maxf(maxf(dur + 0.75, 2.6), text.length() * 0.075 + 0.8))
			await get_tree().create_timer(dur + 0.08, false).timeout
			if not is_inside_tree():
				return
			_duck_target = 0.0


# ================================================================ ИНТЕРНЕТ-РАДИО
func _update_internet(delta: float) -> void:
	if _net_stream == null or _net_player == null:
		return
	var want := powered and _run_active and internet_enabled and _net_station >= 0
	if want and (not _net_stream.is_active() or _net_current != _net_station):
		_net_current = _net_station
		_net_error_notified = false
		_net_playback = null
		_net_player.stop()
		_net_player.volume_db = -60.0
		_net_stream.start(str(INTERNET_STATIONS[_net_station]["url"]), _ffmpeg_path)
	elif not want and _net_stream.is_active():
		_net_stream.stop()
		_net_current = -1
		_net_playback = null
		if _net_player.playing:
			_net_player.stop()
		_net_player.volume_db = -60.0
	var st := _net_stream.state
	if _net_stream.is_active():
		_net_stream.poll(delta)
		st = _net_stream.state

	if want and st == InternetRadioStream.State.ERROR and not _net_error_notified:
		_net_error_notified = true
		if _net_stream.error_text == "не найден ffmpeg":
			toast_requested.emit("ИНТЕРНЕТ-РАДИО: НУЖЕН FFMPEG")
		else:
			toast_requested.emit("НЕТ СЕТИ · " + str(INTERNET_STATIONS[_net_station]["short"]))
	elif st == InternetRadioStream.State.PLAYING:
		_net_error_notified = false

	# подача кадров в AudioStreamGenerator
	if want and st == InternetRadioStream.State.PLAYING:
		if not _net_player.playing:
			_net_player.play()
			_net_playback = _net_player.get_stream_playback() as AudioStreamGeneratorPlayback
		if _net_playback != null:
			var avail := _net_playback.get_frames_available()
			if avail > 0:
				var frames := _net_stream.take_frames(avail)
				var got := frames.size()
				if got < avail:
					var pad := PackedVector2Array()
					pad.resize(avail - got)
					frames.append_array(pad)
				_net_playback.push_buffer(frames)
	else:
		if _net_player.playing:
			_net_player.stop()
		_net_playback = null

	# громкость: эфир играет в фоне, слышен только выбранный (как у «Зари»/«Дороги»)
	var target := -60.0
	if want and _net_station >= 0 and wave == BASE_WAVE_COUNT + _net_station and st == InternetRadioStream.State.PLAYING:
		target = NET_VOLUME_DB - _duck * 16.0 - _interference * 34.0
	_net_player.volume_db = lerpf(_net_player.volume_db, target, 1.0 - exp(-3.2 * delta))
	if _net_player.playing:
		var t := Time.get_ticks_msec() * 0.001
		_net_player.pitch_scale = 1.0 + sin(t * 9.3 + 4.1) * 0.028 * _interference


# ================================================================ ЭФИР
func _process(delta: float) -> void:
	_interference = move_toward(_interference, interference_target, delta * 1.5)
	_duck = move_toward(_duck, _duck_target, delta * (7.0 if _duck_target > _duck else 3.0))
	if _run_active and powered:
		_wave_seconds[WAVE_KEYS[wave]] += delta

	_update_internet(delta)

	var t := Time.get_ticks_msec() * 0.001
	# Два музыкальных эфира: играют «в фоне», слышен только выбранный.
	var items := [[_zarya_player, 0], [_doroga_player, 1]]
	for item in items:
		var p: AudioStreamPlayer = item[0]
		var idx: int = item[1]
		if p == null or p.stream == null:
			continue
		var target := -60.0
		if powered and wave == idx:
			target = BROADCAST_VOLUME_DB - _duck * 16.0 - _interference * 34.0
		p.volume_db = lerpf(p.volume_db, target, 1.0 - exp(-3.2 * delta))
		p.pitch_scale = 1.0 + sin(t * 9.3 + float(idx) * 1.7) * 0.028 * _interference
		if powered:
			if not p.playing:
				p.play()
		elif p.playing and p.volume_db < -52.0:
			p.stop()

	# 96.6 — пустая частота (шум, несущая, обрывки чисел)
	if _empty_player != null and _empty_player.stream != null:
		var etarget := -60.0
		if powered and wave == 3:
			etarget = EMPTY_VOLUME_DB - _duck * 22.0 - _interference * 20.0
		_empty_player.volume_db = lerpf(_empty_player.volume_db, etarget, 1.0 - exp(-3.0 * delta))
		if powered:
			if not _empty_player.playing:
				_empty_player.play()
		elif _empty_player.playing and _empty_player.volume_db < -52.0:
			_empty_player.stop()

	# Шум помех: фон на служебной волне, шум настройки интернет-волн и «глушение» эфира на переезде
	if _static_player != null and _static_player.stream != null:
		var static_target := -60.0
		if powered and wave == 2:
			static_target = -27.0
		elif powered and _run_active and wave >= BASE_WAVE_COUNT:
			var net_st := _net_stream.state if _net_stream != null else InternetRadioStream.State.IDLE
			if net_st != InternetRadioStream.State.PLAYING:
				static_target = NET_STATIC_TUNE_DB
		static_target = maxf(static_target, lerpf(-60.0, -12.0, _interference))
		_static_player.volume_db = lerpf(_static_player.volume_db, static_target, 1.0 - exp(-4.5 * delta))
		if static_target > -52.0 and not _static_player.playing:
			_static_player.play()
		elif _static_player.playing and static_target <= -52.0 and _static_player.volume_db < -50.0:
			_static_player.stop()
