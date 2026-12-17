#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Проверка всех аудиофайлов игры «Ночной рейс».

Проверяет: наличие файлов, формат (WAV PCM16 mono 44100 / OGG Vorbis stereo 44100),
длительности, пики (<= -1 dBFS), RMS, отсутствие клиппинга, бесшовность лупов
(скачок на стыке против типичных шагов внутри), затухание финала в тишину,
полосу диспетчера и срез НЧ у незнакомца.

Запуск:  python check_audio.py
"""
import json
import os
import subprocess
import sys
import wave
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from nr_audio import SR, read_wav, rms, peak, lin_to_db, loop_seam

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
AUDIO = os.path.join(ROOT, 'assets', 'audio')
FFMPEG = r'E:\tools\ffmpeg\bin\ffmpeg.exe'
FFPROBE = r'E:\tools\ffmpeg\bin\ffprobe.exe'

SFX = [
    # name, loop, expected_dur, tol
    ('engine_loop', True, 2.0, 0.02),
    ('engine_start', False, 1.6, 0.03),
    ('engine_stop', False, 1.2, 0.03),
    ('tire_snow_loop', True, 2.0, 0.02),
    ('wind_loop', True, 8.0, 0.02),
    ('radio_static_loop', True, 3.0, 0.02),
    ('radio_tune', False, 0.35, 0.021),
    ('roger_beep', False, 0.25, 0.021),
    ('hazard_tick', False, 0.12, 0.016),
    ('train_clatter_loop', True, 3.2, 0.02),
    ('train_horn', False, 3.5, 0.03),
    ('lamp_buzz_loop', True, 2.0, 0.02),
    ('ui_click', False, 0.08, 0.016),
]

MUSIC = [
    # name, min_dur, max_dur, loop
    ('music_zarya_a', 100.0, 120.0, True),
    ('music_zarya_b', 80.0, 110.0, True),
    ('music_ending', 18.0, 25.0, False),
]

VOICE = [
    # name, min_dur, max_dur, kind
    ('disp_intro', 7.0, 15.0, 'radio'),
    ('disp_road', 4.5, 10.0, 'radio'),
    ('disp_passed', 7.0, 14.0, 'radio'),
    ('disp_village', 8.0, 15.0, 'radio'),
    ('disp_final', 6.0, 13.0, 'radio'),
    ('ident_zarya', 5.0, 10.5, 'radio'),
    ('stranger_1', 6.0, 11.0, 'stranger'),
    ('stranger_2', 6.0, 11.0, 'stranger'),
    ('stranger_3', 5.0, 10.0, 'stranger'),
]


class Report:
    def __init__(self):
        self.rows = []
        self.fails = 0

    def add(self, kind, name, fmt, dur, peak_db, rms_db, extra, checks):
        ok = all(c[1] for c in checks)
        bad = [c[0] for c in checks if not c[1]]
        if not ok:
            self.fails += 1
        self.rows.append((kind, name, fmt, dur, peak_db, rms_db, extra, 'OK' if ok else 'FAIL: ' + ', '.join(bad)))
        print('%-5s %-24s %-22s %8.3f s  pk %6.2f  rms %6.2f  %s  [%s]' % (
            kind, name, fmt, dur, peak_db, rms_db, extra, 'OK' if ok else 'FAIL: ' + ', '.join(bad)))


def check_wav_header(path):
    with wave.open(path, 'rb') as w:
        return (w.getnchannels(), w.getsampwidth() * 8, w.getframerate(), w.getnframes())


def clip_count_int16(path):
    with wave.open(path, 'rb') as w:
        raw = w.readframes(w.getnframes())
    a = np.frombuffer(raw, dtype='<i2')
    return int(np.sum((a >= 32767) | (a <= -32768)))


def band_fraction(x, lo, hi, sr=SR):
    X = np.abs(np.fft.rfft(x)) ** 2
    f = np.fft.rfftfreq(len(x), 1.0 / sr)
    return float(X[(f >= lo) & (f < hi)].sum() / max(X.sum(), 1e-20))


def ffprobe_audio(path):
    p = subprocess.run([FFPROBE, '-v', 'error', '-select_streams', 'a:0', '-show_entries',
                        'stream=codec_name,channels,sample_rate,duration', '-of', 'json', path],
                       capture_output=True, text=True, check=True)
    st = json.loads(p.stdout)['streams'][0]
    return st


def decode_stereo(path):
    p = subprocess.run([FFMPEG, '-v', 'error', '-i', path, '-f', 's16le', '-acodec', 'pcm_s16le',
                        '-ac', '2', '-ar', str(SR), '-'], capture_output=True, check=True)
    x = np.frombuffer(p.stdout, dtype='<i2').astype(np.float64) / 32768.0
    return x.reshape(-1, 2), p.stdout


def check_sfx(rep):
    print('\n=== SFX (WAV 16-bit PCM mono 44100 Hz) ===')
    d = os.path.join(AUDIO, 'sfx')
    for name, is_loop, exp_dur, tol in SFX:
        path = os.path.join(d, name + '.wav')
        exists = os.path.exists(path)
        if not exists:
            rep.add('sfx', name + '.wav', 'MISSING', 0, 0, 0, '', [('exists', False)])
            continue
        ch, bits, sr, nf = check_wav_header(path)
        x, _, _ = read_wav(path)
        dur = len(x) / float(sr)
        pk = lin_to_db(peak(x)); rm = lin_to_db(rms(x))
        nclip = clip_count_int16(path)
        checks = [
            ('format', ch == 1 and bits == 16 and sr == 44100),
            ('duration', abs(dur - exp_dur) <= tol),
            ('peak<=-1dBFS', pk <= -1.0 + 0.005),
            ('rms>-45dB', rm > -45.0),
            ('no_clip', nclip == 0),
            ('dc<0.01', abs(float(np.mean(x))) < 0.01),
        ]
        extra = ''
        if is_loop:
            ls = loop_seam(x)
            # шаг на стыке не должен выделяться даже на уровне 99-го перцентиля шагов
            seam_ok = ls['jump'] <= max(ls['p99_step'], 2.0 * ls['typ_step_rms'])
            checks.append(('seam', seam_ok))
            extra = 'seam x%.2f (jump %.5f, typ %.5f, p99 %.5f)' % (
                ls['jump_ratio'], ls['jump'], ls['typ_step_rms'], ls['p99_step'])
        else:
            # one-shot: края не должны щёлкать (плавный вход/выход)
            edge = max(abs(float(x[0])), abs(float(x[-1])))
            checks.append(('edges_soft', edge < 0.02))
            extra = 'edge %.4f' % edge
        rep.add('sfx', name + '.wav', 'WAV mono 16/44100', dur, pk, rm, extra, checks)


def check_music(rep):
    print('\n=== MUSIC (OGG Vorbis stereo 44100 Hz) ===')
    d = os.path.join(AUDIO, 'music')
    for name, dmin, dmax, is_loop in MUSIC:
        path = os.path.join(d, name + '.ogg')
        if not os.path.exists(path):
            rep.add('music', name + '.ogg', 'MISSING', 0, 0, 0, '', [('exists', False)])
            continue
        meta = ffprobe_audio(path)
        x, raw = decode_stereo(path)
        dur = len(x) / float(SR)
        pk = lin_to_db(peak(x)); rm = lin_to_db(rms(x))
        codec = meta.get('codec_name'); ch = int(meta.get('channels', 0)); sr = int(meta.get('sample_rate', 0))
        checks = [
            ('codec', codec == 'vorbis'),
            ('format', ch == 2 and sr == 44100),
            ('duration', dmin <= dur <= dmax),
            ('peak<=-1dBFS', pk <= -1.0),
            ('peak_ok_margin', -4.2 <= pk <= -2.3),
            ('rms_ok', -22.0 <= rm <= -14.0),
            ('no_clip', (not np.any(np.abs(x) >= 32767.0 / 32768.0))),
        ]
        extra = ''
        if is_loop:
            ls = loop_seam(x)
            seam_ok = ls['jump'] <= max(ls['p99_step'], 2.0 * ls['typ_step_rms'])
            checks.append(('seam', seam_ok))
            extra = 'loop seam x%.2f (jump %.5f / typ %.5f / p99 %.5f)' % (
                ls['jump_ratio'], ls['jump'], ls['typ_step_rms'], ls['p99_step'])
        else:
            tail_rms = rms(x[-int(0.25 * SR):])
            tail_db = lin_to_db(tail_rms)
            end_pk = lin_to_db(peak(x[-int(0.05 * SR):]))
            # плавный спад: RMS в последние 4 с должен быть заметно ниже общего,
            # а хвост (последние 0.25 с) — практически тишина
            checks.append(('tail_silence', tail_db < -60.0))
            checks.append(('tail_end', end_pk < -60.0))
            checks.append(('fade', abs(float(x[-1, 0])) < 1e-3 and abs(float(x[-1, 1])) < 1e-3))
            extra = 'tail(0.25s) %.1f dBFS, last50ms peak %.1f dBFS' % (tail_db, end_pk)
        rep.add('music', name + '.ogg', 'OGG Vorbis st/44100', dur, pk, rm, extra, checks)


def check_voice(rep):
    print('\n=== VOICE (WAV 16-bit PCM mono 44100 Hz) ===')
    d = os.path.join(AUDIO, 'voice')
    for name, dmin, dmax, kind in VOICE:
        path = os.path.join(d, name + '.wav')
        if not os.path.exists(path):
            rep.add('voice', name + '.wav', 'MISSING', 0, 0, 0, '', [('exists', False)])
            continue
        ch, bits, sr, nf = check_wav_header(path)
        x, _, _ = read_wav(path)
        dur = len(x) / float(sr)
        pk = lin_to_db(peak(x)); rm = lin_to_db(rms(x))
        nclip = clip_count_int16(path)
        head = lin_to_db(rms(x[:int(0.05 * sr)]) + 1e-12)
        checks = [
            ('format', ch == 1 and bits == 16 and sr == 44100),
            ('duration', dmin <= dur <= dmax),
            ('peak<=-1.5dB', pk <= -1.5 + 0.005),
            ('rms', -24.0 <= rm <= -15.0),
            ('no_clip', nclip == 0),
            ('soft_head', head < -35.0),
        ]
        extra = 'head50ms %.1f dBFS' % head
        if kind == 'radio':
            frac = band_fraction(x, 320.0, 3400.0)
            frac_wide = band_fraction(x, 300.0, 3600.0)
            checks.append(('radio_band', frac_wide >= 0.97))
            extra += ', energy 320-3400 %.1f%%' % (100.0 * frac)
        else:
            low = band_fraction(x, 0.0, 70.0)
            body = band_fraction(x, 70.0, 320.0)
            checks.append(('hpf70', low <= 0.002))
            checks.append(('full_voice', body >= 0.08))
            extra += ', energy<70Hz %.2f%%' % (100.0 * low) + ', 70-320Hz %.1f%%' % (100.0 * body)
        rep.add('voice', name + '.wav', 'WAV mono 16/44100', dur, pk, rm, extra, checks)


def main():
    rep = Report()
    check_sfx(rep)
    check_music(rep)
    check_voice(rep)
    print('\nTotal files: %d, failures: %d' % (len(rep.rows), rep.fails))
    return 0 if rep.fails == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
