# -*- coding: utf-8 -*-
"""Воркер Silero TTS v5 (русский). Запускается интерпретатором из E:\\ai-xtts\\venv311
(там установлены torch + silero). Принимает JSON-список заданий и синтезирует WAV 48 кГц.

Задание: {"out": "путь.wav", "speaker": "baya|kseniya|xenia|eugene|aidar",
          "ssml": "<speak>...</speak>"}  либо  {"out": ..., "speaker": ..., "text": "..."}
"""
import json
import os
import sys
import warnings

warnings.filterwarnings("ignore")

from silero import silero_tts


def main():
    if len(sys.argv) < 2:
        print("usage: silero_tts_worker.py jobs.json", file=sys.stderr)
        sys.exit(2)
    with open(sys.argv[1], encoding="utf-8") as f:
        jobs = json.load(f)
    try:
        model, _ = silero_tts(language="ru", speaker="v5_ru", device="cuda")
    except Exception:
        model, _ = silero_tts(language="ru", speaker="v5_ru")
    print("SPEAKERS", ",".join(model.speakers))
    for i, job in enumerate(jobs):
        out = job["out"]
        os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
        spk = job.get("speaker", "kseniya")
        sr = int(job.get("sample_rate", 48000))
        if job.get("ssml"):
            model.save_wav(ssml_text=job["ssml"], speaker=spk, sample_rate=sr, audio_path=out)
        else:
            model.save_wav(text=job["text"], speaker=spk, sample_rate=sr, audio_path=out)
        print("OK %d %s %s %d" % (i, spk, os.path.basename(out), os.path.getsize(out)))
    print("DONE")


if __name__ == "__main__":
    main()
