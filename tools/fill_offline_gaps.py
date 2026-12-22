#!/usr/bin/env python3
"""Дорисовывает офлайн-карту на участках, где её не было.

Зачем: на телефоне КП 1–3 «не двигались» и были обрезаны. Причина не в
маркерах и не в камере — под ними просто не было тайлов: готовый пакет
`assets/offline_map` покрывал маршрут от Ялгубы (61.575–63.095, 34.67–36.01),
а старт (Петрозаводск, 61.791/34.391), Ивановский (34.65), Ялгуба и
Медвежьегорск с КП «G» оставались за западной и южной границей. На их месте
тайл-провайдер «размазывал» крайний тайл — отсюда и обрезанные пятна.

Что делает скрипт:
1. Берёт прямоугольники, которых не хватает (по КП из `lib/data/toke_data.dart`
   с запасом), и рисует их из сырых данных OpenStreetMap (PBF) тем же
   рендерером, что и основной пакет — `tools/build_offline_map.py`.
2. Кладёт результат в `assets/offline_map` (z7…z13) рядом с существующими
   тайлами; тайлы, которые уже есть, не перерисовываются.
3. Пересчитывает `lib/data/offline_tiles.dart` (прямоугольники покрытия) по
   фактическому содержимому папки — без этого новые тайлы не попадут в
   проверяемое покрытие, а старые прямоугольники «врут».

Запуск:
  python tools/fill_offline_gaps.py region.osm.pbf
  python tools/fill_offline_gaps.py region.osm.pbf --zooms 7-13 --dry-run
"""
from __future__ import annotations

import argparse
import math
import re
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))

from build_offline_map import (  # noqa: E402
    Extract, FOREST, INK, LAND, ROAD_CASING, ROAD_LOCAL, ROAD_MAIN, WATER,
    draw_geom, project, project_geom,
)

ASSETS = ROOT / 'assets'
MAPS = ASSETS / 'offline_map'
ROUTE_FILE = ROOT / 'lib' / 'data' / 'toke_data.dart'
AREAS_FILE = ROOT / 'lib' / 'data' / 'offline_tiles.dart'

# Запас вокруг маршрута: ~3 км, чтобы КП не стоял на самом краю пакета.
MARGIN_DEG = 0.035


def checkpoints() -> list[tuple[float, float]]:
    text = ROUTE_FILE.read_text(encoding='utf-8')
    return [(float(a), float(b)) for a, b in re.findall(
        r'lat:\s*([0-9.]+),\s*lng:\s*([0-9.]+)', text)]


def wanted_tiles(zooms: range, margin: float) -> dict[int, set[tuple[int, int]]]:
    """Какие тайлы нужны: коридор между КП плюс запас вокруг каждого КП.

    Запас считаем В ТАЙЛАХ, а не в градусах: на грубом зуме один тайл — это
    десятки километров, и «+3 км» там превращается в ноль. Тайловый запас
    одинаково понятен на любом масштабе.
    """
    pts = checkpoints()
    pad_tiles = {7: 1, 8: 1, 9: 1, 10: 1, 11: 1, 12: 2, 13: 2, 14: 3}
    out: dict[int, set[tuple[int, int]]] = {}
    for z in zooms:
        need: set[tuple[int, int]] = set()
        pad = pad_tiles.get(z, 2)

        def add(lat: float, lon: float) -> None:
            x, y = project(lon, lat, z)
            cx, cy = int(x) // 256, int(y) // 256
            for dx in range(-pad, pad + 1):
                for dy in range(-pad, pad + 1):
                    need.add((cx + dx, cy + dy))

        for lat, lon in pts:
            add(lat, lon)
        # коридор между соседними КП: линия тоже должна быть покрыта
        for (lat1, lon1), (lat2, lon2) in zip(pts, pts[1:]):
            steps = int(max(abs(lat2 - lat1), abs(lon2 - lon1)) / 0.01) + 1
            for k in range(steps + 1):
                t = k / steps
                add(lat1 + (lat2 - lat1) * t, lon1 + (lon2 - lon1) * t)
        out[z] = need
        print(f'z{z}: нужно тайлов {len(need)}', flush=True)
    return out


