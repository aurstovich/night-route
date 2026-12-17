# -*- coding: utf-8 -*-
"""Генерация всех текстур игры «Ночной рейс».
Запуск: python tools/textures/gen_textures.py
Текстуры высокого разрешения (×4 от базовой сетки 64 px) — в движке они
сэмплируются nearest-фильтром с mipmaps, поэтому сохраняют пиксельный PS1-вид,
но цифры и надписи читаются. Шрифты: Press Start 2P и PT Mono (assets/fonts);
для цифр приборки, километровых столбов, номеров и табличек используется
Bahnschrift (DIN, Bold Condensed — есть в Windows), с откатом на PT Mono.
"""
from pathlib import Path
import math
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "textures"
OUT.mkdir(parents=True, exist_ok=True)
FONT_PIXEL = ROOT / "assets" / "fonts" / "PressStart2P-Regular.ttf"
FONT_MONO = ROOT / "assets" / "fonts" / "PTM55FT.ttf"
FONT_DIGIT_WIN = Path(r"C:\Windows\Fonts\bahnschrift.ttf")

S = 4  # масштаб разрешения: 64 px → 256 px, 128 → 512 и т. д.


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


_DIGIT_CACHE = {}
_HAS_BAHN = FONT_DIGIT_WIN.exists()


def digit_font(size):
    """Шрифт для цифр: Bahnschrift Bold Condensed (DIN) или PT Mono как запасной."""
    if size not in _DIGIT_CACHE:
        if _HAS_BAHN:
            f = ImageFont.truetype(str(FONT_DIGIT_WIN), size)
            try:
                f.set_variation_by_name("Bold Condensed")
            except Exception:
                pass
        else:
            f = ImageFont.truetype(str(FONT_MONO), size)
        _DIGIT_CACHE[size] = f
    return _DIGIT_CACHE[size]


def _digit_stroke(size):
    return 0 if _HAS_BAHN else max(1, int(round(size * 0.035)))


def draw_digit(d, xy, text, size, fill, anchor="mm"):
    f = digit_font(size)
    sw = _digit_stroke(size)
    if sw:
        d.text(xy, text, font=f, fill=fill, anchor=anchor, stroke_width=sw, stroke_fill=fill)
    else:
        d.text(xy, text, font=f, fill=fill, anchor=anchor)


def digit_bbox(d, xy, text, size, anchor="mm"):
    f = digit_font(size)
    return d.textbbox(xy, text, font=f, anchor=anchor, stroke_width=_digit_stroke(size))


def rgb(c, v=0.0):
    return tuple(int(np.clip(ch + v, 0, 255)) for ch in c)


def noise_rgb(lum, tint=(1.0, 1.0, 1.0), offs=(0, 0, 0)):
    out = np.zeros((lum.shape[0], lum.shape[1], 3))
    for c in range(3):
        out[..., c] = lum * tint[c] + offs[c]
    return out


# ---------------------------------------------------------------- снег
def gen_snow():
    W = 64 * S
    n = fbm(W, 4 * S, 4, 11)
    lum = 216 + (n - 0.5) * 36
    r = rng(5)
    sparkle = (r.random((W, W)) > 0.996).astype(float) * 22
    lum += sparkle
    save_rgb("snow_ground.png", noise_rgb(lum, (0.96, 0.985, 1.03), (-5, 0, 6)), 20)

    # Дорога: 512x512, U — поперёк дороги (0..1), V — вдоль (тайлится).
    W = 128 * S
    y, x = np.mgrid[0:W, 0:W]
    u = (x + 0.5) / W
    base = 210 + (fbm(W, 5 * S, 4, 23) - 0.5) * 26
    tracks = np.zeros_like(base)
    for idx, c in enumerate([0.155, 0.345, 0.655, 0.845]):
        d = np.abs(u - c)
        tr = np.exp(-(d / 0.050) ** 2)
        inner = np.exp(-(d / 0.017) ** 2)
        tracks += tr
        base -= tr * 20
        base -= inner * 10
        # протектор: короткие тёмные штрихи, повторяются по V
        dash = (((y + idx * 3 * S) % (8 * S)) < (4 * S)).astype(float)
        base -= tr * dash * 6
    base -= np.clip(tracks, 0, 1) * 4
    # редкие белые заплаты свежего снега
    patch = fbm(W, 4 * S, 3, 77)
    base += np.where(patch > 0.62, (patch - 0.62) * 70, 0.0)
    save_rgb("snow_road.png", noise_rgb(base, (0.955, 0.98, 1.035), (-6, -1, 7)), 20)

    # Сугробы
    W = 64 * S
    n1 = fbm(W, 3 * S, 4, 41)
    n2 = fbm(W, 8 * S, 2, 47)
    lum = 206 + (n1 - 0.5) * 46 + (n2 - 0.5) * 16
    seam = np.abs(np.sin(np.linspace(0, math.pi * 6, W)[:, None] + n1 * 5.0))
    lum -= np.where(seam < 0.11, 26 * (1 - seam / 0.11), 0.0)
    save_rgb("snowbank.png", noise_rgb(lum, (0.94, 0.975, 1.045), (-8, -2, 9)), 20)

    # Лесной снег (темнее, с проталинами и следами)
    n = fbm(W, 4 * S, 4, 61)
    lum = 158 + (n - 0.5) * 48
    dark = fbm(W, 3 * S, 3, 67)
    lum -= np.clip((dark - 0.55) * 140, 0, 40)
    save_rgb("terrain_snow.png", noise_rgb(lum, (0.93, 0.97, 1.06), (-9, -3, 12)), 20)


