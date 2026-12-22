# -*- coding: utf-8 -*-
"""Обработка голосов для «Ночного рейса»: синтез через Silero v5 (воркер venv311)
и аккуратная пост-обработка под разные роли — диспетчер (рация), незнакомец
(живой голос на улице), ведущие FM (студийный звук)."""
import json
import os
import subprocess
import sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from nr_audio import (SR, write_wav, read_wav, fft_filter, resample_fft,
                      normalize_peak, normalize_rms, fade_in, fade_out, rms, peak, db_to_lin, lin_to_db)

SILERO_PY = r'E:\ai\ai-xtts\venv311\Scripts\python.exe'
SILERO_WORKER = os.path.join(HERE, 'silero_tts_worker.py')
WORK_DIR = r'E:\temp\tmp\opencode\nr\silero\work'


# ---------------------------------------------------------------- синтез
def run_silero_jobs(jobs, work_dir=WORK_DIR, tag='batch'):
    """jobs: список словарей с 'out' (путь wav для сохранения сырья), 'speaker',
    'ssml' или 'text'. Возвращает список моно-массивов 44100 Гц в порядке заданий."""
    os.makedirs(work_dir, exist_ok=True)
    raw_jobs = []
    outs = []
    for i, j in enumerate(jobs):
        raw = os.path.join(work_dir, '%s_%02d.wav' % (tag, i))
        job = {'out': raw, 'speaker': j.get('speaker', 'kseniya'), 'sample_rate': 48000}
        if j.get('ssml'):
            job['ssml'] = j['ssml']
        else:
            job['text'] = j['text']
        raw_jobs.append(job)
        outs.append(raw)
    man = os.path.join(work_dir, '%s_jobs.json' % tag)
    with open(man, 'w', encoding='utf-8') as f:
        json.dump(raw_jobs, f, ensure_ascii=False, indent=1)
    env = dict(os.environ, PYTHONUTF8='1', PYTHONIOENCODING='utf-8')
    r = subprocess.run([SILERO_PY, SILERO_WORKER, man], capture_output=True, text=True,
                       encoding='utf-8', errors='replace', env=env)
    if r.returncode != 0:
        raise RuntimeError('silero worker failed: %s\n%s' % (r.stderr[-800:], r.stdout[-800:]))
    res = []
    for raw, j in zip(outs, jobs):
        x, sr, ch = read_wav(raw)
        if ch > 1:
            x = np.mean(x, axis=1)
        if sr != SR:
            x = resample_fft(x, sr, SR)
        x = np.asarray(x, dtype=np.float64)
        if j.get('save_raw'):
            write_wav(j['save_raw'], x, SR)
        res.append(x)
    return res


