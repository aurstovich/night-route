class_name InternetRadioStream
extends RefCounted
## Потоковое интернет-радио: ffmpeg декодирует сетевой поток в PCM (f32le, 44.1 кГц,
## стерео) и пишет в пайп; GDScript читает пайп, копит кадры в очереди и отдаёт их
## для AudioStreamGenerator. При обрыве/таймауте процесс перезапускается с паузой.
## Если ffmpeg не найден — состояние ERROR без повторных попыток (radio покажет шум).

enum State { IDLE, CONNECTING, PLAYING, ERROR }

const SAMPLE_RATE := 44100
const BYTES_PER_FRAME := 8          # 2 × float32 (L, R)
const READ_CHUNK := 32768
const READS_PER_POLL := 6
const PREBUFFER_FRAMES := 22050     # ~0.5 с перед стартом воспроизведения
const MAX_QUEUE_FRAMES := 66150     # ~1.5 с — дальше старые кадры отбрасываются
const CONNECT_TIMEOUT := 12.0       # сек без данных — считаем попытку неудачной
const RETRY_DELAY := 4.0            # пауза перед переподключением
const DEFAULT_UA := "NightRouteRadio/1.0"

var state: int = State.IDLE
var error_text := ""

var _want := false
var _url := ""
var _ffmpeg := ""
var _permanent := false
var _pid := -1
var _stdio: FileAccess
var _stderr: FileAccess
var _stderr_buf := ""
var _leftover := PackedByteArray()
var _queue := PackedVector2Array()
var _q_head := 0                    # сколько кадров в начале _queue уже прочитано
var _elapsed := 0.0
var _retry_t := 0.0
var _last_exit_logged := ""


static func find_ffmpeg() -> String:
	## Ищет ffmpeg.exe: переменная окружения, папка игры, PATH, типовые места.
	var env_path := OS.get_environment("NIGHTROUTE_FFMPEG").strip_edges()
	if env_path != "" and FileAccess.file_exists(env_path):
		return env_path
	var exe_dir := OS.get_executable_path().get_base_dir()
	var candidates: Array[String] = [
		exe_dir.path_join("ffmpeg.exe"),
		exe_dir.path_join("ffmpeg/bin/ffmpeg.exe"),
		exe_dir.path_join("../ffmpeg/bin/ffmpeg.exe"),
		ProjectSettings.globalize_path("res://tools/ffmpeg/bin/ffmpeg.exe"),
		"E:/tools/ffmpeg/bin/ffmpeg.exe",
		"C:/ffmpeg/bin/ffmpeg.exe",
		"C:/Program Files/ffmpeg/bin/ffmpeg.exe",
	]
	for c in candidates:
		if FileAccess.file_exists(c):
			return c
	var path_env := OS.get_environment("PATH")
	for dir in path_env.split(";", false):
		var d := dir.strip_edges().trim_suffix("\\").trim_suffix("/")
		if d == "":
			continue
		var c2 := d.path_join("ffmpeg.exe")
		if FileAccess.file_exists(c2):
			return c2
	return ""


func is_active() -> bool:
	return _want


func buffered_frames() -> int:
	return _queue.size() - _q_head


func pid() -> int:
	return _pid


func start(url: String, ffmpeg_path: String) -> void:
	stop()
	_want = true
	_url = url
	_ffmpeg = ffmpeg_path
	_spawn()


func stop() -> void:
	_want = false
	_kill_proc()
	_clear_queue()
	_leftover = PackedByteArray()
	_stderr_buf = ""
	_elapsed = 0.0
	_retry_t = 0.0
	_permanent = false
	error_text = ""
	state = State.IDLE


func poll(delta: float) -> void:
	## Вызывать каждый кадр, пока поток активен (is_active()).
	if not _want:
		return
	if state == State.ERROR:
		if _permanent:
			return
		_retry_t -= delta
		if _retry_t <= 0.0:
			_spawn()
		return
	if state == State.IDLE:
		return
	_elapsed += delta

	# --- читаем PCM из stdout ffmpeg
	if _stdio != null:
		for _i in READS_PER_POLL:
			if buffered_frames() >= MAX_QUEUE_FRAMES:
				break
			var chunk := _stdio.get_buffer(READ_CHUNK)
			if chunk.size() < BYTES_PER_FRAME:
				break
			_enqueue_pcm(chunk)
	# --- осушаем stderr, чтобы ffmpeg не заблокировался на переполненном пайпе
	if _stderr != null:
		for _i in 2:
			var eb := _stderr.get_buffer(1024)
			if eb.is_empty():
				break
			_stderr_buf += eb.get_string_from_utf8()
			if _stderr_buf.length() > 800:
				_stderr_buf = _stderr_buf.right(500)

	# --- процесс завершился (обрыв/ошибка/конец файла)
	if _pid > 0 and not OS.is_process_running(_pid):
		_kill_proc()
		_fail("поток недоступен")
		return

	if state == State.CONNECTING:
		if buffered_frames() >= PREBUFFER_FRAMES:
			state = State.PLAYING
		elif _elapsed > CONNECT_TIMEOUT:
			_kill_proc()
			_fail("станция не отвечает")
	elif state == State.PLAYING:
		if buffered_frames() > MAX_QUEUE_FRAMES:
			_q_head += buffered_frames() - MAX_QUEUE_FRAMES


