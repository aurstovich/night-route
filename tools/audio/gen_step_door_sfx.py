# -*- coding: utf-8 -*-
"""SFX для выхода из фургона: шаги по снегу (3 варианта), открытие и закрытие
водительской двери. Запуск: python tools/audio/gen_step_door_sfx.py
"""
import os
import sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from nr_audio import SR, write_wav, fft_filter, normalize_peak, fade_in, fade_out, rms, peak, lin_to_db

ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
SFX_DIR = os.path.join(ROOT, 'assets', 'audio', 'sfx')


def sec(d):
    return int(round(d * SR))


def env_exp(t, tau, t0=0.0):
    return np.exp(-np.maximum(t - t0, 0.0) / tau) * (t >= t0)


def make_footstep(seed, pitch=1.0):
    """Шаг по снегу: мягкий толчок + хрустящий скрип снега, ~0.32 с."""
    dur = 0.34
    n = sec(dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(seed)
    # мягкий удар подошвы (низкий)
    thump = np.sin(2 * np.pi * (58.0 * pitch) * t) * env_exp(t, 0.045, 0.008) * 0.55
    thump += np.sin(2 * np.pi * (92.0 * pitch) * t + 0.6) * env_exp(t, 0.030, 0.012) * 0.25
    # низкочастотный «уплотнение» снега
    low = rng.standard_normal(n)
    low = fft_filter(low, hp=60, lp=420, hp_order=2, lp_order=2, pad=0.02)
    low = low / max(np.std(low), 1e-9) * env_exp(t, 0.055, 0.01) * 0.30
    # хруст: несколько коротких зернистых всплесков в первые 0.2 с
    crunch = np.zeros(n)
    for k in range(7):
        t0 = 0.018 + 0.16 * (k / 6.0) ** 1.15 + rng.uniform(-0.008, 0.008)
        ln = sec(rng.uniform(0.018, 0.045))
        tt = np.arange(ln) / SR
        b = rng.standard_normal(ln)
        b = fft_filter(b, hp=700 * pitch, lp=4200 * pitch, hp_order=2, lp_order=2, pad=0.004)
        b = b / max(np.std(b), 1e-9)
        e = np.exp(-tt / rng.uniform(0.008, 0.02)) * (1.0 - np.exp(-tt / 0.0015))
        a = rng.uniform(0.25, 0.6) * (1.0 - 0.55 * k / 6.0)
        i0 = sec(max(t0, 0.0))
        i1 = min(i0 + ln, n)
        crunch[i0:i1] += b[: i1 - i0] * e[: i1 - i0] * a
    # общий «шорох» снега
    sh = rng.standard_normal(n)
    sh = fft_filter(sh, hp=1200 * pitch, lp=5200 * pitch, hp_order=2, lp_order=2, pad=0.01)
    sh = sh / max(np.std(sh), 1e-9) * np.clip(t / 0.03, 0, 1) * env_exp(t, 0.07, 0.02) * 0.16
    y = thump + low + crunch * 0.55 + sh
    y = fft_filter(y, hp=42, lp=5600, hp_order=2, lp_order=2, pad=0.02)
    y = fade_in(fade_out(y, sec(0.10)), sec(0.004))
    return normalize_peak(y, -8.5)


def make_door_open():
    """Открытие двери: щелчок ручки, скрип петель, мягкий упор, ~0.72 с."""
    dur = 0.72
    n = sec(dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(701)
    y = np.zeros(n)

    def click(t0, f, amp, tau=0.010):
        tt = np.maximum(t - t0, 0.0)
        e = (t >= t0) * np.exp(-tt / tau) * (1.0 - np.exp(-tt / 0.0008))
        nz = rng.standard_normal(n)
        nz = fft_filter(nz, hp=f * 0.8, lp=f * 2.6, hp_order=2, lp_order=2, pad=0.01)
        nz = nz / max(np.std(nz), 1e-9)
        return (np.sin(2 * np.pi * f * tt) * 0.55 + nz * 0.5) * e * amp

    # ручка и замок
    y += click(0.010, 1750.0, 0.55, 0.010)
    y += click(0.075, 1150.0, 0.45, 0.014)
    # скрип петель (пила с вибрацией, тон ползёт вверх)
    t0, t1 = 0.10, 0.60
    u = np.clip((t - t0) / (t1 - t0), 0.0, 1.0)
    env = np.sin(np.pi * u) ** 0.8 * (t >= t0) * (t <= t1)
    f_creak = 235.0 + 165.0 * u + 14.0 * np.sin(2 * np.pi * 6.5 * t)
    ph = 2 * np.pi * np.cumsum(f_creak) / SR
    saw = np.zeros(n)
    for h in range(1, 6):
        saw += np.sin(ph * h + 0.3 * h) / (h ** 1.15)
    wob = 0.72 + 0.28 * np.sin(2 * np.pi * 23.0 * t + 0.4)
    creak = fft_filter(saw * env * wob, hp=300, lp=2500, hp_order=2, lp_order=2, pad=0.01)
    creak = creak / max(np.std(creak), 1e-9)
    y += creak * 0.20
    # низкий скрип-стон
    groan = np.sin(2 * np.pi * (95.0 + 28.0 * u) * t) * env * (0.7 + 0.3 * np.sin(2 * np.pi * 11.0 * t)) * 0.16
    y += groan
    # мягкий упор двери в крайнее положение
    tt = np.maximum(t - 0.56, 0.0)
    e = (t >= 0.56) * np.exp(-tt / 0.055)
    y += (np.sin(2 * np.pi * 72.0 * tt) * 0.55 + np.sin(2 * np.pi * 118.0 * tt) * 0.22) * e * 0.42
    y = fft_filter(y, hp=45, lp=6000, hp_order=2, lp_order=2, pad=0.02)
    y = fade_in(fade_out(y, sec(0.06)), sec(0.003))
    return normalize_peak(y, -6.5)


def make_door_close():
    """Закрытие двери: короткий скрип, глухой удар с металлическим дребезгом, щелчок замка, ~0.52 с."""
    dur = 0.54
    n = sec(dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(702)
    y = np.zeros(n)
    # короткий скрип перед захлопыванием
    t0, t1 = 0.0, 0.15
    u = np.clip((t - t0) / (t1 - t0), 0.0, 1.0)
    env = np.sin(np.pi * u) ** 0.9 * (t <= t1)
    f_c = 420.0 - 180.0 * u + 10.0 * np.sin(2 * np.pi * 8.0 * t)
    ph = 2 * np.pi * np.cumsum(f_c) / SR
    saw = sum(np.sin(ph * h + 0.2 * h) / (h ** 1.2) for h in range(1, 5))
    creak = fft_filter(saw * env, hp=320, lp=2600, hp_order=2, lp_order=2, pad=0.01)
    y += creak / max(np.std(creak), 1e-9) * 0.10
    # удар полотна
    ts = 0.16
    tt = np.maximum(t - ts, 0.0)
    e = (t >= ts) * np.exp(-tt / 0.075)
    thud = np.sin(2 * np.pi * 60.0 * tt) * 0.85 + np.sin(2 * np.pi * 97.0 * tt + 0.4) * 0.42
    thud += np.sin(2 * np.pi * 151.0 * tt + 1.1) * 0.18
    y += thud * e * 0.72
    nz = rng.standard_normal(n)
    nz_low = fft_filter(nz, hp=120, lp=1100, hp_order=2, lp_order=2, pad=0.01)
    nz_low = nz_low / max(np.std(nz_low), 1e-9)
    y += nz_low * (t >= ts) * np.exp(-tt / 0.045) * 0.34
    # металлический дребезг стёкол/ручки
    nz_hi = rng.standard_normal(n)
    nz_hi = fft_filter(nz_hi, hp=1400, lp=4800, hp_order=2, lp_order=2, pad=0.01)
    nz_hi = nz_hi / max(np.std(nz_hi), 1e-9)
    rattle_env = (t >= ts + 0.012) * np.exp(-np.maximum(t - ts - 0.012, 0.0) / 0.05)
    rattle_env *= 0.6 + 0.4 * np.sin(2 * np.pi * 34.0 * t) ** 2
    y += nz_hi * rattle_env * 0.13
    # щелчок замка
    tl = 0.245
    tt2 = np.maximum(t - tl, 0.0)
    e2 = (t >= tl) * np.exp(-tt2 / 0.011) * (1.0 - np.exp(-tt2 / 0.0008))
    click = np.sin(2 * np.pi * 1650.0 * tt2) * 0.5 + nz_hi * 0.45
    y += click * e2 * 0.38
    y = fft_filter(y, hp=42, lp=6200, hp_order=2, lp_order=2, pad=0.02)
    y = fade_in(fade_out(y, sec(0.08)), sec(0.003))
    return normalize_peak(y, -5.0)


def main():
    os.makedirs(SFX_DIR, exist_ok=True)
    outs = []
    for i, (seed, pitch) in enumerate(((811, 0.95), (812, 1.0), (813, 1.06)), 1):
        w = make_footstep(seed, pitch)
        name = 'footstep_snow_%d.wav' % i
        write_wav(os.path.join(SFX_DIR, name), w)
        outs.append((name, w))
    for name, fn in (('door_open.wav', make_door_open), ('door_close.wav', make_door_close)):
        w = fn()
        write_wav(os.path.join(SFX_DIR, name), w)
        outs.append((name, w))
    for name, w in outs:
        print("%-22s %.2f s  peak=%.1f dB  rms=%.1f dB" % (name, len(w) / SR, lin_to_db(peak(w)), lin_to_db(rms(w))))


if __name__ == '__main__':
    main()
