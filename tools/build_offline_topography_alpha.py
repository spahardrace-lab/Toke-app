#!/usr/bin/env python3
"""Топография: из «простыни» в тонкие горизонтали без заливок.

Две проблемы исходных тайлов assets/offline_topography:
1. Фон непрозрачный (бежевая земля) — слой, положенный поверх дорог, их
   закрывал.
2. В исходнике есть крупные ЗАЛИТЫЕ тёмные области (склоны в отмывке
   ArcticDEM). Если просто сделать фон прозрачным, такая заливка становится
   сплошным бежевым пятном — на экране это выглядит как «сектор/клин» поверх
   карты (цвет 193,183,160).

Поэтому: фон → прозрачный, заливки (области толще ~13 px) → вырезаются,
остаются только тонкие горизонтали. Слой читается как рельеф и ничего не
перекрывает.

Запуск:  python3 tools/build_offline_topography_alpha.py [--preview]
Идемпотентно: уже обработанные тайлы (прозрачный фон) пропускаются.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[1]
TOPO = ROOT / "assets" / "offline_topography"

LINE = (138, 116, 86)     # цвет горизонталей
LINE_ALPHA = 132          # плотность: видно рельеф, дороги не теряются
BG_THRESHOLD = 150        # светлее — фон
FILL_SIZE = 13            # объект толще этого — заливка, а не линия
FILL_GROW = 11            # насколько «отрастить» заливку перед вырезанием


def convert(p: Path) -> bool:
    im = Image.open(p)
    im.load()
    if im.mode == "RGBA":
        alpha = im.getchannel("A")
        if alpha.histogram()[0] > (256 * 256) * 0.5:
            return False  # уже обработан
    rgb = im.convert("RGB")
    lum = rgb.convert("L")

    dark = np.array(lum) < BG_THRESHOLD
    # «Ядро» — то, что выживает после сжатия: только толстые заливки.
    core = ndimage.minimum_filter(dark, size=FILL_SIZE)
    # Реконструкция: от ядра «прорастаем» внутрь тёмной области. Так вырезается
    # заливка ЦЕЛИКОМ (а не только её сердцевина), иначе вокруг остаётся рамка.
    fills = ndimage.binary_propagation(core, mask=dark)
    # Плюс небольшой запас, чтобы убрать 1-2 пиксельную кайму заливки.
    fills = ndimage.binary_dilation(fills, iterations=2)
    lines = dark & ~fills
    w, h = rgb.size
    out = Image.fromarray((lines * 255).astype("uint8"), mode="L")

    # Палитровый PNG: индекс 0 прозрачный, индекс 1 — горизонталь.
    # ADAPTIVE здесь нельзя: он теряет альфу, и тайл сохраняется пустым.
    pal = Image.new("P", rgb.size)
    flat = [0, 0, 0, LINE[0], LINE[1], LINE[2]] + [0] * 762
    pal.putpalette(flat)
    pal.putdata([1 if v else 0 for v in lines.ravel()])
    pal.save(p, "PNG", optimize=True, transparency=0)
    return True


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", action="store_true", help="собрать превью 4x4")
    args = ap.parse_args()

    changed = total = 0
    for z in range(7, 15):
        d = TOPO / str(z)
        if not d.is_dir():
            continue
        for p in sorted(d.glob("*/*.png")):
            total += 1
            if convert(p):
                changed += 1
    print(f"топография: тайлов {total}, переведено в горизонтали — {changed}")

    if args.preview:
        z = 13
        x0, y0 = 4894, 2267
        canvas = Image.new("RGB", (512, 512), (255, 255, 255))
        for dx in (0, 1):
            for dy in (0, 1):
                base_p = ROOT / "assets" / "offline_map" / str(z) / str(x0 + dx) / f"{y0 + dy}.png"
                top_p = TOPO / str(z) / str(x0 + dx) / f"{y0 + dy}.png"
                base = (
                    Image.open(base_p).convert("RGBA")
                    if base_p.exists()
                    else Image.new("RGBA", (256, 256), (242, 242, 227, 255))
                )
                if top_p.exists():
                    base.alpha_composite(Image.open(top_p).convert("RGBA"))
                canvas.paste(base.convert("RGB"), (dx * 256, dy * 256))
        out = ROOT.parent.parent / "map_relief_preview.png"
        canvas.save(out)
        print("превью:", out)


if __name__ == "__main__":
    sys.exit(main())
