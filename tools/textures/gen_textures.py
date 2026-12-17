# -*- coding: utf-8 -*-
"""Генерация всех текстур игры «Ночной рейс».
Запуск: python tools/textures/gen_textures.py
Текстуры низкого разрешения (16–256 px), с ограниченной палитрой, без сглаживания —
под PS1-ретро стиль. Шрифты: Press Start 2P (кириллица) из assets/fonts.
"""
from pathlib import Path
import math
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "textures"
OUT.mkdir(parents=True, exist_ok=True)
FONT_PIXEL = ROOT / "assets" / "fonts" / "PressStart2P-Regular.ttf"


# ---------------------------------------------------------------- утилиты
def rng(seed):
    return np.random.default_rng(seed)


def tile_noise(size, cells, seed):
    """Периодический (бесшовный) value-noise size x size, значения 0..1."""
    r = rng(seed)
    grid = r.random((cells, cells))
    t = np.arange(size) / size * cells
    i0 = np.floor(t).astype(int) % cells
    i1 = (i0 + 1) % cells
    f = t - np.floor(t)
    f = f * f * (3 - 2 * f)
    fy, fx = f[:, None], f[None, :]
    top = grid[np.ix_(i0, i0)] * (1 - fx) + grid[np.ix_(i0, i1)] * fx
    bot = grid[np.ix_(i1, i0)] * (1 - fx) + grid[np.ix_(i1, i1)] * fx
    return top * (1 - fy) + bot * fy


def fbm(size, cells, octaves, seed, persistence=0.5):
    total = np.zeros((size, size))
    amp = 1.0
    norm = 0.0
    for o in range(octaves):
        total += tile_noise(size, cells * (2 ** o), seed + o * 17) * amp
        norm += amp
        amp *= persistence
    return total / norm


def save_rgb(name, arr, colors=None):
    arr = np.clip(arr, 0, 255).astype(np.uint8)
    img = Image.fromarray(arr, "RGB")
    if colors:
        img = img.quantize(colors=colors, method=Image.Quantize.MEDIANCUT,
                           dither=Image.Dither.NONE).convert("RGB")
    img.save(OUT / name)
    print("saved", name, img.size)


def save_img(name, img, colors=None):
    if colors and img.mode == "RGB":
        img = img.quantize(colors=colors, method=Image.Quantize.MEDIANCUT,
                           dither=Image.Dither.NONE).convert("RGB")
    img.save(OUT / name)
    print("saved", name, img.size)


def px_font(size):
    return ImageFont.truetype(str(FONT_PIXEL), size)


def rgb(c, v=0.0):
    return tuple(int(np.clip(ch + v, 0, 255)) for ch in c)


def noise_rgb(lum, tint=(1.0, 1.0, 1.0), offs=(0, 0, 0)):
    out = np.zeros((lum.shape[0], lum.shape[1], 3))
    for c in range(3):
        out[..., c] = lum * tint[c] + offs[c]
    return out


# ---------------------------------------------------------------- снег
def gen_snow():
    n = fbm(64, 4, 4, 11)
    lum = 216 + (n - 0.5) * 36
    r = rng(5)
    sparkle = (r.random((64, 64)) > 0.975).astype(float) * 22
    lum += sparkle
    save_rgb("snow_ground.png", noise_rgb(lum, (0.96, 0.985, 1.03), (-5, 0, 6)), 16)

    # Дорога: 128x128, U — поперёк дороги (0..1), V — вдоль (тайлится).
    W = 128
    y, x = np.mgrid[0:W, 0:W]
    u = (x + 0.5) / W
    base = 210 + (fbm(W, 5, 4, 23) - 0.5) * 26
    tracks = np.zeros_like(base)
    for idx, c in enumerate([0.155, 0.345, 0.655, 0.845]):
        d = np.abs(u - c)
        tr = np.exp(-(d / 0.050) ** 2)
        inner = np.exp(-(d / 0.017) ** 2)
        tracks += tr
        base -= tr * 20
        base -= inner * 10
        # протектор: короткие тёмные штрихи, повторяются по V
        dash = ((y + idx * 3) % 8 < 4).astype(float)
        base -= tr * dash * 6
    base -= np.clip(tracks, 0, 1) * 4
    # редкие белые заплаты свежего снега
    patch = fbm(W, 4, 3, 77)
    base += np.where(patch > 0.62, (patch - 0.62) * 70, 0.0)
    save_rgb("snow_road.png", noise_rgb(base, (0.955, 0.98, 1.035), (-6, -1, 7)), 16)

    # Сугробы
    n1 = fbm(64, 3, 4, 41)
    n2 = fbm(64, 8, 2, 47)
    lum = 206 + (n1 - 0.5) * 46 + (n2 - 0.5) * 16
    seam = np.abs(np.sin(np.linspace(0, math.pi * 6, 64)[:, None] + n1 * 5.0))
    lum -= np.where(seam < 0.11, 26 * (1 - seam / 0.11), 0.0)
    save_rgb("snowbank.png", noise_rgb(lum, (0.94, 0.975, 1.045), (-8, -2, 9)), 16)

    # Лесной снег (темнее, с проталинами и следами)
    n = fbm(64, 4, 4, 61)
    lum = 158 + (n - 0.5) * 48
    dark = fbm(64, 3, 3, 67)
    lum -= np.clip((dark - 0.55) * 140, 0, 40)
    save_rgb("terrain_snow.png", noise_rgb(lum, (0.93, 0.97, 1.06), (-9, -3, 12)), 16)


