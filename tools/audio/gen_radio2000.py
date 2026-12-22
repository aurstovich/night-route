# -*- coding: utf-8 -*-
"""Генератор «Радио 2000-х» для «Ночного рейса».

Делает две эфирные станции:
  * «ЗАРЯ 88.4 FM»  — поп-музыка 2000-х, ведущая Алина, джинглы, реклама магазина «Продукты»;
  * «ДОРОГА 103.7 FM» — дорожная волна, шансон, ведущий, шиномонтаж «Колесо», сводка с переезда.

Запуск:
    python tools/audio/gen_radio2000.py music   # синтез треков и джинглов (WAV в temp)
    python tools/audio/gen_radio2000.py voice   # озвучка ведущих (Piper) и её обработка
    python tools/audio/gen_radio2000.py mix     # сборка эфиров в OGG (assets/audio/music)
    python tools/audio/gen_radio2000.py all
"""
import os
import sys
import subprocess
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from nr_audio import (SR, write_wav, read_wav, fft_filter, resample_fft, normalize_peak, normalize_rms,
                      fade_in, fade_out, rms, peak, db_to_lin, lin_to_db)
from voice_proc import run_silero_jobs, process_host_fm, process_dispatch
from radio2000_lib import (sec, hz, osc, adsr, place, stereo_buf, kick, snare, hat, clap, rim, shaker,
                           bass_sig, ks_pluck, strum, reed_chord_sig, lead_saw_sig, lead_flute_sig,
                           reed_lead_sig, pad_chord_sig, bell_pluck_sig, add_echo, make_ir, reverb,
                           master_chain, write_stereo_wav)

ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
TMP = r'E:\temp\tmp\opencode\nr\radio2000'
TRACK_DIR = os.path.join(TMP, 'tracks')
VOICE_DIR = os.path.join(TMP, 'voice')
TEXT_DIR = os.path.join(TMP, 'texts')
RAW_DIR = os.path.join(TMP, 'raw')
MIX_DIR = os.path.join(TMP, 'mix')
for d in (TMP, TRACK_DIR, VOICE_DIR, TEXT_DIR, RAW_DIR, MIX_DIR):
    os.makedirs(d, exist_ok=True)
OUT_MUSIC = os.path.join(ROOT, 'assets', 'audio', 'music')
FFMPEG = r'E:\tools\ffmpeg\bin\ffmpeg.exe'
TTS_PY = r'E:\ai\ai-tts\tts.py'
PY = sys.executable


def add_stereo(buf, start_s, st, gain=1.0):
    i0 = int(round(start_s * SR))
    if i0 >= len(buf) or len(st) == 0:
        return
    n = min(len(st), len(buf) - i0)
    buf[i0:i0 + n] += st[:n] * gain


def add_mono(buf, start_s, mono, gain=1.0, pan=0.0):
    place(buf, start_s, mono, gain, pan)


