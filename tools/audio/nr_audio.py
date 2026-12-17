#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Общие DSP-утилиты для генераторов аудио игры «Ночной рейс».

Только numpy + stdlib (wave). Без scipy/soundfile.
"""
import os
import wave
import numpy as np

SR = 44100


# ---------------------------------------------------------------- базовое ---
def db_to_lin(db):
    return 10.0 ** (db / 20.0)


def lin_to_db(x):
    return 20.0 * np.log10(max(float(x), 1e-12))


def to_float(samples):
    return np.asarray(samples, dtype=np.float64) / 32768.0


def rms(x):
    x = np.asarray(x, dtype=np.float64)
    return float(np.sqrt(np.mean(x * x)))


def peak(x):
    x = np.asarray(x, dtype=np.float64)
    return float(np.max(np.abs(x)))


def write_wav(path, x, sr=SR):
    """x: float [-1..1], (n,) mono или (n,2) stereo -> 16-bit PCM WAV."""
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    x = np.asarray(x, dtype=np.float64)
    if x.ndim == 1:
        n, ch = x.shape[0], 1
    else:
        n, ch = x.shape
    data = np.clip(np.round(x * 32767.0), -32768, 32767).astype('<i2')
    with wave.open(path, 'wb') as w:
        w.setnchannels(ch)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(data.tobytes())


def read_wav(path):
    """-> (float array, sr, channels). Mono -> (n,), stereo -> (n, ch)."""
    with wave.open(path, 'rb') as w:
        ch = w.getnchannels()
        sw = w.getsampwidth()
        sr = w.getframerate()
        n = w.getnframes()
        raw = w.readframes(n)
    if sw == 2:
        x = np.frombuffer(raw, dtype='<i2').astype(np.float64) / 32768.0
    elif sw == 1:
        x = (np.frombuffer(raw, dtype=np.uint8).astype(np.float64) - 128.0) / 128.0
    elif sw == 4:
        x = np.frombuffer(raw, dtype='<i4').astype(np.float64) / 2147483648.0
    else:
        raise ValueError('unsupported sample width: %d' % sw)
    if ch > 1:
        x = x.reshape(-1, ch)
    return x, sr, ch


def normalize_peak(x, peak_db):
    p = peak(x)
    if p < 1e-12:
        return x
    return x * (db_to_lin(peak_db) / p)


def normalize_rms(x, rms_db):
    r = rms(x)
    if r < 1e-12:
        return x
    return x * (db_to_lin(rms_db) / r)


def fade_in(x, n, curve='cos'):
    y = np.array(x, dtype=np.float64, copy=True)
    n = int(min(n, len(y)))
    if n <= 0:
        return y
    k = np.linspace(0.0, 1.0, n, endpoint=False)
    w = 0.5 - 0.5 * np.cos(np.pi * k) if curve == 'cos' else k
    if y.ndim == 2:
        w = w[:, None]
    y[:n] *= w
    return y


def fade_out(x, n, curve='cos'):
    y = np.array(x, dtype=np.float64, copy=True)
    n = int(min(n, len(y)))
    if n <= 0:
        return y
    k = np.linspace(0.0, 1.0, n, endpoint=True)
    w = 0.5 + 0.5 * np.cos(np.pi * k) if curve == 'cos' else 1.0 - k
    if y.ndim == 2:
        w = w[:, None]
    y[-n:] *= w
    return y


def smoothstep(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3.0 - 2.0 * x)


def crossfade_loop(raw, n, fade, equal_power=True):
    """Делает бесшовный луп длиной n из сырья длиной >= n + fade.

    Хвост raw[n:n+fade] плавно вкравливается в начало raw[0:fade].
    В точке склейки out[n-1] == raw[n-1] и out[0] == raw[n] — функция
    непрерывна по построению (для шума используется equal-power).
    """
    raw = np.asarray(raw, dtype=np.float64)
    assert len(raw) >= n + fade, 'raw too short for crossfade_loop'
    y = raw[:n].copy()
    u = np.linspace(0.0, 1.0, fade, endpoint=False)
    if equal_power:
        w_tail = np.cos(0.5 * np.pi * u)   # вес хвоста: 1 -> 0
        w_head = np.sin(0.5 * np.pi * u)   # вес начала: 0 -> 1
    else:
        w_tail = 1.0 - u
        w_head = u
    if y.ndim == 2:
        w_tail = w_tail[:, None]
        w_head = w_head[:, None]
    y[:fade] = raw[n:n + fade] * w_tail + raw[:fade] * w_head
    return y


# ------------------------------------------------------- FFT-фильтрация ---
def fft_gain(freqs, hp=None, lp=None, hp_order=2, lp_order=2,
             hp2=None, lp2=None, hp2_order=2, lp2_order=2):
    g = np.ones_like(freqs, dtype=np.float64)
    f = np.maximum(freqs, 1e-6)
    if hp is not None:
        g *= 1.0 / np.sqrt(1.0 + (hp / f) ** (2 * hp_order))
    if lp is not None:
        g *= 1.0 / np.sqrt(1.0 + (f / lp) ** (2 * lp_order))
    if hp2 is not None:
        g *= 1.0 / np.sqrt(1.0 + (hp2 / f) ** (2 * hp2_order))
    if lp2 is not None:
        g *= 1.0 / np.sqrt(1.0 + (f / lp2) ** (2 * lp2_order))
    return g


def fft_filter(x, sr=SR, hp=None, lp=None, hp_order=2, lp_order=2,
               hp2=None, lp2=None, hp2_order=2, lp2_order=2,
               circular=False, pad=0.25):
    """Zero-phase FFT-фильтр с мягкими (баттерворт-подобными) скатами.

    circular=True — фильтрация по кругу (для лупов, длина не меняется).
    circular=False — с zero-padding по краям (для one-shot), длина не меняется.
    """
    x = np.asarray(x, dtype=np.float64)
    one_d = (x.ndim == 1)
    if one_d:
        x = x[:, None]
    n = x.shape[0]
    if circular:
        npad = 0
        nfft = n
        xin = x
    else:
        npad = int(pad * sr)
        nfft = n + 2 * npad
        xin = np.zeros((nfft, x.shape[1]), dtype=np.float64)
        xin[npad:npad + n] = x
    freqs = np.fft.rfftfreq(nfft, 1.0 / sr)
    g = fft_gain(freqs, hp=hp, lp=lp, hp_order=hp_order, lp_order=lp_order,
                 hp2=hp2, lp2=lp2, hp2_order=hp2_order, lp2_order=lp2_order)
    spec = np.fft.rfft(xin, axis=0)
    y = np.fft.irfft(spec * g[:, None], n=nfft, axis=0)
    if not circular:
        y = y[npad:npad + n]
    if one_d:
        y = y[:, 0]
    return y


def fft_convolve(x, ir, circular=False):
    """FFT-свёртка одномерных сигналов. circular=True — по кругу длины len(x)."""
    x = np.asarray(x, dtype=np.float64)
    ir = np.asarray(ir, dtype=np.float64)
    n = len(x)
    if circular:
        m = n
        if len(ir) > m:
            ir_w = np.zeros(m)
            for s in range(0, len(ir), m):
                seg = ir[s:s + m]
                ir_w[:len(seg)] += seg
            ir = ir_w
        return np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(ir, m), m)
    m = n + len(ir) - 1
    mfft = 1 << int(np.ceil(np.log2(m)))
    return np.fft.irfft(np.fft.rfft(x, mfft) * np.fft.rfft(ir, mfft), mfft)[:m]


def resample_fft(x, sr_in, sr_out):
    """Качественный ресемплинг band-limited сигнала через FFT (без сдвига фазы)."""
    x = np.asarray(x, dtype=np.float64)
    if sr_in == sr_out:
        return x.copy()
    one_d = (x.ndim == 1)
    if one_d:
        x = x[:, None]
    n_in, ch = x.shape
    n_out = int(round(n_in * sr_out / float(sr_in)))
    # небольшой padding, чтобы края не «заворачивались»
    pad = int(0.05 * sr_in)
    nfft = 1 << int(np.ceil(np.log2(n_in + 2 * pad)))
    xin = np.zeros((nfft, ch))
    xin[pad:pad + n_in] = x
    X = np.fft.rfft(xin, axis=0)
    nfft_out = int(round(nfft * sr_out / float(sr_in)))
    nf_in = X.shape[0]
    nf_out = nfft_out // 2 + 1
    Y = np.zeros((nf_out, ch), dtype=np.complex128)
    k = min(nf_in, nf_out)
    Y[:k] = X[:k]
    if nfft_out < nfft:
        # при понижении частоты режем выше новой Найквист-частоты
        Y[-1] *= 0.0
    y = np.fft.irfft(Y * (nfft_out / float(nfft)), n=nfft_out, axis=0)
    start = int(round(pad * sr_out / float(sr_in)))
    y = y[start:start + n_out]
    if one_d:
        y = y[:, 0]
    return y


def resample_linear(x, sr_in, sr_out):
    """Простая линейная интерполяция (для огибающих / не-аудио)."""
    x = np.asarray(x, dtype=np.float64)
    n_out = int(round(len(x) * sr_out / float(sr_in)))
    xi = np.linspace(0.0, len(x) - 1.0, n_out)
    return np.interp(xi, np.arange(len(x)), x)


# ---------------------------------------------------------------- анализ ---
def stats(x, sr=SR):
    x = np.asarray(x, dtype=np.float64)
    if x.ndim == 1:
        p = peak(x)
        r = rms(x)
        dc = float(np.mean(x))
    else:
        p = peak(x)
        r = rms(x)
        dc = float(np.mean(x))
    return {
        'dur_s': len(x) / float(sr),
        'peak_db': lin_to_db(p),
        'rms_db': lin_to_db(r),
        'dc': dc,
    }


def loop_seam(x):
    """Метрики стыка лупа: скачок last->first против типичных шагов внутри.

    Возвращает dict: jump (last->first), typical_rms_step, p99_step, jump_ratio.
    jump_ratio ~ 1 или меньше — стык не выделяется на фоне сигнала.
    """
    x = np.asarray(x, dtype=np.float64)
    if x.ndim == 2:
        d = np.diff(x, axis=0)
        step_norm = np.sqrt(np.mean(d * d, axis=1))
        jump = np.sqrt(np.mean((x[0] - x[-1]) ** 2))
    else:
        d = np.diff(x)
        step_norm = np.abs(d)
        jump = float(np.abs(x[0] - x[-1]))
    typ = float(np.sqrt(np.mean(step_norm ** 2)))
    p99 = float(np.percentile(step_norm, 99))
    mx = float(np.max(step_norm))
    return {
        'jump': jump,
        'typ_step_rms': typ,
        'p99_step': p99,
        'max_step': mx,
        'jump_ratio': jump / max(typ, 1e-12),
    }
