#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Генератор голосовых реплик для игры «Ночной рейс» (Piper TTS + обработка).

Диспетчер (женский голос irina): радийная обработка — полоса ~320–3400 Гц,
мягкая сатурация tanh, лёгкий эфирный шум ~2 %, короткая тишина по краям,
нормализация по RMS/пику. ident_zarya — чуть мягче.

Незнакомец у машины (мужской голос, выбирается MALE_VOICE): полный голос без
радийной полосы, срез ниже ~72 Гц, лёгкий ночной «воздух», пик <= -3 dBFS.

Тексты передаются в Piper ТОЛЬКО через UTF-8 файлы (--text-file).
Временные файлы: E:\\temp\\tmp\\opencode\\nr\\{texts,raw_voice}
Результат: E:\\NightRoute\\assets\\audio\\voice\\*.wav (mono 16-bit 44100 Гц).

Запуск:  python gen_voice.py [--only name1,name2] [--probe-male]
"""
import argparse
import os
import subprocess
import sys
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from nr_audio import (SR, read_wav, write_wav, rms, peak, normalize_peak, normalize_rms,
                      db_to_lin, lin_to_db, fft_filter, resample_fft, smoothstep,
                      stats)

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
VOICE_DIR = os.path.join(ROOT, 'assets', 'audio', 'voice')
TMP_DIR = os.path.join(r'E:\temp\tmp\opencode\nr', 'voice_work')
TEXT_DIR = os.path.join(TMP_DIR, 'texts')
RAW_DIR = os.path.join(TMP_DIR, 'raw')
TTS_PY = r'E:\ai\ai-tts\tts.py'

# --------------------------------------------------------- ФИНАЛЬНЫЕ ТЕКСТЫ --
TEXTS_DISPATCHER = [
    # name, voice, length_scale, sentence_silence, text, params
    ('disp_intro', 'irina', 1.08, 0.40,
     'Двенадцатый, приём. Ящики в фургоне. Довезёшь до магазина в Нижних Соснах — и смена закрыта. До полуночи успей, понял?',
     dict(kind='radio', drive=1.45, hp=320.0, lp=3400.0, noise=0.020, rms_db=-19.0, seed=101)),
    ('disp_road', 'irina', 1.08, 0.40,
     'Двенадцатый, как слышно? Дорога старая, фонари через один горят. Не гони.',
     dict(kind='radio', drive=1.45, hp=320.0, lp=3400.0, noise=0.020, rms_db=-19.0, seed=102)),
    ('disp_passed', 'irina', 1.08, 0.40,
     'Двенадцатый, на обочине машина с аварийкой. Рядом никого не видно? Понял. Езжай, я в дежурку сообщу.',
     dict(kind='radio', drive=1.45, hp=320.0, lp=3400.0, noise=0.020, rms_db=-19.0, seed=103)),
    ('disp_village', 'irina', 1.08, 0.40,
     'Двенадцатый, видишь огни? Это Нижние Сосны. Магазин справа, у самой дороги. Притормози, не проскочи.',
     dict(kind='radio', drive=1.45, hp=320.0, lp=3400.0, noise=0.020, rms_db=-19.0, seed=104)),
    ('disp_final', 'irina', 1.08, 0.40,
     'Двенадцатый, принял. Ящики на месте — смена закрыта. Отдыхай. Хорошей ночи.',
     dict(kind='radio', drive=1.45, hp=320.0, lp=3400.0, noise=0.020, rms_db=-19.0, seed=105)),
    ('ident_zarya', 'irina', 1.07, 0.45,
     'Волна восемьдесят восемь и четыре. Радио „Заря“. Тихая музыка для долгой дороги.',
     dict(kind='radio_soft', drive=1.15, hp=300.0, lp=3550.0, noise=0.018, rms_db=-19.5, seed=106)),
]

MALE_VOICE = 'denis'          # выбран после прослушивания/сравнения denis vs dmitri
MALE_LENGTH_SCALE = 1.15
MALE_SENTENCE_SILENCE = 0.45

TEXTS_STRANGER = [
    ('stranger_1',
     'Слышь, шеф! Не гони сильно — на переезде состав стоит. Минут двадцать простоишь, не меньше.',
     dict(seed=201)),
    ('stranger_2',
     'А я вот свою в кювет загнал. Теперь до утра тут куковать. Фары у тебя хорошие, видно далеко.',
     dict(seed=202)),
    ('stranger_3',
     'Ну, спасибо, что остановился. Пойду в машину, а то холодно. Счастливо!',
     dict(seed=203)),
]


# ------------------------------------------------------------ утилиты ------
def run_piper(name, voice, text, length_scale, sentence_silence):
    """Пишет UTF-8 текст во временный файл и вызывает Piper через --text-file."""
    os.makedirs(TEXT_DIR, exist_ok=True)
    os.makedirs(RAW_DIR, exist_ok=True)
    txt_path = os.path.join(TEXT_DIR, '%s_%s.txt' % (name, voice))
    raw_path = os.path.join(RAW_DIR, '%s_%s.wav' % (name, voice))
    with open(txt_path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text + '\n')
    cmd = [sys.executable, TTS_PY, '--text-file', txt_path, '--out', raw_path,
           '--voice', voice, '--length-scale', '%.2f' % length_scale,
           '--sentence-silence', '%.2f' % sentence_silence]
    env = dict(os.environ, PYTHONUTF8='1', PYTHONIOENCODING='utf-8')
    res = subprocess.run(cmd, capture_output=True, text=True, encoding='utf-8',
                         errors='replace', env=env)
    if res.returncode != 0 or not os.path.exists(raw_path):
        raise RuntimeError('Piper failed for %s: %s %s' % (name, res.stdout[-400:], res.stderr[-400:]))
    x, sr, ch = read_wav(raw_path)
    if ch != 1:
        raise RuntimeError('%s: raw is not mono' % name)
    return x, sr


def trim_speech(x, sr, thresh_db=-46.0, pre_ms=10.0, post_ms=25.0):
    """Обрезает ведущую/хвостовую тишину по сглаженной огибающей."""
    x = np.asarray(x, dtype=np.float64)
    w = max(1, int(0.005 * sr))
    env = np.convolve(np.abs(x), np.ones(w) / w, mode='same')
    pk = float(np.max(env))
    if pk <= 0:
        return x
    thr = pk * db_to_lin(thresh_db)
    idx = np.where(env > thr)[0]
    if len(idx) == 0:
        return x
    a = max(0, int(idx[0]) - int(pre_ms * 0.001 * sr))
    b = min(len(x), int(idx[-1]) + int(post_ms * 0.001 * sr))
    return x[a:b]


def fade_edges(x, sr, n_ms=6.0):
    y = np.array(x, dtype=np.float64, copy=True)
    n = int(n_ms * 0.001 * sr)
    n = min(n, len(y) // 2)
    if n > 1:
        k = np.arange(n) / float(n)
        w = 0.5 - 0.5 * np.cos(np.pi * k)
        y[:n] *= w
        y[-n:] *= w[::-1]
    return y


def spread_rms(x):
    """RMS активной части (кадры 20 мс выше -45 дБ от максимума)."""
    fr = int(0.02 * SR)
    k = len(x) // fr
    if k < 1:
        return rms(x)
    e = np.array([rms(x[i * fr:(i + 1) * fr]) for i in range(k)])
    thr = np.max(e) * db_to_lin(-45.0)
    act = e > thr
    if not np.any(act):
        return rms(x)
    return float(np.sqrt(np.mean(e[act] ** 2)))


# ----------------------------------------------- обработка диспетчера -----
def process_radio(x, params, lead_s=0.12, tail_s=0.14):
    rng = np.random.default_rng(params['seed'])
    sr = SR
    y = x - np.mean(x)
    y = trim_speech(y, sr)
    y = fade_edges(y, sr, 5.0)
    # полосовой фильтр «радийного» тракта
    y = fft_filter(y, hp=params['hp'], hp_order=3, lp=params['lp'], lp_order=3,
                   lp2=params['lp'] * 1.10, lp2_order=2, pad=0.25)
    # выравниваем уровень перед сатурацией
    y = y / max(rms(y), 1e-12) * 0.16
    # мягкая сатурация tanh (основной тон + тёплые гармоники)
    drive = params['drive']
    y = np.tanh(drive * y * 1.2) / np.tanh(drive)
    # лёгкое ограничение полосы после нелинейности, чтобы не было «песка»
    y = fft_filter(y, hp=params['hp'] * 0.90, hp_order=2, lp=params['lp'] * 1.12,
                   lp_order=2, pad=0.1)
    y = fade_edges(y, sr, 4.0)
    y = y / max(rms(y), 1e-12)
    # паддинг тишиной
    lead = np.zeros(int(round(lead_s * sr)))
    tail = np.zeros(int(round(tail_s * sr)))
    speech = np.concatenate([lead, y, tail])
    speech_rms = rms(y)                        # RMS активной речи = 1.0
    # лёгкий эфирный шум ~2 % от RMS речи (во всей длине файла)
    n = rng.standard_normal(len(speech))
    n = fft_filter(n, hp=params['hp'] * 0.95, hp_order=2, lp=params['lp'] * 1.05,
                   lp_order=2, pad=0.1)
    n = n / max(rms(n), 1e-12) * (params['noise'] * speech_rms)
    out = speech + n
    out = fade_edges(out, sr, 15.0)
    # нормализация: сначала по RMS, затем страхуем пик
    out = normalize_rms(out, params['rms_db'])
    pk_cap = db_to_lin(params.get('peak_cap_db', -2.0))
    if peak(out) > pk_cap:
        out *= pk_cap / peak(out)
    return out


# ------------------------------------------------ обработка незнакомца -----
def process_stranger(x, params, lead_s=0.15, tail_s=0.22):
    rng = np.random.default_rng(params['seed'])
    sr = SR
    y = x - np.mean(x)
    y = trim_speech(y, sr)
    y = fade_edges(y, sr, 5.0)
    # полный голос, но без инфраниза: срез ниже ~72 Гц, мягкое приглушение верха
    y = fft_filter(y, hp=72.0, hp_order=2, lp=8800.0, lp_order=2, pad=0.25)
    # очень лёгкая тёплая сатурация (почти линейно)
    y = y / max(peak(y), 1e-12)
    y = np.tanh(1.08 * y) / np.tanh(1.08)
    y = fade_edges(y, sr, 4.0)
    y = y / max(rms(y), 1e-12)
    lead = np.zeros(int(round(lead_s * sr)))
    tail = np.zeros(int(round(tail_s * sr)))
    speech = np.concatenate([lead, y, tail])
    # лёгкий ночной воздух: полосовой шум ~1.1 % RMS, медленное «дыхание»
    n = rng.standard_normal(len(speech))
    n = fft_filter(n, hp=160.0, hp_order=1, lp=4200.0, lp_order=1, pad=0.1)
    n = n / max(rms(n), 1e-12)
    t = np.arange(len(speech)) / sr
    n *= 1.0 + 0.15 * np.sin(2.0 * np.pi * 0.23 * t + rng.uniform(0, 2 * np.pi))
    n *= params.get('air', 0.011)
    out = speech + n
    out = fade_edges(out, sr, 20.0)
    out = normalize_peak(out, params.get('peak_db', -3.0))
    rms_cap = db_to_lin(params.get('rms_cap_db', -18.5))
    if rms(out) > rms_cap:
        out *= rms_cap / rms(out)
    return out


# ------------------------------------------------------------- генерация ---
def synth_to_44k(name, voice, text, length_scale, sentence_silence):
    x, sr_raw = run_piper(name, voice, text, length_scale, sentence_silence)
    info = {'sr_raw': sr_raw, 'dur_raw': len(x) / float(sr_raw),
            'peak_raw': lin_to_db(peak(x)), 'rms_raw': lin_to_db(rms(x)),
            'clip_raw': int(np.sum(np.abs(x) >= 32767.0 / 32768.0))}
    if sr_raw != SR:
        x = resample_fft(x, sr_raw, SR)
    return x, info


def build_all(only, probe_male=False):
    os.makedirs(VOICE_DIR, exist_ok=True)
    names = [t[0] for t in TEXTS_DISPATCHER] + [t[0] for t in TEXTS_STRANGER]

    if probe_male:
        print('--- PROBE: мужские голоса (stranger_1..3), сырьё Piper ---')
        for voice in ('denis', 'dmitri'):
            for name, text, _ in TEXTS_STRANGER:
                x, info = synth_to_44k(name + '_probe_' + voice, voice, text,
                                       MALE_LENGTH_SCALE, MALE_SENTENCE_SILENCE)
                tr = trim_speech(x, SR)
                # грубая оценка медианной F0 по автокорреляции
                f0s = []
                fr = int(0.04 * SR)
                for i in range(0, len(tr) - fr, fr):
                    seg = tr[i:i + fr]
                    if rms(seg) < rms(tr) * 0.5:
                        continue
                    seg = seg - np.mean(seg)
                    ac = np.correlate(seg, seg, mode='full')[len(seg) - 1:]
                    lo, hi = int(SR / 260.0), int(SR / 65.0)
                    if ac[0] <= 0:
                        continue
                    j = lo + int(np.argmax(ac[lo:hi]))
                    if ac[j] > 0.3 * ac[0]:
                        f0s.append(SR / float(j))
                f0 = float(np.median(f0s)) if f0s else 0.0
                print('%-9s %-22s raw=%.2fs trimmed=%.2fs raw_rms=%.1f raw_peak=%.1f clip=%d f0~%.0fHz' % (
                    voice, name, info['dur_raw'], len(tr) / float(SR), info['rms_raw'],
                    info['peak_raw'], info['clip_raw'], f0))
        return

    print('%-22s %7s %8s %8s %8s  %s' % ('file', 'dur_s', 'peak_dB', 'rms_dB', 'raw_dur', 'voice'))
    # --- диспетчер и радио-идентификация
    for name, voice, ls, ss, text, params in TEXTS_DISPATCHER:
        if only and name not in only:
            continue
        x, info = synth_to_44k(name, voice, text, ls, ss)
        y = process_radio(x, params, lead_s=0.12 if name != 'ident_zarya' else 0.13,
                          tail_s=0.14 if name != 'ident_zarya' else 0.15)
        path = os.path.join(VOICE_DIR, name + '.wav')
        write_wav(path, y)
        st = stats(y)
        print('%-22s %7.3f %8.2f %8.2f %8.2f  %s (raw %.1fs @%dHz, peak %.1f, rms %.1f)' % (
            name + '.wav', st['dur_s'], st['peak_db'], st['rms_db'], info['dur_raw'],
            voice, info['dur_raw'], info['sr_raw'], info['peak_raw'], info['rms_raw']))
        assert peak(y) <= db_to_lin(-1.5) + 1e-9 and np.all(np.isfinite(y))

    # --- незнакомец
    print('--- незнакомец: голос %s (length-scale %.2f, sentence-silence %.2f) ---' % (
        MALE_VOICE, MALE_LENGTH_SCALE, MALE_SENTENCE_SILENCE))
    for name, text, params in TEXTS_STRANGER:
        if only and name not in only:
            continue
        x, info = synth_to_44k(name, MALE_VOICE, text, MALE_LENGTH_SCALE,
                               MALE_SENTENCE_SILENCE)
        y = process_stranger(x, params)
        path = os.path.join(VOICE_DIR, name + '.wav')
        write_wav(path, y)
        st = stats(y)
        print('%-22s %7.3f %8.2f %8.2f %8.2f  %s (raw %.1fs @%dHz, peak %.1f, rms %.1f)' % (
            name + '.wav', st['dur_s'], st['peak_db'], st['rms_db'], info['dur_raw'],
            MALE_VOICE, info['dur_raw'], info['sr_raw'], info['peak_raw'], info['rms_raw']))
        assert peak(y) <= db_to_lin(-1.5) + 1e-9 and np.all(np.isfinite(y))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--only', default='')
    ap.add_argument('--probe-male', action='store_true')
    args = ap.parse_args()
    only = [s.strip() for s in args.only.split(',') if s.strip()]
    build_all(only, probe_male=args.probe_male)


if __name__ == '__main__':
    main()