# ================================================================ ТРЕКИ
def track_z1():
    """«Заря»: евро-поп 2000-х, 122 BPM, ля минор. ~102 с."""
    bpm = 122.0
    beat = 60.0 / bpm
    bar = beat * 4.0
    total_bars = 52
    dur = total_bars * bar + 1.0
    drums = stereo_buf(dur)
    bass = stereo_buf(dur)
    stabs = stereo_buf(dur)
    arp = stereo_buf(dur)
    pad = stereo_buf(dur)
    lead = stereo_buf(dur)

    chords = [  # (аккорд для пэда/стабов, басовая нота)
        ([57, 60, 64, 69], 33),   # Am
        ([53, 57, 60, 65], 29),   # F
        ([48, 52, 55, 60], 36),   # C
        ([55, 59, 62, 67], 31),   # G
    ]
    # Секции: (начало, конец, тип)
    def section_kind(b):
        if b < 4: return 'intro'
        if b < 12: return 'verse'
        if b < 20: return 'chorus'
        if b < 24: return 'break'
        if b < 32: return 'chorus'
        if b < 40: return 'chorus3'
        if b < 48: return 'groove'
        return 'outro'

    lead_notes = [
        # такт 0 (Am)
        (0, 0.0, 76, 0.75), (0, 0.75, 81, 0.75), (0, 1.5, 79, 0.5), (0, 2.0, 76, 0.75), (0, 2.75, 74, 0.25), (0, 3.0, 72, 0.75),
        (1, 0.0, 74, 0.5), (1, 0.5, 76, 0.5), (1, 1.0, 77, 1.25), (1, 2.25, 76, 0.5), (1, 2.75, 74, 0.5), (1, 3.25, 72, 0.5),
        (2, 0.0, 76, 0.75), (2, 0.75, 79, 0.75), (2, 1.5, 76, 0.5), (2, 2.0, 72, 0.75), (2, 2.75, 74, 0.25), (2, 3.0, 76, 0.75),
        (3, 0.0, 74, 1.0), (3, 1.0, 71, 0.75), (3, 1.75, 74, 0.75), (3, 2.5, 76, 1.25),
        (4, 0.0, 76, 0.75), (4, 0.75, 81, 0.75), (4, 1.5, 84, 0.75), (4, 2.25, 83, 0.5), (4, 2.75, 81, 0.5), (4, 3.25, 79, 0.5),
        (5, 0.0, 77, 1.0), (5, 1.0, 79, 0.5), (5, 1.5, 81, 1.25), (5, 2.75, 79, 0.5), (5, 3.25, 77, 0.5),
        (6, 0.0, 76, 0.75), (6, 0.75, 79, 0.5), (6, 1.25, 76, 0.5), (6, 1.75, 72, 0.75), (6, 2.5, 74, 0.5), (6, 3.0, 76, 0.5),
        (7, 0.0, 74, 0.75), (7, 0.75, 71, 0.75), (7, 1.5, 74, 0.5), (7, 2.0, 76, 1.5),
    ]
    break_notes = [
        (0, 0.0, 81, 1.5), (0, 1.5, 76, 1.5), (1, 0.0, 77, 2.0), (1, 2.0, 72, 1.6),
        (2, 0.0, 79, 1.5), (2, 1.5, 76, 1.5), (3, 0.0, 74, 2.0), (3, 2.0, 71, 1.6),
    ]

    for b in range(total_bars):
        t0 = b * bar
        kind = section_kind(b)
        ci = b % 4
        chord, root = chords[ci]
        full_drums = kind in ('chorus', 'chorus3', 'groove')
        # --- барабаны
        if kind not in ('break',):
            for q in range(4):
                kick(drums, t0 + q * beat, 0.82 if full_drums else 0.72)
            if full_drums:
                clap(drums, t0 + beat, 0.55)
                clap(drums, t0 + 3 * beat, 0.55)
                snare(drums, t0 + beat, 0.28)
                snare(drums, t0 + 3 * beat, 0.28)
            else:
                snare(drums, t0 + beat, 0.16)
                snare(drums, t0 + 3 * beat, 0.16)
            for k in range(8):
                tt = t0 + k * beat * 0.5
                if full_drums and k % 2 == 1:
                    hat(drums, tt, 0.55, open_=True, pan=0.18)
                else:
                    hat(drums, tt, 0.34 if k % 2 == 0 else 0.24, pan=0.16)
            if kind in ('chorus', 'chorus3'):
                for k in range(16):
                    hat(drums, t0 + k * beat * 0.25, 0.12, pan=-0.25)
        else:
            # breakdown: только хэты и редкие бас-бочки
            kick(drums, t0, 0.6)
            kick(drums, t0 + 2.5 * beat, 0.45)
            for k in range(8):
                hat(drums, t0 + k * beat * 0.5, 0.26, pan=0.18)
        # --- бас
        pattern = [root, root, root + 12, root, root, root + 12, root, root + 12]
        if kind in ('chorus', 'chorus3', 'groove') or kind == 'intro':
            for k in range(8):
                g = 0.74 if k % 2 == 0 else 0.62
                place(bass, t0 + k * beat * 0.5, bass_sig(pattern[k], beat * 0.42, bright=0.44), g)
        else:
            place(bass, t0, bass_sig(root, beat * 1.4, bright=0.32), 0.72)
            place(bass, t0 + 1.5 * beat, bass_sig(root + 7, beat * 0.6, bright=0.32), 0.58)
            place(bass, t0 + 2.0 * beat, bass_sig(root, beat * 1.0, bright=0.32), 0.66)
            place(bass, t0 + 3.5 * beat, bass_sig(root + 12, beat * 0.5, bright=0.32), 0.56)
        # --- стабы на слабых долях
        if kind not in ('break',):
            for off in (0.5, 1.5, 2.5, 3.5):
                sig = np.zeros(sec(beat * 0.42))
                for m in chord:
                    s = lead_saw_sig(m + 12, beat * 0.36, 1.0, vib=0.002, wave='saw')
                    sig[:min(len(sig), len(s))] += s[:len(sig)]
                sig /= len(chord) ** 0.7
                sig *= adsr(len(sig), 0.008, 0.06, 0.35, 0.05)
                place(stabs, t0 + off * beat, sig, 0.34, pan=-0.25 if off in (0.5, 2.5) else 0.25)
        # --- арпеджио (колокольчик/плак) 16-ми
        if kind in ('verse', 'chorus', 'chorus3', 'break', 'groove', 'outro'):
            seq = [0, 1, 2, 3, 2, 3, 1, 2]
            for k in range(16):
                m = chord[seq[k % 8]] + 24
                if kind == 'break' and k % 2 == 1:
                    continue
                sig = bell_pluck_sig(m, beat * 0.42, gain=0.42)
                pan = -0.35 if (k // 2) % 2 == 0 else 0.35
                place(arp, t0 + k * beat * 0.25, sig, 1.0, pan=pan)
        # --- пэд
        if kind in ('verse', 'chorus', 'chorus3', 'break', 'groove', 'outro'):
            sig = pad_chord_sig(chord, bar * 0.96, attack=0.25, release=0.55, gain=0.34)
            add_mono(pad, t0, sig, 1.0, pan=0.0)
        # --- лид
        if kind in ('chorus', 'chorus3'):
            for (lb, lbeat, m, ld) in lead_notes:
                if lb // 4 == b // 8 and (b % 8) == (b % 8):
                    pass
        # (лид добавляем отдельно ниже)

    # лид-мелодия в припевах
    for start_bar in (12, 24, 32):
        for (b, lbeat, m, ld) in lead_notes:
            tt = (start_bar + b) * bar + lbeat * beat
            sig = lead_saw_sig(m, ld * beat * 0.95, gain=0.5, vib=0.0038)
            if start_bar == 32:
                sig2 = lead_saw_sig(m - 12, ld * beat * 0.95, gain=0.25, vib=0.003, wave='square')
                place(lead, tt, sig2, 0.9, pan=-0.25)
            place(lead, tt, sig, 1.0, pan=0.12)
            # короткое эхо-подхватывание
            place(lead, tt + beat * 0.75, sig, 0.16, pan=-0.2)
    # лид в брейкдауне (20–23)
    for (b, lbeat, m, ld) in break_notes:
        tt = (20 + b) * bar + lbeat * beat
        sig = lead_saw_sig(m, ld * beat * 0.9, gain=0.36, vib=0.004)
        place(lead, tt, sig, 1.0, pan=0.1)

    # --- обработка шин
    drums = fft_filter(drums, hp=32, lp=9000, hp_order=2, lp_order=2, pad=0.05)
    bass = fft_filter(bass, hp=30, lp=520, hp_order=2, lp_order=2, pad=0.05)
    stabs = fft_filter(stabs, hp=170, lp=4200, hp_order=2, lp_order=2, pad=0.05)
    arp = fft_filter(arp, hp=250, lp=6500, hp_order=2, lp_order=2, pad=0.05)
    pad = fft_filter(pad, hp=160, lp=2300, hp_order=2, lp_order=2, pad=0.05)
    lead = fft_filter(lead, hp=180, lp=4800, hp_order=2, lp_order=2, pad=0.05)

    mix = (drums * 0.95 + bass * 0.95 + stabs * 0.85 + arp * 0.72 + pad * 0.95 + lead * 0.95)
    ir = make_ir(dur=1.5, decay=0.34, seed=21, lp=4200)
    mix = mix + reverb(pad + lead * 0.7 + arp * 0.4, wet=0.16, ir=ir)
    # плавное начало/конец
    mix = fade_in(mix, sec(0.02))
    mix = fade_out(mix, sec(0.6))
    return master_chain(mix, hp=42, lp=11500, peak_db=-2.0, target_rms_db=-15.3)


def track_z2():
    """«Заря»: поп-баллада/поп-рок, 96 BPM, ре минор. ~110 с."""
    bpm = 96.0
    beat = 60.0 / bpm
    bar = beat * 4.0
    total_bars = 44
    dur = total_bars * bar + 1.2
    drums = stereo_buf(dur)
    bass = stereo_buf(dur)
    guitar = stereo_buf(dur)
    pad = stereo_buf(dur)
    flute = stereo_buf(dur)
    bell = stereo_buf(dur)

    chords = [
        ([50, 57, 62, 65], 38),  # Dm
        ([46, 53, 58, 62], 34),  # Bb
        ([53, 57, 60, 65], 41),  # F
        ([48, 52, 55, 60], 36),  # C
    ]

    def kind(b):
        if b < 4: return 'intro'
        if b < 12: return 'verse'
        if b < 20: return 'chorus'
        if b < 28: return 'verse'
        if b < 36: return 'chorus'
        return 'outro'

    mel_a = [
        (0, 0.0, 69, 1.0), (0, 1.0, 74, 0.5), (0, 1.5, 77, 1.0), (0, 2.5, 76, 0.5), (0, 3.0, 74, 1.0),
        (1, 0.0, 74, 1.5), (1, 1.5, 70, 0.5), (1, 2.0, 74, 1.0), (1, 3.0, 77, 1.0),
        (2, 0.0, 76, 1.0), (2, 1.0, 72, 0.5), (2, 1.5, 77, 1.0), (2, 2.5, 76, 0.5), (2, 3.0, 72, 1.0),
        (3, 0.0, 74, 1.5), (3, 1.5, 71, 0.5), (3, 2.0, 74, 1.0), (3, 3.0, 79, 1.0),
        (4, 0.0, 81, 1.0), (4, 1.0, 77, 0.5), (4, 1.5, 74, 1.0), (4, 2.5, 77, 0.5), (4, 3.0, 76, 1.0),
        (5, 0.0, 74, 1.5), (5, 1.5, 70, 0.5), (5, 2.0, 74, 1.0), (5, 3.0, 77, 0.75),
        (6, 0.0, 72, 1.0), (6, 1.0, 76, 0.5), (6, 1.5, 79, 0.75), (6, 2.25, 77, 0.5), (6, 2.75, 76, 0.5), (6, 3.25, 72, 0.75),
        (7, 0.0, 74, 1.25), (7, 1.25, 71, 0.5), (7, 1.75, 74, 0.5), (7, 2.25, 72, 0.5), (7, 2.75, 74, 1.25),
    ]
    mel_b = [
        (0, 0.0, 81, 1.0), (0, 1.0, 84, 0.5), (0, 1.5, 86, 1.0), (0, 2.5, 84, 0.5), (0, 3.0, 81, 1.0),
        (1, 0.0, 82, 1.0), (1, 1.0, 77, 0.5), (1, 1.5, 81, 0.75), (1, 2.25, 82, 0.5), (1, 2.75, 84, 1.0),
        (2, 0.0, 84, 1.0), (2, 1.0, 81, 0.5), (2, 1.5, 77, 1.0), (2, 2.5, 81, 0.5), (2, 3.0, 84, 1.0),
        (3, 0.0, 86, 1.0), (3, 1.0, 84, 0.5), (3, 1.5, 81, 0.75), (3, 2.25, 79, 0.5), (3, 2.75, 81, 1.25),
        (4, 0.0, 81, 0.75), (4, 0.75, 84, 0.75), (4, 1.5, 86, 0.75), (4, 2.25, 89, 0.75), (4, 3.0, 86, 1.0),
        (5, 0.0, 84, 0.75), (5, 0.75, 82, 0.5), (5, 1.25, 81, 0.5), (5, 1.75, 82, 0.75), (5, 2.5, 84, 0.5), (5, 3.0, 82, 1.0),
        (6, 0.0, 81, 1.0), (6, 1.0, 84, 0.5), (6, 1.5, 86, 0.75), (6, 2.25, 84, 0.5), (6, 2.75, 81, 0.75), (6, 3.5, 79, 0.5),
        (7, 0.0, 81, 1.0), (7, 1.0, 79, 0.5), (7, 1.5, 77, 0.5), (7, 2.0, 79, 0.5), (7, 2.5, 81, 1.5),
    ]

    for b in range(total_bars):
        t0 = b * bar
        k = kind(b)
        ci = b % 4
        chord, root = chords[ci]
        # --- гитара: арпеджио / боем
        if k in ('intro', 'verse', 'outro', 'chorus'):
            seq = [0, 1, 2, 3, 2, 1, 2, 3]
            for j in range(8):
                m = chord[seq[j]] + (12 if j in (0, 4) else 0)
                sig = ks_pluck(m, beat * 1.15, damp=0.9972, bright=0.58, seed=j + b)
                place(guitar, t0 + j * beat * 0.5, sig, 0.42 if j else 0.5, pan=-0.3 + 0.1 * (j % 3))
            if k == 'chorus':
                for st in (0.0, 1.0, 2.0, 3.0):
                    strum(guitar, t0 + st * beat, [m + 12 for m in chord], beat * 1.2, gain=0.20, down=True, spread=0.016, pan=0.15, seed=b * 7 + int(st * 10))
                strum(guitar, t0 + 1.5 * beat, [m + 12 for m in chord], beat * 0.6, gain=0.13, down=False, spread=0.012, pan=0.15, seed=b * 11 + 3)
                strum(guitar, t0 + 3.5 * beat, [m + 12 for m in chord], beat * 0.6, gain=0.13, down=False, spread=0.012, pan=0.15, seed=b * 11 + 5)
        else:
            # в соло-куплете гитара уходит на второй план
            for j in range(8):
                m = chord[[0, 1, 2, 3, 2, 1, 2, 3][j]]
                sig = ks_pluck(m, beat * 1.1, damp=0.997, bright=0.5, seed=j + b)
                place(guitar, t0 + j * beat * 0.5, sig, 0.34, pan=-0.3)
        # --- бас
        if k == 'chorus':
            for j in range(8):
                m = root if j % 2 == 0 else root + 12
                if j == 7:
                    m = root + 7
                place(bass, t0 + j * beat * 0.5, bass_sig(m, beat * 0.42, bright=0.36), 0.68 if j % 2 == 0 else 0.55)
        elif k in ('verse', 'outro'):
            place(bass, t0, bass_sig(root, beat * 1.8, bright=0.28), 0.72)
            place(bass, t0 + 2.0 * beat, bass_sig(root if ci != 1 else root + 7, beat * 1.2, bright=0.28), 0.62)
            place(bass, t0 + 3.5 * beat, bass_sig(root + 7, beat * 0.45, bright=0.28), 0.46)
        elif k == 'intro':
            place(bass, t0, bass_sig(root, beat * 3.2, bright=0.22), 0.42)
        # --- барабаны
        if k == 'verse':
            kick(drums, t0, 0.55)
            kick(drums, t0 + 2.5 * beat, 0.42)
            rim(drums, t0 + beat, 0.50)
            rim(drums, t0 + 3 * beat, 0.58)
            for j in range(8):
                shaker(drums, t0 + j * beat * 0.5, 0.38 if j % 2 == 0 else 0.26)
        elif k == 'chorus':
            kick(drums, t0, 0.82)
            kick(drums, t0 + 2 * beat, 0.76)
            kick(drums, t0 + 2.75 * beat, 0.36)
            snare(drums, t0 + beat, 0.62)
            snare(drums, t0 + 3 * beat, 0.68)
            for j in range(8):
                if j == 7:
                    hat(drums, t0 + j * beat * 0.5, 0.46, open_=True, pan=0.2)
                else:
                    hat(drums, t0 + j * beat * 0.5, 0.40 if j % 2 == 0 else 0.28, pan=0.2)
                shaker(drums, t0 + j * beat * 0.5, 0.22, pan=-0.25)
        # --- пэд в припевах и интро/аутро
        if k in ('intro', 'outro'):
            sig = pad_chord_sig([m + 12 for m in chord], bar * 0.96, attack=0.6, release=0.8, gain=0.28)
            add_mono(pad, t0, sig, 1.0, 0.0)
        elif k in ('chorus',):
            sig = pad_chord_sig([m + 12 for m in chord], bar * 0.96, attack=0.3, release=0.6, gain=0.40)
            add_mono(pad, t0, sig, 1.0, 0.0)
        elif k == 'verse':
            sig = pad_chord_sig(chord, bar * 0.96, attack=0.45, release=0.6, gain=0.20)
            add_mono(pad, t0, sig, 1.0, 0.0)

    # --- мелодии
    for start in (4, 20, 28):
        for (b, lbeat, m, ld) in mel_a:
            tt = (start + b) * bar + lbeat * beat
            sig = lead_flute_sig(m, ld * beat * 0.95, gain=0.46)
            place(flute, tt, sig, 1.0, pan=0.1)
            if start == 20:
                place(flute, tt + beat * 0.75, sig, 0.16, pan=-0.2)
    for start in (12, 28):
        for (b, lbeat, m, ld) in mel_b:
            tt = (start + b) * bar + lbeat * beat
            sig = lead_flute_sig(m, ld * beat * 0.95, gain=0.58, vib=0.0048)
            place(flute, tt, sig, 1.0, pan=0.12)
            place(flute, tt + beat * 0.75, sig, 0.17, pan=-0.22)
            # подкладка октавой ниже в повторе припева
            if start == 28:
                h = lead_flute_sig(m - 12, ld * beat * 0.95, gain=0.28, vib=0.003)
                place(flute, tt, h, 1.0, pan=-0.15)
    # колокольчики в интро/аутро
    for b in list(range(0, 4)) + list(range(36, 44)):
        t0 = b * bar
        chord, _ = chords[b % 4]
        for j, m in enumerate(chord + [chord[0] + 12]):
            place(bell, t0 + j * beat * 0.5, bell_pluck_sig(m + 24, beat * 0.9, gain=0.32), 1.0, pan=-0.2 + 0.1 * j)

    # --- обработка шин
    drums = fft_filter(drums, hp=35, lp=9000, hp_order=2, lp_order=2, pad=0.05)
    bass = fft_filter(bass, hp=30, lp=520, hp_order=2, lp_order=2, pad=0.05)
    guitar = fft_filter(guitar, hp=95, lp=5200, hp_order=2, lp_order=2, pad=0.05)
    pad = fft_filter(pad, hp=170, lp=2400, hp_order=2, lp_order=2, pad=0.05)
    flute = fft_filter(flute, hp=220, lp=5200, hp_order=2, lp_order=2, pad=0.05)
    bell = fft_filter(bell, hp=350, lp=6500, hp_order=2, lp_order=2, pad=0.05)

    mix = drums * 0.9 + bass * 0.95 + guitar * 0.95 + pad * 0.9 + flute * 1.0 + bell * 0.6
    ir = make_ir(dur=1.9, decay=0.5, seed=27, lp=3800)
    mix = mix + reverb(pad * 0.8 + flute * 0.75 + bell * 0.9 + guitar * 0.25, wet=0.20, ir=ir)
    mix = fade_in(mix, sec(0.02))
    mix = fade_out(mix, sec(0.6))
    return master_chain(mix, hp=42, lp=11200, peak_db=-2.0, target_rms_db=-15.5)


def track_d1():
    """«Дорога»: поп-шансон, 108 BPM, ля минор, гитара + баян. ~89 с."""
    bpm = 108.0
    beat = 60.0 / bpm
    bar = beat * 4.0
    total_bars = 40
    dur = total_bars * bar + 1.0
    drums = stereo_buf(dur)
    bass = stereo_buf(dur)
    guitar = stereo_buf(dur)
    accordion = stereo_buf(dur)
    reeds_bg = stereo_buf(dur)

    chords = [
        ([45, 52, 57, 60, 64], 33),  # Am
        ([50, 57, 62, 65, 69], 38),  # Dm
        ([47, 52, 56, 59, 62], 40),  # E7
        ([45, 52, 57, 60, 64], 33),  # Am
    ]

    def kind(b):
        if b < 4: return 'intro'
        if b < 12: return 'verse'
        if b < 20: return 'chorus'
        if b < 28: return 'verse'
        if b < 36: return 'chorus'
        return 'outro'

    mel = [
        (0, 0.0, 76, 1.0), (0, 1.0, 72, 0.5), (0, 1.5, 69, 1.0), (0, 2.5, 71, 0.5), (0, 3.0, 72, 1.0),
        (1, 0.0, 74, 1.0), (1, 1.0, 77, 0.5), (1, 1.5, 76, 0.5), (1, 2.0, 74, 1.0), (1, 3.0, 72, 0.5), (1, 3.5, 71, 0.5),
        (2, 0.0, 71, 0.75), (2, 0.75, 68, 0.75), (2, 1.5, 71, 0.5), (2, 2.0, 76, 1.0), (2, 3.0, 74, 0.5), (2, 3.5, 72, 0.5),
        (3, 0.0, 69, 1.5), (3, 1.5, 72, 0.5), (3, 2.0, 76, 1.0), (3, 3.0, 69, 1.0),
        (4, 0.0, 76, 0.75), (4, 0.75, 76, 0.25), (4, 1.0, 81, 1.0), (4, 2.0, 79, 0.5), (4, 2.5, 76, 0.5), (4, 3.0, 74, 1.0),
        (5, 0.0, 77, 1.0), (5, 1.0, 76, 0.5), (5, 1.5, 74, 0.5), (5, 2.0, 72, 1.0), (5, 3.0, 74, 0.5), (5, 3.5, 76, 0.5),
        (6, 0.0, 77, 0.5), (6, 0.5, 76, 0.5), (6, 1.0, 74, 0.5), (6, 1.5, 71, 0.5), (6, 2.0, 72, 0.5), (6, 2.5, 68, 0.5), (6, 3.0, 71, 1.0),
        (7, 0.0, 69, 2.0), (7, 2.0, 72, 0.5), (7, 2.5, 71, 0.5), (7, 3.0, 69, 1.0),
    ]

    for b in range(total_bars):
        t0 = b * bar
        k = kind(b)
        ci = b % 4
        chord, root = chords[ci]
        # --- гитара: «восьмёрками» вниз-вверх
        if k != 'intro' or True:
            g = 0.46 if k in ('verse', 'chorus', 'intro') else 0.40
            for j in range(8):
                down = (j % 2 == 0)
                tt = t0 + j * beat * 0.5 + (0.03 if not down else 0.0)
                gv = g if down else g * 0.62
                if k == 'outro' and b >= 38 and j % 2 == 1:
                    continue
                strum(guitar, tt, chord, beat * 0.62, gain=gv, down=down, spread=0.014, pan=-0.28, seed=b * 13 + j)
        # --- бас
        if k in ('verse', 'chorus', 'outro'):
            place(bass, t0, bass_sig(root, beat * 1.6, bright=0.30), 0.76)
            place(bass, t0 + 1.5 * beat, bass_sig(root + 7, beat * 0.5, bright=0.28), 0.55)
            place(bass, t0 + 2.0 * beat, bass_sig(root, beat * 1.0, bright=0.30), 0.70)
            if k == 'chorus':
                place(bass, t0 + 3.0 * beat, bass_sig(root + 7, beat * 0.5, bright=0.28), 0.58)
                place(bass, t0 + 3.5 * beat, bass_sig(root + 12, beat * 0.45, bright=0.26), 0.50)
            else:
                place(bass, t0 + 3.5 * beat, bass_sig(root + 7, beat * 0.45, bright=0.26), 0.48)
        # --- барабаны
        if k in ('verse', 'chorus', 'outro'):
            kick(drums, t0, 0.78)
            kick(drums, t0 + 2 * beat, 0.70)
            if k == 'chorus':
                kick(drums, t0 + 1.5 * beat, 0.36)
                snare(drums, t0 + beat, 0.55)
                snare(drums, t0 + 3 * beat, 0.62)
                for j in range(8):
                    if j == 3 or j == 7:
                        hat(drums, t0 + j * beat * 0.5, 0.42, open_=True, pan=0.2)
                    else:
                        hat(drums, t0 + j * beat * 0.5, 0.34, pan=0.2)
                    shaker(drums, t0 + j * beat * 0.5, 0.24, pan=-0.3)
            else:
                rim(drums, t0 + beat, 0.52)
                rim(drums, t0 + 3 * beat, 0.58)
                for j in range(8):
                    hat(drums, t0 + j * beat * 0.5, 0.22 if j % 2 == 0 else 0.16, pan=0.2)
                    shaker(drums, t0 + j * beat * 0.5, 0.30 if j % 2 == 0 else 0.20, pan=-0.28)
        elif k == 'intro' and b >= 2:
            kick(drums, t0, 0.62)
            rim(drums, t0 + 3 * beat, 0.42)
            for j in range(8):
                shaker(drums, t0 + j * beat * 0.5, 0.28, pan=-0.28)
        # баян: аккорды-подкладки на 2 и 4 в припеве
        if k == 'chorus':
            for off in (1.0, 3.0):
                sig = reed_chord_sig([m + 12 for m in chord[:4]], beat * 0.34, gain=0.36)
                add_mono(reeds_bg, t0 + off * beat, sig, 1.0, pan=0.22)
        if k == 'intro' and b == 3:
            for j, (bt, m, ld) in enumerate([(2.0, 69, 0.5), (2.5, 72, 0.5), (3.0, 76, 0.5), (3.5, 81, 0.5)]):
                add_mono(accordion, t0 + bt * beat, reed_lead_sig(m, ld * beat, gain=0.42), 1.0, pan=-0.1)

    # --- мелодия баяна в припевах
    for start in (12, 28):
        for (b, lbeat, m, ld) in mel:
            tt = (start + b) * bar + lbeat * beat
            sig = reed_lead_sig(m, ld * beat * 0.95, gain=0.55)
            add_mono(accordion, tt, sig, 1.0, pan=-0.12)
            if start == 28:
                add_mono(accordion, tt, reed_lead_sig(m - 12, ld * beat * 0.95, gain=0.22, vib=0.003), 1.0, pan=0.25)
    # короткие подыгрыши баяна во втором куплете
    for b in range(20, 28):
        if b % 2 == 1:
            t0 = b * bar
            for bt, m, ld in [(2.0, 69, 0.5), (2.5, 72, 0.5), (3.0, 76, 0.5)]:
                add_mono(accordion, t0 + bt * beat, reed_lead_sig(m, ld * beat, gain=0.26), 1.0, pan=-0.12)
    # аутро: завершающая фраза баяна
    for (bt, m, ld) in [(0.0, 76, 1.0), (1.0, 74, 0.5), (1.5, 72, 0.5), (2.0, 69, 1.8)]:
        add_mono(accordion, 36 * bar + bt * beat, reed_lead_sig(m, ld * beat, gain=0.42), 1.0, pan=-0.12)

    # --- обработка шин
    drums = fft_filter(drums, hp=35, lp=8500, hp_order=2, lp_order=2, pad=0.05)
    bass = fft_filter(bass, hp=30, lp=480, hp_order=2, lp_order=2, pad=0.05)
    guitar = fft_filter(guitar, hp=100, lp=5200, hp_order=2, lp_order=2, pad=0.05)
    accordion = fft_filter(accordion + reeds_bg, hp=170, lp=3700, hp_order=2, lp_order=2, pad=0.05)

    mix = drums * 0.88 + bass * 0.92 + guitar * 1.0 + accordion * 0.95
    ir = make_ir(dur=1.4, decay=0.32, seed=31, lp=3600)
    mix = mix + reverb(accordion * 0.7 + guitar * 0.25, wet=0.15, ir=ir)
    mix = fade_in(mix, sec(0.02))
    mix = fade_out(mix, sec(0.7))
    return master_chain(mix, hp=42, lp=11000, peak_db=-2.0, target_rms_db=-15.2)


def track_d2():
    """«Дорога»: лирический шансон, 92 BPM, ре минор, гитара + баян. ~104 с."""
    bpm = 92.0
    beat = 60.0 / bpm
    bar = beat * 4.0
    total_bars = 40
    dur = total_bars * bar + 1.2
    drums = stereo_buf(dur)
    bass = stereo_buf(dur)
    guitar = stereo_buf(dur)
    accordion = stereo_buf(dur)
    pad = stereo_buf(dur)

    chords = [
        ([50, 57, 62, 65, 69], 38),  # Dm
        ([43, 50, 55, 58, 62], 43),  # Gm
        ([45, 52, 57, 61, 64], 45),  # A7
        ([50, 57, 62, 65, 69], 38),  # Dm
    ]

    def kind(b):
        if b < 4: return 'intro'
        if b < 12: return 'verse'
        if b < 20: return 'chorus'
        if b < 28: return 'verse'
        if b < 36: return 'chorus'
        return 'outro'

    mel = [
        (0, 0.0, 69, 1.0), (0, 1.0, 74, 1.0), (0, 2.0, 77, 0.75), (0, 2.75, 76, 0.25), (0, 3.0, 74, 1.0),
        (1, 0.0, 70, 1.5), (1, 1.5, 74, 0.5), (1, 2.0, 79, 1.0), (1, 3.0, 77, 0.5), (1, 3.5, 74, 0.5),
        (2, 0.0, 76, 1.0), (2, 1.0, 73, 0.5), (2, 1.5, 76, 0.75), (2, 2.25, 79, 0.75), (2, 3.0, 76, 0.5), (2, 3.5, 73, 0.5),
        (3, 0.0, 74, 1.5), (3, 1.5, 69, 0.5), (3, 2.0, 74, 1.0), (3, 3.0, 77, 1.0),
        (4, 0.0, 81, 1.0), (4, 1.0, 77, 0.5), (4, 1.5, 74, 0.75), (4, 2.25, 77, 0.75), (4, 3.0, 76, 1.0),
        (5, 0.0, 74, 0.5), (5, 0.5, 70, 0.5), (5, 1.0, 74, 0.75), (5, 1.75, 79, 0.75), (5, 2.5, 77, 0.5), (5, 3.0, 74, 1.0),
        (6, 0.0, 76, 0.75), (6, 0.75, 79, 0.75), (6, 1.5, 76, 0.5), (6, 2.0, 73, 0.75), (6, 2.75, 76, 0.5), (6, 3.25, 73, 0.75),
        (7, 0.0, 74, 1.5), (7, 1.5, 69, 0.5), (7, 2.0, 74, 1.5),
    ]

    for b in range(total_bars):
        t0 = b * bar
        k = kind(b)
        ci = b % 4
        chord, root = chords[ci]
        # --- гитарный перебор
        seq = [0, 1, 2, 3, 4, 3, 2, 1]
        for j in range(8):
            m = chord[seq[j]] + (12 if j in (0, 4) else 0)
            sig = ks_pluck(m, beat * 1.25, damp=0.9975, bright=0.55, seed=j * 3 + b)
            place(guitar, t0 + j * beat * 0.5, sig, 0.46 if j in (0, 4) else 0.36, pan=-0.25 + 0.08 * (j % 3))
        if k == 'chorus':
            for st in (0.0, 2.0):
                strum(guitar, t0 + st * beat, [m + 12 for m in chord[:4]], beat * 1.6, gain=0.22, down=True, spread=0.018, pan=0.12, seed=b * 5 + int(st))
            strum(guitar, t0 + 1.5 * beat, [m + 12 for m in chord[:4]], beat * 0.7, gain=0.14, down=False, spread=0.014, pan=0.12, seed=b * 5 + 3)
            strum(guitar, t0 + 3.5 * beat, [m + 12 for m in chord[:4]], beat * 0.7, gain=0.14, down=False, spread=0.014, pan=0.12, seed=b * 5 + 4)
        # --- бас
        if k in ('verse', 'chorus', 'outro'):
            place(bass, t0, bass_sig(root, beat * 1.8, bright=0.25), 0.74)
            place(bass, t0 + 2.0 * beat, bass_sig(root if ci != 1 else root + 7, beat * 1.2, bright=0.25), 0.64)
            if k == 'chorus':
                place(bass, t0 + 3.5 * beat, bass_sig(root + 7, beat * 0.45, bright=0.25), 0.48)
        # --- барабаны
        if k == 'verse':
            for j in range(8):
                shaker(drums, t0 + j * beat * 0.5, 0.34 if j % 2 == 0 else 0.22, pan=-0.28)
            kick(drums, t0, 0.40)
        elif k == 'chorus':
            kick(drums, t0, 0.72)
            kick(drums, t0 + 2.5 * beat, 0.48)
            rim(drums, t0 + beat, 0.50)
            rim(drums, t0 + 3 * beat, 0.56)
            for j in range(8):
                shaker(drums, t0 + j * beat * 0.5, 0.36 if j % 2 == 0 else 0.24, pan=-0.28)
                hat(drums, t0 + j * beat * 0.5, 0.24 if j % 2 == 0 else 0.16, pan=0.2)
        # --- струнный пэд (тихий)
        if k in ('intro', 'outro'):
            add_mono(pad, t0, pad_chord_sig([m + 12 for m in chord[:4]], bar * 0.95, attack=0.5, release=0.7, gain=0.26), 1.0, 0.0)
        elif k == 'chorus':
            add_mono(pad, t0, pad_chord_sig([m + 12 for m in chord[:4]], bar * 0.95, attack=0.35, release=0.6, gain=0.38), 1.0, 0.0)
        elif k == 'verse':
            add_mono(pad, t0, pad_chord_sig(chord[:4], bar * 0.95, attack=0.5, release=0.6, gain=0.18), 1.0, 0.0)

    for start in (12, 28):
        for (b, lbeat, m, ld) in mel:
            tt = (start + b) * bar + lbeat * beat
            sig = reed_lead_sig(m, ld * beat * 0.95, gain=0.55, vib=0.0052)
            add_mono(accordion, tt, sig, 1.0, pan=-0.12)
            if start == 28:
                add_mono(accordion, tt, reed_lead_sig(m - 12, ld * beat * 0.95, gain=0.22, vib=0.004), 1.0, pan=0.24)
    for b in (22, 24, 26):
        t0 = b * bar
        for bt, m, ld in [(2.0, 69, 0.5), (2.5, 74, 0.5), (3.0, 77, 0.75)]:
            add_mono(accordion, t0 + bt * beat, reed_lead_sig(m, ld * beat, gain=0.26), 1.0, pan=-0.12)
    for bt, m, ld in [(0.0, 74, 1.0), (1.0, 76, 0.5), (1.5, 77, 0.5), (2.0, 74, 1.8)]:
        add_mono(accordion, 36 * bar + bt * beat, reed_lead_sig(m, ld * beat, gain=0.40), 1.0, pan=-0.12)

    drums = fft_filter(drums, hp=35, lp=8200, hp_order=2, lp_order=2, pad=0.05)
    bass = fft_filter(bass, hp=30, lp=460, hp_order=2, lp_order=2, pad=0.05)
    guitar = fft_filter(guitar, hp=95, lp=5200, hp_order=2, lp_order=2, pad=0.05)
    accordion = fft_filter(accordion, hp=170, lp=3600, hp_order=2, lp_order=2, pad=0.05)
    pad = fft_filter(pad, hp=150, lp=2200, hp_order=2, lp_order=2, pad=0.05)

    mix = drums * 0.84 + bass * 0.92 + guitar * 1.0 + accordion * 0.95 + pad * 0.9
    ir = make_ir(dur=1.6, decay=0.4, seed=37, lp=3600)
    mix = mix + reverb(accordion * 0.7 + pad * 0.7 + guitar * 0.25, wet=0.17, ir=ir)
    mix = fade_in(mix, sec(0.02))
    mix = fade_out(mix, sec(0.7))
    return master_chain(mix, hp=42, lp=10800, peak_db=-2.0, target_rms_db=-15.4)


# ================================================================ ДЖИНГЛЫ
def jingle_zarya():
    """Яркая поп-заставка «Заря 88.4 FM», ~3.6 с."""
    dur = 3.7
    buf = stereo_buf(dur)
    beat = 0.26
    notes = [(0.00, 72, 0.42), (0.11, 76, 0.42), (0.22, 79, 0.42), (0.33, 84, 0.55), (0.52, 84, 0.45), (0.64, 79, 0.4), (0.78, 84, 1.2)]
    for (t, m, d) in notes:
        sig = lead_saw_sig(m, d, 1.0, vib=0.002)
        place(buf, t + 0.12, sig, 0.55, pan=-0.1)
        place(buf, t + 0.14, lead_saw_sig(m - 12, d, 1.0, vib=0.0, wave='square'), 0.34, pan=0.2)
        place(buf, t + 0.12 + 0.19, sig, 0.16, pan=0.3)
    # финальный аккорд
    for m in (60, 64, 67, 72, 76):
        place(buf, 1.18, lead_saw_sig(m, 1.25, 1.0, vib=0.002, wave='saw'), 0.26, pan=(m - 68) / 12.0)
    for m in (48, 60, 64, 67):
        place(buf, 1.18, pad_chord_sig([m], 1.25, attack=0.04, release=0.9, gain=0.34), 1.0, 0.0)
    # бочка, клэп, тарелка
    for t, g in ((0.12, 0.7), (0.52, 0.6), (1.18, 0.95)):
        kick(buf, t, g)
    snare(buf, 0.36, 0.42)
    snare(buf, 0.52, 0.5)
    clap(buf, 1.18, 0.55)
    # шумовой «взлёт» к финалу
    n = sec(0.55)
    t = np.arange(n) / SR
    rng = np.random.default_rng(5)
    sweep = rng.standard_normal(n) * (t / 0.55) ** 2.5
    sweep = fft_filter(sweep, hp=1500, lp=8000, hp_order=2, lp_order=2, pad=0.01)
    place(buf, 1.18 - 0.55, sweep, 0.28, pan=0.0)
    buf = fft_filter(buf, hp=60, lp=9000, hp_order=2, lp_order=2, pad=0.05)
    ir = make_ir(dur=1.3, decay=0.28, seed=41, lp=4500)
    buf = buf + reverb(buf, wet=0.15, ir=ir)
    buf = fade_out(fade_in(buf, sec(0.01)), sec(0.5))
    return master_chain(buf, hp=50, lp=9500, peak_db=-2.0, target_rms_db=-14.5)


def jingle_doroga():
    """Заставка «Дорожная волна 103.7 FM»: гитара + баян, ~3.8 с."""
    dur = 3.9
    buf = stereo_buf(dur)
    guitar = stereo_buf(dur)
    accord = stereo_buf(dur)
    chords = [[43, 50, 55, 59, 62], [48, 52, 55, 60, 64], [50, 54, 57, 62, 66], [43, 50, 55, 59, 62]]
    for i, ch in enumerate(chords):
        t = 0.08 + i * 0.27
        strum(guitar, t, ch, 0.55, gain=0.55 if i < 3 else 0.65, down=True, spread=0.013, pan=-0.2, seed=i)
        if i < 3:
            strum(guitar, t + 0.13, ch, 0.3, gain=0.3, down=False, spread=0.011, pan=-0.2, seed=i + 9)
    strum(guitar, 1.17, chords[3] + [67], 1.9, gain=0.62, down=True, spread=0.016, pan=-0.2, seed=21)
    # мотив баяна: соль-мажор
    for (t, m, d) in [(0.08, 67, 0.2), (0.28, 71, 0.2), (0.50, 74, 0.25), (0.78, 72, 0.2), (0.97, 71, 0.5), (1.17, 67, 0.4), (1.55, 74, 1.2)]:
        add_mono(accord, t, reed_lead_sig(m, d, gain=0.55), 1.0, pan=0.12)
    for (t, ch) in ((0.08, [55, 59, 62]), (1.17, [55, 59, 62, 67])):
        add_mono(accord, t, reed_chord_sig(ch, 0.45 if t < 1 else 1.3, gain=0.28), 1.0, pan=0.22)
    kick(buf, 0.08, 0.55)
    kick(buf, 1.17, 0.85)
    rim(buf, 0.53, 0.55)
    rim(buf, 1.44, 0.5)
    snare(buf, 1.17, 0.45)
    guitar = fft_filter(guitar, hp=95, lp=5200, hp_order=2, lp_order=2, pad=0.05)
    accord = fft_filter(accord, hp=170, lp=3600, hp_order=2, lp_order=2, pad=0.05)
    buf += guitar * 1.0 + accord * 0.95
    ir = make_ir(dur=1.3, decay=0.3, seed=43, lp=3600)
    buf = buf + reverb(guitar * 0.3 + accord * 0.6, wet=0.15, ir=ir)
    buf = fade_out(fade_in(buf, sec(0.01)), sec(0.55))
    return master_chain(buf, hp=45, lp=9000, peak_db=-2.0, target_rms_db=-14.8)


# ================================================================ СИНТЕЗ (режим music)
def make_music():
    print("[music] z1: ночной экспресс (Заря)")
    z1 = track_z1()
    write_stereo_wav(os.path.join(TRACK_DIR, 'z1_pop_dance.wav'), z1)
    print("   dur=%.1f s  rms=%.1f dB  peak=%.1f dB" % (len(z1) / SR, lin_to_db(rms(z1)), lin_to_db(peak(z1))))
    print("[music] z2: снег на ладонях (Заря)")
    z2 = track_z2()
    write_stereo_wav(os.path.join(TRACK_DIR, 'z2_pop_ballad.wav'), z2)
    print("   dur=%.1f s  rms=%.1f dB  peak=%.1f dB" % (len(z2) / SR, lin_to_db(rms(z2)), lin_to_db(peak(z2))))
    print("[music] d1: дорога дальняя (Дорога)")
    d1 = track_d1()
    write_stereo_wav(os.path.join(TRACK_DIR, 'd1_shanson.wav'), d1)
    print("   dur=%.1f s  rms=%.1f dB  peak=%.1f dB" % (len(d1) / SR, lin_to_db(rms(d1)), lin_to_db(peak(d1))))
    print("[music] d2: огни родного дома (Дорога)")
    d2 = track_d2()
    write_stereo_wav(os.path.join(TRACK_DIR, 'd2_shanson_lyric.wav'), d2)
    print("   dur=%.1f s  rms=%.1f dB  peak=%.1f dB" % (len(d2) / SR, lin_to_db(rms(d2)), lin_to_db(peak(d2))))
    print("[music] jingles")
    jz = jingle_zarya()
    write_stereo_wav(os.path.join(TRACK_DIR, 'jingle_zarya.wav'), jz)
    jd = jingle_doroga()
    write_stereo_wav(os.path.join(TRACK_DIR, 'jingle_doroga.wav'), jd)
    print("   jz=%.1f s jd=%.1f s" % (len(jz) / SR, len(jd) / SR))


# ================================================================ ОЗВУЧКА (Silero v5 + SSML)
ZARYA_SPEAKER = "baya"      # ведущая «Зари» Алина — живой, энергичный женский голос
DOROGA_SPEAKER = "eugene"   # ведущий «Дороги» — спокойный тёплый мужской голос
EMPTY_SPEAKER = "aidar"     # «числа» на пустой частоте — низкий мужской голос


def _fast(s):
    return '<prosody rate="fast">%s</prosody>' % s


def _med(s):
    return '<prosody rate="medium">%s</prosody>' % s


def _slow(s):
    return '<prosody rate="slow">%s</prosody>' % s


def _br(ms):
    return '<break time="%dms"/>' % ms


def _speak(*parts):
    return '<speak>' + ''.join(parts) + '</speak>'


ZARYA_LINES = [
    ("z_ident", _speak(_fast("Восемьдесят восемь и четыре эф-эм!"), _br(160),
                       _med("Радио «Заря» — музыка большого города!"))),
    ("z_link1", _speak(_fast("Добрый вечер! В эфире «Заря», и это лучшая музыка для тех, кто ещё не дома."), _br(170),
                       _med("С вами Алина — оставайтесь на волне восемьдесят восемь и четыре!"))),
    ("z_link2", _speak(_fast("Кстати, о погоде:"), _br(140),
                       _med("в Нижних Соснах минус двенадцать, снег."), _br(180),
                       _fast("На трассе гололёд, так что, водители, не гоните:"), _br(120),
                       _med("музыка подождёт, а вы — нет!"))),
    ("z_ad1", _speak(_fast("Магазин «Продукты» в Нижних Соснах!"), _br(130),
                     _med("Свежий хлеб, молоко, тушёнка и горячий чай — всё, что нужно после долгой дороги."), _br(150),
                     _fast("Ждём вас каждый день до полуночи!"))),
    ("z_link3", _speak(_fast("А сейчас — новый хит этой зимы!"), _br(150),
                       _med("Радио «Заря», восемьдесят восемь и четыре эф-эм!"))),
]
DOROGA_LINES = [
    ("d_ident", _speak(_med("Сто три и семь эф-эм!"), _br(170),
                       _fast("«Дорожная волна» — с нами за рулём веселее!"))),
    ("d_link1", _speak(_med("Здравствуйте, уважаемые водители!"), _br(170),
                       _med("На связи «Дорожная волна»."), _br(180),
                       _med("Желаем вам ровной дороги и хорошего настроения."), _br(220),
                       _slow("А если устали — притормозите да отдохните:"), _br(130),
                       _med("дома-то заждались!"))),
    ("d_link2", _speak(_med("Внимание на трассу:"), _br(170),
                       _med("на переезде перед Нижними Соснами сейчас идёт состав."), _br(210),
                       _med("Кто торопится — лучше не торопиться."), _br(150),
                       _fast("Лучше послушайте хорошую песню!"))),
    ("d_ad1", _speak(_fast("Шиномонтаж «Колесо» у самого переезда!"), _br(150),
                     _med("Замена колёс, балансировка, подкачка — от ста пятидесяти рублей."), _br(180),
                     _med("Работаем круглосуточно, горячий чай — бесплатно!"))),
    ("d_link3", _speak(_med("Передаём большой привет всем, кто сейчас в пути!"), _br(180),
                       _med("Хорошей смены, мужики, и сухого асфальта —"), _br(140),
                       _slow("хотя какой там асфальт, зима!"))),
]

_EMPTY_WORDS = ["семь", "четыре", "ноль", "девять", "один", "три", "восемь", "два", "пять",
                "шесть", "ноль", "четыре", "семь", "девять", "один", "два", "ноль", "восемь", "три"]
EMPTY_SSML = _speak(*[p for w in _EMPTY_WORDS for p in (_slow(w + "..."), _br(270))])


def gen_voices():
    """Синтез ведущих и рекламы через Silero v5 (SSML) + студийная обработка."""
    jobs = []
    order = []
    for name, ssml in ZARYA_LINES:
        jobs.append({"speaker": ZARYA_SPEAKER, "ssml": ssml})
        order.append((name, ZARYA_SPEAKER))
    for name, ssml in DOROGA_LINES:
        jobs.append({"speaker": DOROGA_SPEAKER, "ssml": ssml})
        order.append((name, DOROGA_SPEAKER))
    raws = run_silero_jobs(jobs, tag="radio_hosts")
    voices = {}
    for i, ((name, spk), raw) in enumerate(zip(order, raws)):
        y = process_host_fm(raw, rms_db=-15.8 if spk == ZARYA_SPEAKER else -15.6, seed=300 + i)
        write_wav(os.path.join(VOICE_DIR, name + '.wav'), y, SR)
        voices[name] = y
        print("[voice] %-8s %-6s %.2f s  rms=%.1f dB  peak=%.1f dB" % (
            name, spk, len(y) / SR, lin_to_db(rms(y)), lin_to_db(peak(y))))
    return voices


# ================================================================ ЭФИРНЫЕ ПОДЛОЖКИ ПОД РАЗГОВОР
def _bed_zarya(dur_s):
    bpm = 122.0
    beat = 60.0 / bpm
    bar = beat * 4.0
    buf = stereo_buf(dur_s + bar)
    chords = [([57, 60, 64, 69], 33), ([53, 57, 60, 65], 29), ([48, 52, 55, 60], 36), ([55, 59, 62, 67], 31)]
    nbars = int(np.ceil(dur_s / bar)) + 1
    drums = stereo_buf(dur_s + bar)
    for b in range(nbars):
        t0 = b * bar
        ch, root = chords[b % 4]
        for q in range(4):
            kick(drums, t0 + q * beat, 0.42)
        for q in (1, 3):
            clap(drums, t0 + q * beat, 0.28)
        for k in range(8):
            hat(drums, t0 + k * beat * 0.5, 0.25 if k % 2 == 0 else 0.18, pan=0.2)
            place(buf, t0 + k * beat * 0.5, bass_sig(root if k % 2 == 0 else root + 12, beat * 0.36, bright=0.3), 0.40)
        add_mono(buf, t0, pad_chord_sig(ch, bar * 0.95, attack=0.12, release=0.3, gain=0.42), 1.0, 0.0)
        for k in range(8):
            m = ch[[0, 1, 2, 3, 2, 1, 2, 3][k]] + 24
            place(buf, t0 + k * beat * 0.25, bell_pluck_sig(m, beat * 0.4, gain=0.30), 1.0, pan=0.3 if k % 2 else -0.3)
    buf = fft_filter(buf, hp=160, lp=3200, hp_order=2, lp_order=2, pad=0.05)
    drums = fft_filter(drums, hp=35, lp=8000, hp_order=2, lp_order=2, pad=0.05)
    out = buf + drums * 0.85
    return out[:sec(dur_s)]


def _bed_doroga(dur_s):
    bpm = 108.0
    beat = 60.0 / bpm
    bar = beat * 4.0
    nbars = int(np.ceil(dur_s / bar)) + 1
    buf = stereo_buf(dur_s + bar)
    g = stereo_buf(dur_s + bar)
    ab = stereo_buf(dur_s + bar)
    d = stereo_buf(dur_s + bar)
    chords = [([45, 52, 57, 60, 64], 33), ([50, 57, 62, 65, 69], 38), ([47, 52, 56, 59, 62], 40), ([45, 52, 57, 60, 64], 33)]
    for b in range(nbars):
        t0 = b * bar
        ch, root = chords[b % 4]
        for j in range(8):
            down = j % 2 == 0
            strum(g, t0 + j * beat * 0.5 + (0.03 if not down else 0.0), ch, beat * 0.6, gain=0.42 if down else 0.26,
                  down=down, spread=0.014, pan=-0.25, seed=b * 9 + j)
        place(buf, t0, bass_sig(root, beat * 1.5, bright=0.28), 0.62)
        place(buf, t0 + 2.0 * beat, bass_sig(root, beat * 1.2, bright=0.28), 0.56)
        kick(d, t0, 0.5)
        kick(d, t0 + 2 * beat, 0.45)
        rim(d, t0 + beat, 0.36)
        rim(d, t0 + 3 * beat, 0.40)
        for j in range(8):
            shaker(d, t0 + j * beat * 0.5, 0.26 if j % 2 == 0 else 0.17, pan=-0.25)
        if b % 2 == 1:
            add_mono(ab, t0 + 2.0 * beat, reed_chord_sig([m + 12 for m in ch[:3]], beat * 0.5, gain=0.26), 1.0, pan=0.2)
    g = fft_filter(g, hp=95, lp=4800, hp_order=2, lp_order=2, pad=0.05)
    buf = fft_filter(buf, hp=30, lp=460, hp_order=2, lp_order=2, pad=0.05)
    ab = fft_filter(ab, hp=170, lp=3400, hp_order=2, lp_order=2, pad=0.05)
    d = fft_filter(d, hp=35, lp=8000, hp_order=2, lp_order=2, pad=0.05)
    return (g * 1.0 + buf * 0.9 + ab * 0.8 + d * 0.8)[:sec(dur_s)]


def _fit_bed(bed, dur_s, rms_db=-22.5):
    n = sec(dur_s)
    if len(bed) < n:
        reps = int(np.ceil(n / len(bed)))
        bed = np.tile(bed, (reps, 1))
    y = bed[:n].copy()
    y = normalize_rms(y, rms_db)
    nf = min(sec(0.35), n // 4)
    y[:nf] *= np.linspace(0.0, 1.0, nf)[:, None]
    y[-nf:] *= np.linspace(1.0, 0.0, nf)[:, None]
    return y


# ================================================================ СБОРКА ЭФИРА
def _load_track(name):
    x, sr, ch = read_wav(os.path.join(TRACK_DIR, name))
    if sr != SR:
        x = resample_fft(x, sr, SR)
    if ch == 1:
        x = np.stack([x, x], axis=1)
    return x


def _load_jingle(name):
    return _load_track(name + '.wav')


class Broadcast:
    def __init__(self, bed_fn):
        self.parts = []
        self.t = 0.0
        self.bed_fn = bed_fn

    def add_jingle(self, jingle, voice, voff=0.55, gap=0.32):
        self.parts.append(('audio', self.t, jingle, 1.0))
        if voice is not None:
            self.parts.append(('mono', self.t + voff, voice, 1.0, 0.0))
            dur = max(len(jingle) / SR, voff + len(voice) / SR + 0.15)
        else:
            dur = len(jingle) / SR
        self.t += dur + gap

    def add_track(self, track, rms_db=-17.0, gap=0.35):
        st = normalize_rms(track, rms_db)
        pk = peak(st)
        cap = db_to_lin(-1.2)
        if pk > cap:
            st = st * (cap / pk)
        self.parts.append(('audio', self.t, st, 1.0))
        self.t += len(st) / SR + gap

    def add_talk(self, voice, bed_rms=-23.0, voff=0.75, gap=0.45):
        dur = voff + len(voice) / SR + 0.65
        bed = _fit_bed(self.bed_fn(dur), dur, bed_rms)
        self.parts.append(('audio', self.t, bed, 1.0))
        self.parts.append(('mono', self.t + voff, voice, 1.0, 0.0))
        self.t += dur + gap

    def render(self):
        total = self.t + 0.5
        buf = stereo_buf(total)
        for p in self.parts:
            if p[0] == 'audio':
                add_stereo(buf, p[1], p[2], p[3])
            else:
                add_mono(buf, p[1], p[2], p[3], p[4])
        return buf[:sec(self.t)]


def radio_chain(x, rms_db=-15.8, peak_db=-1.5, lp=7600.0, hp=62.0, sat=1.06, seed=11):
    """Обработка готового эфира «под FM-приёмник 2000-х»: полоса пошире (7600 Гц),
    лёгкая сатурация, едва заметный шум эфира."""
    y = fft_filter(x, hp=hp, lp=lp, hp_order=2, lp_order=2, pad=0.2)
    # мягкая сатурация (как у перегруженного передатчика/динамика)
    y = normalize_rms(y, -16.0)
    y = np.tanh(sat * y) / sat
    y = fft_filter(y, hp=hp, lp=lp * 1.04, hp_order=2, lp_order=2, pad=0.1)
    # лёгкое сужение стереобазы (у приёмника она уже)
    mid = 0.5 * (y[:, 0] + y[:, 1])
    side = 0.5 * (y[:, 0] - y[:, 1])
    side *= 0.8
    y = np.stack([mid + side, mid - side], axis=1)
    # слабый эфирный шум + редкие щелчки
    rng = np.random.default_rng(seed)
    nz = rng.standard_normal((len(y), 2))
    nz = fft_filter(nz, hp=250, lp=6200, hp_order=2, lp_order=2, pad=0.05)
    nz /= np.maximum(np.sqrt(np.mean(nz * nz, axis=0, keepdims=True)), 1e-9)
    y = y + nz * db_to_lin(-48.5)
    # щелчки (очень редко)
    clicks = np.zeros(len(y))
    for _ in range(max(2, len(y) // (SR * 12))):
        i = int(rng.integers(sec(0.5), max(sec(0.6), len(y) - sec(0.5))))
        clicks[i:i + 20] += rng.uniform(0.05, 0.13) * np.hanning(20)
    y[:, 0] += clicks
    y[:, 1] += clicks * 0.8
    y = normalize_rms(y, rms_db)
    cap = db_to_lin(peak_db)
    if peak(y) > cap:
        y = y * (cap / peak(y))
    y = fade_in(y, sec(0.03))
    y = fade_out(y, sec(0.08))
    return y


def _work_dir_for(name):
    return os.path.join(MIX_DIR, name)


def build_broadcasts():
    tz1 = _load_track('z1_pop_dance.wav')
    tz2 = _load_track('z2_pop_ballad.wav')
    td1 = _load_track('d1_shanson.wav')
    td2 = _load_track('d2_shanson_lyric.wav')
    jz = _load_jingle('jingle_zarya')
    jd = _load_jingle('jingle_doroga')
    voices = {}
    for name in ['z_ident', 'z_link1', 'z_link2', 'z_ad1', 'z_link3', 'd_ident', 'd_link1', 'd_link2', 'd_ad1', 'd_link3']:
        v, sr, ch = read_wav(os.path.join(VOICE_DIR, name + '.wav'))
        voices[name] = np.asarray(v, dtype=np.float64)

    # --- ЗАРЯ 88.4 FM
    z = Broadcast(_bed_zarya)
    z.add_jingle(jz, voices['z_ident'], voff=0.62, gap=0.35)
    z.add_track(tz1, rms_db=-17.0, gap=0.35)
    z.add_talk(voices['z_link1'], bed_rms=-23.5, voff=0.75, gap=0.35)
    z.add_talk(voices['z_ad1'], bed_rms=-22.5, voff=0.75, gap=0.45)
    z.add_jingle(jz[:sec(2.2)] if False else jz, None, gap=0.25)
    z.add_track(tz2, rms_db=-17.0, gap=0.3)
    z.add_talk(voices['z_link2'], bed_rms=-23.5, voff=0.75, gap=0.35)
    z.add_talk(voices['z_link3'], bed_rms=-23.0, voff=0.75, gap=0.5)
    bz = radio_chain(z.render(), seed=101)
    wz = os.path.join(MIX_DIR, 'radio_zarya.wav')
    write_wav(wz, bz, SR)
    print("[mix] Заря: %.1f s  rms=%.1f dB  peak=%.1f dB" % (len(bz) / SR, lin_to_db(rms(bz)), lin_to_db(peak(bz))))

    # --- ДОРОГА 103.7 FM
    d = Broadcast(_bed_doroga)
    d.add_jingle(jd, voices['d_ident'], voff=0.62, gap=0.35)
    d.add_track(td1, rms_db=-16.8, gap=0.35)
    d.add_talk(voices['d_link1'], bed_rms=-24.0, voff=0.75, gap=0.35)
    d.add_talk(voices['d_ad1'], bed_rms=-23.0, voff=0.75, gap=0.45)
    d.add_jingle(jd, None, gap=0.25)
    d.add_track(td2, rms_db=-16.8, gap=0.3)
    d.add_talk(voices['d_link2'], bed_rms=-24.0, voff=0.75, gap=0.35)
    d.add_talk(voices['d_link3'], bed_rms=-23.5, voff=0.75, gap=0.5)
    bd = radio_chain(d.render(), seed=202)
    wd = os.path.join(MIX_DIR, 'radio_doroga.wav')
    write_wav(wd, bd, SR)
    print("[mix] Дорога: %.1f s  rms=%.1f dB  peak=%.1f dB" % (len(bd) / SR, lin_to_db(rms(bd)), lin_to_db(peak(bd))))

    # --- OGG
    os.makedirs(OUT_MUSIC, exist_ok=True)
    for wav, ogg in ((wz, os.path.join(OUT_MUSIC, 'radio_zarya.ogg')), (wd, os.path.join(OUT_MUSIC, 'radio_doroga.ogg'))):
        cmd = [FFMPEG, '-y', '-loglevel', 'error', '-i', wav, '-c:a', 'libvorbis', '-q:a', '5', ogg]
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode != 0:
            raise RuntimeError('ffmpeg failed: ' + r.stderr[-400:])
        print("[mix] wrote", ogg, "%.1f MB" % (os.path.getsize(ogg) / 1048576.0))


EMPTY_TEXT = ("семь... четыре... ноль... девять... один... три... восемь... два... пять... "
              "шесть... ноль... четыре... семь... девять... один... два... ноль... восемь... три...")


def make_empty():
    """«96.6» — пустая частота: эфирный шум, гудение несущей, обрывки чисел."""
    raw = run_silero_jobs([{"speaker": EMPTY_SPEAKER, "ssml": EMPTY_SSML}], tag="empty")[0]
    v = process_dispatch(raw, drive=1.05, noise=0.03, rms_db=-18.0, seed=404, lead=0.0, tail=0.0)
    # эхо, чтобы голос звучал далеко и «плыл»
    venv = v.copy()
    for k in range(1, 5):
        d = sec(0.27 * k)
        if d < len(venv):
            venv[d:] += v[:len(v) - d] * (0.48 ** k)
    dur = 54.0
    buf = stereo_buf(dur)
    rng = np.random.default_rng(409)
    t = np.arange(len(buf)) / SR
    for c in range(2):
        n = rng.standard_normal(len(buf))
        n = fft_filter(n, hp=280, lp=3300, hp_order=2, lp_order=2, pad=0.1)
        lfo = 0.72 + 0.28 * np.sin(2 * np.pi * 0.071 * t + c * 1.3) * np.sin(2 * np.pi * 0.023 * t + 0.7)
        buf[:, c] = n / max(np.sqrt(np.mean(n * n)), 1e-9) * lfo
    buf = normalize_rms(buf, -20.0)
    hum = 0.014 * np.sin(2 * np.pi * 50.0 * t) + 0.007 * np.sin(2 * np.pi * 100.0 * t + 0.4) + 0.004 * np.sin(2 * np.pi * 150.0 * t + 1.1)
    buf[:, 0] += hum
    buf[:, 1] += hum * 0.9
    # короткие сигналы перед «голосом»
    for tt in (3.2, 3.55, 3.9):
        n = sec(0.14)
        tc = np.arange(n) / SR
        beep = np.sin(2 * np.pi * 1020.0 * tc) * np.hanning(n) * 0.10
        place(buf, tt, beep, 1.0, 0.0)
    place(buf, 6.0, venv, 0.95, -0.15)
    for tt in (27.0, 27.35, 27.7):
        n = sec(0.14)
        tc = np.arange(n) / SR
        beep = np.sin(2 * np.pi * 930.0 * tc) * np.hanning(n) * 0.09
        place(buf, tt, beep, 1.0, 0.0)
    place(buf, 30.0, venv, 0.82, 0.2)
    # лёгкая «пропажа сигнала» — провалы громкости
    lfo = 0.82 + 0.18 * np.sin(2 * np.pi * 0.11 * t + 1.0)
    buf *= lfo[:, None]
    buf = radio_chain(buf, rms_db=-18.5, peak_db=-2.5, lp=3600.0, seed=909)
    wav = os.path.join(MIX_DIR, 'radio_empty.wav')
    write_wav(wav, buf, SR)
    ogg = os.path.join(OUT_MUSIC, 'radio_empty.ogg')
    cmd = [FFMPEG, '-y', '-loglevel', 'error', '-i', wav, '-c:a', 'libvorbis', '-q:a', '4', ogg]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError('ffmpeg failed: ' + r.stderr[-400:])
    print("[mix] 96.6 пустая частота: %.1f s  rms=%.1f dB  peak=%.1f dB  -> %.1f MB" % (
        len(buf) / SR, lin_to_db(rms(buf)), lin_to_db(peak(buf)), os.path.getsize(ogg) / 1048576.0))


if __name__ == '__main__':
    mode = sys.argv[1] if len(sys.argv) > 1 else 'all'
    if mode in ('music', 'all'):
        make_music()
    if mode in ('voice', 'all'):
        gen_voices()
    if mode in ('mix', 'all'):
        build_broadcasts()
    if mode in ('empty', 'all'):
        make_empty()