# ---------------------------------------------------------------- общие функции
def fade_edges(y, n_ms=5.0):
    n = min(int(n_ms * 0.001 * SR), len(y) // 2)
    if n > 1:
        k = np.arange(n) / float(n)
        w = 0.5 - 0.5 * np.cos(np.pi * k)
        y[:n] *= w
        y[-n:] *= w[::-1]
    return y


def trim_speech(x, thresh_db=-44.0, pre_ms=12.0, post_ms=30.0):
    x = np.asarray(x, dtype=np.float64)
    fr = int(0.015 * SR)
    nfr = len(x) // fr
    if nfr < 2:
        return x
    e = np.array([rms(x[i * fr:(i + 1) * fr]) for i in range(nfr)])
    act = np.where(e > np.max(e) * db_to_lin(thresh_db))[0]
    if len(act) == 0:
        return x
    i0 = max(0, act[0] * fr - int(pre_ms * 0.001 * SR))
    i1 = min(len(x), (act[-1] + 1) * fr + int(post_ms * 0.001 * SR))
    return x[i0:i1]


def soft_compress(y, attack_ms=8.0, release_ms=120.0, thresh=0.35, ratio=2.2):
    """Простой компрессор по огибающей (плавающий порог): делает речь ровнее,
    не превращая её в «телефонную». Работает по модулю сигнала."""
    env = np.abs(y)
    # быстрая атака / медленный релиз через два однополюсных сглаживания
    a_att = np.exp(-1.0 / (attack_ms * 0.001 * SR))
    a_rel = np.exp(-1.0 / (release_ms * 0.001 * SR))
    # векторный приближённый детектор: максимум в скользящем окне + сглаживание
    win = int(0.02 * SR)
    if win > 1 and len(env) > win:
        k = np.ones(win) / win
        e_s = np.convolve(env, k, mode='same')
    else:
        e_s = env
    e_s = np.maximum(e_s, 1e-5)
    over = np.maximum(e_s - thresh, 0.0)
    gain = np.where(e_s > thresh, (thresh + over / ratio) / e_s, 1.0)
    # сглаживаем gain, чтобы не было ступенек
    k2 = int(0.01 * SR)
    if k2 > 1:
        gain = np.convolve(gain, np.ones(k2) / k2, mode='same')
    return y * gain


# ---------------------------------------------------------------- роли
def process_dispatch(raw, drive=1.18, noise=0.016, rms_db=-16.5, seed=101, lead=0.10, tail=0.14):
    """Диспетчер по рации: узкая полоса, мягкая сатурация, лёгкий эфирный шум."""
    rng = np.random.default_rng(seed)
    y = np.asarray(raw, dtype=np.float64)
    y = trim_speech(y - np.mean(y))
    y = fade_edges(y, 6.0)
    y = fft_filter(y, hp=290.0, hp_order=3, lp=3500.0, lp_order=3, lp2=3900.0, lp2_order=2, pad=0.25)
    y = y / max(rms(y), 1e-12) * 0.17
    y = np.tanh(drive * y * 1.15) / np.tanh(drive)
    y = fft_filter(y, hp=260.0, hp_order=2, lp=3900.0, lp_order=2, pad=0.1)
    y = fade_edges(y, 5.0)
    y = y / max(rms(y), 1e-12)
    y = soft_compress(y, thresh=0.32, ratio=2.0)
    y = y / max(rms(y), 1e-12)
    speech = np.concatenate([np.zeros(int(lead * SR)), y, np.zeros(int(tail * SR))])
    n = fft_filter(rng.standard_normal(len(speech)), hp=300.0, lp=3600.0, hp_order=2, lp_order=2, pad=0.1)
    n = n / max(rms(n), 1e-12) * noise
    out = fade_edges(speech + n, 10.0)
    out = normalize_rms(out, rms_db)
    cap = db_to_lin(-1.8)
    if peak(out) > cap:
        out *= cap / peak(out)
    return out


def process_stranger(raw, rms_db=-16.5, seed=202, lead=0.12, tail=0.20):
    """Незнакомец на ночной дороге: полный живой голос, без рацийной полосы и
    жёсткой компрессии; лишь лёгкий ночной воздух и едва заметная реверберация."""
    rng = np.random.default_rng(seed)
    y = np.asarray(raw, dtype=np.float64)
    y = trim_speech(y - np.mean(y))
    y = fade_edges(y, 6.0)
    # естественная полоса голоса + мягкий срез инфраниза
    y = fft_filter(y, hp=62.0, hp_order=2, lp=9800.0, lp_order=2, lp2=11500.0, lp2_order=2, pad=0.25)
    y = y / max(peak(y), 1e-12)
    y = np.tanh(1.04 * y) / np.tanh(1.04)
    y = fade_edges(y, 4.0)
    y = y / max(rms(y), 1e-12)
    y = soft_compress(y, thresh=0.30, ratio=1.8)
    y = y / max(rms(y), 1e-12)
    # очень короткий «дворовый» отклик (снег, стены гаража) — почти незаметный
    ir_n = int(0.16 * SR)
    tt = np.arange(ir_n) / SR
    ir = rng.standard_normal(ir_n) * np.exp(-tt / 0.035)
    ir[:int(0.012 * SR)] = 0.0
    ir = fft_filter(ir, hp=250.0, lp=3200.0, hp_order=2, lp_order=2, pad=0.01)
    ir /= max(np.sqrt(np.sum(ir * ir)), 1e-9)
    wet_n = len(y) + ir_n - 1
    nfft = 1 << int(np.ceil(np.log2(wet_n)))
    wet = np.fft.irfft(np.fft.rfft(y, nfft) * np.fft.rfft(ir, nfft), nfft)[:len(y)]
    y = y + wet * 0.055
    speech = np.concatenate([np.zeros(int(lead * SR)), y, np.zeros(int(tail * SR))])
    # тихий ночной воздух
    n = fft_filter(rng.standard_normal(len(speech)), hp=120.0, lp=4200.0, hp_order=2, lp_order=2, pad=0.1)
    n = n / max(rms(n), 1e-12) * 0.006
    out = fade_edges(speech + n, 10.0)
    out = normalize_rms(out, rms_db)
    cap = db_to_lin(-1.5)
    if peak(out) > cap:
        out *= cap / peak(out)
    return out


def process_host_fm(raw, rms_db=-16.0, seed=303, lead=0.10, tail=0.16, presence=True):
    """Ведущий FM-станции: чистый студийный голос (полная полоса, без «рации»),
    лёгкая компрессия и сатурация, чуть поднятая разборчивость."""
    rng = np.random.default_rng(seed)
    y = np.asarray(raw, dtype=np.float64)
    y = trim_speech(y - np.mean(y))
    y = fade_edges(y, 6.0)
    y = fft_filter(y, hp=78.0, hp_order=2, lp=8800.0, lp_order=2, lp2=10500.0, lp2_order=2, pad=0.25)
    y = y / max(rms(y), 1e-12) * 0.17
    y = np.tanh(1.05 * y * 1.15) / np.tanh(1.05)
    y = fade_edges(y, 4.0)
    y = y / max(rms(y), 1e-12)
    y = soft_compress(y, thresh=0.32, ratio=2.2)
    y = y / max(rms(y), 1e-12)
    speech = np.concatenate([np.zeros(int(lead * SR)), y, np.zeros(int(tail * SR))])
    n = fft_filter(rng.standard_normal(len(speech)), hp=300.0, lp=5200.0, hp_order=2, lp_order=2, pad=0.1)
    n = n / max(rms(n), 1e-12) * 0.004
    out = fade_edges(speech + n, 10.0)
    out = normalize_rms(out, rms_db)
    cap = db_to_lin(-1.5)
    if peak(out) > cap:
        out *= cap / peak(out)
    return out