func take_frames(max_frames: int) -> PackedVector2Array:
	## Забирает до max_frames кадров из очереди (старые — первыми).
	var avail := buffered_frames()
	if avail <= 0 or max_frames <= 0:
		return PackedVector2Array()
	var n := mini(max_frames, avail)
	var out := _queue.slice(_q_head, _q_head + n)
	_q_head += n
	if _q_head >= _queue.size():
		_queue = PackedVector2Array()
		_q_head = 0
	elif _q_head >= 16384:
		# периодически поджимаем очередь, чтобы не копить прочитанный хвост
		_queue = _queue.slice(_q_head)
		_q_head = 0
	return out


# ================================================================ ВНУТРЕННЕЕ
func _clear_queue() -> void:
	_queue = PackedVector2Array()
	_q_head = 0


func _kill_proc() -> void:
	if _pid > 0:
		if OS.is_process_running(_pid):
			OS.kill(_pid)
		_pid = -1
	_stdio = null
	_stderr = null


func _spawn() -> void:
	_kill_proc()
	_clear_queue()
	_leftover = PackedByteArray()
	_stderr_buf = ""
	error_text = ""
	_elapsed = 0.0
	_retry_t = 0.0
	if not _want:
		state = State.IDLE
		return
	if _ffmpeg == "" or not FileAccess.file_exists(_ffmpeg):
		_permanent = true
		state = State.ERROR
		error_text = "не найден ffmpeg"
		return
	var args := PackedStringArray(["-hide_banner", "-loglevel", "error", "-nostdin"])
	if _url.begins_with("http://") or _url.begins_with("https://"):
		args.append_array(PackedStringArray([
			"-user_agent", DEFAULT_UA,
			"-reconnect", "1", "-reconnect_streamed", "1", "-reconnect_delay_max", "4",
			"-rw_timeout", "15000000",
		]))
	args.append_array(PackedStringArray([
		"-i", _url,
		"-vn", "-sn", "-dn",
		"-f", "f32le", "-acodec", "pcm_f32le", "-ac", "2", "-ar", str(SAMPLE_RATE),
		"-",
	]))
	var res := OS.execute_with_pipe(_ffmpeg, args, false)
	var new_pid := int(res.get("pid", 0)) if res.has("pid") else 0
	if res.is_empty() or not res.has("stdio") or new_pid <= 0:
		_permanent = true
		state = State.ERROR
		error_text = "не удалось запустить ffmpeg"
		return
	_pid = new_pid
	_stdio = res.get("stdio") as FileAccess
	_stderr = res.get("stderr") as FileAccess
	state = State.CONNECTING


func _fail(msg: String) -> void:
	var detail := _last_err_line()
	_last_exit_logged = detail
	error_text = msg if detail == "" else msg + ": " + detail
	state = State.ERROR
	_retry_t = RETRY_DELAY


func _last_err_line() -> String:
	var lines := _stderr_buf.strip_edges().split("\n", false)
	if lines.is_empty():
		return ""
	var line := lines[lines.size() - 1].strip_edges()
	return line.right(120)


func _enqueue_pcm(chunk: PackedByteArray) -> void:
	var data := chunk
	if not _leftover.is_empty():
		var merged := PackedByteArray()
		merged.append_array(_leftover)
		merged.append_array(chunk)
		data = merged
		_leftover = PackedByteArray()
	var n := data.size() / BYTES_PER_FRAME
	if n <= 0:
		_leftover = data
		return
	var rest := data.size() - n * BYTES_PER_FRAME
	if rest > 0:
		_leftover = data.slice(n * BYTES_PER_FRAME)
		data.resize(n * BYTES_PER_FRAME)
	var floats := data.to_float32_array()
	var base := _queue.size()
	_queue.resize(base + n)
	for i in n:
		_queue[base + i] = Vector2(floats[i * 2], floats[i * 2 + 1])
