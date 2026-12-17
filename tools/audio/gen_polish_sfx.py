# -*- coding: utf-8 -*-
"""Дополнительные SFX для полировки кабины: дворники и скрип салона.
Запуск: python tools/audio/gen_polish_sfx.py
"""
import os
import sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from nr_audio import SR, write_wav, fft_filter, normalize_peak, normalize_rms, fade_in, fade_out, rms, peak, lin_to_db

ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
SFX_DIR = os.path.join(ROOT, 'assets', 'audio', 'sfx')


def sec(d):
    return int(round(d * SR))


def make_wiper():
    """Один взмах дворника: мягкий резиновый «шорох-скрип» ~1.25 с."""
    dur = 1.30
    n = sec(dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(501)
    # основной шорох резины по стеклу: шум, отфильтрованный и промодулированный дугой взмаха
    nz = rng.standard_normal(n)
    nz = fft_filter(nz, hp=320, lp=2600, hp_order=2, lp_order=2, pad=0.01)
    arc = np.clip(np.sin(np.pi * np.clip(t / 1.12, 0.0, 1.0)), 0.0, 1.0) ** 0.7
    # лёгкая неоднородность (трение резинки)
    wob = 0.78 + 0.22 * np.sin(2 * np.pi * 7.5 * t + 0.4) * np.sin(2 * np.pi * 2.3 * t)
    swish = nz / max(np.std(nz), 1e-9) * arc * wob
    # тихий скрип в середине взмаха (узкополосный тон с вибрацией)
    f_sq = 860.0 - 180.0 * np.clip((t - 0.35) / 0.6, 0.0, 1.0)
    sq = np.sin(2 * np.pi * np.cumsum(f_sq) / SR) * np.exp(-((t - 0.55) / 0.22) ** 2) * 0.22
    # мягкий стук в начале и в конце (доводка механизма)
    th1 = np.sin(2 * np.pi * 95.0 * t) * np.exp(-t / 0.045) * 0.5
    th2 = np.sin(2 * np.pi * 80.0 * t) * np.exp(-((t - 1.08) / 0.04) ** 2) * 0.35
    y = swish * 0.32 + sq + th1 + th2
    y = fft_filter(y, hp=70, lp=4200, hp_order=2, lp_order=2, pad=0.02)
    y = fade_in(fade_out(y, sec(0.06)), sec(0.02))
    y = normalize_peak(y, -7.0)
    return y


def make_cabin_rattle():
    """Тихий скрип и дребезг пластика салона на неровностях — бесшовный луп 2.4 с."""
    dur = 2.4
    n = sec(dur)
    rng = np.random.default_rng(502)
    y = np.zeros(n)
    # низкий гул кузова
    for f, a in ((38.0, 0.35), (57.0, 0.22), (91.0, 0.12)):
        cyc = int(round(f * dur))
        t = np.arange(n) / SR
        y += a * np.sin(2 * np.pi * cyc / dur * t + rng.uniform(0, 6.28)) * (0.7 + 0.3 * np.sin(2 * np.pi * t * 1.25 + f))
    # редкие короткие «тик-так» пластика (заворачиваем по кругу для бесшовности)
    for _ in range(14):
        pos = int(rng.integers(0, n))
        ln = sec(rng.uniform(0.012, 0.03))
        tt = np.arange(ln) / SR
        f = rng.uniform(700, 1900)
        click = np.sin(2 * np.pi * f * tt + rng.uniform(0, 6)) * np.exp(-tt / 0.006) * rng.uniform(0.12, 0.34)
        idx = (pos + np.arange(ln)) % n
        y[idx] += click
    # скрип-писк пластика (2-3 коротких)
    for _ in range(3):
        pos = int(rng.integers(0, n))
        ln = sec(rng.uniform(0.06, 0.13))
        tt = np.arange(ln) / SR
        f0 = rng.uniform(520, 900)
        sweep = f0 * (1.0 + 0.25 * (tt / tt[-1]))
        ph = np.cumsum(sweep) / SR
        sq = np.sign(np.sin(2 * np.pi * ph)) * 0.08 + np.sin(2 * np.pi * ph * 2.0) * 0.05
        env = np.clip(np.sin(np.pi * tt / tt[-1]), 0.0, 1.0) ** 1.2
        sq = fft_filter(sq * env, hp=450, lp=2400, hp_order=2, lp_order=2, pad=0.01)
        idx = (pos + np.arange(ln)) % n
        y[idx] += sq * rng.uniform(0.5, 1.0)
    y = fft_filter(y, circular=True, hp=32, lp=3200, hp_order=2, lp_order=2)
    y = y / max(np.sqrt(np.mean(y * y)), 1e-9)
    y = normalize_rms(y, -16.0)
    # страховка стыка: лёгкий equal-power кроссфейд не нужен (всё завернуто по кругу),
    # но проверим, что первый и последний сэмплы близки
    return y


def main():
    os.makedirs(SFX_DIR, exist_ok=True)
    w = make_wiper()
    write_wav(os.path.join(SFX_DIR, 'wiper_sweep.wav'), w)
    print("wiper_sweep.wav  %.2f s  peak=%.1f dB  rms=%.1f dB" % (len(w) / SR, lin_to_db(peak(w)), lin_to_db(rms(w))))
    c = make_cabin_rattle()
    write_wav(os.path.join(SFX_DIR, 'cabin_rattle_loop.wav'), c)
    print("cabin_rattle_loop.wav  %.2f s  peak=%.1f dB  rms=%.1f dB  seam=%.4f" % (
        len(c) / SR, lin_to_db(peak(c)), lin_to_db(rms(c)), abs(float(c[0] - c[-1]))))


if __name__ == '__main__':
    main()