# ---------------------------------------------------------------- дерево, кирпич, бетон, металл
def gen_surfaces():
    W = 64
    y, x = np.mgrid[0:W, 0:W]
    r = rng(101)

    # Тёмные вертикальные доски (заборы, сараи, ворота)
    arr = np.zeros((W, W, 3))
    plank = x // 16
    shades = r.normal(0, 7, 4)
    grain = np.sin(x * 0.55 + 2.2 * np.sin(y * 0.10 + x * 0.15)) * 5 + (fbm(W, 16, 2, 103) - 0.5) * 10
    for p in range(4):
        m = plank == p
        for c, base in enumerate((82, 66, 52)):
            arr[..., c][m] = base + shades[p] * (1.0 - c * 0.1) + grain[m]
    seam = (x % 16) < 2
    arr[seam] *= 0.45
    arr[(x % 16) == 15] *= 0.75
    # гвозди
    for p in range(4):
        for yy in (6, 56):
            arr[yy:yy + 2, p * 16 + 6:p * 16 + 8] = (30, 26, 22)
    save_rgb("wood_dark.png", arr, 14)

    # Горизонтальные брёвна (избы)
    arr = np.zeros((W, W, 3))
    log = y // 16
    band = r.normal(0, 8, 4)
    grain = np.sin(x * 0.22 + 1.8 * np.sin(y * 0.9 + log * 2.1)) * 6 + (fbm(W, 16, 2, 107) - 0.5) * 8
    for p in range(4):
        m = log == p
        for c, base in enumerate((112, 80, 55)):
            arr[..., c][m] = base + band[p] * (1.0 + c * 0.15) + grain[m] * (1.0 + c * 0.2)
    ly = y % 16
    hi = (ly >= 2) & (ly <= 4)
    gap = (ly <= 1) | (ly == 15)
    arr[hi] += 20
    arr[gap] *= 0.35
    save_rgb("wood_log.png", arr, 14)

    # Кирпич
    arr = np.zeros((W, W, 3))
    rows = 8
    bw = 16
    rh = W // rows
    for iy in range(W):
        row = iy // rh
        fy = iy % rh
        off = (row % 2) * (bw // 2)
        for ix in range(W):
            fx = (ix + off) % bw
            bid = (row * 7 + ((ix + off) // bw) * 13) % 31
            tone = (r.random(64) - 0.5) * 26
            if fy < 1 or fy >= rh - 1 or fx < 1:
                col = (62, 58, 56)
                arr[iy, ix] = col
            else:
                base = (104, 54, 43)
                v = tone[bid] if False else ((bid * 37) % 23 - 11)
                arr[iy, ix] = (104 + v, 54 + v * 0.6, 43 + v * 0.5)
    arr *= (0.9 + fbm(W, 8, 2, 113) * 0.2)[..., None]
    save_rgb("brick.png", arr, 14)

    # Бетон (панели, столбы, забор)
    n = fbm(W, 3, 4, 127)
    streak = np.zeros((W, W))
    for cx in (8, 22, 40, 52):
        streak += np.exp(-((x - cx) / 2.2) ** 2) * np.clip((y / W) - 0.3, 0, 1)
    lum = 118 + (n - 0.5) * 34 - np.clip(streak, 0, 1.5) * 16
    lum[(y % 32) == 0] *= 0.6
    lum[:, 0:1] *= 0.7
    save_rgb("concrete.png", noise_rgb(lum, (0.98, 0.99, 1.02), (-2, 0, 2)), 14)

    # Ржавый металл
    n = fbm(W, 4, 4, 131)
    n2 = fbm(W, 8, 2, 137)
    lum = 74 + (n2 - 0.5) * 22
    arr = noise_rgb(lum, (0.94, 0.98, 1.05), (-2, 0, 4))
    rust = np.clip((n - 0.52) * 6, 0, 1)
    rust_col = noise_rgb(96 + (n2 - 0.5) * 50, (1.25, 0.72, 0.42), (0, 0, 0))
    arr = arr * (1 - rust[..., None]) + rust_col * rust[..., None]
    save_rgb("metal_rust.png", arr, 14)

    # Шифер / рубероид
    corr = np.sin(x * 0.98) * 9
    lum = 46 + corr + (fbm(W, 8, 2, 149) - 0.5) * 16
    lum[(y % 12) == 0] *= 0.65
    save_rgb("roof_slate.png", noise_rgb(lum, (0.90, 0.97, 1.10), (0, 1, 5)), 12)


# ---------------------------------------------------------------- окна и вывески
def gen_windows_and_signs():
    # Тёплые окна изб 48x48
    for idx, variant in enumerate(("window_warm_1.png", "window_warm_2.png"), start=1):
        W = 48
        img = Image.new("RGB", (W, W), (114, 102, 84))
        d = ImageDraw.Draw(img)
        # стёкла с тёплым градиентом (центр ярче)
        for iy in range(4, W - 4):
            for ix in range(4, W - 4):
                t = 1.0 - math.hypot((ix - W / 2) / (W * 0.62), (iy - W * 0.54) / (W * 0.62))
                t = max(0.0, min(1.0, t))
                col = (int(196 + 58 * t), int(126 + 92 * t), int(62 + 74 * t))
                img.putpixel((ix, iy), col)
        # шторы
        cur = Image.new("RGBA", (W, W), (0, 0, 0, 0))
        cd = ImageDraw.Draw(cur)
        if variant == 1:
            cd.polygon([(4, 4), (20, 4), (10, 24), (4, 30)], fill=(244, 214, 160, 110))
            cd.polygon([(44, 4), (28, 4), (38, 24), (44, 30)], fill=(244, 214, 160, 110))
        else:
            cd.rectangle([4, 4, 44, 11], fill=(238, 205, 148, 120))
            cd.polygon([(4, 4), (14, 4), (4, 20)], fill=(238, 205, 148, 120))
        img.paste(cur, (0, 0), cur)
        d = ImageDraw.Draw(img)
        frame = (128, 112, 90)
        d.rectangle([0, 0, W - 1, W - 1], outline=(64, 54, 42), width=2)
        d.rectangle([2, 2, W - 3, W - 3], outline=frame, width=3)
        d.rectangle([W // 2 - 2, 2, W // 2 + 2, W - 3], fill=frame)
        d.rectangle([2, W // 2 - 2, W - 3, W // 2 + 2], fill=frame)
        if variant == 2:
            # силуэт чахлого растения на подоконнике
            d.rectangle([30, 38, 39, 44], fill=(52, 36, 28))
            d.line([(34, 38), (33, 28)], fill=(42, 52, 34), width=2)
            d.line([(35, 36), (40, 30)], fill=(42, 52, 34), width=2)
            d.line([(33, 34), (28, 31)], fill=(42, 52, 34), width=2)
        save_img("window_warm_%d.png" % idx, img, 14)

    # Тёмное окно
    W = 48
    img = Image.new("RGB", (W, W), (60, 68, 80))
    d = ImageDraw.Draw(img)
    for iy in range(4, W - 4):
        for ix in range(4, W - 4):
            v = 22 + (ix + iy - 48) * 0.12
            img.putpixel((ix, iy), (int(22 + v * 0.5), int(28 + v * 0.7), int(42 + v * 0.9)))
    d.rectangle([0, 0, W - 1, W - 1], outline=(28, 34, 44), width=2)
    d.rectangle([2, 2, W - 3, W - 3], outline=(64, 72, 86), width=3)
    d.rectangle([W // 2 - 2, 2, W // 2 + 2, W - 3], fill=(60, 68, 82))
    d.rectangle([2, W // 2 - 2, W - 3, W // 2 + 2], fill=(60, 68, 82))
    save_img("window_dark.png", img, 12)

    # Большая витрина магазина 128x96
    W, H = 128, 96
    img = Image.new("RGB", (W, H), (86, 62, 42))
    d = ImageDraw.Draw(img)
    for iy in range(6, H - 6):
        for ix in range(6, W - 6):
            t = 1.0 - math.hypot((ix - W / 2) / (W * 0.6), (iy - H * 0.48) / (H * 0.62))
            t = max(0.0, min(1.0, t))
            col = (int(214 + 38 * t), int(150 + 78 * t), int(78 + 62 * t))
            img.putpixel((ix, iy), col)
    # полки с товарами (силуэты)
    for sy in (40, 64):
        d.rectangle([8, sy, W - 9, sy + 3], fill=(104, 66, 38))
        for bx in range(12, W - 14, 9):
            bh = 6 + (bx * 7) % 9
            bw = 4 + (bx * 3) % 3
            col = (96, 58, 34) if (bx // 9) % 3 else (70, 46, 30)
            d.rectangle([bx, sy - bh, bx + bw, sy - 1], fill=col)
    # рама и переплёт
    frame = (92, 66, 44)
    for k in range(6):
        d.rectangle([k, k, W - 1 - k, H - 1 - k], outline=(52, 36, 24) if k == 0 else frame)
    d.rectangle([W // 2 - 3, 6, W // 2 + 3, H - 7], fill=frame)
    d.rectangle([6, 34, W - 7, 38], fill=frame)
    save_img("shop_window.png", img, 22)

    # Дверь магазина 64x96
    W, H = 64, 96
    arr = np.zeros((H, W, 3))
    y, x = np.mgrid[0:H, 0:W]
    grain = np.sin(x * 0.5 + 2.0 * np.sin(y * 0.09)) * 5
    for c, base in enumerate((92, 64, 42)):
        arr[..., c] = base + grain
    arr[:, :3] = (40, 28, 18)
    arr[:, -3:] = (40, 28, 18)
    arr[:3, :] = (40, 28, 18)
    arr[-3:, :] = (40, 28, 18)
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")
    d = ImageDraw.Draw(img)
    # верхние стёкла (тёплый свет)
    for gx in (10, 36):
        d.rectangle([gx - 2, 10, gx + 20, 34], fill=(40, 28, 18))
        d.rectangle([gx, 12, gx + 18, 32], fill=(238, 186, 108))
        d.line([(gx + 9, 12), (gx + 9, 32)], fill=(70, 48, 28), width=2)
    # филёнки
    d.rectangle([10, 44, 54, 68], outline=(48, 32, 20), width=2)
    d.rectangle([10, 74, 54, 88], outline=(48, 32, 20), width=2)
    d.rectangle([50, 56, 55, 61], fill=(160, 140, 100))
    save_img("shop_door.png", img, 16)

    # Вывеска «ПРОДУКТЫ»
    W, H = 256, 56
    img = Image.new("RGB", (W, H), (94, 26, 22))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, W - 1, H - 1], outline=(28, 10, 8), width=2)
    d.rectangle([4, 4, W - 5, H - 5], outline=(224, 184, 116), width=2)
    f = px_font(19)
    d.text((W // 2, H // 2 - 1), "ПРОДУКТЫ", font=f, fill=(255, 230, 172), anchor="mm")
    save_img("sign_products.png", img, 10)

    # Километровые столбы
    for num in (12, 13, 14, 15):
        W, H = 128, 64
        img = Image.new("RGB", (W, H), (232, 232, 224))
        d = ImageDraw.Draw(img)
        d.rectangle([0, 0, W - 1, H - 1], outline=(170, 40, 32), width=5)
        d.rectangle([7, 7, W - 8, H - 8], outline=(24, 26, 30), width=2)
        d.text((52, 32), str(num), font=px_font(26), fill=(22, 24, 28), anchor="mm")
        d.text((100, 44), "км", font=px_font(9), fill=(22, 24, 28), anchor="mm")
        img = Image.eval(img, lambda v: int(v * 0.94))
        save_img("km_%d.png" % num, img, 8)

    # Знак переезда
    W, H = 160, 64
    img = Image.new("RGB", (W, H), (234, 232, 224))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, W - 1, H - 1], outline=(174, 42, 34), width=5)
    d.text((W // 2, 21), "Ж/Д", font=px_font(14), fill=(22, 24, 28), anchor="mm")
    d.text((W // 2, 43), "ПЕРЕЕЗД", font=px_font(11), fill=(22, 24, 28), anchor="mm")
    save_img("sign_crossing.png", img, 8)

    # Номерной знак
    W, H = 96, 28
    img = Image.new("RGB", (W, H), (226, 226, 218))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, W - 1, H - 1], outline=(20, 22, 26), width=2)
    d.text((40, 14), "12-34", font=px_font(11), fill=(18, 20, 24), anchor="mm")
    d.text((80, 18), "РУС", font=px_font(6), fill=(18, 20, 24), anchor="mm")
    save_img("plate.png", img, 6)

    # Полосы шлагбаума
    W, H = 128, 16
    arr = np.zeros((H, W, 3))
    y, x = np.mgrid[0:H, 0:W]
    for ix in range(W):
        block = (ix // 16) % 2
        col = (198, 46, 36) if block == 0 else (226, 224, 214)
        arr[:, ix, :] = col
    arr += (np.sin(x * 0.9 + y * 0.7) * 4)[..., None]
    arr += (fbm(128, 8, 2, 301)[:H, :W, None] - 0.5) * 16
    save_rgb("barrier_stripes.png", arr, 10)


# ---------------------------------------------------------------- гаражные ворота
def gen_garages():
    bases = [(78, 96, 86), (72, 88, 108), (108, 82, 62), (92, 94, 100), (98, 68, 60)]
    numbers = ["12", "13", "14", "15", "16"]
    W, H = 64, 96
    y, x = np.mgrid[0:H, 0:W]
    for i, (base, num) in enumerate(zip(bases, numbers)):
        r = rng(400 + i)
        arr = np.zeros((H, W, 3))
        plank = y // 12
        band = r.normal(0, 7, 8)
        grain = np.sin(x * 0.35 + 2.0 * np.sin(y * 0.12 + x * 0.08 + i)) * 5
        for p in range(8):
            m = plank == p
            for c in range(3):
                arr[..., c][m] = base[c] + band[p] + grain[m]
        seam = (y % 12) < 2
        arr[seam] *= 0.5
        # ржавчина и грязь снизу
        rn = fbm(128, 4, 3, 500 + i)[:H, :W]
        rust = np.clip((y / H - 0.62) * 2.4, 0, 1) * (0.5 + rn * 0.7)
        mask = np.clip(rust, 0, 0.85)[..., None]
        arr = arr * (1 - mask) + np.array([104, 62, 36]) * mask
        # края
        arr[:, :2] *= 0.45
        arr[:, -2:] *= 0.45
        arr[:2, :] *= 0.45
        img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")
        d = ImageDraw.Draw(img)
        # номер и ручка
        d.text((W // 2, 30), num, font=px_font(17), fill=(228, 222, 204), anchor="mm")
        d.rectangle([W - 14, 52, W - 9, 62], fill=(36, 34, 34))
        save_img("garage_door_%d.png" % (i + 1), img, 14)


# ---------------------------------------------------------------- приборная панель
def gen_dashboard():
    W, H = 256, 96
    img = Image.new("RGB", (W, H), (30, 27, 24))
    d = ImageDraw.Draw(img)
    # панель
    d.rectangle([0, 0, W - 1, H - 1], outline=(14, 13, 12), width=2)
    d.rectangle([3, 3, W - 4, H - 4], outline=(52, 45, 38), width=1)
    # козырёк приборки
    d.rectangle([6, 5, 112, 90], fill=(22, 21, 19), outline=(58, 50, 42), width=2)
    # спидометр
    cx, cy, R = 58, 48, 36
    d.ellipse([cx - R, cy - R, cx + R, cy + R], fill=(13, 16, 14), outline=(120, 110, 88), width=3)
    d.ellipse([cx - R + 5, cy - R + 5, cx + R - 5, cy + R - 5], outline=(58, 62, 52), width=1)
    for v in range(0, 81, 10):
        ang = math.radians(135 + v / 80 * 270)
        r1 = R - 6
        r2 = R - (11 if v % 20 == 0 else 8)
        d.line([cx + math.cos(ang) * r1, cy + math.sin(ang) * r1,
                cx + math.cos(ang) * r2, cy + math.sin(ang) * r2],
               fill=(232, 224, 196) if v % 20 == 0 else (150, 146, 128), width=2 if v % 20 == 0 else 1)
    for v, label in ((0, "0"), (20, "20"), (40, "40"), (60, "60"), (80, "80")):
        ang = math.radians(135 + v / 80 * 270 + 15)
        d.text((cx + math.cos(ang) * (R - 20), cy + math.sin(ang) * (R - 20)), label,
               font=px_font(6), fill=(228, 220, 192), anchor="mm")
    d.text((cx, cy + 17), "км/ч", font=px_font(5), fill=(150, 142, 118), anchor="mm")
    # малые приборы справа от спидометра
    for (sx, sy, sr, col) in ((128, 26, 13, (170, 80, 50)), (128, 64, 13, (90, 150, 110))):
        d.ellipse([sx - sr, sy - sr, sx + sr, sy + sr], fill=(13, 16, 14), outline=(100, 92, 76), width=2)
        for k in range(5):
            a = math.radians(200 + k * 35)
            d.line([sx + math.cos(a) * (sr - 3), sy + math.sin(a) * (sr - 3),
                    sx + math.cos(a) * (sr - 6), sy + math.sin(a) * (sr - 6)], fill=col, width=1)
        d.line([sx, sy, sx + 5, sy - 5], fill=(226, 210, 170), width=1)
    # центральная консоль: радио и часы
    d.rectangle([150, 12, 236, 42], fill=(18, 18, 18), outline=(70, 62, 52), width=2)
    d.rectangle([156, 18, 204, 34], fill=(16, 30, 22))
    d.text((180, 26), "88.4", font=px_font(8), fill=(130, 230, 150), anchor="mm")
    for kx in (212, 220, 228):
        d.ellipse([kx - 3, 23, kx + 3, 29], fill=(64, 58, 50), outline=(20, 18, 16))
    # дефлекторы
    for vx in (150, 196):
        d.rectangle([vx, 54, vx + 36, 70], fill=(16, 16, 16), outline=(62, 56, 48), width=1)
        for ly in (58, 62, 66):
            d.line([(vx + 3, ly), (vx + 33, ly)], fill=(44, 42, 40), width=1)
    # бардачок и нижняя кромка
    d.rectangle([142, 78, 246, 90], outline=(54, 48, 40), width=1)
    d.rectangle([116, 0, 122, H - 1], fill=(20, 18, 16))
    d.rectangle([246, 0, 255, H - 1], fill=(20, 18, 16))
    # лёгкий шум/царапины
    save_img("dashboard.png", img, 24)


def add_uaz_textures():
    """Текстуры салона «буханки» по референсу УАЗ-452: центральный приборный щиток,
    накладка руля с эмблемой, ткань и дерматин сидений, серый ковёр кожуха, пол."""
    # ---------------------------------------------------- приборный щиток 256x144
    W, H = 256, 144
    base = np.zeros((H, W, 3))
    base[..., :] = (17, 18, 19)
    yy, xx = np.mgrid[0:H, 0:W]
    vig = 1.0 - 0.24 * (((xx / W - 0.5) * 2.0) ** 2 + ((yy / H - 0.5) * 2.0) ** 2)
    base *= vig[..., None]
    r0 = np.random.default_rng(950)
    base += r0.normal(0, 2.2, (H, W, 1))
    img = Image.fromarray(np.clip(base, 0, 255).astype(np.uint8), "RGB")
    d = ImageDraw.Draw(img)
    # рамка-бортик щитка (скруглённая)
    d.rounded_rectangle([0, 0, W - 1, H - 1], radius=12, outline=(58, 59, 58), width=2)
    d.rounded_rectangle([3, 3, W - 4, H - 4], radius=10, outline=(26, 27, 28), width=1)
    f8, f7, f6, f5 = px_font(8), px_font(7), px_font(6), px_font(5)

    def ang(v, vmax):
        return math.radians(135.0 + (v / float(vmax)) * 270.0)

    # --- спидометр 0–120 слева
    cx, cy, R, vmax = 84, 72, 58, 120
    d.ellipse([cx - R, cy - R, cx + R, cy + R], fill=(9, 10, 11), outline=(128, 124, 108), width=3)
    d.ellipse([cx - R + 5, cy - R + 5, cx + R - 5, cy + R - 5], outline=(46, 48, 44), width=1)
    # красная зона 100–120
    pts_out = [(cx + math.cos(ang(v, vmax)) * (R - 2), cy + math.sin(ang(v, vmax)) * (R - 2)) for v in (100, 105, 110, 115, 120)]
    pts_in = [(cx + math.cos(ang(v, vmax)) * (R - 6), cy + math.sin(ang(v, vmax)) * (R - 6)) for v in (120, 115, 110, 105, 100)]
    d.polygon(pts_out + pts_in, fill=(176, 46, 36))
    for v in range(0, vmax + 1, 10):
        major = (v % 20 == 0)
        a = ang(v, vmax)
        r1, r2 = R - 5, R - (13 if major else 8)
        d.line([cx + math.cos(a) * r1, cy + math.sin(a) * r1, cx + math.cos(a) * r2, cy + math.sin(a) * r2],
               fill=(236, 228, 200) if major else (150, 146, 128), width=2 if major else 1)
    for v in range(0, vmax + 1, 20):
        a = ang(v, vmax)
        d.text((cx + math.cos(a) * (R - 22), cy + math.sin(a) * (R - 22)), str(v), font=f8,
               fill=(238, 230, 202), anchor="mm")
    d.text((cx, cy - 22), "км/ч", font=f5, fill=(158, 152, 132), anchor="mm")
    # одометр (ниже цифр 0 и 120, внутри циферблата)
    d.rectangle([cx - 20, cy + 33, cx + 20, cy + 43], fill=(5, 5, 5), outline=(96, 94, 84))
    d.text((cx, cy + 38), "03215", font=f7, fill=(232, 226, 200), anchor="mm")
    # ось стрелки
    d.ellipse([cx - 4, cy - 4, cx + 4, cy + 4], fill=(62, 62, 58))

    # --- малые приборы справа: топливо и температура
    def small_dial(gx, gy, gr, kind):
        d.ellipse([gx - gr, gy - gr, gx + gr, gy + gr], fill=(9, 10, 11), outline=(118, 114, 100), width=2)
        for k in range(9):
            deg = 140 + k * 32.5
            a = math.radians(deg)
            if kind == "fuel":
                col = (186, 52, 40) if k < 2 else ((86, 164, 96) if k > 6 else (214, 208, 186))
            else:
                col = (84, 142, 204) if k < 2 else ((190, 58, 42) if k > 6 else (214, 208, 186))
            d.line([gx + math.cos(a) * (gr - 2), gy + math.sin(a) * (gr - 2),
                    gx + math.cos(a) * (gr - 6), gy + math.sin(a) * (gr - 6)], fill=col, width=1)
        d.text((gx, gy), "Б" if kind == "fuel" else "T", font=f6, fill=(170, 166, 148), anchor="mm")
        ndl = math.radians(248 if kind == "fuel" else 252)
        d.line([gx, gy, gx + math.cos(ndl) * (gr - 6), gy + math.sin(ndl) * (gr - 6)], fill=(238, 230, 202), width=2)
        d.ellipse([gx - 2, gy - 2, gx + 2, gy + 2], fill=(66, 66, 60))
    small_dial(198, 38, 24, "fuel")
    small_dial(198, 88, 24, "temp")

    # --- контрольные лампы внизу справа
    lamps = [(156, (58, 212, 92)), (177, (58, 212, 92)), (198, (240, 162, 32)),
             (219, (232, 56, 42)), (240, (64, 136, 236))]
    for lx, col in lamps:
        d.ellipse([lx - 8, 126 - 8, lx + 8, 126 + 8], fill=(8, 8, 8), outline=(44, 44, 44))
        d.ellipse([lx - 6, 126 - 6, lx + 6, 126 + 6], fill=col)
        hi = tuple(min(255, int(c * 1.15) + 22) for c in col)
        d.ellipse([lx - 4, 126 - 5, lx + 1, 126 - 1], fill=hi)
    save_img("cluster_uaz.png", img, 48)

    # ---------------------------------------------------- накладка руля с эмблемой 128x64
    W, H = 128, 64
    pad = np.zeros((H, W, 3))
    pad[..., :] = (23, 23, 25)
    yy, xx = np.mgrid[0:H, 0:W]
    pad += (np.clip(1.0 - np.abs(xx / W - 0.5) * 1.3, 0, 1) * np.clip(1.0 - yy / H * 1.3, 0, 1) * 12)[..., None]
    r2 = np.random.default_rng(951)
    pad += r2.normal(0, 2.4, (H, W, 1))
    img = Image.fromarray(np.clip(pad, 0, 255).astype(np.uint8), "RGB")
    d = ImageDraw.Draw(img)
    # тиснёные «крылья» эмблемы УАЗ
    col = (98, 100, 98)
    hi = (126, 128, 124)
    for side in (-1, 1):
        for (dy, ln, th) in ((0, 40, 5), (7, 33, 4), (13, 24, 3)):
            x_in = 64 + side * 5
            x_out = 64 + side * (5 + ln)
            y_in = 21 + dy
            y_out = 16 + dy * 0.72
            poly = [(x_in, y_in - th / 2.0), (x_out, y_out - th / 2.0 + 1),
                    (x_out, y_out + th / 2.0 - 1), (x_in, y_in + th / 2.0)]
            d.polygon(poly, fill=col)
            d.line([(x_in, y_in - th / 2.0 + 1), (x_out, y_out - th / 2.0 + 1)], fill=hi, width=1)
    d.ellipse([57, 14, 71, 33], fill=col, outline=hi)
    d.polygon([(60, 30), (68, 30), (66, 37), (62, 37)], fill=col)
    d.text((64, 50), "УАЗ", font=px_font(11), fill=(108, 110, 107), anchor="mm")
    save_img("wheel_pad.png", img, 16)

    # ---------------------------------------------------- ткань сидений 64x64 (серая «в клеточку»)
    W = 64
    yy, xx = np.mgrid[0:W, 0:W]
    weave = ((xx // 4 + yy // 4) % 2).astype(float)
    fine = ((xx + yy) % 2).astype(float)
    v = 80.0 + weave * 20.0 + (fine - 0.5) * 14.0
    r3 = np.random.default_rng(952)
    v += r3.normal(0, 5.5, (W, W))
    arr = np.zeros((W, W, 3))
    arr[..., 0] = v * 0.90
    arr[..., 1] = v * 0.94
    arr[..., 2] = v * 1.00
    save_rgb("seat_fabric.png", arr, 16)

    # ---------------------------------------------------- чёрный дерматин сидений 64x64
    n1 = fbm(64, 8, 2, 953)
    r4 = np.random.default_rng(954)
    v = 28.0 + (n1 - 0.5) * 10.0 + r4.normal(0, 3.0, (W, W))
    arr = np.zeros((W, W, 3))
    for c, k in enumerate((0.96, 0.98, 1.03)):
        arr[..., c] = v * k
    for fy in (14, 38, 54):
        arr[fy:fy + 1, :, :] *= 0.72
        arr[fy + 1:fy + 2, :, :] += 5
    save_rgb("seat_vinyl.png", arr, 12)

    # ---------------------------------------------------- серый ковёр на кожухе 64x64
    n2 = fbm(64, 5, 2, 955)
    r5 = np.random.default_rng(956)
    v = 64.0 + (n2 - 0.5) * 9.0 + r5.normal(0, 3.0, (W, W))
    arr = np.zeros((W, W, 3))
    arr[..., 0] = v * 0.96
    arr[..., 1] = v * 0.99
    arr[..., 2] = v * 1.04
    save_rgb("carpet_grey.png", arr, 24)

    # ---------------------------------------------------- чёрный рифлёный резиновый пол 64x64
    arr = np.zeros((64, 64, 3))
    yy, xx = np.mgrid[0:64, 0:64]
    rib = (yy % 8)
    shade = np.where(rib < 2, 44.0, np.where(rib < 4, 26.0, 15.0))
    n3 = fbm(64, 8, 2, 957)
    shade = shade + (n3 - 0.5) * 7.0
    arr[..., 0] = shade * 0.97
    arr[..., 1] = shade * 0.99
    arr[..., 2] = shade * 1.03
    save_rgb("floor_rubber.png", arr, 8)


# ---------------------------------------------------------------- эффекты
def gen_fx():
    # ореол лампы (RGBA)
    W = 64
    y, x = np.mgrid[0:W, 0:W]
    r = np.hypot(x - (W - 1) / 2, y - (W - 1) / 2) / (W / 2)
    a = np.clip(1.0 - r, 0, 1) ** 2.4
    core = np.clip(1.0 - r * 2.4, 0, 1) ** 2
    alpha = np.clip(a * 0.75 + core * 0.3, 0, 1)
    rgbv = np.ones((W, W, 3)) * 255
    arr = np.dstack([rgbv, alpha * 255]).astype(np.uint8)
    Image.fromarray(arr, "RGBA").save(OUT / "halo.png")
    print("saved halo.png")

    # снежинка (мягкая точка)
    W = 8
    y, x = np.mgrid[0:W, 0:W]
    r = np.hypot(x - 3.5, y - 3.5) / 4.0
    a = np.clip(1.0 - r, 0, 1) ** 1.4
    arr = np.dstack([np.full((W, W, 3), 255), a * 255]).astype(np.uint8)
    Image.fromarray(arr, "RGBA").save(OUT / "snowflake.png")
    print("saved snowflake.png")

    # белая текстура-заглушка
    Image.new("RGB", (4, 4), (255, 255, 255)).save(OUT / "flat_white.png")
    print("saved flat_white.png")


def main():
    gen_snow()
    gen_surfaces()
    gen_windows_and_signs()
    gen_garages()
    gen_dashboard()
    add_uaz_textures()
    gen_fx()
    print("ALL TEXTURES DONE")


if __name__ == "__main__":
    main()
