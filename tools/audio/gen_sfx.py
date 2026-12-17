#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Генератор всех SFX для игры «Ночной рейс».

Выход: E:\\NightRoute\\assets\\audio\\sfx\\*.wav  (16-bit PCM, mono, 44100 Гц).
Все лупы бесшовные (периодические компоненты + круговая FFT-фильтрация +
кроссфейд/заворачивание хвостов по модулю). Скрипт воспроизводим (фикс. seed).
Запуск:  python gen_sfx.py [--out DIR] [--only name1,name2]
"""
import argparse
import os
import sys
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from nr_audio import (SR, write_wav, rms, peak, normalize_peak, normalize_rms, fade_in, fade_out,
                      smoothstep, crossfade_loop, fft_filter, fft_gain,
                      stats, loop_seam, db_to_lin, lin_to_db)

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_OUT = os.path.normpath(os.path.join(HERE, '..', '..', 'assets', 'audio', 'sfx'))


# ------------------------------------------------------------- помощники ---
def circ_noise(rng, n, hp=None, lp=None, hp_order=2, lp_order=2,
               hp2=None, lp2=None, hp2_order=2, lp2_order=2):
    """Круговой отфильтрованный белый шум длины n, RMS = 1."""
    x = rng.standard_normal(n)
    y = fft_filter(x, hp=hp, lp=lp, hp_order=hp_order, lp_order=lp_order,
                   hp2=hp2, lp2=lp2, hp2_order=hp2_order, lp2_order=lp2_order,
                   circular=True)
    return y / max(rms(y), 1e-12)


def lin_noise(rng, n, hp=None, lp=None, hp_order=2, lp_order=2,
              hp2=None, lp2=None, hp2_order=2, lp2_order=2):
    """Линейный (zero-padded) отфильтрованный белый шум длины n, RMS = 1."""
    x = rng.standard_normal(n)
    y = fft_filter(x, hp=hp, lp=lp, hp_order=hp_order, lp_order=lp_order,
                   hp2=hp2, lp2=lp2, hp2_order=hp2_order, lp2_order=lp2_order,
                   circular=False, pad=0.05)
    return y / max(rms(y), 1e-12)


def smooth_env(v, win_s):
    """Сглаживание огибающей окном Ханна (с продлением краёв)."""
    w = max(3, int(win_s * SR) | 1)
    k = np.hanning(w + 2)[1:-1]
    k /= k.sum()
    half = w // 2
    vp = np.concatenate([np.full(half, v[0]), v, np.full(half, v[-1])])
    return np.convolve(vp, k, mode='valid')


def smooth_curve(t, pts_t, pts_v, win_s=0.02):
    v = np.interp(t, pts_t, pts_v)
    return smooth_env(v, win_s)


def add_circ(buf, seg, pos):
    """Круговое добавление сегмента в буфер (хвост заворачивается в начало)."""
    n = len(buf)
    idx = (pos + np.arange(len(seg))) % n
    np.add.at(buf, idx, seg)


def pulse_env(phi, order=1.5):
    """Мягкий импульсный «выпуск»: 0..1, один максимум на 2π."""
    return (0.5 + 0.5 * np.sin(phi - 0.45)) ** order


# таблица гармоник дизельного холостого хода (доли порядка f0)
DIESEL_ORDERS = [
    # order, amp, phase, wobble_freq(Hz), wobble_index
    (0.5, 0.17, 0.35, 1.5, 0.30),
    (1.0, 0.42, 0.00, 2.0, 0.20),
    (1.5, 0.10, 1.25, 2.5, 0.18),
    (2.0, 0.27, 0.55, 2.0, 0.22),
    (2.5, 0.065, 2.05, 3.0, 0.15),
    (3.0, 0.18, 1.05, 2.5, 0.20),
    (3.5, 0.04, 0.25, 3.5, 0.12),
    (4.0, 0.115, 2.40, 2.0, 0.18),
    (5.0, 0.088, 0.70, 3.0, 0.15),
    (6.0, 0.062, 1.90, 2.5, 0.14),
    (7.0, 0.047, 0.40, 4.0, 0.10),
    (8.0, 0.037, 2.70, 3.0, 0.12),
    (10.0, 0.027, 1.10, 4.0, 0.10),
    (12.0, 0.019, 0.20, 3.5, 0.10),
    (14.0, 0.013, 1.60, 4.5, 0.08),
    (16.0, 0.008, 2.20, 5.0, 0.08),
    (18.0, 0.005, 0.90, 5.5, 0.06),
]


def diesel_tone(phi, t, orders=DIESEL_ORDERS, bright=1.0):
    """Сумма гармоник дизеля по готовой фазе phi(t)."""
    x = np.zeros_like(phi)
    for k, a, ph, wf, wi in orders:
        amp = a * (bright ** (k - 1.0) if bright != 1.0 else 1.0)
        pm = wi * np.sin(2.0 * np.pi * wf * t + 0.9 * ph)
        x += amp * np.sin(k * phi + ph + pm)
    return x


# =========================================================== 1. engine ====
def make_engine_loop(rng):
    """Холостой ход: 27 Гц (54 периода за 2 с), полупорядки, биения, шум."""
    N = int(2.0 * SR)
    t = np.arange(N) / SR
    f0 = 27.0
    phi = 2.0 * np.pi * f0 * t
    tone = diesel_tone(phi, t)
    # медленная «колбасня» оборотов (все частоты кратны 0.5 Гц -> период 2 с)
    am = (1.0 + 0.10 * np.sin(2 * np.pi * 1.5 * t + 0.3)
          + 0.055 * np.sin(2 * np.pi * 3.0 * t + 1.1)
          + 0.035 * np.sin(2 * np.pi * 5.5 * t + 2.2))
    tone *= am
    tone /= rms(tone)
    # шум впуска/выпуска, промодулированный вспышками
    nz = circ_noise(rng, N, hp=45, lp=360, hp_order=2, lp_order=2)
    comb = nz * (0.42 + 0.58 * pulse_env(phi, 1.5))
    x = tone + 0.30 * comb
    # мягкая эквализация «из-под капота» и тёплая сатурация (без памяти -> луп)
    x = fft_filter(x, hp=22, lp=1000, hp_order=2, lp_order=3, circular=True)
    x /= peak(x)
    x = np.tanh(1.9 * x)
    x -= np.mean(x)
    return normalize_peak(x, -6.0)


def make_engine_start(rng):
    """1.6 с: стартер (~0.84 с), вспышка, выход на холостой ход 27 Гц."""
    T = 1.6
    N = int(T * SR)
    t = np.arange(N) / SR
    t_catch = 0.84
    t_flare = 1.0
    t_idle = 1.34

    # ---- двигатель: частота вспышек
    f_e = np.zeros(N)
    m1 = (t >= t_catch) & (t < t_flare)
    u1 = (t[m1] - t_catch) / (t_flare - t_catch)
    f_e[m1] = 9.0 + (36.0 - 9.0) * smoothstep(u1)
    m2 = (t >= t_flare) & (t < t_idle)
    u2 = (t[m2] - t_flare) / (t_idle - t_flare)
    f_e[m2] = 36.0 + (27.0 - 36.0) * smoothstep(u2)
    f_e[t >= t_idle] = 27.0
    phi_e = 2.0 * np.pi * np.cumsum(f_e) / SR
    env_e = smooth_curve(t, [0.0, t_catch - 0.01, t_catch + 0.05, t_catch + 0.13,
                             t_flare + 0.04, t_idle, T],
                         [0.0, 0.0, 1.02, 1.16, 0.98, 0.84, 0.84], win_s=0.035)
    # гармоники: чуть ярче на вспышке, потом мягче
    tone = diesel_tone(phi_e, t)
    tone *= env_e
    tone *= (1.0 + 0.09 * np.sin(2 * np.pi * 2.6 * t + 0.4)
             + 0.05 * np.sin(2 * np.pi * 5.1 * t + 1.9))
    tone_n = tone / max(rms(tone), 1e-12)

    # шум выхлопа двигателя
    nz_e = lin_noise(rng, N, hp=55, lp=520, hp_order=2, lp_order=2)
    nz_env = env_e * (0.35 + 0.65 * pulse_env(phi_e, 1.5))
    nz_e = nz_e * nz_env
    # вспышка при схватывании
    tb = t - t_catch
    burst = np.zeros(N)
    mb = tb >= 0
    burst[mb] = (rng.standard_normal(int(mb.sum())))
    burst = fft_filter(burst, hp=70, lp=650, hp_order=2, lp_order=2, pad=0.05)
    burst /= max(rms(burst), 1e-12)
    burst *= np.where(tb >= 0, np.exp(-np.maximum(tb, 0) / 0.075) * smoothstep(tb / 0.012), 0.0)

    # ---- стартер (0.045 .. 0.84 с)
    s_on, s_off = 0.045, 0.835
    u = np.clip((t - s_on) / (s_off - s_on), 0.0, 1.0)
    crank_f = np.where(t >= s_on, 2.35 + 1.45 * smoothstep(u * 1.15), 0.0)
    crank_phi = 2.0 * np.pi * np.cumsum(crank_f) / SR
    comp_s = 0.5 + 0.5 * np.sin(2.0 * crank_phi - 0.5)       # 2 такта сжатия на оборот
    comp_p = comp_s ** 1.6
    env_s = smoothstep((t - s_on) / 0.03) * (1.0 - smoothstep((t - (s_off - 0.035)) / 0.035))
    # мотор стартера: под нагрузкой чуть проседает по частоте
    f_m = 176.0 + 22.0 * smoothstep(u) - 16.0 * (comp_s - 0.5)
    phi_m = 2.0 * np.pi * np.cumsum(f_m * (t >= s_on)) / SR
    whine = (np.sin(phi_m) + 0.46 * np.sin(2.0 * phi_m + 0.5)
             + 0.24 * np.sin(3.0 * phi_m + 1.1) + 0.12 * np.sin(4.0 * phi_m + 0.2)
             + 0.06 * np.sin(6.0 * phi_m + 0.7) + 0.04 * np.sin(8.0 * phi_m + 1.5))
    whine *= env_s * (0.52 + 0.48 * comp_p)
    whine = whine / max(rms(whine), 1e-12)
    s_noise = lin_noise(rng, N, hp=650, lp=3300, hp_order=2, lp_order=2)
    s_noise *= env_s * (0.55 + 0.45 * comp_p)
    s_noise = s_noise / max(rms(s_noise), 1e-12)

    # щелчок втягивающего реле и мелкие щелчки
    def click(t0, f_lo, f_hi, tau_n, amp, tau_sine=0.004, f_sine=1400.0):
        dt = t - t0
        m = dt >= 0
        out = np.zeros(N)
        if not np.any(m):
            return out
        n = rng.standard_normal(int(m.sum()))
        n = np.convolve(n, np.array([1.0, -0.85]), mode='same')  # грубый ВЧ-акцент
        out[m] = (amp * (0.8 * n / 2.5 * np.exp(-dt[m] / tau_n)
                         + 0.6 * np.sin(2 * np.pi * f_sine * dt[m]) * np.exp(-dt[m] / tau_sine)
                         + 0.5 * np.sin(2 * np.pi * 170.0 * dt[m]) * np.exp(-dt[m] / 0.018)))
        return out

    clicks = (click(0.018, 0, 0, 0.006, 0.55, tau_sine=0.0035, f_sine=1650.0)
              + click(0.030, 0, 0, 0.010, 0.30, tau_sine=0.006, f_sine=980.0)
              + click(s_off - 0.005, 0, 0, 0.008, 0.28, tau_sine=0.005, f_sine=1200.0))

    # ---- сборка
    x = (0.92 * tone_n
         + 0.21 * nz_e / max(rms(nz_e), 1e-12) * env_e
         + 0.42 * burst
         + 0.30 * whine
         + 0.10 * s_noise
         + clicks)
    x = fft_filter(x, hp=28, lp=4800, hp_order=2, lp_order=2, pad=0.05)
    x = fade_in(x, int(0.004 * SR))
    x = fade_out(x, int(0.028 * SR))
    x /= peak(x)
    x = np.tanh(1.25 * x) / np.tanh(1.25)
    return normalize_peak(x, -2.5)


def make_engine_stop(rng):
    """1.2 с: двигатель глохнет — падение тона, дрожь, последний выдох."""
    T = 1.2
    N = int(T * SR)
    t = np.arange(N) / SR
    pts_t = [0.0, 0.03, 0.22, 0.45, 0.66, 0.82, 0.94, 1.05, 1.12, T]
    pts_f = [27.0, 27.7, 25.2, 20.0, 14.5, 10.8, 8.4, 7.2, 6.8, 6.6]
    f_e = smooth_curve(t, pts_t, pts_f, win_s=0.04)
    phi = 2.0 * np.pi * np.cumsum(f_e) / SR
    tone = diesel_tone(phi, t)
    # замедление вспышек: пульсация выпуска становится всё реже
    puff = pulse_env(phi, 1.4)
    # дрожь/пропуски вспышек
    sputter = np.ones(N)
    for tc, depth, wid in [(0.44, 0.42, 0.020), (0.63, 0.50, 0.022),
                           (0.78, 0.52, 0.024), (0.905, 0.60, 0.026),
                           (1.005, 0.68, 0.024)]:
        sputter *= 1.0 - depth * np.exp(-0.5 * ((t - tc) / wid) ** 2)
    trem = 1.0 + 0.16 * np.sin(2 * np.pi * 9.5 * t + 0.3) * np.clip(1.0 - t / 0.8, 0.0, 1.0)
    env = smooth_curve(t, [0.0, 0.035, 0.25, 0.50, 0.72, 0.86, 0.96, 1.06, 1.12, T],
                       [0.0, 1.0, 0.94, 0.86, 0.80, 0.66, 0.46, 0.24, 0.0, 0.0], win_s=0.03)
    env *= (0.58 + 0.42 * puff) * sputter * trem
    tone = tone / max(rms(tone), 1e-12) * env
    nz = lin_noise(rng, N, hp=50, lp=430, hp_order=2, lp_order=2)
    nz *= env * (0.45 + 0.55 * pulse_env(phi, 1.4))
    nz = nz / max(rms(nz), 1e-12)
    # слабый металлический дребезг на затухании
    rattle = (np.sin(phi * 41.0 + 0.2) * 0.5 + np.sin(phi * 67.0 + 1.4) * 0.35)
    rattle *= env ** 2 * (0.4 + 0.6 * (0.5 + 0.5 * np.sin(phi * 7.0)))
    x = tone + 0.24 * nz + 0.035 * rattle
    x = fft_filter(x, hp=24, lp=2200, hp_order=2, lp_order=2, pad=0.05)
    x = fade_in(x, int(0.015 * SR))
    x = fade_out(x, int(0.06 * SR))
    x /= peak(x)
    x = np.tanh(1.35 * x) / np.tanh(1.35)
    return normalize_peak(x, -3.0)


def make_engine_crank(rng):
    """Бесшовный луп 2.0 с: стартер прокручивает холодный дизель («рух-рух-рух»)."""
    dur = 2.0
    N = int(dur * SR)
    t = np.arange(N) / SR
    # 3 об/с -> 6 оборотов за 2 с; 2 такта сжатия на оборот -> пульсация 12 Гц (24 цикла)
    comp = 0.5 + 0.5 * np.sin(2.0 * np.pi * 12.0 * t - 0.6)
    comp_p = comp ** 1.7
    # наждачный вой стартера (170 Гц = 340 циклов) с просадкой на сжатии
    phi_m = 2.0 * np.pi * 170.0 * t
    whine = (np.sin(phi_m) + 0.46 * np.sin(2.0 * phi_m + 0.5)
             + 0.24 * np.sin(3.0 * phi_m + 1.1) + 0.12 * np.sin(4.0 * phi_m + 0.2)
             + 0.06 * np.sin(6.0 * phi_m + 0.7) + 0.04 * np.sin(8.0 * phi_m + 1.5))
    whine *= (0.50 + 0.50 * comp_p)
    whine = whine / max(rms(whine), 1e-12) * 0.42
    # низкие «толчки» поршней
    thump = (0.55 * np.sin(2.0 * np.pi * 30.0 * t + 0.4)
             + 0.32 * np.sin(2.0 * np.pi * 60.0 * t + 1.2)
             + 0.18 * np.sin(2.0 * np.pi * 90.0 * t + 2.1))
    thump *= (0.30 + 0.70 * comp_p)
    thump = thump / max(rms(thump), 1e-12) * 0.46
    # шум щёток/шестерён и глухой шорох впуска
    nz_hi = circ_noise(rng, N, hp=520, lp=2800, hp_order=2, lp_order=2) * (0.5 + 0.5 * comp_p) * 0.17
    nz_lo = circ_noise(rng, N, hp=42, lp=320, hp_order=2, lp_order=2) * (0.4 + 0.6 * comp_p) * 0.25
    x = whine + thump + nz_hi + nz_lo
    x = fft_filter(x, hp=30, lp=3600, hp_order=2, lp_order=2, circular=True)
    x /= peak(x)
    x = np.tanh(1.5 * x) / np.tanh(1.5)
    x -= np.mean(x)
    return normalize_peak(x, -5.0)


def make_key_jingle(rng):
    """0.68 с: связка ключей звякает, когда её берут или вставляют в замок."""
    T = 0.68
    N = int(T * SR)
    t = np.arange(N) / SR
    y = np.zeros(N)
    times = [0.01, 0.065, 0.125, 0.185, 0.265, 0.335, 0.425]
    for k, t0 in enumerate(times):
        amp = rng.uniform(0.35, 1.0) * (0.86 ** k)
        base = rng.uniform(2600.0, 5200.0)
        ln = int(0.22 * SR)
        tt = np.arange(ln) / SR
        ping = np.zeros(ln)
        for mult, a, tau in ((1.0, 1.0, 0.045), (1.47, 0.55, 0.030),
                             (2.09, 0.40, 0.020), (2.83, 0.25, 0.014)):
            ping += a * np.sin(2.0 * np.pi * base * mult * tt + rng.uniform(0, 6.28)) * np.exp(-tt / tau)
        ping *= amp
        i0 = int(t0 * SR)
        m = min(ln, N - i0)
        y[i0:i0 + m] += ping[:m]
    nz = rng.standard_normal(N)
    nz = fft_filter(nz, hp=1800, lp=6500, hp_order=2, lp_order=2, pad=0.02)
    env = np.exp(-((t - 0.10) / 0.08) ** 2) + 0.6 * np.exp(-((t - 0.33) / 0.09) ** 2)
    y += nz / max(peak(nz), 1e-12) * env * 0.10
    y = fft_filter(y, hp=600, lp=7800, hp_order=2, lp_order=2, pad=0.02)
    y = fade_in(fade_out(y, int(0.05 * SR)), int(0.003 * SR))
    return normalize_peak(y, -8.0)


# ============================================================== 2. шины ===
def make_tire_snow_loop(rng):
    """2.0 с луп: мягкое шипение/хруст шин по снегу."""
    N = int(2.0 * SR)
    t = np.arange(N) / SR
    base = circ_noise(rng, N, hp=620, lp=3200, hp_order=2, lp_order=2,
                      hp2=260, lp2=5200, hp2_order=1, lp2_order=2)
    # вдыхаемый «низ» снега под шиной
    low = circ_noise(rng, N, hp=180, lp=620, hp_order=2, lp_order=2)
    # медленная неоднородность (все частоты кратны 0.5 Гц -> период 2 с)
    mod = (1.0 + 0.16 * np.sin(2 * np.pi * 0.5 * t + 0.4)
           + 0.10 * np.sin(2 * np.pi * 1.0 * t + 1.7)
           + 0.07 * np.sin(2 * np.pi * 2.0 * t + 0.9)
           + 0.045 * np.sin(2 * np.pi * 3.0 * t + 2.5)
           + 0.03 * np.sin(2 * np.pi * 5.0 * t + 0.1))
    # круговая низкочастотная случайная огибающая
    lf = fft_filter(rng.standard_normal(N), lp=4.0, hp=0.4, hp_order=1, lp_order=2, circular=True)
    lf = lf / max(rms(lf), 1e-12)
    env = np.clip(0.82 + 0.22 * lf, 0.45, 1.18) * mod
    bed = base * env
    # крупка/хруст: короткие зёрна-щелчки
    g_car = circ_noise(rng, N, hp=1500, lp=5000, hp_order=2, lp_order=2)
    g_env = np.zeros(N)
    n_grains = 58
    for _ in range(n_grains):
        pos = int(rng.integers(0, N))
        dur = rng.uniform(0.012, 0.040)
        glen = int(dur * 6.0 * SR)
        tg = np.arange(glen) / SR
        tau = dur / 3.0
        e = np.exp(-tg / tau) * np.minimum(1.0, tg / 0.0008)
        e *= rng.uniform(0.25, 1.0)
        add_circ(g_env, e, pos)
    g_env = fft_filter(g_env, lp=60, hp=1, hp_order=1, lp_order=2, circular=True)
    crackle = g_car * g_env
    crackle = crackle / max(rms(crackle), 1e-12)
    x = bed / rms(bed) + 0.42 * crackle + 0.20 * (low * env) / rms(low * env)
    x = fft_filter(x, hp=140, lp=3600, hp_order=2, lp_order=2,
                   lp2=5600, lp2_order=2, circular=True)
    return normalize_peak(x, -6.0)


# ============================================================== 3. ветер ===
def gust_envelope(rng, t, period_s, weights, sharp=1.0):
    """Плавная периодическая огибающая порывов (период = period_s), 0..1."""
    g = np.zeros_like(t)
    for k, a in weights:
        g += a * np.sin(2.0 * np.pi * k * t / period_s + rng.uniform(0, 2 * np.pi))
    g = (g - np.mean(g)) / max(np.std(g), 1e-12)
    return 0.5 + 0.5 * np.tanh(sharp * g)


def make_wind_loop(rng):
    """8.0 с луп: низкий зимний ветер с медленными порывами, без свиста."""
    T = 8.0
    N = int(T * SR)
    t = np.arange(N) / SR
    weights = [(1, 1.0), (2, 0.70), (3, 0.52), (4, 0.36), (5, 0.26),
               (6, 0.20), (7, 0.14), (9, 0.09), (11, 0.06)]
    g1 = gust_envelope(rng, t, T, weights, sharp=0.95)
    g2 = gust_envelope(rng, t, T, weights, sharp=1.05)
    g3 = gust_envelope(rng, t, T, weights, sharp=0.80)
    # сдвиги по фазе (циклические) — порывы «докатываются» до верхних слоёв
    g2d = np.roll(g2, int(0.35 * SR))
    g3d = np.roll(g3, int(0.60 * SR))

    low = (circ_noise(rng, N, hp=30, lp=150, hp_order=2, lp_order=2)
           + 0.55 * circ_noise(rng, N, hp=22, lp=70, hp_order=2, lp_order=3,
                               hp2=15, hp2_order=0))
    low = low / rms(low) * (0.62 + 0.38 * g1)

    mid = circ_noise(rng, N, hp=140, lp=620, hp_order=2, lp_order=2)
    mid = mid / rms(mid) * (0.14 + 0.92 * g2 ** 1.7)

    moan = circ_noise(rng, N, hp=95, lp=250, hp_order=3, lp_order=3)
    moan = moan / rms(moan) * (0.08 + 0.92 * g3d ** 2.1)

    air = circ_noise(rng, N, hp=650, lp=2000, hp_order=2, lp_order=2)
    air = air / rms(air) * (0.04 + 0.96 * g2d ** 2.6)

    x = 1.00 * low + 0.62 * mid + 0.36 * moan + 0.20 * air
    x = fft_filter(x, hp=20, lp=2300, hp_order=2, lp_order=2,
                   lp2=3600, lp2_order=2, circular=True)
    x -= np.mean(x)
    # выравниваем умеренно, чтобы порывы не были громкими
    x = normalize_peak(x, -4.0)
    return x


# ============================================================== 4. радио ===
def make_radio_static_loop(rng):
    """3.0 с луп: эфирный шум пустой частоты 300–3500 Гц + редкий треск."""
    N = int(3.0 * SR)
    t = np.arange(N) / SR
    base = circ_noise(rng, N, hp=300, lp=3400, hp_order=3, lp_order=3,
                      hp2=380, lp2=2800, hp2_order=1, lp2_order=1)
    # лёгкое «дыхание» эфира (частоты кратны 1/3 Гц -> период 3 с)
    am = (1.0 + 0.085 * np.sin(2 * np.pi * (1.0 / 3.0) * t + 0.4)
          + 0.060 * np.sin(2 * np.pi * (2.0 / 3.0) * t + 1.9)
          + 0.050 * np.sin(2 * np.pi * 1.0 * t + 0.2)
          + 0.035 * np.sin(2 * np.pi * (5.0 / 3.0) * t + 2.6))
    # треск: короткие всплески-разряды, завёрнутые по кругу
    car = circ_noise(rng, N, hp=500, lp=3200, hp_order=2, lp_order=2)
    c_env = np.zeros(N)
    n_pops = 46
    for _ in range(n_pops):
        pos = int(rng.integers(0, N))
        tau = rng.uniform(0.0012, 0.0075)
        glen = int(min(0.06, tau * 8) * SR)
        tg = np.arange(glen) / SR
        e = np.exp(-tg / tau) * rng.uniform(0.15, 1.0) ** 1.5
        # иногда двойной щелчок
        if rng.random() < 0.30:
            e2 = np.zeros(glen)
            shift = int(rng.uniform(0.004, 0.018) * SR)
            if shift < glen:
                e2[shift:] = e[:glen - shift] * 0.6
            e = e + e2
        add_circ(c_env, e, pos)
    crack = car * c_env
    crack = crack / max(rms(crack), 1e-12)
    x = base * am + 0.16 * crack
    x = fft_filter(x, hp=290, lp=3600, hp_order=2, lp_order=2, circular=True)
    x -= np.mean(x)
    return normalize_rms(x, -20.0)


def make_radio_tune(rng):
    """0.35 с: щелчок переключателя + всплеск помех при смене волны."""
    T = 0.35
    N = int(T * SR)
    t = np.arange(N) / SR
    x = np.zeros(N)
    # щелчок
    t0 = 0.008
    dt = t - t0
    m = dt >= 0
    nclick = rng.standard_normal(int(m.sum()))
    nclick = fft_filter(nclick, hp=650, lp=3600, hp_order=2, lp_order=2, pad=0.02)
    nclick /= max(peak(nclick), 1e-12)
    x[m] += (0.72 * nclick * np.exp(-dt[m] / 0.0055)
             + 0.50 * np.sin(2 * np.pi * 1750.0 * dt[m]) * np.exp(-dt[m] / 0.0035)
             + 0.48 * np.sin(2 * np.pi * 330.0 * dt[m]) * np.exp(-dt[m] / 0.013))
    # всплеск помех
    burst = lin_noise(rng, N, hp=320, lp=3300, hp_order=2, lp_order=2)
    env_b = smooth_curve(t, [0.0, 0.028, 0.050, 0.078, 0.115, 0.150, 0.195, 0.235, 0.275, 0.315, T],
                         [0.0, 0.0, 0.85, 0.55, 0.82, 0.50, 0.66, 0.40, 0.22, 0.0, 0.0],
                         win_s=0.010)
    x += 0.86 * burst * env_b
    # «гетеродин»: короткий уходящий свист настройки (два тона, мягко)
    env_s = np.sin(np.pi * np.clip((t - 0.030) / 0.200, 0.0, 1.0)) ** 2
    env_s *= np.clip(1.0 - smoothstep((t - 0.20) / 0.08), 0, 1)
    f_sw = 1750.0 * np.exp(-np.log(1750.0 / 430.0) * np.clip((t - 0.03) / 0.19, 0.0, 1.0))
    ph = 2 * np.pi * np.cumsum(f_sw) / SR
    flutter = 0.72 + 0.28 * np.sin(2 * np.pi * 41.0 * t + 0.6)
    sw = (np.sin(ph) + 0.28 * np.sin(2.0 * ph + 0.4) + 0.12 * np.sin(3.0 * ph + 1.1))
    f_sw2 = 900.0 * np.exp(np.log(2400.0 / 900.0) * np.clip((t - 0.05) / 0.18, 0.0, 1.0))
    ph2 = 2 * np.pi * np.cumsum(f_sw2) / SR
    sw2 = np.sin(ph2 + 0.5) * np.sin(np.pi * np.clip((t - 0.05) / 0.19, 0.0, 1.0)) ** 2
    x += 0.26 * sw * env_s * flutter + 0.085 * sw2 * flutter
    x = fft_filter(x, hp=230, lp=3800, hp_order=2, lp_order=2, pad=0.04)
    x = fade_in(x, int(0.003 * SR))
    x = fade_out(x, int(0.03 * SR))
    x -= np.mean(x)
    return normalize_peak(x, -4.0)


def make_roger_beep(rng):
    """0.25 с: двухтональный радиописк конца передачи (1175 -> 880 Гц), мягкий."""
    T = 0.25
    N = int(T * SR)
    t = np.arange(N) / SR

    def tone_seg(freq, t_start, dur, amp=1.0):
        seg = np.zeros(N)
        m = (t >= t_start) & (t < t_start + dur)
        tl = t[m] - t_start
        w = np.sin(np.pi * tl / dur) ** 1.4          # мягкие края
        # лёгкое ограничение полосы «радио»: основной тон + слабые гармоники
        s = (np.sin(2 * np.pi * freq * tl)
             + 0.10 * np.sin(2 * np.pi * 2 * freq * tl + 0.4)
             + 0.045 * np.sin(2 * np.pi * 3 * freq * tl + 1.0))
        seg[m] = amp * w * s
        return seg

    x = tone_seg(1175.0, 0.012, 0.085) + tone_seg(880.0, 0.106, 0.112)
    x = fft_filter(x, hp=330, lp=3100, hp_order=2, lp_order=3, pad=0.05)
    x /= peak(x)
    x = np.tanh(1.3 * x) / np.tanh(1.3)
    x = fade_out(x, int(0.012 * SR))
    return normalize_peak(x, -9.0)


def make_hazard_tick(rng):
    """0.12 с: тихий щелчок реле аварийки (двухчастный «тик»)."""
    T = 0.12
    N = int(T * SR)
    t = np.arange(N) / SR
    x = np.zeros(N)

    def clack(t0, g, pitch=1.0, bright=1.0):
        dt = t - t0
        m = dt >= 0
        if not np.any(m):
            return
        d = dt[m]
        nr = rng.standard_normal(int(m.sum()))
        # простой полосовой акцент: разность соседних сэмплов
        nr = np.concatenate([[0.0], np.diff(nr)])
        nr /= max(peak(nr), 1e-12)
        x[m] += g * (
            0.62 * np.sin(2 * np.pi * 1850.0 * pitch * d) * np.exp(-d / 0.0016)
            + 0.55 * np.sin(2 * np.pi * 610.0 * pitch * d + 0.3) * np.exp(-d / 0.0040)
            + 0.42 * np.sin(2 * np.pi * 290.0 * pitch * d + 0.8) * np.exp(-d / 0.0085)
            + 0.13 * bright * np.sin(2 * np.pi * 2950.0 * pitch * d) * np.exp(-d / 0.012)
            + 0.40 * nr * np.exp(-d / 0.0030)
        )

    clack(0.005, 1.0, 1.0, 1.0)
    clack(0.021, 0.34, 1.06, 0.7)
    x = fft_filter(x, hp=120, lp=5200, hp_order=1, lp_order=2, pad=0.03)
    x = fade_in(x, int(0.0015 * SR))
    x = fade_out(x, int(0.015 * SR))
    x -= np.mean(x)
    return normalize_peak(x, -9.0)


# ============================================================== 5. поезд ===
def wheel_hit(rng, pitch=1.0, metal=1.0, body=1.0):
    """Одиночный удар колеса на стыке (тук): низкий удар + стук + металл."""
    T = 0.55
    n = int(T * SR)
    tl = np.arange(n) / SR
    att = smoothstep(tl / 0.0015)
    # низкий удар (корпус вагона)
    thump = (1.00 * np.sin(2 * np.pi * (84.0 * pitch) * tl + 0.2) * np.exp(-tl / 0.055)
             + 0.48 * np.sin(2 * np.pi * (131.0 * pitch) * tl + 0.5) * np.exp(-tl / 0.028)
             + 0.30 * np.sin(2 * np.pi * (196.0 * pitch) * tl + 1.1) * np.exp(-tl / 0.016))
    # стук (короткий полосовой шум)
    kn = rng.standard_normal(n)
    kn = fft_filter(kn, hp=230, lp=950, hp_order=2, lp_order=2, pad=0.05)
    kn /= max(peak(kn), 1e-12)
    knock = kn * np.exp(-tl / 0.021) * smoothstep(tl / 0.0010)
    # металлический отзвук (негармонические партиалы)
    parts = [(1120.0, 0.100, 0.23), (1680.0, 0.075, 0.18), (2310.0, 0.055, 0.115),
             (3160.0, 0.038, 0.09), (4030.0, 0.025, 0.065)]
    ring = np.zeros(n)
    for f, tau, a in parts:
        ff = f * pitch * rng.uniform(0.96, 1.04)
        ring += a * np.sin(2 * np.pi * ff * tl + rng.uniform(0, 2 * np.pi)) * np.exp(-tl / tau)
    mn = rng.standard_normal(n)
    mn = fft_filter(mn, hp=1600, lp=4600, hp_order=2, lp_order=2, pad=0.05)
    mn /= max(peak(mn), 1e-12)
    ring_n = mn * np.exp(-tl / 0.020) * 0.26
    y = body * thump + 0.88 * knock + metal * (1.0 * ring + ring_n)
    return y * att


def make_train_clatter_loop(rng):
    """3.2 с луп: «тук-тук-тук… тук-тук» + низкий гул + лёгкий металлический отзвук."""
    T = 3.2
    N = int(T * SR)
    t = np.arange(N) / SR
    # низкий гул состава (круговой)
    bed = (circ_noise(rng, N, hp=28, lp=140, hp_order=2, lp_order=2)
           + 0.40 * circ_noise(rng, N, hp=110, lp=260, hp_order=2, lp_order=2))
    bed *= (1.0 + 0.10 * np.sin(2 * np.pi * (1.0 / 3.2) * t + 0.4)
            + 0.06 * np.sin(2 * np.pi * (2.0 / 3.2) * t + 1.2)
            + 0.04 * np.sin(2 * np.pi * (4.0 / 3.2) * t + 2.0))
    bed = bed / rms(bed)
    hits = np.zeros(N)
    # «тук-тук-тук … тук-тук»
    pattern = [(0.21, 0.84, 0.97), (0.43, 1.00, 1.00), (0.65, 0.76, 1.04),
               (1.93, 0.93, 1.01), (2.15, 0.81, 0.96)]
    for th, strength, pitch in pattern:
        pos = int(round(th * SR))
        add_circ(hits, strength * wheel_hit(rng, pitch=pitch, metal=1.0), pos)
        # далёкое эхо-отражение от следующего вагона (тихо, мягче)
        ghost = wheel_hit(rng, pitch=pitch * 0.92, metal=0.55, body=0.9)
        add_circ(hits, 0.14 * strength * ghost, (pos + int(0.315 * SR)) % N)
    # лёгкая шумо-подложка «качения» (тихая, круговая)
    roll = circ_noise(rng, N, hp=180, lp=1400, hp_order=2, lp_order=2)
    roll *= (0.55 + 0.45 * (0.5 + 0.5 * np.sin(2 * np.pi * (2.0 / 3.2) * t + 0.2)) ** 2)
    roll = roll / rms(roll)
    mix = hits / rms(hits) + 2.0 * bed + 0.32 * roll
    mix = fft_filter(mix, hp=26, lp=5200, hp_order=2, lp_order=2, circular=True)
    mix -= np.mean(mix)
    return normalize_peak(mix, -5.0)


def make_train_horn(rng):
    """3.5 с: далёкий двухтональный гудок тепловоза (G3 + B3), эхо/дистанция."""
    T = 3.5
    N = int(T * SR)
    t = np.arange(N) / SR
    tones = [196.0, 246.94]                    # G3 + B3 (большая терция)
    # огибающая: мягкая атака, плавный спад до ~3.0 с
    att = smoothstep(t / 0.26)
    rel = 1.0 - smoothstep((t - 1.72) / 1.25)
    env = att * rel
    # лёгкий «подъезд» по высоте в начале
    scoop = 1.0 - 0.022 * np.exp(-t / 0.11)
    horn = np.zeros(N)
    for f0 in tones:
        for det, ph0 in [(-0.0028, 0.3), (0.0030, 1.7), (0.0, 0.9)]:
            f = f0 * (1.0 + det) * scoop
            ph = 2 * np.pi * np.cumsum(f) / SR + ph0
            s = np.zeros(N)
            for k in range(1, 11):
                if k * f0 > 1600.0:
                    break
                ak = 1.0 / (k ** 1.08)
                if k % 2 == 0:
                    ak *= 0.62                    # мягче чётные -> «рупорный» тембр
                s += ak * np.sin(k * ph + 0.17 * k * k)
            horn += (0.42 if det != 0.0 else 0.32) * s
    horn *= env * (1.0 + 0.035 * np.sin(2 * np.pi * 5.3 * t + 0.4))
    horn = horn / peak(horn)
    # дистанция: приглушённые верха
    horn = fft_filter(horn, hp=55, lp=1050, hp_order=2, lp_order=2, pad=0.2)
    # эхо и реверб «просторов»: пишем в буфер с запасом
    extra = int(1.2 * SR)
    full = np.zeros(N + extra)
    full[:N] += horn
    for delay, gain, lp in [(0.30, 0.34, 800.0), (0.60, 0.17, 620.0), (0.92, 0.085, 480.0)]:
        e = fft_filter(horn, hp=55, lp=lp, hp_order=2, lp_order=2, pad=0.15)
        d = int(delay * SR)
        full[d:d + N] += gain * e
    # диффузное эхо (шумовой IR)
    ir_len = int(0.9 * SR)
    ti = np.arange(ir_len) / SR
    ir = rng.standard_normal(ir_len) * np.exp(-ti / 0.22) * smoothstep(ti / 0.02)
    ir = fft_filter(ir, hp=90, lp=900, hp_order=2, lp_order=2, pad=0.05)
    ir /= max(np.sqrt(np.sum(ir * ir)), 1e-12)
    wet = np.convolve(horn, ir, mode='full')[:N + extra]
    if len(wet) < N + extra:
        wet = np.pad(wet, (0, N + extra - len(wet)))
    full += 0.30 * wet
    y = full[:N].copy()
    y = fade_in(y, int(0.006 * SR))
    y = fade_out(y, int(0.45 * SR))
    y -= np.mean(y)
    return normalize_peak(y, -6.0)


# ============================================================== 6. прочее ==
def make_lamp_buzz_loop(rng):
    """2.0 с луп: очень тихое гудение натриевого фонаря (50 Гц + гармоники)."""
    N = int(2.0 * SR)
    t = np.arange(N) / SR
    f0 = 50.0                                    # 100 периодов за 2 с
    harmonics = [(1, 0.22, 0.3), (2, 1.00, 0.0), (3, 0.14, 1.2), (4, 0.42, 0.6),
                 (5, 0.075, 2.0), (6, 0.21, 1.4), (7, 0.045, 0.1), (8, 0.10, 2.4),
                 (9, 0.028, 1.8), (10, 0.055, 0.9), (12, 0.030, 2.1),
                 (14, 0.018, 0.4), (16, 0.011, 1.6), (18, 0.007, 2.7)]
    tone = np.zeros(N)
    for k, a, ph in harmonics:
        # лёгкая фазовая шероховатость (кратна 0.5 Гц -> периодична)
        pm = 0.035 * np.sin(2 * np.pi * 0.5 * t + 0.7 * k) + 0.02 * np.sin(2 * np.pi * 1.5 * t + 0.3 * k)
        tone += a * np.sin(2 * np.pi * k * f0 * t + ph + pm)
    tone /= rms(tone)
    # шероховатость дуги: полосовой шум, промодулированный 100 Гц
    rough = circ_noise(rng, N, hp=420, lp=2600, hp_order=2, lp_order=2,
                       lp2=4200, lp2_order=1)
    rough *= (0.30 + 0.70 * (0.5 + 0.5 * np.sin(2 * np.pi * 100.0 * t)) ** 2)
    rough = rough / rms(rough)
    am = 1.0 + 0.045 * np.sin(2 * np.pi * 0.5 * t + 0.2) + 0.025 * np.sin(2 * np.pi * 1.0 * t + 1.1)
    x = tone * am + 0.085 * rough
    x = fft_filter(x, hp=38, lp=3000, hp_order=2, lp_order=2, circular=True)
    x -= np.mean(x)
    return normalize_rms(x, -27.0)


def make_ui_click(rng):
    """0.08 с: мягкий тихий щелчок для кнопок меню."""
    T = 0.08
    N = int(T * SR)
    t = np.arange(N) / SR
    att = smoothstep(t / 0.0022)
    body = (1.00 * np.sin(2 * np.pi * 720.0 * t + 0.3) * np.exp(-t / 0.0105)
            + 0.26 * np.sin(2 * np.pi * 1440.0 * t + 0.7) * np.exp(-t / 0.0045)
            + 0.10 * np.sin(2 * np.pi * 2160.0 * t) * np.exp(-t / 0.0025))
    nr = rng.standard_normal(N)
    nr = fft_filter(nr, hp=550, lp=2900, hp_order=2, lp_order=2, pad=0.03)
    nr /= max(peak(nr), 1e-12)
    x = att * (body + 0.30 * nr * np.exp(-t / 0.0032))
    x = fft_filter(x, hp=160, lp=3600, hp_order=1, lp_order=2, pad=0.03)
    x = fade_in(x, int(0.0015 * SR))
    x = fade_out(x, int(0.02 * SR))
    return normalize_peak(x, -11.0)


# ================================================================== main ===
GENERATORS = [
    ('engine_loop', make_engine_loop, True),
    ('engine_start', make_engine_start, False),
    ('engine_stop', make_engine_stop, False),
    ('tire_snow_loop', make_tire_snow_loop, True),
    ('wind_loop', make_wind_loop, True),
    ('radio_static_loop', make_radio_static_loop, True),
    ('radio_tune', make_radio_tune, False),
    ('roger_beep', make_roger_beep, False),
    ('hazard_tick', make_hazard_tick, False),
    ('train_clatter_loop', make_train_clatter_loop, True),
    ('train_horn', make_train_horn, False),
    ('lamp_buzz_loop', make_lamp_buzz_loop, True),
    ('ui_click', make_ui_click, False),
    ('engine_crank', make_engine_crank, True),
    ('key_jingle', make_key_jingle, False),
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', default=DEFAULT_OUT)
    ap.add_argument('--only', default='')
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    only = [s.strip() for s in args.only.split(',') if s.strip()]
    print('%-20s %7s %8s %8s %8s  %s' % ('file', 'dur_s', 'peak_dB', 'rms_dB', 'crest', 'loop seam (jump/typ)'))
    for i, (name, fn, is_loop) in enumerate(GENERATORS):
        if only and name not in only:
            continue
        rng = np.random.default_rng(1000 + i * 37)
        x = fn(rng)
        assert x.ndim == 1, name + ': mono expected'
        assert np.all(np.isfinite(x)), name + ': non-finite samples'
        assert peak(x) <= db_to_lin(-1.0) + 1e-9, name + ': peak > -1 dBFS'
        path = os.path.join(args.out, name + '.wav')
        write_wav(path, x)
        st = stats(x)
        seam = ''
        if is_loop:
            ls = loop_seam(x)
            seam = '%.5f/%.5f (x%.2f)' % (ls['jump'], ls['typ_step_rms'], ls['jump_ratio'])
        print('%-20s %7.3f %8.2f %8.2f %8.2f  %s' % (
            name + '.wav', st['dur_s'], st['peak_db'], st['rms_db'],
            st['peak_db'] - st['rms_db'], seam))


if __name__ == '__main__':
    main()
