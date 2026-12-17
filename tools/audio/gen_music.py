#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Генератор музыки для игры «Ночной рейс».

Три трека в стиле «тихое ночное радио»: тёплые пэды, мягкий бас, колокольчиково-
электропианинный лейтмотив с длинным релизом, эхо/реверб, едва заметный винил.

  music_zarya_a.ogg  — ля минор, 66 BPM, 32 такта (16 аккордов по 2 такта), ~116.36 с, луп
  music_zarya_b.ogg  — ре минор, 60 BPM, 24 такта (12 аккордов по 2 такта), 96.0 с, луп
  music_ending.ogg   — тёплый разрешающий пэд Fmaj9 -> Cadd9, плавный спад в тишину, 22.0 с

Пайплайн: синтез (numpy) -> WAV 16-bit stereo 44100 в E:\\temp\\tmp\\opencode\\nr\\music_wav
-> ffmpeg libvorbis -q:a 5 -> OGG в E:\\NightRoute\\assets\\audio\\music.
Лупы строятся циклически (все события, хвосты, реверб, эхо, хорус и шум
заворачиваются по модулю N), поэтому стык бесшовный по построению.

Запуск:  python gen_music.py [--only a,b,ending] [--keep-wav]
"""
import argparse
import os
import subprocess
import sys
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from nr_audio import (SR, write_wav, rms, peak, normalize_peak, db_to_lin, lin_to_db,
                      smoothstep, fft_filter, fft_convolve, loop_seam, stats)

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
MUSIC_DIR = os.path.join(ROOT, 'assets', 'audio', 'music')
TMP_DIR = os.path.join(r'E:\temp\tmp\opencode\nr', 'music_wav')
FFMPEG = r'E:\tools\ffmpeg\bin\ffmpeg.exe'


# ------------------------------------------------------------- помощники ---
def midi_hz(m):
    return 440.0 * 2.0 ** ((float(m) - 69.0) / 12.0)


def pan_lr(pan):
    """Постоянная мощность; pan в [-1..1], центр = 0.707/0.707."""
    ang = (np.clip(pan, -1.0, 1.0) + 1.0) * (np.pi / 4.0)
    return float(np.cos(ang)), float(np.sin(ang))


def add_circ(buf, seg, pos):
    """Круговое добавление сегмента seg в буфер buf (хвост заворачивается)."""
    N = buf.shape[0]
    L = seg.shape[0]
    pos = int(pos) % N
    off = 0
    while off < L:
        room = N - pos
        k = min(room, L - off)
        buf[pos:pos + k] += seg[off:off + k]
        pos = (pos + k) % N
        off += k


def add_lin(buf, seg, pos):
    """Линейное добавление сегмента с обрезкой по границам буфера."""
    N = buf.shape[0]
    pos = int(pos)
    if pos >= N:
        return
    a = max(0, -pos)
    b = min(seg.shape[0], N - pos)
    if b > a:
        buf[pos + a:pos + b] += seg[a:b]


def smooth_noise_lf_circ(rng, N, cycles, phase=0.0, shape=1.0):
    """Плавная периодическая огибающая 0..1 из синусов с целыми циклами за луп."""
    t = np.arange(N) / float(N)
    g = np.zeros(N)
    for k, a in cycles:
        g += a * np.sin(2.0 * np.pi * k * t + rng.uniform(0, 2 * np.pi))
    g = (g - np.mean(g)) / max(np.std(g), 1e-12)
    return 0.5 + 0.5 * np.tanh(shape * g)


# =============================================================== ПЭДЫ =====
def make_pad_table(K, bright, rng, n=4096):
    """Одна волна-«срез» мягкого пилообразного тембра (K гармоник) для интерполяции."""
    u = np.arange(n + 1) / float(n)
    val = np.zeros(n + 1)
    for k in range(1, K + 1):
        a = (bright ** (k - 1)) / (k ** 1.62)
        val += a * np.sin(2.0 * np.pi * k * u + rng.uniform(0, 2 * np.pi))
    val[-1] = val[0]
    return u, val


def synth_pad_chord(notes, chord_dur, attack, release, gain, bright, rng,
                    detune=7.5, spread=0.68, voices=3):
    """Аккорд тёплого пэда: (len(notes)*voices) расстроенных голосов.

    Длина сегмента = chord_dur + release; атака начинается в 0, релиз — в chord_dur.
    Возвращает stereo (L, 2).
    """
    L = int(round((chord_dur + release) * SR))
    t = np.arange(L) / SR
    env = np.ones(L)
    na = int(round(attack * SR))
    na = min(na, L)
    if na > 1:
        k = np.arange(na) / float(na - 1)
        env[:na] = 0.5 - 0.5 * np.cos(np.pi * k)
    nr = int(round(release * SR))
    nr = min(nr, L)
    if nr > 1:
        k = np.arange(nr) / float(nr - 1)
        env[-nr:] *= 0.5 + 0.5 * np.cos(np.pi * k)
    out = np.zeros((L, 2), dtype=np.float64)
    dets = [(-detune, 0), (detune * 0.12, 1), (detune, 2)][:voices]
    inv2pi = 1.0 / (2.0 * np.pi)
    for ni, m in enumerate(notes):
        f0 = midi_hz(m)
        for vi, (det, _) in enumerate(dets):
            f = f0 * 2.0 ** ((det + rng.uniform(-1.3, 1.3)) / 1200.0)
            lfo_f = rng.uniform(0.10, 0.28)          # медленное «дыхание» высоты
            lfo_d = rng.uniform(0.0010, 0.0022)
            lfo_ph = rng.uniform(0, 2 * np.pi)
            # фаза = 2π f (t - d/(2π f_l) cos(2π f_l t + ph))
            ph = 2.0 * np.pi * f * (t - (lfo_d / (2.0 * np.pi * lfo_f)) * np.cos(2.0 * np.pi * lfo_f * t + lfo_ph))
            K = int(min(8, max(2, (2350.0 * bright) / f)))
            tu, tv = make_pad_table(K, bright, rng)
            u = (ph * inv2pi) % 1.0
            s = np.interp(u, tu, tv)
            # лёгкое медленное амплитудное дыхание голоса
            s *= 1.0 + 0.09 * np.sin(2.0 * np.pi * rng.uniform(0.07, 0.19) * t + rng.uniform(0, 2 * np.pi))
            # панорама: голоса расходятся, у соседних нот знак чередуется
            vpos = (vi - (len(dets) - 1) / 2.0) / max(1.0, (len(dets) - 1) / 2.0)
            sign = 1.0 if (ni % 2 == 0) else -1.0
            pan = spread * vpos * sign
            gl, gr = pan_lr(pan)
            out[:, 0] += s * gl
            out[:, 1] += s * gr
    out *= env[:, None] * (gain / float(len(notes)))
    return out


# ================================================================ БАС =====
def synth_bass(midi, dur_s, vel, rng, tail=0.42):
    """Мягкий круглый бас: синус + чуть 2-й/3-й гармоник, плавные атака/релиз."""
    f = midi_hz(midi)
    L = int(round((dur_s + tail) * SR))
    t = np.arange(L) / SR
    env = smoothstep(t / 0.045) * (0.80 + 0.20 * np.exp(-t / 0.9))
    env *= 1.0 - smoothstep((t - dur_s) / tail)
    ph = 2.0 * np.pi * f * t
    s = (np.sin(ph)
         + 0.30 * np.sin(2.0 * ph + 0.3) * np.exp(-t / 1.5)
         + 0.10 * np.sin(3.0 * ph + 0.7) * np.exp(-t / 0.9)
         + 0.035 * np.sin(4.0 * ph + 0.1) * np.exp(-t / 0.6))
    # едва заметное «дыхание» громкости
    s *= 1.0 + 0.035 * np.sin(2.0 * np.pi * 0.6 * t + rng.uniform(0, 2 * np.pi))
    return vel * env * s


# ================================================== ЛЕЙТМОТИВ (EP/БЕЛЛ) ==
def synth_lead(midi, dur_s, vel, rng, rel=2.3, vib_depth=0.0022, fm_i1=0.82,
               fm_i2=0.30, attack=0.010, glass=0.0):
    """Мягкое электропиано/колокольчик: FM 1:2 с затухающим индексом + синус,
    вибрато с задержкой, длинный плавный релиз."""
    f = midi_hz(midi)
    L = int(round((dur_s + rel) * SR))
    t = np.arange(L) / SR
    vr = 4.6 + rng.uniform(-0.25, 0.25)
    vph = rng.uniform(0, 2 * np.pi)
    venv = smoothstep((t - 0.16) / 0.45)
    dphi = 2.0 * np.pi * f * (1.0 + vib_depth * venv * np.sin(2.0 * np.pi * vr * t + vph)) / SR
    ph = np.cumsum(dphi)
    I1 = fm_i1 * (vel ** 0.6) * np.exp(-t / 0.26) + 0.10
    I2 = fm_i2 * np.exp(-t / 0.055)
    car = np.sin(ph + I1 * np.sin(2.0 * ph + 0.25) + I2 * np.sin(3.0 * ph + 0.6))
    s = car + 0.40 * np.sin(ph) + 0.07 * np.sin(2.0 * ph + 0.9) * np.exp(-t / 0.8)
    if glass > 0.0:
        s += glass * np.sin(2.756 * ph + 0.4) * np.exp(-t / 0.40) * np.minimum(1.0, t / 0.004)
    env = smoothstep(t / attack)
    env *= 0.62 + 0.38 * np.exp(-t / 0.85)
    env *= 1.0 - smoothstep((t - dur_s) / rel)
    return vel * env * s


# ================================================= ЭХО / ХОРУС / РЕВЕРБ ===
def echo_circ(lead, dt_s, fb=0.40, taps=5, rng=None):
    """Пинг-понг эхо по кругу: k-й отклик = fb^k, каналы меняются местами."""
    src = fft_filter(lead, hp=260, lp=2800, hp_order=1, lp_order=1, circular=True)
    src = fft_filter(src, lp=3000, lp_order=1, circular=True)
    wet = np.zeros_like(lead)
    d = int(round(dt_s * SR))
    for k in range(1, taps + 1):
        g = fb ** k
        sh = np.roll(src, k * d, axis=0)
        if k % 2 == 1:
            sh = sh[:, ::-1]
        wet += g * sh
    return wet


def echo_linear(lead, dt_s, fb=0.40, taps=5):
    """То же эхо, но без заворота (для незацикленного финала)."""
    src = fft_filter(lead, hp=260, lp=2800, hp_order=1, lp_order=1, circular=False)
    wet = np.zeros_like(lead)
    d = int(round(dt_s * SR))
    N = lead.shape[0]
    for k in range(1, taps + 1):
        g = fb ** k
        if k * d >= N:
            break
        sh = np.zeros_like(lead)
        seg = src[:N - k * d]
        if k % 2 == 1:
            sh[k * d:, 0] = seg[:, 1]
            sh[k * d:, 1] = seg[:, 0]
        else:
            sh[k * d:] = seg
        wet += g * sh
    return wet


def chorus_circ(x, T, rng, base_ms=13.0, depth_ms=2.6, cycles=41, mix=0.32):
    """Мягкий стерео-хорус (два голоса на канал) с целым числом циклов LFO за луп."""
    N = x.shape[0]
    t = np.arange(N) / SR
    out = x.copy()
    voices = [(base_ms, depth_ms, cycles, 0.0),
              (base_ms * 1.41, depth_ms * 0.8, cycles + 19, 1.9)]
    for ch in range(2):
        src = x[:, ch]
        acc = np.zeros(N)
        for bms, dms, kcyc, ph0 in voices:
            lfo = np.sin(2.0 * np.pi * kcyc * t / T + ph0 + ch * 0.9)
            delay = (bms + dms * lfo) * 0.001 * SR
            idx = np.arange(N) - delay
            i0 = np.floor(idx).astype(np.int64)
            frac = idx - i0
            s0 = src[i0 % N]
            s1 = src[(i0 + 1) % N]
            acc += s0 * (1.0 - frac) + s1 * frac
        out[:, ch] += mix * 0.5 * acc
    return out


def make_reverb_ir(rng, dur=2.3, decay=0.58, pre_ms=16.0, hp=200.0, lp=3600.0):
    """Синтетический импульсный отклик тёплого «ночного» реверба, энергия = 1."""
    L = int(dur * SR)
    t = np.arange(L) / SR
    ir = rng.standard_normal(L) * np.exp(-t / decay) * smoothstep(t / 0.012)
    # ранние отражения (очень мягкие)
    for d_ms, g in [(17.0, 0.30), (29.0, 0.22), (47.0, 0.16), (71.0, 0.10)]:
        i = int(d_ms * 0.001 * SR)
        if i + 40 < L:
            w = np.hanning(41)
            ir[i:i + 41] += g * rng.choice([-1.0, 1.0]) * w * 0.25
    ir = fft_filter(ir, hp=hp, lp=lp, hp_order=1, lp_order=2, pad=0.05)
    ir[:int(pre_ms * 0.001 * SR)] = 0.0
    # Нормировка: средний коэффициент передачи по рабочей полосе = 1,
    # чтобы wet_gain напрямую задавал отношение wet/dry по RMS.
    nfft = 1 << 18
    H = np.fft.rfft(ir, nfft)
    f = np.fft.rfftfreq(nfft, 1.0 / SR)
    m = (f > hp * 1.3) & (f < min(lp * 0.75, 3000.0))
    g = np.sqrt(np.mean(np.abs(H[m]) ** 2))
    ir /= max(g, 1e-12)
    return ir


def reverb_stereo(dry, irL, irR, circular=True):
    L = fft_convolve(dry[:, 0], irL, circular=circular)
    R = fft_convolve(dry[:, 1], irR, circular=circular)
    if not circular:
        n = dry.shape[0]
        L = L[:n]
        R = R[:n]
        if len(L) < n:
            L = np.pad(L, (0, n - len(L)))
            R = np.pad(R, (0, n - len(R)))
    return np.stack([L, R], axis=1)


# ======================================================== ВИНИЛОВЫЙ ШУМ ===
def vinyl_bed(N, T, rng):
    """Едва заметный виниловый шум: полосовой шелест + низкий рокот + редкие «тики».
    Всё круговое (для лупа бесшовно). RMS = 1."""
    out = np.zeros((N, 2))
    for ch in range(2):
        n = rng.standard_normal(N)
        n = fft_filter(n, hp=300, lp=3200, hp_order=1, lp_order=2,
                       lp2=5200, lp2_order=1, circular=True)
        n /= max(rms(n), 1e-12)
        out[:, ch] = n
    out[:, 1] = 0.82 * out[:, 1] + 0.18 * out[:, 0]     # чуть коррелированный шелест
    rum = fft_filter(rng.standard_normal(N), hp=24, lp=68, hp_order=2, lp_order=2, circular=True)
    rum /= max(rms(rum), 1e-12)
    out += 0.85 * rum[:, None]
    # «тики» (щелчки пластинки)
    n_ticks = max(3, int(round(T * 6.5)))
    car = fft_filter(rng.standard_normal(N), hp=900, lp=4800, hp_order=2, lp_order=2, circular=True)
    car /= max(rms(car), 1e-12)
    envm = np.zeros(N)
    for _ in range(n_ticks):
        pos = int(rng.integers(0, N))
        tau = rng.uniform(0.0004, 0.0015)
        gl = int(max(8, tau * 7 * SR))
        tg = np.arange(gl) / SR
        e = np.exp(-tg / tau) * (rng.uniform(0.15, 1.0) ** 1.7)
        add_circ(envm, e, pos)
    tk = car * envm
    tk /= max(rms(tk), 1e-12)
    pan = 0.45 * np.sin(2.0 * np.pi * 3.0 * np.arange(N) / N + 0.7)
    out[:, 0] += 0.55 * tk * np.sqrt(0.5 * (1.0 - pan))
    out[:, 1] += 0.55 * np.roll(tk, 13) * np.sqrt(0.5 * (1.0 + pan))
    out /= max(rms(out), 1e-12)
    return out


# ======================================================== РЕНДЕР ЛУПА =====
DEFAULT_GAINS = dict(pad=1.0, bass=1.0, lead=1.0, echo=1.0, wet=0.36, vinyl_db=-37.0,
                     peak_db=-3.0)


def render_loop(spec, seed=12345, verbose=True):
    """spec: описание трека. Возвращает (mix stereo float, info dict)."""
    rng = np.random.default_rng(seed)
    bpm = spec['bpm']
    beat_s = 60.0 / bpm
    total_beats = spec['total_beats']
    N = int(round(total_beats * beat_s * SR))
    T = N / SR
    chords = spec['chords']
    voicings = spec['voicings']          # [cycle][chord] -> list of midi
    roots = spec['roots']                # chord -> (root_midi, fifth_midi)
    gaps = spec['gains']

    # ---------- ПЭДЫ
    pad_bus = np.zeros((N, 2))
    n_cyc = len(voicings)
    for c in range(n_cyc):
        for ci, ch in enumerate(chords):
            start_beat = (c * len(chords) + ci) * 8.0
            pos = int(round(start_beat * beat_s * SR))
            seg = synth_pad_chord(voicings[c][ch], 8.0 * beat_s,
                                  spec['pad_attack'], spec['pad_release'],
                                  spec['pad_gain'], spec['pad_bright'][c],
                                  rng, detune=spec['pad_detune'], spread=0.66)
            add_circ(pad_bus, seg, pos)
    pad_bus = fft_filter(pad_bus, hp=spec.get('pad_hp', 95.0), lp=spec['pad_cut'],
                         hp_order=2, lp_order=2, lp2=spec['pad_cut'] * 1.9, lp2_order=2,
                         circular=True)

    # ---------- БАС
    bass_mono = np.zeros(N)
    for c in range(n_cyc):
        dyn = spec['bass_dyn'][c % len(spec['bass_dyn'])]
        for ci, ch in enumerate(chords):
            root_m, fifth_m = roots[ch]
            start_beat = (c * len(chords) + ci) * 8.0
            for lb, db, which, vel in spec['bass_pattern']:
                m = root_m if which == 'root' else fifth_m
                seg = synth_bass(m, db * beat_s, vel * dyn, rng)
                pos = int(round((start_beat + lb) * beat_s * SR))
                add_circ(bass_mono, seg, pos)
    bass_bus = np.stack([bass_mono, bass_mono], axis=1)
    bass_bus = fft_filter(bass_bus, hp=28.0, lp=620.0, hp_order=2, lp_order=2, circular=True)

    # ---------- ЛЕЙТМОТИВ
    lead_bus = np.zeros((N, 2))
    ep = spec['lead']
    idx = 0
    for c in range(n_cyc):
        for ci, ch in enumerate(chords):
            start_beat = (c * len(chords) + ci) * 8.0
            for lb, db, m in spec['melody'][c][ch]:
                # акценты: сильные доли чуть громче, высокие ноты — мягче
                on_beat = abs(lb - round(lb)) < 0.06 and (int(round(lb)) % 2 == 0)
                vel = spec['lead_dyn'][c] * (1.0 if on_beat else 0.86)
                if m >= 81:
                    vel *= 0.86
                vel *= rng.uniform(0.95, 1.03)
                dur_s = db * beat_s * ep.get('legato', 0.97)
                seg_m = synth_lead(m, dur_s, vel, rng, rel=ep['rel'],
                                   vib_depth=ep['vib_depth'], fm_i1=ep['fm_i1'],
                                   fm_i2=ep['fm_i2'], attack=ep['attack'], glass=ep['glass'])
                pan = 0.20 * np.sin(1.1 + 0.83 * idx)
                gl, gr = pan_lr(pan)
                seg = np.empty((len(seg_m), 2))
                seg[:, 0] = seg_m * gl
                seg[:, 1] = seg_m * gr
                pos = int(round((start_beat + lb) * beat_s * SR))
                add_circ(lead_bus, seg, pos)
                idx += 1
    lead_bus = fft_filter(lead_bus, hp=spec.get('lead_hp', 170.0), lp=ep.get('lp', 5200.0),
                          hp_order=1, lp_order=2, circular=True)
    lead_bus = chorus_circ(lead_bus, T, rng, mix=ep['chorus_mix'])

    # ---------- ЭХО
    echo_bus = echo_circ(lead_bus, ep['echo_beats'] * beat_s, fb=ep['echo_fb'], taps=5)

    # ---------- РЕВЕРБ
    irL = make_reverb_ir(rng, dur=spec['reverb_dur'], decay=spec['reverb_decay'],
                         hp=200.0, lp=spec['reverb_lp'])
    irR = make_reverb_ir(rng, dur=spec['reverb_dur'], decay=spec['reverb_decay'],
                         hp=230.0, lp=spec['reverb_lp'] * 0.92)
    send = pad_bus * gaps['pad'] + lead_bus * gaps['lead'] + echo_bus * gaps['echo']
    wet = reverb_stereo(send, irL, irR, circular=True)

    # ---------- СВЕДЕНИЕ
    mix = (pad_bus * gaps['pad'] + bass_bus * gaps['bass'] + lead_bus * gaps['lead']
           + echo_bus * gaps['echo'] + wet * gaps['wet'])
    mix = fft_filter(mix, hp=26.0, lp=10500.0, hp_order=2, lp_order=2, circular=True)
    mix_rms = rms(mix)
    vb = vinyl_bed(N, T, rng) * (mix_rms * db_to_lin(gaps['vinyl_db']))
    mix = mix + vb
    mix -= np.mean(mix, axis=0, keepdims=True)
    mix = normalize_peak(mix, gaps['peak_db'])

    info = {
        'N': N, 'T': T, 'peak_db': lin_to_db(peak(mix)), 'rms_db': lin_to_db(rms(mix)),
        'stems': {
            'pad_db': lin_to_db(rms(pad_bus * gaps['pad'])),
            'bass_db': lin_to_db(rms(bass_bus * gaps['bass'])),
            'lead_db': lin_to_db(rms(lead_bus * gaps['lead'])),
            'echo_db': lin_to_db(rms(echo_bus * gaps['echo'])),
            'wet_db': lin_to_db(rms(wet * gaps['wet'])),
            'vinyl_db': lin_to_db(rms(vb)),
        },
        'seam': loop_seam(mix),
    }
    if verbose:
        print('   stems (pre-normalize RMS): ' + ', '.join(
            '%s=%.1f' % (k[:-3], v) for k, v in info['stems'].items()))
        print('   loop seam: jump=%.5f typ=%.5f ratio=%.2f' % (
            info['seam']['jump'], info['seam']['typ_step_rms'], info['seam']['jump_ratio']))
    return mix, info


# ====================================================== КОМПОЗИЦИЯ A ======
VOICINGS_A = [
    {'Am': [57, 64, 69, 72, 76], 'F': [53, 57, 64, 69, 72], 'C': [48, 55, 64, 67, 74], 'G': [55, 62, 67, 71, 74]},
    {'Am': [57, 64, 67, 72, 76], 'F': [53, 57, 64, 67, 72], 'C': [48, 55, 64, 71, 74], 'G': [55, 62, 67, 69, 74]},
    {'Am': [57, 64, 67, 71, 76], 'F': [53, 60, 64, 69, 72], 'C': [48, 55, 62, 64, 67], 'G': [55, 62, 67, 69, 76]},
    {'Am': [57, 64, 69, 72, 76], 'F': [53, 57, 64, 69, 72], 'C': [48, 55, 64, 67, 74], 'G': [55, 62, 67, 71, 74]},
]

MELODY_A = [
    {   # цикл 1 — тема, разреженно
        'Am': [(0.50, 1.50, 76), (2.00, 1.00, 81), (3.00, 0.50, 79), (3.50, 2.00, 76),
               (5.75, 0.50, 74), (6.25, 0.75, 72), (7.00, 0.75, 74)],
        'F':  [(0.25, 1.25, 72), (2.00, 1.00, 76), (3.00, 1.00, 77), (4.00, 0.50, 76),
               (4.50, 2.00, 72), (6.75, 0.75, 69), (7.50, 0.50, 74)],
        'C':  [(0.25, 1.25, 76), (1.75, 0.75, 79), (2.50, 0.50, 81), (3.00, 1.50, 79),
               (4.75, 0.75, 76), (5.50, 1.50, 74), (7.25, 0.50, 72)],
        'G':  [(0.25, 1.25, 74), (1.75, 0.75, 71), (2.50, 0.75, 74), (3.25, 1.00, 76),
               (4.50, 1.00, 74), (5.50, 0.75, 71), (6.50, 1.00, 69)],
    },
    {   # цикл 2 — тема с вариацией, более связная
        'Am': [(0.50, 1.00, 72), (1.50, 1.00, 76), (2.50, 1.00, 81), (3.50, 0.50, 79),
               (4.00, 1.50, 76), (5.50, 0.50, 74), (6.00, 0.75, 72), (6.75, 0.75, 71)],
        'F':  [(0.50, 1.00, 69), (1.50, 0.75, 72), (2.25, 1.00, 76), (3.25, 1.25, 77),
               (4.50, 0.75, 76), (5.25, 1.00, 72), (6.25, 0.50, 74), (6.75, 1.00, 76)],
        'C':  [(0.50, 1.00, 79), (1.50, 0.75, 76), (2.25, 0.75, 72), (3.00, 1.00, 74),
               (4.00, 1.50, 76), (5.50, 0.75, 79), (6.25, 0.75, 76), (7.00, 0.75, 74)],
        'G':  [(0.50, 1.00, 74), (1.50, 0.75, 71), (2.25, 0.75, 67), (3.00, 1.00, 71),
               (4.00, 1.00, 74), (5.00, 1.00, 79), (6.00, 1.50, 76), (7.50, 0.50, 74)],
    },
    {   # цикл 3 — подъём, верхний регистр
        'Am': [(0.25, 1.75, 76), (2.00, 1.00, 81), (3.00, 1.00, 83), (4.00, 1.50, 81),
               (5.50, 0.50, 79), (6.00, 1.50, 76)],
        'F':  [(0.25, 1.25, 77), (1.50, 0.75, 81), (2.25, 0.75, 79), (3.00, 1.50, 77),
               (4.50, 0.75, 76), (5.25, 1.00, 72), (6.25, 0.75, 74), (7.00, 0.75, 76)],
        'C':  [(0.25, 1.25, 79), (1.50, 0.75, 83), (2.25, 0.75, 79), (3.00, 1.50, 76),
               (4.50, 0.75, 79), (5.25, 0.75, 81), (6.00, 1.50, 79)],
        'G':  [(0.25, 1.25, 74), (1.50, 0.75, 79), (2.25, 0.75, 81), (3.00, 1.25, 83),
               (4.25, 0.75, 81), (5.00, 0.75, 79), (5.75, 0.50, 76), (6.25, 0.75, 74),
               (7.00, 0.75, 71)],
    },
    {   # цикл 4 — возвращение темы с орнаментом
        'Am': [(0.50, 1.25, 76), (1.75, 0.50, 79), (2.25, 1.00, 81), (3.25, 0.50, 79),
               (3.75, 1.25, 76), (5.00, 0.75, 72), (5.75, 0.50, 74), (6.25, 1.50, 76)],
        'F':  [(0.25, 1.00, 72), (1.25, 0.75, 76), (2.00, 1.25, 77), (3.25, 0.75, 81),
               (4.00, 0.75, 79), (4.75, 0.75, 77), (5.50, 1.00, 76), (6.50, 1.25, 72)],
        'C':  [(0.25, 1.25, 76), (1.50, 0.75, 79), (2.25, 1.25, 81), (3.50, 0.75, 79),
               (4.25, 0.75, 76), (5.00, 0.75, 74), (5.75, 0.75, 72), (6.50, 1.00, 74)],
        'G':  [(0.25, 1.00, 71), (1.25, 0.75, 74), (2.00, 1.25, 79), (3.25, 0.75, 76),
               (4.00, 1.00, 74), (5.00, 1.00, 71), (6.00, 1.50, 69)],
    },
]

SPEC_A = dict(
    name='zarya_a', bpm=66.0, total_beats=128.0,
    chords=['Am', 'F', 'C', 'G'],
    voicings=VOICINGS_A,
    roots={'Am': (45, 52), 'F': (41, 48), 'C': (36, 43), 'G': (43, 50)},
    melody=MELODY_A,
    pad_gain=1.0, pad_attack=1.9, pad_release=2.85, pad_detune=7.5,
    pad_bright=[0.86, 0.96, 1.05, 0.96], pad_cut=1750.0,
    bass_pattern=[(0.0, 2.6, 'root', 1.00), (3.0, 0.85, 'root', 0.55),
                  (4.0, 2.1, 'fifth', 0.80), (6.5, 1.25, 'root', 0.68)],
    bass_dyn=[0.88, 0.94, 1.0, 0.92],
    lead_dyn=[0.84, 0.92, 0.98, 0.90],
    lead=dict(rel=2.35, vib_depth=0.0022, fm_i1=0.82, fm_i2=0.30, attack=0.010,
              glass=0.0, echo_beats=0.75, echo_fb=0.40, chorus_mix=0.30, lp=5000.0,
              legato=0.97),
    reverb_dur=2.3, reverb_decay=0.58, reverb_lp=3500.0,
    gains=dict(pad=1.0, bass=0.52, lead=0.58, echo=0.62, wet=0.34, vinyl_db=-37.0, peak_db=-3.0),
)


# ====================================================== КОМПОЗИЦИЯ B ======
VOICINGS_B = [
    {'Dm': [50, 57, 65, 69, 76], 'Bb': [46, 53, 62, 69, 74],
     'Gm': [55, 58, 62, 65, 69], 'C': [48, 55, 64, 67, 74]},
    {'Dm': [50, 57, 65, 72, 76], 'Bb': [46, 53, 62, 65, 69],
     'Gm': [55, 62, 65, 70, 74], 'C': [48, 55, 62, 64, 67]},
    {'Dm': [50, 57, 65, 69, 76], 'Bb': [46, 53, 62, 65, 74],
     'Gm': [55, 62, 67, 69, 74], 'C': [48, 55, 64, 67, 72]},
]

MELODY_B = [
    {   # цикл 1 — созерцательное вступление
        'Dm': [(0.50, 2.00, 69), (2.50, 1.00, 74), (3.50, 1.50, 77), (5.50, 1.00, 76),
               (6.50, 1.50, 74)],
        'Bb': [(0.50, 1.50, 70), (2.00, 1.00, 74), (3.00, 1.50, 77), (4.50, 1.50, 74),
               (6.00, 1.50, 69)],
        'Gm': [(0.50, 1.00, 70), (1.50, 1.00, 74), (2.50, 1.50, 79), (4.00, 1.00, 77),
               (5.00, 1.50, 74), (6.50, 1.00, 72)],
        'C':  [(0.50, 1.50, 76), (2.00, 1.00, 74), (3.00, 1.00, 72), (4.00, 1.00, 70),
               (5.00, 1.00, 72), (6.00, 1.50, 74)],
    },
    {   # цикл 2 — лейтмотив набирает движение
        'Dm': [(0.50, 1.00, 69), (1.50, 1.00, 74), (2.50, 0.75, 77), (3.25, 0.75, 76),
               (4.00, 1.50, 74), (5.50, 0.50, 72), (6.00, 0.75, 70), (6.75, 1.00, 69)],
        'Bb': [(0.50, 1.25, 74), (1.75, 0.75, 77), (2.50, 1.25, 81), (3.75, 0.75, 79),
               (4.50, 1.00, 77), (5.50, 1.50, 74), (7.00, 0.75, 72)],
        'Gm': [(0.25, 1.25, 74), (1.50, 0.75, 70), (2.25, 0.75, 74), (3.00, 1.50, 79),
               (4.50, 1.00, 77), (5.50, 0.75, 74), (6.25, 0.75, 72), (7.00, 0.75, 70)],
        'C':  [(0.25, 1.25, 67), (1.50, 0.75, 72), (2.25, 1.00, 76), (3.25, 1.25, 79),
               (4.50, 0.75, 76), (5.25, 1.00, 74), (6.25, 0.75, 72), (7.00, 0.75, 74)],
    },
    {   # цикл 3 — кульминация и растворение
        'Dm': [(0.25, 1.50, 74), (1.75, 0.50, 76), (2.25, 1.25, 77), (3.50, 0.75, 81),
               (4.25, 0.75, 79), (5.00, 1.00, 77), (6.00, 0.75, 76), (6.75, 1.00, 74)],
        'Bb': [(0.25, 1.25, 77), (1.50, 0.75, 74), (2.25, 0.75, 77), (3.00, 1.25, 82),
               (4.25, 0.75, 81), (5.00, 0.75, 79), (5.75, 1.00, 77), (6.75, 0.75, 74)],
        'Gm': [(0.25, 1.25, 79), (1.50, 0.75, 77), (2.25, 0.75, 74), (3.00, 1.25, 70),
               (4.25, 0.75, 74), (5.00, 0.75, 77), (5.75, 0.75, 79), (6.50, 1.00, 81)],
        'C':  [(0.25, 1.25, 79), (1.50, 0.75, 76), (2.25, 0.75, 79), (3.00, 0.75, 81),
               (3.75, 1.00, 79), (4.75, 0.75, 76), (5.50, 0.75, 74), (6.25, 0.75, 72),
               (7.00, 1.00, 74)],
    },
]

SPEC_B = dict(
    name='zarya_b', bpm=60.0, total_beats=96.0,
    chords=['Dm', 'Bb', 'Gm', 'C'],
    voicings=VOICINGS_B,
    roots={'Dm': (38, 45), 'Bb': (34, 41), 'Gm': (43, 50), 'C': (36, 43)},
    melody=MELODY_B,
    pad_gain=1.0, pad_attack=2.3, pad_release=3.2, pad_detune=8.5,
    pad_bright=[0.80, 0.88, 0.96], pad_cut=1550.0, pad_hp=90.0,
    bass_pattern=[(0.0, 3.3, 'root', 1.00), (4.0, 2.1, 'fifth', 0.74),
                  (6.5, 1.3, 'root', 0.62)],
    bass_dyn=[0.86, 0.93, 0.98],
    lead_dyn=[0.84, 0.91, 0.97],
    lead=dict(rel=2.8, vib_depth=0.0026, fm_i1=0.68, fm_i2=0.24, attack=0.018,
              glass=0.05, echo_beats=0.75, echo_fb=0.45, chorus_mix=0.34, lp=4600.0,
              legato=0.98),
    reverb_dur=2.6, reverb_decay=0.68, reverb_lp=3200.0,
    gains=dict(pad=1.0, bass=0.50, lead=0.58, echo=0.66, wet=0.40, vinyl_db=-37.0, peak_db=-3.0),
)


# ======================================================== ФИНАЛ ==========
def render_ending(seed=777, verbose=True):
    """22 с: Fmaj9 -> Cadd9, тёплое разрешение, мелодия E-D-C ... C, плавный сход в тишину."""
    rng = np.random.default_rng(seed)
    T = 22.0
    N = int(round(T * SR))
    g = dict(pad=1.0, bass=0.55, lead=0.60, echo=0.66, wet=0.40, vinyl_db=-38.0, peak_db=-3.0)

    # ---- пэды
    pad_bus = np.zeros((N, 2))
    # Fmaj9 (F C F A E G C E)
    seg1 = synth_pad_chord([41, 48, 53, 57, 64, 67, 72, 76], 3.0, 1.6, 2.7,
                           1.0, 0.90, rng, detune=8.0, spread=0.66)
    add_lin(pad_bus, seg1, int(0.0 * SR))
    # Cadd9 (C G C E G C D G) — тёплое разрешение
    seg2 = synth_pad_chord([36, 48, 55, 64, 67, 72, 74, 79], 13.5, 1.9, 4.2,
                           1.0, 0.94, rng, detune=8.0, spread=0.66)
    add_lin(pad_bus, seg2, int(4.1 * SR))
    pad_bus = fft_filter(pad_bus, hp=95.0, lp=1700.0, lp2=3200.0, hp_order=2, lp_order=2,
                         lp2_order=2, circular=False)

    # ---- бас
    bass_mono = np.zeros(N)
    for t0, dur, m, vel in [(0.30, 2.9, 41, 0.78), (4.15, 5.2, 36, 0.86),
                            (9.8, 3.3, 43, 0.52), (13.7, 3.6, 36, 0.62)]:
        seg = synth_bass(m, dur, vel, rng, tail=0.6)
        add_lin(bass_mono, seg, int(t0 * SR))
    bass_bus = np.stack([bass_mono, bass_mono], axis=1)
    bass_bus = fft_filter(bass_bus, hp=28.0, lp=600.0, lp2=1200.0, hp_order=2, lp_order=2,
                          lp2_order=1, circular=False)

    # ---- мелодия (электропиано с длинным релизом)
    lead_bus = np.zeros((N, 2))
    notes = [
        (0.50, 1.60, 76, 0.80), (2.00, 1.00, 74, 0.70), (2.90, 1.70, 72, 0.76),
        (4.50, 2.00, 76, 0.84), (6.40, 1.00, 79, 0.78), (7.40, 1.20, 76, 0.76),
        (8.60, 1.50, 74, 0.78), (10.10, 1.80, 72, 0.80), (12.10, 1.50, 74, 0.72),
        (13.60, 3.60, 72, 0.78),
    ]
    for i, (t0, dur, m, vel) in enumerate(notes):
        seg_m = synth_lead(m, dur, vel, rng, rel=2.7, vib_depth=0.0023, fm_i1=0.76,
                           fm_i2=0.26, attack=0.014, glass=0.0)
        pan = 0.18 * np.sin(0.9 + 0.83 * i)
        gl, gr = pan_lr(pan)
        seg = np.empty((len(seg_m), 2))
        seg[:, 0] = seg_m * gl
        seg[:, 1] = seg_m * gr
        add_lin(lead_bus, seg, int(round(t0 * SR)))
    lead_bus = fft_filter(lead_bus, hp=170.0, lp=4800.0, hp_order=1, lp_order=2, circular=False)

    echo_bus = echo_linear(lead_bus, 0.66, fb=0.42, taps=5)

    irL = make_reverb_ir(rng, dur=2.6, decay=0.68, hp=200.0, lp=3200.0)
    irR = make_reverb_ir(rng, dur=2.6, decay=0.68, hp=230.0, lp=2950.0)
    send = pad_bus * g['pad'] + lead_bus * g['lead'] + echo_bus * g['echo']
    wet = reverb_stereo(send, irL, irR, circular=False)

    mix = (pad_bus * g['pad'] + bass_bus * g['bass'] + lead_bus * g['lead']
           + echo_bus * g['echo'] + wet * g['wet'])
    mix = fft_filter(mix, hp=26.0, lp=10000.0, hp_order=2, lp_order=2, circular=False)
    mix_rms = rms(mix)
    # виниловый шум (незацикленный, но с запасом; затухает вместе с миксом)
    vb = vinyl_bed(N, T, rng) * (mix_rms * db_to_lin(g['vinyl_db']))
    mix = mix + vb
    mix -= np.mean(mix, axis=0, keepdims=True)
    # плавный сход в тишину (последние 3.6 с) и мягкий вход
    k_in = np.arange(int(0.04 * SR)) / float(int(0.04 * SR))
    mix[:len(k_in)] *= (0.5 - 0.5 * np.cos(np.pi * k_in))[:, None]
    n_out = int(3.6 * SR)
    k_out = np.arange(n_out) / float(n_out - 1)
    mix[-n_out:] *= (0.5 + 0.5 * np.cos(np.pi * k_out))[:, None]
    mix[-int(0.05 * SR):] = 0.0
    mix = normalize_peak(mix, g['peak_db'])

    tail_db = lin_to_db(rms(mix[-int(0.25 * SR):]))
    info = {
        'N': N, 'T': T, 'peak_db': lin_to_db(peak(mix)), 'rms_db': lin_to_db(rms(mix)),
        'stems': {
            'pad_db': lin_to_db(rms(pad_bus * g['pad'])),
            'bass_db': lin_to_db(rms(bass_bus * g['bass'])),
            'lead_db': lin_to_db(rms(lead_bus * g['lead'])),
            'echo_db': lin_to_db(rms(echo_bus * g['echo'])),
            'wet_db': lin_to_db(rms(wet * g['wet'])),
            'vinyl_db': lin_to_db(rms(vb)),
        },
        'tail_rms_db': tail_db,
    }
    if verbose:
        print('   stems (pre-normalize RMS): ' + ', '.join(
            '%s=%.1f' % (k[:-3], v) for k, v in info['stems'].items()))
        print('   tail rms (last 0.25 s) = %.1f dBFS' % tail_db)
    return mix, info


# ================================================== ПАЙПЛАЙН / ПРОВЕРКА ====
def decode_with_ffmpeg(path):
    p = subprocess.run([FFMPEG, '-v', 'error', '-i', path, '-f', 's16le',
                        '-acodec', 'pcm_s16le', '-'], capture_output=True, check=True)
    x = np.frombuffer(p.stdout, dtype='<i2').astype(np.float64) / 32768.0
    if x.size % 2 == 0:
        x = x.reshape(-1, 2)
    return x


def wav_to_ogg(wav_path, ogg_path, quality=5):
    os.makedirs(os.path.dirname(os.path.abspath(ogg_path)), exist_ok=True)
    cmd = [FFMPEG, '-y', '-hide_banner', '-loglevel', 'error', '-i', wav_path,
           '-c:a', 'libvorbis', '-q:a', str(quality), '-ar', str(SR), '-ac', '2', ogg_path]
    subprocess.run(cmd, check=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--only', default='')
    ap.add_argument('--out', default=MUSIC_DIR)
    ap.add_argument('--tmp', default=TMP_DIR)
    args = ap.parse_args()
    only = [s.strip() for s in args.only.split(',') if s.strip()]
    os.makedirs(args.tmp, exist_ok=True)
    os.makedirs(args.out, exist_ok=True)

    jobs = [
        ('a', 'music_zarya_a', lambda: render_loop(SPEC_A, seed=202601)),
        ('b', 'music_zarya_b', lambda: render_loop(SPEC_B, seed=202602)),
        ('ending', 'music_ending', lambda: render_ending(seed=202603)),
    ]
    print('%-16s %8s %9s %8s %8s %8s %8s  %s' % (
        'track', 'dur_s', 'wav_pk', 'wav_rms', 'ogg_pk', 'ogg_rms', 'ch', 'loop seam (ratio)'))
    for key, name, fn in jobs:
        if only and key not in only:
            continue
        print('== ' + name)
        mix, info = fn()
        assert np.all(np.isfinite(mix)), name + ': non-finite'
        assert peak(mix) <= db_to_lin(-1.0) + 1e-9, name + ': peak > -1 dBFS'
        wav_path = os.path.join(args.tmp, name + '.wav')
        ogg_path = os.path.join(args.out, name + '.ogg')
        write_wav(wav_path, mix)
        wav_to_ogg(wav_path, ogg_path)
        dec = decode_with_ffmpeg(ogg_path)
        st_w = stats(mix)
        st_o = stats(dec)
        seam_txt = ''
        if key in ('a', 'b'):
            ls = loop_seam(dec)
            seam_txt = '%.2f (jump %.5f / typ %.5f)' % (ls['jump_ratio'], ls['jump'], ls['typ_step_rms'])
            assert ls['jump_ratio'] < 4.0, name + ': loop seam click suspected'
        assert st_o['peak_db'] <= -1.0, name + ': ogg peak > -1 dBFS'
        assert abs(st_o['dur_s'] - st_w['dur_s']) < 0.02, name + ': ogg duration mismatch'
        ch = 2 if dec.ndim == 2 else 1
        print('%-16s %8.3f %9.2f %8.2f %8.2f %8.2f %8d  %s' % (
            name + '.ogg', st_o['dur_s'], st_w['peak_db'], st_w['rms_db'],
            st_o['peak_db'], st_o['rms_db'], ch, seam_txt))
        print('   -> %s  (%d bytes)' % (ogg_path, os.path.getsize(ogg_path)))


if __name__ == '__main__':
    main()