def gen_ballast():
    """Щебёночная насыпь ж/д пути: тёмный колотый камень с лёгкой снежной присыпкой (бесшовная)."""
    W = 64 * S
    r = rng(303)
    luma = np.zeros((W, W))
    tint = np.zeros((W, W, 3))
    filled = np.zeros((W, W), dtype=bool)
    yy, xx = np.mgrid[0:W, 0:W].astype(float)
    cells = 13
    cs = W / float(cells)
    order = [(cx, cy) for cy in range(cells) for cx in range(cells)]
    for idx in order:
        cx, cy = idx
        c0x = (cx + 0.5 + r.uniform(-0.30, 0.30)) * cs
        c0y = (cy + 0.5 + r.uniform(-0.30, 0.30)) * cs
        rx = cs * r.uniform(0.46, 0.66)
        ry = cs * r.uniform(0.42, 0.62)
        ang = r.uniform(0.0, math.pi)
        dx = (xx - c0x + W * 1.5) % W - W * 0.5
        dy = (yy - c0y + W * 1.5) % W - W * 0.5
        ca, sa = math.cos(ang), math.sin(ang)
        ux = dx * ca + dy * sa
        uy = -dx * sa + dy * ca
        d = (ux / rx) ** 2 + (uy / ry) ** 2
        mask = (d < 1.0) & (~filled)
        if not mask.any():
            continue
        lum = r.uniform(40.0, 78.0)
        bevel = np.clip(1.08 - d, 0.0, 1.15)
        facet = np.clip(1.0 - np.abs(ux * 0.55 + uy * 0.45) / (rx * 0.9), 0.0, 1.0)
        shade = lum * (0.72 + 0.28 * bevel + 0.16 * facet)
        tr = r.uniform(0.90, 1.00)
        tg = r.uniform(0.94, 1.02)
        tb = r.uniform(1.03, 1.14)
        luma[mask] = shade[mask]
        tint[..., 0][mask] = tr
        tint[..., 1][mask] = tg
        tint[..., 2][mask] = tb
        filled |= mask
    gap = ~filled
    luma[gap] = 24.0
    tint[..., 0][gap] = 0.95
    tint[..., 1][gap] = 0.97
    tint[..., 2][gap] = 1.06
    # лёгкая снежная присыпка: в основном в щелях между камнями
    n1 = fbm(W, 4 * S, 3, 307)
    n2 = fbm(W, 12 * S, 2, 311)
    snow = np.clip((n1 - 0.55) * 4.0, 0.0, 1.0)
    snow_w = np.clip(snow * np.where(gap, 0.85, 0.30) + np.clip(n2 - 0.70, 0.0, 1.0) * 1.2 * np.where(gap, 1.0, 0.45), 0.0, 0.75)
    arr = noise_rgb(luma, (1.0, 1.0, 1.0), (0, 0, 0)) * tint
    snow_rgb = noise_rgb(np.full((W, W), 128.0) + (n2 - 0.5) * 24.0, (0.92, 0.97, 1.07), (0, 0, 0))
    arr = arr * (1.0 - snow_w[..., None]) + snow_rgb * snow_w[..., None]
    grain = (r.random((W, W)) - 0.5) * 12.0
    arr += grain[..., None]
    save_rgb("ballast.png", arr, 20)


