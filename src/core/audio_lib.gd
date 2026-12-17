class_name AudioLib
extends RefCounted
## Загрузка аудио с поддержкой бесшовных лупов. Если файла ещё нет — возвращает null.

const SFX_DIR := "res://assets/audio/sfx/"
const MUSIC_DIR := "res://assets/audio/music/"
const VOICE_DIR := "res://assets/audio/voice/"


static func sfx(file_name: String, loop: bool = false) -> AudioStream:
	return load_stream(SFX_DIR + file_name, loop)


static func music(file_name: String, loop: bool = true) -> AudioStream:
	return load_stream(MUSIC_DIR + file_name, loop)


static func voice(file_name: String, loop: bool = false) -> AudioStream:
	return load_stream(VOICE_DIR + file_name, loop)


static func load_stream(path: String, loop: bool = false) -> AudioStream:
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	if res == null:
		return null
	var s := res as AudioStream
	if s == null:
		return null
	if loop:
		if s is AudioStreamWAV:
			var w := s.duplicate() as AudioStreamWAV
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = int(round(w.get_length() * float(w.mix_rate)))
			return w
		elif s is AudioStreamOggVorbis:
			var o := s.duplicate() as AudioStreamOggVorbis
			o.loop = true
			return o
		elif s is AudioStreamMP3:
			var m := s.duplicate() as AudioStreamMP3
			m.loop = true
			return m
	return s
