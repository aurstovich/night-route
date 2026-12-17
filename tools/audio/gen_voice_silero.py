# -*- coding: utf-8 -*-
"""Озвучка «Ночного рейса» на Silero TTS v5 (русский): диспетчер и незнакомец.
Синтез идёт через venv311 (torch + silero), обработка — здесь (numpy).
Запуск: python tools/audio/gen_voice_silero.py
"""
import os
import sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from nr_audio import SR, write_wav, rms, peak, lin_to_db
from voice_proc import run_silero_jobs, process_dispatch, process_stranger

ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
VOICE_DIR = os.path.join(ROOT, 'assets', 'audio', 'voice')

# --- Диспетчер (женский голос kseniya, рация). Текст совпадает с субтитрами в world.gd.
DISPATCH_LINES = [
    ("disp_intro", "<speak>Двенадцатый, приём.<break time=\"260ms\"/> Ящики в фургоне.<break time=\"220ms\"/> "
                   "Довезёшь до магазина в Нижних Соснах — <break time=\"110ms\"/>и смена закрыта.<break time=\"240ms\"/> "
                   "До полуночи успей, понял?</speak>"),
    ("disp_road", "<speak>Двенадцатый, как слышно?<break time=\"240ms\"/> Дорога старая, фонари через один горят.<break time=\"200ms\"/> "
                  "Не гони.</speak>"),
    ("disp_passed", "<speak>Двенадцатый, на обочине машина с аварийкой.<break time=\"220ms\"/> Рядом никого не видно?<break time=\"380ms\"/> "
                    "Понял.<break time=\"170ms\"/> Езжай, я в дежурку сообщу.</speak>"),
    ("disp_village", "<speak>Двенадцатый, видишь огни?<break time=\"170ms\"/> Это Нижние Сосны.<break time=\"200ms\"/> "
                     "Магазин справа, у самой дороги.<break time=\"180ms\"/> Притормози, не проскочи.</speak>"),
    ("disp_final", "<speak>Двенадцатый, принял.<break time=\"200ms\"/> Ящики на месте — <break time=\"110ms\"/>смена закрыта.<break time=\"240ms\"/> "
                   "Отдыхай.<break time=\"200ms\"/> Хорошей ночи.</speak>"),
]

# --- Незнакомец (мужской голос aidar, живой полный голос).
STRANGER_LINES = [
    ("stranger_1", "<speak>Слышь, шеф!<break time=\"190ms\"/> Не гони сильно — <break time=\"110ms\"/>на переезде состав стоит."
                   "<break time=\"230ms\"/> Минут двадцать простоишь, не меньше.</speak>"),
    ("stranger_2", "<speak>А я вот свою в кювет загнал.<break time=\"250ms\"/> Теперь до утра тут куковать.<break time=\"210ms\"/> "
                   "Фары у тебя хорошие,<break time=\"110ms\"/> видно далеко.</speak>"),
    ("stranger_3", "<speak>Ну, спасибо, что остановился.<break time=\"200ms\"/> Пойду в машину, а то холодно.<break time=\"170ms\"/> Счастливо!</speak>"),
]


def main():
    os.makedirs(VOICE_DIR, exist_ok=True)
    jobs = []
    for name, ssml in DISPATCH_LINES:
        jobs.append({"speaker": "kseniya", "ssml": ssml})
    for name, ssml in STRANGER_LINES:
        jobs.append({"speaker": "aidar", "ssml": ssml})
    raws = run_silero_jobs(jobs, tag="game_voices")
    idx = 0
    for name, _ in DISPATCH_LINES:
        y = process_dispatch(raws[idx], drive=1.18, noise=0.016, rms_db=-16.5, seed=110 + idx)
        idx += 1
        write_wav(os.path.join(VOICE_DIR, name + ".wav"), y, SR)
        print("%-12s %.2f s  rms=%.1f dB  peak=%.1f dB" % (name, len(y) / SR, lin_to_db(rms(y)), lin_to_db(peak(y))))
    for name, _ in STRANGER_LINES:
        y = process_stranger(raws[idx], rms_db=-16.5, seed=210 + idx)
        idx += 1
        write_wav(os.path.join(VOICE_DIR, name + ".wav"), y, SR)
        print("%-12s %.2f s  rms=%.1f dB  peak=%.1f dB" % (name, len(y) / SR, lin_to_db(rms(y)), lin_to_db(peak(y))))
    print("VOICES DONE")


if __name__ == "__main__":
    main()