# ---------------------------------------------------------------- дерево, кирпич, бетон, металл
def gen_surfaces():
    W = 64 * S
    y, x = np.mgrid[0:W, 0:W]
    bx, by = x / float(S), y / float(S)
    r = rng(101)

    # Тёмные вертикальные доски (заборы, сараи, ворота)
    arr = np.zeros((W, W, 3))
    pw = 16 * S
    plank = x // pw
    shades = r.normal(0, 7, 4)
    grain = np.sin(bx * 0.55 + 2.2 * np.sin(by * 0.10 + bx * 0.15)) * 5 + (fbm(W, 16 * S, 2, 103) - 0.5) * 10
    for p in range(4):
        m = plank == p
        for c, base in enumerate((82, 66, 52)):
            arr[..., c][m] = base + shades[p] * (1.0 - c * 0.1) + grain[m]
    seam = (x % pw) < 2 * S
    arr[seam] *= 0.45
    arr[((x % pw) >= pw - S)] *= 0.75
    # гвозди
    for p in range(4):
        for yy in (6 * S, 56 * S):
            arr[yy:yy + 2 * S, p * pw + 6 * S:p * pw + 8 * S] = (30, 26, 22)
    save_rgb("wood_dark.png", arr, 16)

    # Горизонтальные брёвна (избы)
    arr = np.zeros((W, W, 3))
    lh = 16 * S
    log = y // lh
    band = r.normal(0, 8, 4)
    grain = np.sin(bx * 0.22 + 1.8 * np.sin(by * 0.9 + log * 2.1)) * 6 + (fbm(W, 16 * S, 2, 107) - 0.5) * 8
    for p in range(4):
        m = log == p
        for c, base in enumerate((112, 80, 55)):
            arr[..., c][m] = base + band[p] * (1.0 + c * 0.15) + grain[m] * (1.0 + c * 0.2)
    ly = y % lh
    hi = (ly >= 8) & (ly < 20)
    gap = (ly < 8) | (ly >= 60)
    arr[hi] += 20
    arr[gap] *= 0.35
    save_rgb("wood_log.png", arr, 16)

    # Кирпич
    arr = np.zeros((W, W, 3))
    rows = 8
    bw = 16 * S
    rh = W // rows
    for iy in range(W):
        row = iy // rh
        fy = iy % rh
        off = (row % 2) * (bw // 2)
        for ix in range(W):
            fx = (ix + off) % bw
            bid = (row * 7 + ((ix + off) // bw) * 13) % 31
            if fy < S or fy >= rh - S or fx < S:
                arr[iy, ix] = (62, 58, 56)
            else:
                v = ((bid * 37) % 23 - 11)
                arr[iy, ix] = (104 + v, 54 + v * 0.6, 43 + v * 0.5)
    arr *= (0.9 + fbm(W, 8 * S, 2, 113) * 0.2)[..., None]
    save_rgb("brick.png", arr, 16)

    # Бетон (панели, столбы, забор)
    n = fbm(W, 3 * S, 4, 127)
    streak = np.zeros((W, W))
    for cx in (8 * S, 22 * S, 40 * S, 52 * S):
        streak += np.exp(-((x - cx) / (2.2 * S)) ** 2) * np.clip((by / 64.0) - 0.3, 0, 1)
    lum = 118 + (n - 0.5) * 34 - np.clip(streak, 0, 1.5) * 16
    lum[(y % (32 * S)) < S] *= 0.6
    lum[:, 0:S] *= 0.7
    save_rgb("concrete.png", noise_rgb(lum, (0.98, 0.99, 1.02), (-2, 0, 2)), 16)

    # Ржавый металл
    n = fbm(W, 4 * S, 4, 131)
    n2 = fbm(W, 8 * S, 2, 137)
    lum = 74 + (n2 - 0.5) * 22
    arr = noise_rgb(lum, (0.94, 0.98, 1.05), (-2, 0, 4))
    rust = np.clip((n - 0.52) * 6, 0, 1)
    rust_col = noise_rgb(96 + (n2 - 0.5) * 50, (1.25, 0.72, 0.42), (0, 0, 0))
    arr = arr * (1 - rust[..., None]) + rust_col * rust[..., None]
    save_rgb("metal_rust.png", arr, 16)

    # Шифер / рубероид
    corr = np.sin(bx * 0.98) * 9
    lum = 46 + corr + (fbm(W, 8 * S, 2, 149) - 0.5) * 16
    lum[(y % (12 * S)) < S] *= 0.65
    save_rgb("roof_slate.png", noise_rgb(lum, (0.90, 0.97, 1.10), (0, 1, 5)), 14)


# ---------------------------------------------------------------- окна и вывески
def gen_windows_and_signs():
    # Тёплые окна изб 192x192
    for idx, variant in enumerate(("window_warm_1.png", "window_warm_2.png"), start=1):
        W = 48 * S
        img = Image.new("RGB", (W, W), (114, 102, 84))
        d = ImageDraw.Draw(img)
        m = 4 * S
        for iy in range(m, W - m):
            for ix in range(m, W - m):
                t = 1.0 - math.hypot((ix - W / 2) / (W * 0.62), (iy - W * 0.54) / (W * 0.62))
                t = max(0.0, min(1.0, t))
                col = (int(196 + 58 * t), int(126 + 92 * t), int(62 + 74 * t))
                img.putpixel((ix, iy), col)
        # шторы
        cur = Image.new("RGBA", (W, W), (0, 0, 0, 0))
        cd = ImageDraw.Draw(cur)
        if variant == 1:
            cd.polygon([(4 * S, 4 * S), (20 * S, 4 * S), (10 * S, 24 * S), (4 * S, 30 * S)], fill=(244, 214, 160, 110))
            cd.polygon([(44 * S, 4 * S), (28 * S, 4 * S), (38 * S, 24 * S), (44 * S, 30 * S)], fill=(244, 214, 160, 110))
        else:
            cd.rectangle([4 * S, 4 * S, 44 * S, 11 * S], fill=(238, 205, 148, 120))
            cd.polygon([(4 * S, 4 * S), (14 * S, 4 * S), (4 * S, 20 * S)], fill=(238, 205, 148, 120))
        img.paste(cur, (0, 0), cur)
        d = ImageDraw.Draw(img)
        frame = (128, 112, 90)
        d.rectangle([0, 0, W - 1, W - 1], outline=(64, 54, 42), width=2 * S)
        d.rectangle([2 * S, 2 * S, W - 3 * S, W - 3 * S], outline=frame, width=3 * S)
        d.rectangle([W // 2 - 2 * S, 2 * S, W // 2 + 2 * S, W - 3 * S], fill=frame)
        d.rectangle([2 * S, W // 2 - 2 * S, W - 3 * S, W // 2 + 2 * S], fill=frame)
        if variant == 2:
            # силуэт чахлого растения на подоконнике
            d.rectangle([30 * S, 38 * S, 39 * S, 44 * S], fill=(52, 36, 28))
            d.line([(34 * S, 38 * S), (33 * S, 28 * S)], fill=(42, 52, 34), width=2 * S)
            d.line([(35 * S, 36 * S), (40 * S, 30 * S)], fill=(42, 52, 34), width=2 * S)
            d.line([(33 * S, 34 * S), (28 * S, 31 * S)], fill=(42, 52, 34), width=2 * S)
        save_img("window_warm_%d.png" % idx, img, 16)

    # Тёмное окно 192x192
    W = 48 * S
    img = Image.new("RGB", (W, W), (60, 68, 80))
    d = ImageDraw.Draw(img)
    m = 4 * S
    for iy in range(m, W - m):
        for ix in range(m, W - m):
            v = 22 + ((ix + iy) / S - 48) * 0.12
            img.putpixel((ix, iy), (int(22 + v * 0.5), int(28 + v * 0.7), int(42 + v * 0.9)))
    d.rectangle([0, 0, W - 1, W - 1], outline=(28, 34, 44), width=2 * S)
    d.rectangle([2 * S, 2 * S, W - 3 * S, W - 3 * S], outline=(64, 72, 86), width=3 * S)
    d.rectangle([W // 2 - 2 * S, 2 * S, W // 2 + 2 * S, W - 3 * S], fill=(60, 68, 82))
    d.rectangle([2 * S, W // 2 - 2 * S, W - 3 * S, W // 2 + 2 * S], fill=(60, 68, 82))
    save_img("window_dark.png", img, 14)

    # Большая витрина магазина 512x384
    W, H = 128 * S, 96 * S
    img = Image.new("RGB", (W, H), (86, 62, 42))
    d = ImageDraw.Draw(img)
    m = 6 * S
    for iy in range(m, H - m):
        for ix in range(m, W - m):
            t = 1.0 - math.hypot((ix - W / 2) / (W * 0.6), (iy - H * 0.48) / (H * 0.62))
            t = max(0.0, min(1.0, t))
            col = (int(214 + 38 * t), int(150 + 78 * t), int(78 + 62 * t))
            img.putpixel((ix, iy), col)
    # полки с товарами (силуэты)
    for sy in (40 * S, 64 * S):
        d.rectangle([8 * S, sy, W - 9 * S, sy + 3 * S], fill=(104, 66, 38))
        for bx in range(12 * S, W - 14 * S, 9 * S):
            k = bx // S
            bh = (6 + (k * 7) % 9) * S
            bw = (4 + ((k * 3) % 3)) * S
            col = (96, 58, 34) if (k // 9) % 3 else (70, 46, 30)
            d.rectangle([bx, sy - bh, bx + bw, sy - 1], fill=col)
    # рама и переплёт
    frame = (92, 66, 44)
    for k in range(6):
        d.rectangle([k * S, k * S, W - 1 - k * S, H - 1 - k * S],
                    outline=(52, 36, 24) if k == 0 else frame, width=S)
    d.rectangle([W // 2 - 3 * S, 6 * S, W // 2 + 3 * S, H - 7 * S], fill=frame)
    d.rectangle([6 * S, 34 * S, W - 7 * S, 38 * S], fill=frame)
    save_img("shop_window.png", img, 28)

    # Дверь магазина 256x384
    W, H = 64 * S, 96 * S
    arr = np.zeros((H, W, 3))
    y, x = np.mgrid[0:H, 0:W]
    bx, by = x / float(S), y / float(S)
    grain = np.sin(bx * 0.5 + 2.0 * np.sin(by * 0.09)) * 5
    for c, base in enumerate((92, 64, 42)):
        arr[..., c] = base + grain
    b = 3 * S
    arr[:, :b] = (40, 28, 18)
    arr[:, -b:] = (40, 28, 18)
    arr[:b, :] = (40, 28, 18)
    arr[-b:, :] = (40, 28, 18)
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")
    d = ImageDraw.Draw(img)
    # верхние стёкла (тёплый свет)
    for gx in (10 * S, 36 * S):
        d.rectangle([gx - 2 * S, 10 * S, gx + 20 * S, 34 * S], fill=(40, 28, 18))
        d.rectangle([gx, 12 * S, gx + 18 * S, 32 * S], fill=(238, 186, 108))
        d.line([(gx + 9 * S, 12 * S), (gx + 9 * S, 32 * S)], fill=(70, 48, 28), width=2 * S)
    # филёнки
    d.rectangle([10 * S, 44 * S, 54 * S, 68 * S], outline=(48, 32, 20), width=2 * S)
    d.rectangle([10 * S, 74 * S, 54 * S, 88 * S], outline=(48, 32, 20), width=2 * S)
    d.rectangle([50 * S, 56 * S, 55 * S, 61 * S], fill=(160, 140, 100))
    save_img("shop_door.png", img, 18)

    # Вывеска «ПРОДУКТЫ» 1024x224
    W, H = 256 * S, 56 * S
    img = Image.new("RGB", (W, H), (94, 26, 22))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, W - 1, H - 1], outline=(28, 10, 8), width=2 * S)
    d.rectangle([4 * S, 4 * S, W - 5 * S, H - 5 * S], outline=(224, 184, 116), width=2 * S)
    d.text((W // 2, H // 2 - S), "ПРОДУКТЫ", font=px_font(24 * S), fill=(255, 230, 172), anchor="mm")
    save_img("sign_products.png", img, 12)

    # Километровые столбы 512x256
    for num in (12, 13, 14, 15):
        W, H = 128 * S, 64 * S
        img = Image.new("RGB", (W, H), (232, 232, 224))
        d = ImageDraw.Draw(img)
        d.rectangle([0, 0, W - 1, H - 1], outline=(170, 40, 32), width=5 * S)
        d.rectangle([7 * S, 7 * S, W - 8 * S, H - 8 * S], outline=(24, 26, 30), width=2 * S)
        draw_digit(d, (196, 128), str(num), 148, (22, 24, 28))
        draw_digit(d, (392, 172), "км", 64, (22, 24, 28))
        img = Image.eval(img, lambda v: int(v * 0.94))
        save_img("km_%d.png" % num, img, 10)

    # Знак переезда 640x256
    W, H = 160 * S, 64 * S
    img = Image.new("RGB", (W, H), (234, 232, 224))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, W - 1, H - 1], outline=(174, 42, 34), width=5 * S)
    d.text((W // 2, 20 * S), "Ж/Д", font=px_font(18 * S), fill=(22, 24, 28), anchor="mm")
    d.text((W // 2, 43 * S), "ПЕРЕЕЗД", font=px_font(13 * S), fill=(22, 24, 28), anchor="mm")
    save_img("sign_crossing.png", img, 10)

    # Номерной знак 384x112
    W, H = 96 * S, 28 * S
    img = Image.new("RGB", (W, H), (226, 226, 218))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, W - 1, H - 1], outline=(20, 22, 26), width=2 * S)
    draw_digit(d, (160, 54), "12-34", 58, (18, 20, 24))
    draw_digit(d, (326, 74), "РУС", 34, (18, 20, 24))
    save_img("plate.png", img, 8)

    # Полосы шлагбаума 512x64
    W, H = 128 * S, 16 * S
    arr = np.zeros((H, W, 3))
    y, x = np.mgrid[0:H, 0:W]
    for ix in range(W):
        block = (ix // (16 * S)) % 2
        col = (198, 46, 36) if block == 0 else (226, 224, 214)
        arr[:, ix, :] = col
    arr += (np.sin((x / S) * 0.9 + (y / S) * 0.7) * 4)[..., None]
    arr += (fbm(W, 8 * S, 2, 301)[:H, :W, None] - 0.5) * 16
    save_rgb("barrier_stripes.png", arr, 12)


# ---------------------------------------------------------------- гаражные ворота
def gen_garages():
    bases = [(78, 96, 86), (72, 88, 108), (108, 82, 62), (92, 94, 100), (98, 68, 60)]
    numbers = ["12", "13", "14", "15", "16"]
    W, H = 64 * S, 96 * S
    y, x = np.mgrid[0:H, 0:W]
    bx, by = x / float(S), y / float(S)
    rn_full = None
    for i, (base, num) in enumerate(zip(bases, numbers)):
        r = rng(400 + i)
        arr = np.zeros((H, W, 3))
        plank = y // (12 * S)
        band = r.normal(0, 7, 8)
        grain = np.sin(bx * 0.35 + 2.0 * np.sin(by * 0.12 + bx * 0.08 + i)) * 5
        for p in range(8):
            m = plank == p
            for c in range(3):
                arr[..., c][m] = base[c] + band[p] + grain[m]
        seam = (y % (12 * S)) < 2 * S
        arr[seam] *= 0.5
        # ржавчина и грязь снизу
        rn = fbm(128 * S, 4 * S, 3, 500 + i)[:H, :W]
        rust = np.clip((y / float(H) - 0.62) * 2.4, 0, 1) * (0.5 + rn * 0.7)
        mask = np.clip(rust, 0, 0.85)[..., None]
        arr = arr * (1 - mask) + np.array([104, 62, 36]) * mask
        # края
        e = 2 * S
        arr[:, :e] *= 0.45
        arr[:, -e:] *= 0.45
        arr[:e, :] *= 0.45
        img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")
        d = ImageDraw.Draw(img)
        # номер и ручка
        draw_digit(d, (W // 2 + 3, 30 * S + 3), num, 25 * S, (26, 24, 22))
        draw_digit(d, (W // 2, 30 * S), num, 25 * S, (236, 230, 212))
        d.rectangle([W - 14 * S, 52 * S, W - 9 * S, 62 * S], fill=(36, 34, 34))
        save_img("garage_door_%d.png" % (i + 1), img, 16)


# ---------------------------------------------------------------- приборный щиток и салон «буханки»
def gen_cluster_uaz():
    """Щиток приборов 1024x576: спидометр 0–90 с крупными читаемыми цифрами,
    датчики топлива/температуры, одометр «03215» и цветные контрольные лампы."""
    W, H = 256 * S, 144 * S
    base = np.zeros((H, W, 3))
    base[..., :] = (17, 18, 19)
    yy, xx = np.mgrid[0:H, 0:W]
    vig = 1.0 - 0.24 * (((xx / W - 0.5) * 2.0) ** 2 + ((yy / H - 0.5) * 2.0) ** 2)
    base *= vig[..., None]
    r0 = np.random.default_rng(950)
    base += r0.normal(0, 2.2, (H, W, 1))
    img = Image.fromarray(np.clip(base, 0, 255).astype(np.uint8), "RGB")
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, W - 1, H - 1], radius=46, outline=(64, 65, 63), width=8)
    d.rounded_rectangle([9, 9, W - 10, H - 10], radius=38, outline=(26, 27, 28), width=4)

    # ---------------- спидометр 0–90
    cx, cy, R = 286, 288, 270
    vmax = 90
    d.ellipse([cx - R, cy - R, cx + R, cy + R], fill=(8, 9, 10), outline=(134, 130, 114), width=12)
    d.ellipse([cx - R + 26, cy - R + 26, cx + R - 26, cy + R - 26], outline=(46, 48, 44), width=4)

    def ang(v):
        return math.radians(135.0 + (v / float(vmax)) * 270.0)

    tick_out = R - 18
    tick_in_major = R - 58
    # красная зона 75–90
    pts_out = [(cx + math.cos(ang(v)) * (tick_out + 2), cy + math.sin(ang(v)) * (tick_out + 2)) for v in (75, 78, 81, 84, 87, 90)]
    pts_in = [(cx + math.cos(ang(v)) * tick_in_major, cy + math.sin(ang(v)) * tick_in_major) for v in (90, 87, 84, 81, 78, 75)]
    d.polygon(pts_out + pts_in, fill=(186, 48, 36))
    # деления: каждые 5 км/ч (малые), 10 (средние), 30 (длинные)
    for v in range(0, vmax + 1, 5):
        if v % 30 == 0:
            r_in, col, w = tick_in_major, (240, 232, 204), 11
        elif v % 10 == 0:
            r_in, col, w = R - 50, (240, 232, 204), 10
        else:
            r_in, col, w = R - 38, (150, 146, 128), 6
        a = ang(v)
        d.line([cx + math.cos(a) * tick_out, cy + math.sin(a) * tick_out,
                cx + math.cos(a) * r_in, cy + math.sin(a) * r_in], fill=col, width=w)

    # крупные цифры 0, 30, 60, 90: максимальный размер без наложений
    tick_clear = tick_in_major - 6
    hub_r = 48
    labels = [(v, str(v)) for v in (0, 30, 60, 90)]
    km_size = 42
    km_pos = (cx, cy - 164)
    km_bb = digit_bbox(d, km_pos, "км/ч", km_size)
    best = None
    for size in range(170, 60, -2):
        opts = []
        ok = True
        for v, s in labels:
            a = ang(v)
            cand = []
            for r in range(240, 80, -2):
                x, y = cx + math.cos(a) * r, cy + math.sin(a) * r
                bb = digit_bbox(d, (x, y), s, size)
                far = max(math.hypot(bx - cx, by - cy) for bx in (bb[0], bb[2]) for by in (bb[1], bb[3]))
                if far > tick_clear:
                    continue
                nx = 0 if bb[0] <= cx <= bb[2] else min(abs(bb[0] - cx), abs(bb[2] - cx))
                ny = 0 if bb[1] <= cy <= bb[3] else min(abs(bb[1] - cy), abs(bb[3] - cy))
                if math.hypot(nx, ny) < hub_r:
                    continue
                if not (bb[2] + 8 < km_bb[0] or km_bb[2] + 8 < bb[0] or bb[3] + 8 < km_bb[1] or km_bb[3] + 8 < bb[1]):
                    continue
                cand.append((r, bb))
            if not cand:
                ok = False
                break
            opts.append(cand)
        if not ok:
            continue

        def _overlap(a, b, m=8):
            return not (a[2] + m < b[0] or b[2] + m < a[0] or a[3] + m < b[1] or b[3] + m < a[1])

        sol = [None] * len(labels)

        def _bt(i, used):
            if i == len(labels):
                return True
            for r, bb in opts[i]:
                if any(_overlap(bb, u) for u in used):
                    continue
                sol[i] = (r, bb)
                if _bt(i + 1, used + [bb]):
                    return True
            return False

        if _bt(0, []):
            best = (size, sol)
            break
    if best is None:
        raise RuntimeError("cluster labels layout failed")
    lsize, sol = best
    print("cluster label size:", lsize)
    for (v, s), (r, bb) in zip(labels, sol):
        a = ang(v)
        draw_digit(d, (cx + math.cos(a) * r, cy + math.sin(a) * r), s, lsize, (242, 235, 208))
    draw_digit(d, km_pos, "км/ч", km_size, (172, 166, 144))
    d.ellipse([cx - 26, cy - 26, cx + 26, cy + 26], fill=(30, 31, 31), outline=(70, 70, 64), width=3)

    # ---------------- правый блок: топливо и температура
    def small_dial(gx, gy, gr, kind):
        d.ellipse([gx - gr, gy - gr, gx + gr, gy + gr], fill=(8, 9, 10), outline=(124, 120, 106), width=8)
        for k in range(9):
            deg = 140 + k * 32.5
            a = math.radians(deg)
            if kind == "fuel":
                col = (196, 54, 42) if k < 2 else ((88, 172, 100) if k > 6 else (222, 216, 194))
            else:
                col = (86, 148, 212) if k < 2 else ((198, 60, 44) if k > 6 else (222, 216, 194))
            d.line([gx + math.cos(a) * (gr - 8), gy + math.sin(a) * (gr - 8),
                    gx + math.cos(a) * (gr - 26), gy + math.sin(a) * (gr - 26)], fill=col, width=6)
        draw_digit(d, (gx, gy + 40), "Б" if kind == "fuel" else "T", 46, (184, 178, 158))
        # стрелка топлива запечена в текстуру; стрелка температуры — отдельная 3D-стрелка (прогрев)
        if kind == "fuel":
            ndl = math.radians(248)
            d.line([gx, gy, gx + math.cos(ndl) * (gr - 24), gy + math.sin(ndl) * (gr - 24)], fill=(240, 232, 204), width=8)
        d.ellipse([gx - 9, gy - 9, gx + 9, gy + 9], fill=(72, 72, 66))

    small_dial(668, 130, 86, "fuel")
    small_dial(916, 130, 86, "temp")

    # ---------------- одометр
    draw_digit(d, (790, 246), "ПРОБЕГ", 30, (152, 148, 130))
    d.rounded_rectangle([580, 264, 1000, 376], radius=16, fill=(4, 4, 4), outline=(104, 102, 92), width=6)
    draw_digit(d, (790, 318), "03215", 114, (240, 234, 208))

    # ---------------- контрольные лампы
    lamps = [(606, (58, 212, 92)), (698, (58, 212, 92)), (790, (240, 162, 32)),
             (882, (232, 56, 42)), (974, (64, 136, 236))]
    for lx, col in lamps:
        d.ellipse([lx - 44, 460 - 44, lx + 44, 460 + 44], fill=(8, 8, 8), outline=(50, 50, 48), width=4)
        d.ellipse([lx - 34, 460 - 34, lx + 34, 460 + 34], fill=col)
        hi = tuple(min(255, int(c * 1.15) + 24) for c in col)
        d.ellipse([lx - 22, 460 - 26, lx + 4, 460 - 2], fill=hi)
    save_img("cluster_uaz.png", img, 128)


def add_uaz_textures():
    """Текстуры салона «буханки»: приборный щиток, накладка руля, сиденья, ковёр, пол."""
    gen_cluster_uaz()

    # ---------------------------------------------------- накладка руля с эмблемой 512x256
    W, H = 128 * S, 64 * S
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
            x_in = 64 * S + side * 5 * S
            x_out = 64 * S + side * (5 + ln) * S
            y_in = (21 + dy) * S
            y_out = (16 + dy * 0.72) * S
            poly = [(x_in, y_in - th * S / 2.0), (x_out, y_out - th * S / 2.0 + S),
                    (x_out, y_out + th * S / 2.0 - S), (x_in, y_in + th * S / 2.0)]
            d.polygon(poly, fill=col)
            d.line([(x_in, y_in - th * S / 2.0 + S), (x_out, y_out - th * S / 2.0 + S)], fill=hi, width=S)
    d.ellipse([57 * S, 14 * S, 71 * S, 33 * S], fill=col, outline=hi, width=S)
    d.polygon([(60 * S, 30 * S), (68 * S, 30 * S), (66 * S, 37 * S), (62 * S, 37 * S)], fill=col)
    d.text((64 * S, 50 * S), "УАЗ", font=px_font(14 * S), fill=(112, 114, 110), anchor="mm")
    save_img("wheel_pad.png", img, 16)

    # ---------------------------------------------------- ткань сидений 256x256 (серая «в клеточку»)
    W = 64 * S
    yy, xx = np.mgrid[0:W, 0:W]
    weave = (((xx // (4 * S)) + (yy // (4 * S))) % 2).astype(float)
    fine = ((xx + yy) % 2).astype(float)
    v = 80.0 + weave * 20.0 + (fine - 0.5) * 14.0
    r3 = np.random.default_rng(952)
    v += r3.normal(0, 5.5, (W, W))
    arr = np.zeros((W, W, 3))
    arr[..., 0] = v * 0.90
    arr[..., 1] = v * 0.94
    arr[..., 2] = v * 1.00
    save_rgb("seat_fabric.png", arr, 18)

    # ---------------------------------------------------- чёрный дерматин сидений 256x256
    n1 = fbm(W, 8 * S, 2, 953)
    r4 = np.random.default_rng(954)
    v = 28.0 + (n1 - 0.5) * 10.0 + r4.normal(0, 3.0, (W, W))
    arr = np.zeros((W, W, 3))
    for c, k in enumerate((0.96, 0.98, 1.03)):
        arr[..., c] = v * k
    for fy in (14 * S, 38 * S, 54 * S):
        arr[fy:fy + S, :, :] *= 0.72
        arr[fy + S:fy + 2 * S, :, :] += 5
    save_rgb("seat_vinyl.png", arr, 14)

    # ---------------------------------------------------- серый ковёр на кожухе 256x256
    n2 = fbm(W, 5 * S, 2, 955)
    r5 = np.random.default_rng(956)
    v = 64.0 + (n2 - 0.5) * 9.0 + r5.normal(0, 5.0, (W, W))
    arr = np.zeros((W, W, 3))
    arr[..., 0] = v * 0.96
    arr[..., 1] = v * 0.99
    arr[..., 2] = v * 1.04
    save_rgb("carpet_grey.png", arr, 28)

    # ---------------------------------------------------- чёрный рифлёный резиновый пол 256x256
    arr = np.zeros((W, W, 3))
    yy, xx = np.mgrid[0:W, 0:W]
    rib = (yy % (8 * S))
    shade = np.where(rib < 2 * S, 44.0, np.where(rib < 4 * S, 26.0, 15.0))
    n3 = fbm(W, 8 * S, 2, 957)
    shade = shade + (n3 - 0.5) * 7.0
    arr[..., 0] = shade * 0.97
    arr[..., 1] = shade * 0.99
    arr[..., 2] = shade * 1.03
    save_rgb("floor_rubber.png", arr, 10)


# ---------------------------------------------------------------- эффекты
def gen_fx():
    # ореол лампы (RGBA) 256x256
    W = 64 * S
    y, x = np.mgrid[0:W, 0:W]
    r = np.hypot(x - (W - 1) / 2, y - (W - 1) / 2) / (W / 2)
    a = np.clip(1.0 - r, 0, 1) ** 2.4
    core = np.clip(1.0 - r * 2.4, 0, 1) ** 2
    alpha = np.clip(a * 0.75 + core * 0.3, 0, 1)
    rgbv = np.ones((W, W, 3)) * 255
    arr = np.dstack([rgbv, alpha * 255]).astype(np.uint8)
    Image.fromarray(arr, "RGBA").save(OUT / "halo.png")
    print("saved halo.png", (W, W))

    # снежинка (мягкая точка) 32x32
    W = 8 * S
    y, x = np.mgrid[0:W, 0:W]
    r = np.hypot(x - (W - 1) / 2.0, y - (W - 1) / 2.0) / (W / 2.0)
    a = np.clip(1.0 - r, 0, 1) ** 1.4
    arr = np.dstack([np.full((W, W, 3), 255), a * 255]).astype(np.uint8)
    Image.fromarray(arr, "RGBA").save(OUT / "snowflake.png")
    print("saved snowflake.png", (W, W))

    # белая текстура-заглушка
    Image.new("RGB", (16, 16), (255, 255, 255)).save(OUT / "flat_white.png")
    print("saved flat_white.png")


def main():
    gen_snow()
    gen_ballast()
    gen_surfaces()
    gen_windows_and_signs()
    gen_garages()
    add_uaz_textures()
    gen_fx()
    print("ALL TEXTURES DONE")


if __name__ == "__main__":
    main()
