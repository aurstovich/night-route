# -*- coding: utf-8 -*-
"""Небольшая синтезаторная библиотека для «Радио 2000-х»: осцилляторы, барабаны,
гитара (Карплус-Стронг), бас, пэды, рид-инструменты, эффекты и сведение."""
import os
import sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from nr_audio import (SR, fft_filter, fft_convolve, write_wav, read_wav, normalize_peak,
                      normalize_rms, fade_in, fade_out, rms, peak, db_to_lin, lin_to_db)


def sec(dur):
    return int(round(dur * SR))


def hz(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def _phase(freq, dur, detune=0.0, vib_rate=0.0, vib_depth=0.0, phase0=0.0, vib_delay=0.0):
    n = sec(dur)
    t = np.arange(n) / SR
    f = freq * (1.0 + detune)
    if vib_rate > 0.0:
        depth = vib_depth * np.clip((t - vib_delay) / 0.25, 0.0, 1.0)
        f_t = f * (1.0 + depth * np.sin(2.0 * np.pi * vib_rate * t + phase0 * 6.283))
        return np.cumsum(f_t) / SR, t
    return f * t + phase0, t


def osc(freq, dur, wave='saw', detune=0.0, vib_rate=0.0, vib_depth=0.0, phase0=0.0, vib_delay=0.0):
    ph, t = _phase(freq, dur, detune, vib_rate, vib_depth, phase0, vib_delay)
    if wave == 'saw':
        return 2.0 * (ph - np.floor(ph)) - 1.0
    if wave == 'square':
        return np.where((ph - np.floor(ph)) < 0.5, 1.0, -1.0)
    if wave == 'pulse':
        return np.where((ph - np.floor(ph)) < 0.25, 1.0, -1.0)
    if wave == 'tri':
        return 4.0 * np.abs((ph - np.floor(ph)) - 0.5) - 1.0
    return np.sin(2.0 * np.pi * ph)


def adsr(n, attack, decay, sustain, release, curve=1.0):
    """n — полная длина в сэмплах (включая release)."""
    env = np.ones(n, dtype=np.float64)
    na = min(sec(attack), n)
    if na > 0:
        env[:na] = np.linspace(0.0, 1.0, na, endpoint=False) ** curve
    nd = min(sec(decay), max(0, n - na))
    if nd > 0:
        env[na:na + nd] = np.linspace(1.0, sustain, nd, endpoint=False)
    nr = min(sec(release), n)
    if nr > 0:
        env[-nr:] *= np.linspace(1.0, 0.0, nr) ** 1.2
    return env


def place(buf, start_s, sig, gain=1.0, pan=0.0):
    """Добавить моно-сигнал в стерео-буфер с панорамой -1..1 (равномощная)."""
    i0 = int(round(start_s * SR))
    if i0 < 0:
        sig = sig[-i0:]
        i0 = 0
    if i0 >= len(buf) or len(sig) == 0:
        return
    n = min(len(sig), len(buf) - i0)
    ang = (np.clip(pan, -1.0, 1.0) + 1.0) * 0.25 * np.pi
    buf[i0:i0 + n, 0] += sig[:n] * gain * np.cos(ang) * 1.4142
    buf[i0:i0 + n, 1] += sig[:n] * gain * np.sin(ang) * 1.4142


def stereo_buf(dur_s):
    return np.zeros((sec(dur_s), 2), dtype=np.float64)


# ---------------------------------------------------------------- барабаны
_KICK = None
_SNARE = None
_HAT = None
_OHAT = None
_CLAP = None
_RIM = None


def _init_drums():
    global _KICK, _SNARE, _HAT, _OHAT, _CLAP, _RIM
    if _KICK is not None:
        return
    # бочка
    n = sec(0.30)
    t = np.arange(n) / SR
    f = 46.0 + (150.0 - 46.0) * np.exp(-t / 0.032)
    ph = np.cumsum(f) / SR
    body = np.sin(2.0 * np.pi * ph) * np.exp(-t / 0.115)
    click = np.exp(-t / 0.003) * np.sin(2.0 * np.pi * 1600 * t) * 0.35
    _KICK = np.tanh(1.4 * (body + click)) * 0.95
    # малый / рабочий
    n = sec(0.24)
    t = np.arange(n) / SR
    rng = np.random.default_rng(71)
    nz = rng.standard_normal(n) * np.exp(-t / 0.078)
    nz = fft_filter(nz, hp=320, lp=6800, hp_order=2, lp_order=2, pad=0.01)
    tone = np.sin(2.0 * np.pi * 185.0 * t + 1.5 * np.deg2rad(60.0) * np.sin(2.0 * np.pi * 85.0 * t)) * np.exp(-t / 0.055)
    _SNARE = (nz * 0.55 + tone * 0.5) * 0.9
    # хэт закрытый / открытый
    rng = np.random.default_rng(73)
    n = sec(0.09)
    t = np.arange(n) / SR
    nz = rng.standard_normal(n) * np.exp(-t / 0.020)
    _HAT = fft_filter(nz, hp=6800, hp_order=3, pad=0.004) * 0.55
    n = sec(0.32)
    t = np.arange(n) / SR
    nz = rng.standard_normal(n) * np.exp(-t / 0.13)
    _OHAT = fft_filter(nz, hp=6200, hp_order=3, pad=0.006) * 0.42
    # клэп
    n = sec(0.24)
    env = np.zeros(n)
    for k, d in enumerate((0.0, 0.011, 0.023, 0.040)):
        i = sec(d)
        env[i:] = np.maximum(env[i:], np.exp(-np.arange(n - i) / SR / 0.034) * (0.8 + 0.05 * k))
    rng = np.random.default_rng(79)
    nz = rng.standard_normal(n) * env
    nz = fft_filter(nz, hp=750, lp=3900, hp_order=2, lp_order=2, pad=0.006)
    _CLAP = nz * 0.5
    # римшот / деревянный щелчок (для шансона)
    n = sec(0.07)
    t = np.arange(n) / SR
    rng = np.random.default_rng(83)
    nz = rng.standard_normal(n) * np.exp(-t / 0.013)
    nz = fft_filter(nz, hp=1300, lp=4200, hp_order=2, lp_order=2, pad=0.004)
    _RIM = (nz * 0.6 + np.sin(2.0 * np.pi * 840.0 * t) * np.exp(-t / 0.016) * 0.5) * 0.8


def kick(buf, t, gain=1.0):
    _init_drums()
    place(buf, t, _KICK, gain)


def snare(buf, t, gain=1.0, pan=0.0):
    _init_drums()
    place(buf, t, _SNARE, gain, pan)


def hat(buf, t, gain=1.0, open_=False, pan=0.15):
    _init_drums()
    place(buf, t, _OHAT if open_ else _HAT, gain, pan)


def clap(buf, t, gain=1.0, pan=0.0):
    _init_drums()
    place(buf, t, _CLAP, gain, pan)


def rim(buf, t, gain=1.0, pan=-0.15):
    _init_drums()
    place(buf, t, _RIM, gain, pan)


def shaker(buf, t, gain=1.0, pan=0.3):
    _init_drums()
    place(buf, t, _HAT, gain * 0.55, pan)


# ---------------------------------------------------------------- мелодические инструменты
def bass_sig(midi, dur, bright=0.35, amp_decay=0.0):
    f = hz(midi)
    n = sec(dur + 0.08)
    t = np.arange(n) / SR
    ph = f * t
    raw = 0.55 * (2.0 * (ph - np.floor(ph)) - 1.0) + 0.45 * np.sin(2.0 * np.pi * ph)
    raw = fft_filter(raw, hp=32, lp=240 + 1500 * bright, hp_order=2, lp_order=2, pad=0.01)
    env = adsr(n, 0.006, 0.08, 0.72 if amp_decay <= 0 else 0.45, 0.06)
    if amp_decay > 0:
        env *= np.exp(-t / amp_decay)
    return raw * env


def ks_pluck(midi, dur, damp=0.9976, bright=0.62, seed=0):
    """Карплус-Стронг: нейлоновая/стальная гитара."""
    f = hz(midi)
    period = SR / f
    N = max(2, int(round(period)))
    n = sec(dur)
    rng = np.random.default_rng(1000 + seed * 37 + int(midi * 11))
    exc = rng.uniform(-1.0, 1.0, N + 1)
    a = 0.35 + 0.55 * bright
    if a < 0.999:
        exc_f = exc.copy()
        for k in range(1, len(exc)):
            exc_f[k] = a * exc[k] + (1.0 - a) * exc_f[k - 1]
        exc = exc_f
    exc -= np.mean(exc)
    y = np.zeros(n)
    m = min(n, N + 1)
    y[:m] = exc[:m]
    start = N + 1
    while start < n:
        prev = y[start - N - 1:start]
        block = 0.5 * damp * (prev[:-1] + prev[1:])
        e = min(start + N, n)
        y[start:e] = block[:e - start]
        start += N
    # мягкая атака и спад в конце
    na = min(sec(0.002), n)
    y[:na] *= np.linspace(0.0, 1.0, na)
    nr = min(sec(0.03), n)
    y[-nr:] *= np.linspace(1.0, 0.0, nr)
    mx = np.max(np.abs(y))
    return y * (0.6 / mx) if mx > 1e-9 else y


def strum(guitar_buf, t, chord, dur, gain=1.0, down=True, spread=0.015, pan=-0.25, damp=0.9976, seed=0):
    notes = list(chord) if down else list(reversed(chord))
    for k, m in enumerate(notes):
        sig = ks_pluck(m, dur, damp=damp, seed=seed + k * 3 + int(t * 10))
        place(guitar_buf, t + k * spread, sig, gain / (1.0 + 0.18 * k), pan)


def reed_chord_sig(chord, dur, gain=1.0):
    sig = np.zeros(sec(dur + 0.12))
    for m in chord:
        s = 0.55 * osc(hz(m), dur + 0.12, 'saw', detune=0.002 * ((m % 3) - 1), vib_rate=5.1, vib_depth=0.003)
        s += 0.35 * osc(hz(m), dur + 0.12, 'pulse', detune=-0.002)
        sig += s[:len(sig)]
    sig /= max(len(chord), 1) ** 0.7
    n = len(sig)
    sig *= adsr(n, 0.03, 0.08, 0.8, 0.12)
    return sig * gain


def lead_saw_sig(midi, dur, gain=1.0, vib=0.0035, detune=0.0, wave='saw'):
    f = hz(midi)
    n = sec(dur + 0.06)
    a = osc(f, dur + 0.06, wave, detune=0.004 + detune, vib_rate=5.6, vib_depth=vib, vib_delay=0.08, phase0=0.11)
    b = osc(f, dur + 0.06, wave, detune=-0.004, vib_rate=5.6, vib_depth=vib, vib_delay=0.12, phase0=0.47)
    c = osc(f * 2.0, dur + 0.06, 'tri', detune=0.001, vib_rate=5.6, vib_depth=vib, vib_delay=0.1, phase0=0.3)
    sig = 0.45 * a + 0.40 * b + 0.22 * c
    sig *= adsr(n, 0.015, 0.05, 0.82, 0.055)
    return sig * gain


def lead_flute_sig(midi, dur, gain=1.0, vib=0.0045):
    f = hz(midi)
    n = sec(dur + 0.09)
    t = np.arange(n) / SR
    s = osc(f, dur + 0.09, 'sine', vib_rate=5.2, vib_depth=vib, vib_delay=0.12)
    s += 0.28 * osc(f, dur + 0.09, 'tri', vib_rate=5.2, vib_depth=vib, vib_delay=0.12, phase0=0.2)
    s += 0.10 * osc(f * 2.0, dur + 0.09, 'sine', detune=0.0, phase0=0.3)
    breath = np.random.default_rng(int(midi * 17 + dur * 100)).standard_normal(n)
    breath = fft_filter(breath, hp=1800, lp=6000, hp_order=2, lp_order=2, pad=0.01) * 0.035
    env = adsr(n, 0.05, 0.12, 0.8, 0.09)
    return (s * 0.62 + breath) * env * gain


def reed_lead_sig(midi, dur, gain=1.0, vib=0.0048):
    f = hz(midi)
    n = sec(dur + 0.09)
    a = osc(f, dur + 0.09, 'saw', detune=0.0025, vib_rate=5.3, vib_depth=vib, vib_delay=0.1)
    b = osc(f, dur + 0.09, 'pulse', detune=-0.0031, vib_rate=5.3, vib_depth=vib, vib_delay=0.14, phase0=0.3)
    c = osc(f * 0.5, dur + 0.09, 'saw', detune=0.001)
    s = 0.42 * a + 0.34 * b + 0.20 * c
    s *= adsr(n, 0.032, 0.07, 0.82, 0.085)
    return s * gain


def pad_chord_sig(chord, dur, attack=0.45, release=0.9, gain=1.0, detune_cents=7.0):
    n = sec(dur + release)
    sig = np.zeros(n)
    for m in chord:
        for k, dc in enumerate((-detune_cents, 0.0, detune_cents)):
            s = osc(hz(m), dur + release, 'saw', detune=dc / 1200.0, phase0=0.13 * (k + 1) + 0.07 * m)
            sig[:len(s)] += s[:n]
    sig /= max(len(chord) * 3, 1) ** 0.75
    sig *= adsr(n, attack, 0.15, 0.86, release)
    return sig * gain


def bell_pluck_sig(midi, dur, gain=1.0):
    """Мягкое электропиано / колокольчик для поп-баллад и арпеджио."""
    f = hz(midi)
    n = sec(dur + 0.25)
    t = np.arange(n) / SR
    s = np.sin(2.0 * np.pi * f * t) * np.exp(-t / (dur * 0.55))
    s += 0.35 * np.sin(2.0 * np.pi * f * 2.0 * t) * np.exp(-t / (dur * 0.32))
    s += 0.18 * np.sin(2.0 * np.pi * f * 3.01 * t) * np.exp(-t / (dur * 0.2))
    na = min(sec(0.004), n)
    s[:na] *= np.linspace(0.0, 1.0, na)
    nr = min(sec(0.04), n)
    s[-nr:] *= np.linspace(1.0, 0.0, nr)
    return s * gain * 0.7


# ---------------------------------------------------------------- эффекты
def add_echo(buf, delay_s, feedback=0.34, taps=4, mix=0.32, pingpong=True):
    out = buf.copy()
    d = sec(delay_s)
    for k in range(1, taps + 1):
        g = mix * (feedback ** (k - 1))
        off = d * k
        if off >= len(buf):
            break
        src = buf[:len(buf) - off]
        if pingpong and (k % 2 == 1):
            out[off:, 0] += src[:, 1] * g
            out[off:, 1] += src[:, 0] * g
        else:
            out[off:] += src * g
    return out


def make_ir(dur=1.7, decay=0.42, seed=5, lp=4200.0):
    n = sec(dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(seed)
    ir = rng.standard_normal((n, 2)) * np.exp(-t / decay)[:, None]
    ir[:sec(0.014)] = 0.0
    ir = fft_filter(ir, hp=220, lp=lp, hp_order=2, lp_order=2, pad=0.02)
    ir /= np.sqrt(np.sum(ir * ir, axis=0, keepdims=True))
    return ir


def reverb(buf, wet=0.18, ir=None):
    if ir is None:
        ir = make_ir()
    n = len(buf)
    out = np.zeros_like(buf)
    for c in range(2):
        w = fft_convolve(buf[:, c], ir[:, c])[:n]
        out[:, c] = w
    return out * wet


def master_chain(buf, hp=45.0, lp=11500.0, peak_db=-2.0, target_rms_db=-15.5):
    y = fft_filter(buf, hp=hp, lp=lp, hp_order=2, lp_order=2, pad=0.1)
    y = normalize_rms(y, target_rms_db)
    y = normalize_peak(y, peak_db)
    return y


def write_stereo_wav(path, x):
    write_wav(path, np.clip(x, -1.0, 1.0), SR)