def missing(need: dict[int, set[tuple[int, int]]]) -> dict[int, set[tuple[int, int]]]:
    out: dict[int, set[tuple[int, int]]] = {}
    for z, tiles in need.items():
        out[z] = {xy for xy in tiles
                  if not (MAPS / str(z) / str(xy[0]) / f'{xy[1]}.png').is_file()}
    return out


def render(pbf: Path, want: dict[int, set[tuple[int, int]]]) -> int:
    """Рисует только недостающие тайлы. Возвращает их количество."""
    all_tiles = set().union(*want.values()) if want else set()
    if not all_tiles:
        return 0
    # Область интереса — прямоугольник вокруг нужных тайлов (с запасом).
    # Важно: переводим пиксельные координаты в градусы на ТОМ ЖЕ зуме, на
    # котором они посчитаны (мировые пиксели разных зумов не сравнимы).
    pts = checkpoints()
    lats = [p[0] for p in pts]
    lons = [p[1] for p in pts]
    pad = 0.25
    bounds = (min(lons) - pad, min(lats) - pad,
              max(lons) + pad, max(lats) + pad)
    print('область отрисовки lon/lat', bounds, flush=True)

    h = Extract(bounds)
    h.apply_file(str(pbf), locations=True)
    print('объектов OSM', len(h.features), 'подписей', len(h.labels), flush=True)

    drawn = 0
    for z in sorted(want):
        tiles = want[z]
        if not tiles:
            continue
        buckets: dict[tuple[int, int], list] = {t: [] for t in tiles}
        for kind, g, style in h.features:
            pg = project_geom(g, z)
            bx0, by0, bx1, by1 = pg.bounds
            ax, bx = int(bx0 // 256), int(bx1 // 256)
            ay, by = int(by0 // 256), int(by1 // 256)
            for tx in range(ax, bx + 1):
                for ty in range(ay, by + 1):
                    if (tx, ty) in buckets:
                        buckets[(tx, ty)].append((kind, pg, style))
        labels: dict[tuple[int, int], list] = {t: [] for t in tiles}
        if z >= 9:
            for p, name, importance in h.labels:
                px, py = project(p.x, p.y, z)
                key = (int(px // 256), int(py // 256))
                if key in labels:
                    labels[key].append((px, py, name, importance))
        for tx, ty in sorted(tiles):
            feats = buckets[(tx, ty)]
            img = Image.new('RGB', (256, 256), LAND)
            from PIL import ImageDraw
            d = ImageDraw.Draw(img)
            ox, oy = tx * 256, ty * 256
            from shapely.geometry import box as sbox
            for kind, g, style in feats:
                if kind in ('water', 'forest'):
                    draw_geom(d, g.intersection(sbox(ox, oy, ox + 256, oy + 256)),
                              ox, oy, kind, style, z)
            for kind, g, style in feats:
                if kind in ('river', 'road'):
                    draw_geom(d, g.intersection(sbox(ox - 2, oy - 2, ox + 258, oy + 258)),
                              ox, oy, kind, style, z)
            if labels[(tx, ty)]:
                from PIL import ImageFont
                try:
                    font = ImageFont.truetype(
                        '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
                        max(9, min(12, 8 + z - 9)))
                except Exception:
                    font = ImageFont.load_default()
                for px, py, name, importance in sorted(
                        labels[(tx, ty)], key=lambda e: e[3]):
                    x, y = int(px - ox), int(py - oy)
                    if 0 <= x < 256 and 0 <= y < 256:
                        d.text((x + 3, y - 6), name, fill=INK, font=font,
                               stroke_width=2, stroke_fill=(250, 250, 244))
            out = MAPS / str(z) / str(tx) / f'{ty}.png'
            out.parent.mkdir(parents=True, exist_ok=True)
            img.save(out, optimize=True)
            drawn += 1
        print(f'z{z}: дорисовано тайлов {len(tiles)}', flush=True)
    return drawn


def edges(root: Path, z: int) -> tuple[int, int, int, int] | None:
    """Рамка покрытия зума по фактическим файлам (x0, x1, y0, y1)."""
    d = root / str(z)
    if not d.is_dir():
        return None
    xs: list[int] = []
    ys: list[int] = []
    for p in d.glob('*/*.png'):
        if p.stat().st_size < 100:
            continue
        xs.append(int(p.parent.name))
        ys.append(int(p.stem))
    if not xs:
        return None
    return min(xs), max(xs), min(ys), max(ys)


def holes(root: Path, z: int) -> list[tuple[int, int]]:
    """Тайлы внутри рамки, которых нет: на их месте было бы пятно."""
    box = edges(root, z)
    if box is None:
        return []
    x0, x1, y0, y1 = box
    have = {(int(p.parent.name), int(p.stem))
            for p in (root / str(z)).glob('*/*.png')
            if p.stat().st_size >= 100}
    return [(x, y) for x in range(x0, x1 + 1) for y in range(y0, y1 + 1)
            if (x, y) not in have]


def write_area_file() -> None:
    """Переписывает lib/data/offline_tiles.dart по реальному содержимому."""
    def block(name: str, root: Path, zooms: range) -> str:
        lines = [f'const List<OfflineTileArea> {name} = <OfflineTileArea>[']
        for z in zooms:
            box = edges(root, z)
            if box is None:
                continue
            x0, x1, y0, y1 = box
            lines.append(f'  OfflineTileArea({z}, {x0}, {x1}, {y0}, {y1}),')
        lines.append('];')
        return '\n'.join(lines)

    head = '''// СГЕНЕРИРОВАНО tools/fill_offline_gaps.py, не редактировать вручную.
// Прямоугольники покрытия офлайн-тайлов: внутри них файл гарантированно есть.
class OfflineTileArea {
  const OfflineTileArea(this.z, this.x0, this.x1, this.y0, this.y1);
  final int z, x0, x1, y0, y1;

  bool has(int zz, int x, int y) =>
      zz == z && x >= x0 && x <= x1 && y >= y0 && y <= y1;

  int clampX(int x) => x < x0 ? x0 : (x > x1 ? x1 : x);

  int clampY(int y) => y < y0 ? y0 : (y > y1 ? y1 : y);

  @override
  String toString() => 'z$z [$x0..$x1, $y0..$y1]';
}

'''
    body = []
    body.append(block('kRoadAreas', MAPS, range(7, 15)))
    body.append('')
    body.append(block('kReliefAreas', ASSETS / 'offline_topography', range(7, 14)))
    body.append('')
    body.append('const int kMinOfflineZoom = 7;')
    body.append('const int kMaxOfflineZoom = 14;')
    body.append('''
OfflineTileArea? areaFor(List<OfflineTileArea> areas, int z) {
  for (final area in areas) {
    if (area.z == z) return area;
  }
  return null;
}''')
    AREAS_FILE.write_text(head + '\n'.join(body) + '\n', encoding='utf-8')
    print('переписан', AREAS_FILE.relative_to(ROOT), flush=True)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument('pbf', type=Path)
    ap.add_argument('--zooms', default='7-14')
    ap.add_argument('--margin', type=float, default=MARGIN_DEG)
    ap.add_argument('--dry-run', action='store_true')
    args = ap.parse_args()
    a, _, b = args.zooms.partition('-')
    zmax = 14 if b == '' else int(b)
    zooms = range(int(a), min(zmax, 14) + 1)
    need = wanted_tiles(zooms, args.margin)
    gaps = missing(need)
    # Плюс дырки ВНУТРИ уже имеющейся рамки: именно они дают пятна на карте
    # (пакет рисовался коридором, и между линиями маршрута оставался фон).
    zmax = max(zooms)
    for z in range(min(zooms), zmax + 1):
        holes_z = holes(MAPS, z)
        if holes_z:
            gaps.setdefault(z, set()).update(holes_z)
    total = sum(len(v) for v in gaps.values())
    for z in sorted(gaps):
        print(f'z{z}: коридор {len(need[z])}, дырок в рамке {len(holes(MAPS, z))}, '
              f'к отрисовке {len(gaps[z])}', flush=True)
    print('всего к отрисовке', total, flush=True)
    if args.dry_run or total == 0:
        return
    render(args.pbf, gaps)
    left = {z: len(holes(MAPS, z)) for z in range(min(zooms), zmax + 1)}
    left = {z: n for z, n in left.items() if n}
    if left:
        print('ВНИМАНИЕ: остались дырки', left, flush=True)
    else:
        print('дырок в рамке не осталось', flush=True)
    write_area_file()


if __name__ == '__main__':
    main()
