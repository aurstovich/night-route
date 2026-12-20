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
    ("disp_intro", "<speak><prosody rate=\"medium\">Двенадцатый, приём!</prosody><break time=\"220ms\"/> "
                   "<prosody rate=\"fast\">Наконец-то!</prosody><break time=\"240ms\"/> Ящики в фургоне —<break time=\"110ms\"/> "
                   "довезёшь до магазина в Нижних Соснах,<break time=\"140ms\"/> и смена закрыта.<break time=\"260ms\"/> "
                   "До полуночи успей, понял?<break time=\"220ms\"/> <prosody rate=\"slow\">Ни пуха!</prosody></speak>"),
    ("disp_road", "<speak><prosody rate=\"medium\">Двенадцатый, как слышно?</prosody><break time=\"260ms\"/> "
                  "Дорога старая:<break time=\"110ms\"/> фонарей нет,<break time=\"140ms\"/> темень — хоть глаз выколи,<break time=\"120ms\"/> снег метёт.<break time=\"240ms\"/> "
                  "<prosody rate=\"slow\">Ты не гони, ладно?</prosody><break time=\"230ms\"/> "
                  "<prosody rate=\"fast\">Мне тебя потом по частям собирать неохота.</prosody></speak>"),
    ("disp_passed", "<speak><prosody rate=\"medium\">Двенадцатый, аварийка на обочине — видел?</prosody><break time=\"240ms\"/> "
                    "<prosody rate=\"fast\">Рядом никого?</prosody><break time=\"380ms\"/> Понял...<break time=\"300ms\"/> "
                    "Ладно, я в дежурку стукну,<break time=\"130ms\"/> пусть проверят.<break time=\"230ms\"/> "
                    "Ты езжай, не задерживайся.</speak>"),
    ("disp_village", "<speak><prosody rate=\"medium\">Двенадцатый, видишь огни?</prosody><break time=\"200ms\"/> "
                     "<prosody rate=\"slow\">Это Нижние Сосны.</prosody><break time=\"230ms\"/> Магазин справа,<break time=\"110ms\"/> "
                     "у самой дороги, с вывеской.<break time=\"220ms\"/> <prosody rate=\"medium\">Притормози, не проскочи —</prosody>"
                     "<break time=\"140ms\"/> <prosody rate=\"fast\">потом по сугробам бегать!</prosody></speak>"),
    ("disp_final", "<speak><prosody rate=\"fast\">Двенадцатый, принял!</prosody><break time=\"200ms\"/> "
                   "Ящики на месте —<break time=\"100ms\"/> смена закрыта.<break time=\"320ms\"/> Всё, выдыхай.<break time=\"280ms\"/> "
                   "Доезжай спокойно,<break time=\"120ms\"/> чайку горячего...<break time=\"320ms\"/> "
                   "<prosody rate=\"slow\">Хорошей ночи!</prosody></speak>"),
]

# --- Незнакомец (мужской голос aidar, живой полный голос).
STRANGER_LINES = [
    ("stranger_1", "<speak><prosody rate=\"fast\">Слышь, шеф!</prosody><break time=\"180ms\"/> Спасибо, что тормознул!<break time=\"260ms\"/> "
                   "Ты на переезд?<break time=\"200ms\"/> Там состав стоит,<break time=\"120ms\"/> минут двадцать простоишь, не меньше —"
                   "<break time=\"170ms\"/> <prosody rate=\"medium\">так что не гони.</prosody></speak>"),
    ("stranger_2", "<speak>А я вот свою ласточку в кювет убрал —<break time=\"180ms\"/> "
                   "<prosody rate=\"fast\">думал, проскочу.</prosody><break time=\"300ms\"/> "
                   "<prosody rate=\"medium\">Слушай, а вытащишь меня?</prosody><break time=\"240ms\"/> "
                   "Трос у меня есть,<break time=\"100ms\"/> крепкий, буксировочный!</speak>"),
    ("stranger_3", "<speak><prosody rate=\"medium\">Зацепи за фаркопы,</prosody><break time=\"120ms\"/> "
                   "только трогайся плавно, без рывка.<break time=\"260ms\"/> Я рядом постою, послежу.<break time=\"240ms\"/> "
                   "<prosody rate=\"fast\">Вытащишь — с меня причитается!</prosody></speak>"),
    ("stranger_4", "<speak><prosody rate=\"fast\">Во, вот так!</prosody><break time=\"200ms\"/> "
                   "Теперь потихоньку вперёд...<break time=\"240ms\"/> "
                   "<prosody rate=\"fast\">Давай, родимая, вылезай!</prosody></speak>"),
    ("stranger_5", "<speak><prosody rate=\"fast\">О-о, вылезла!</prosody><break time=\"220ms\"/> Ну, шеф, спасибо!<break time=\"260ms\"/> "
                   "<prosody rate=\"medium\">Выручил так выручил —</prosody><break time=\"140ms\"/> "
                   "<prosody rate=\"slow\">век не забуду!</prosody></speak>"),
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
