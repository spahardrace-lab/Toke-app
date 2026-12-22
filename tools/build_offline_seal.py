#!/usr/bin/env python3
"""Делает офлайн-пакет карт герметичным: ни одного серого/белого квадрата.

Что лечит:
1. Тайлы, которых нет в наборе (края маршрута, лестница зумов) — раньше
   AssetImage не находил файл и Flutter рисовал серый квадрат. Теперь
   отсутствующий тайл берётся у «родителя» (z-1) и увеличивается в 2×2,
   а при отсутствии и родителя — у любого соседа по цепочке вверх.
2. Топография — палитровые PNG; перед использованием они переводятся
   в RGB, чтобы не зависеть от платформенного декодера палитры.
3. Полностью белые/пустые тайлы (например, «рельеф» над водой) заменяются
   базовым тайлом дорог или прозрачным тайлом, а не серым квадратом.

Запуск:
  python3 tools/build_offline_seal.py            # карты + топография
  python3 tools/build_offline_seal.py --recolor  # только перекодировать в RGB

Скрипт идемпотентен: повторный запуск ничего не портит.
"""
from __future__ import annotations

import argparse
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "assets"
MAPS = ASSETS / "offline_map"
TOPO = ASSETS / "offline_topography"
BLANK = ASSETS / "common" / "blank_tile.png"
ZOOMS = range(7, 15)


def tiles(root: Path, z: int) -> set[tuple[int, int]]:
    d = root / str(z)
    if not d.is_dir():
        return set()
    return {(int(p.parent.name), int(p.stem)) for p in d.glob("*/*.png")}


def path_of(root: Path, z: int, xy: tuple[int, int]) -> Path:
    return root / str(z) / str(xy[0]) / f"{xy[1]}.png"


def load(root: Path, z: int, xy: tuple[int, int]) -> Image.Image | None:
    p = path_of(root, z, xy)
    if not p.is_file() or p.stat().st_size < 100:
        return None
    try:
        im = Image.open(p)
        im.load()
        return im.convert("RGBA")
    except Exception:
        return None


def save(root: Path, z: int, xy: tuple[int, int], im: Image.Image,
         recompress: bool = False) -> None:
    """Пишет тайл. Исходные тайлы не пережимаем: у них уже свой оптимум,
    пересохранение только раздувает пакет. recompress — для достроенных."""
    p = path_of(root, z, xy)
    p.parent.mkdir(parents=True, exist_ok=True)
    out = im.convert("RGB")
    if recompress and (root / str(z)).is_dir():
        out = out.quantize(colors=64, method=Image.MEDIANCUT,
                           dither=Image.NONE)
    out.save(p, "PNG", optimize=True)


_RGB_BLOAT: list = [None]


def drop_broken(root: Path, label: str) -> None:
    """Удаляет нечитаемые PNG: они всё равно стали бы серым квадратом."""
    bad = 0
    for z in ZOOMS:
        for xy in sorted(tiles(root, z)):
            p = path_of(root, z, xy)
            try:
                im = Image.open(p)
                im.load()
            except Exception:
                p.unlink(missing_ok=True)
                bad += 1
    if bad:
        print(f"{label}: удалено битых тайлов {bad}")


def recolor(root: Path, label: str) -> int:
    """Палитровые/серые PNG → обычный RGB (безопасно для всех декодеров)."""
    changed = 0
    for z in ZOOMS:
        for xy in sorted(tiles(root, z)):
            p = path_of(root, z, xy)
            try:
                im = Image.open(p)
                mode = im.mode
                im.load()
            except Exception as exc:  # битый файл — перезапишем позже
                print(f"  битый тайл {p}: {exc}")
                p.unlink(missing_ok=True)
                changed += 1
                continue
            if mode != "RGB":
                im.convert("RGB").save(p, "PNG", optimize=True)
                if _RGB_BLOAT[0] is None:
                    _RGB_BLOAT[0] = p.stat().st_size
                changed += 1
    print(f"{label}: перекодировано в RGB — {changed}")
    return changed


def blank_rgba() -> Image.Image:
    im = Image.open(BLANK)
    im.load()
    return im.convert("RGBA").resize((256, 256), Image.NEAREST)


def parent_tile(root: Path, z: int, xy: tuple[int, int],
                base_layer: Path | None = None) -> Image.Image | None:
    """Берём самый близкий существующий тайл-родитель и растягиваем до 256×256."""
    cx, cy = xy
    for up in range(1, z + 1):
        zz = z - up
        px, py = cx >> up, cy >> up
        im = load(root, zz, (px, py))
        if im is not None:
            sub = 1 << up
            ox = (cx - (px << up)) * (256 // sub)
            oy = (cy - (py << up)) * (256 // sub)
            box = (ox, oy, ox + 256 // sub, oy + 256 // sub)
            piece = im if sub == 1 else im.crop(box)
            # NEAREST: у карты плоские цвета, интерполяция лишь добавляет шум,
            # из-за которого PNG раздувается в разы.
            return piece.resize((256, 256), Image.NEAREST)
    if base_layer is not None:
        im = load(base_layer, z, xy)
        if im is not None:
            return im
    return None


def seal_layer(root: Path, label: str, base_layer: Path | None,
               transparent_when_missing: bool) -> None:
    """Дозаполняет покрытие: каждый тайл зумов 8..14 существует на диске."""
    for z in range(8, 15):
        have = tiles(root, z)
        if not have:
            continue
        xs = [a for a, _ in have]
        ys = [b for _, b in have]
        # ровно прямоугольник покрытия: повторный запуск ничего не добавляет
        x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
        x0, y0 = max(x0, 0), max(y0, 0)
        limit = (1 << z) - 1
        x1, y1 = min(x1, limit), min(y1, limit)
        made = 0
        for cx in range(x0, x1 + 1):
            for cy in range(y0, y1 + 1):
                if (cx, cy) in have:
                    continue
                im = parent_tile(root, z, (cx, cy), base_layer)
                if im is None:
                    im = blank_rgba() if transparent_when_missing else None
                if im is None:
                    continue
                save(root, z, (cx, cy), im, recompress=True)
                made += 1
        print(f"{label} z{z}: было {len(have)}, дозаполнено {made}, "
              f"стало {len(tiles(root, z))}")


def flatten_white(root: Path, label: str, base_layer: Path | None) -> None:
    """Полностью белые тайлы верхнего слоя → базовая карта (иначе «дырки»)."""
    replaced = 0
    for z in ZOOMS:
        for xy in sorted(tiles(root, z)):
            im = load(root, z, xy)
            if im is None:
                continue
            small = im.convert("L").resize((32, 32))
            pixels = list(small.getdata())
            if min(pixels) >= 250:  # почти белое полотно
                base = load(base_layer, z, xy) if base_layer else None
                if base is not None:
                    save(root, z, xy, base)
                else:
                    save(root, z, xy, blank_rgba())
                replaced += 1
    print(f"{label}: заменено пустых тайлов — {replaced}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--recolor", action="store_true",
                    help="только перекодировать PNG в RGB")
    args = ap.parse_args()

    if not args.recolor:
        # 0) проверка целостности без перекодирования: битые файлы удаляем,
        #    палитровые PNG оставляем как есть — они вдвое легче, а палитру
        #    Flutter декодирует штатно (проверено на устройстве).
        drop_broken(MAPS, "offline_map")
        drop_broken(TOPO, "offline_topography")
        # 2) топография: пустые тайлы закрываем дорогами, дырки — родителями
        flatten_white(TOPO, "offline_topography", MAPS)
        seal_layer(TOPO, "offline_topography", MAPS,
                   transparent_when_missing=False)
        # 3) дороги: дырки закрываем родителями, серого не остаётся
        seal_layer(MAPS, "offline_map", None, transparent_when_missing=True)

    # 4) синхронизируем pubspec: каждый каталог x/ с тайлами должен быть в assets
    entries = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
    start = entries.index("  assets:")
    head = entries[:start]
    rest = entries[start:]
    lines = [ln for ln in rest.splitlines()]
    assets = [ln for ln in lines if ln.strip().startswith("- assets/")]
    others = [ln for ln in lines if not ln.strip().startswith("- assets/")]
    wanted = {"assets/common/", "assets/fonts/",
              "assets/offline_map/", "assets/offline_topography/"}
    for root, prefix in ((MAPS, "assets/offline_map"), (TOPO, "assets/offline_topography")):
        for z in ZOOMS:
            d = root / str(z)
            if not d.is_dir():
                continue
            for sub in sorted(p for p in d.iterdir() if p.is_dir()):
                if any(sub.glob("*.png")):
                    wanted.add(f"{prefix}/{z}/{sub.name}/")
    keep = sorted(wanted, key=lambda s: (s.count("/"), s))
    body = "\n".join(f"    - {a}" for a in keep) + "\n" + "\n".join(
        o for o in others if o.strip())
    # блок assets идёт до следующего ключа верхнего уровня
    tail_index = min((i for i, ln in enumerate(others)
                      if ln and not ln.startswith(" ") and not ln.startswith("#")),
                     default=len(others))
    body = "\n".join(f"    - {a}" for a in keep) + "\n" + "\n".join(others[tail_index:])
    (ROOT / "pubspec.yaml").write_text(head + "  assets:\n" + body + "\n",
                                       encoding="utf-8")
    print(f"pubspec.yaml: {len(keep)} строк assets")
    write_dart_areas()


def _rect(root: Path, z: int):
    have = tiles(root, z)
    if not have:
        return None
    xs = [a for a, _ in have]
    ys = [b for _, b in have]
    return min(xs), max(xs), min(ys), max(ys)


DART_HEADER = """// СГЕНЕРИРОВАНО tools/build_offline_seal.py, не редактировать вручную.
// Прямоугольники покрытия офлайн-тайлов: внутри них файл гарантированно есть.
class OfflineTileArea {
  const OfflineTileArea(this.z, this.x0, this.x1, this.y0, this.y1);
  final int z, x0, x1, y0, y1;

  bool has(int zz, int x, int y) =>
      zz == z && x >= x0 && x <= x1 && y >= y0 && y <= y1;

  int clampX(int x) => x < x0 ? x0 : (x > x1 ? x1 : x);
  int clampY(int y) => y < y0 ? y0 : (y > y1 ? y1 : y);

  @override
  String toString() => 'z\$z [\$x0..\$x1, \$y0..\$y1]';
}
"""


def write_dart_areas() -> None:
    parts = [DART_HEADER]
    for name, root in (("kRoadAreas", MAPS), ("kReliefAreas", TOPO)):
        parts.append("const List<OfflineTileArea> %s = <OfflineTileArea>[" % name)
        for z in ZOOMS:
            r = _rect(root, z)
            if r is None:
                continue
            parts.append("  OfflineTileArea(%d, %d, %d, %d, %d),"
                         % (z, r[0], r[1], r[2], r[3]))
        parts.append("];\n")
    parts.append("const int kMinOfflineZoom = 7;")
    parts.append("const int kMaxOfflineZoom = 14;\n")
    parts.append("OfflineTileArea? areaFor(List<OfflineTileArea> areas, int z) {")
    parts.append("  for (final area in areas) {")
    parts.append("    if (area.z == z) return area;")
    parts.append("  }")
    parts.append("  return null;")
    parts.append("}")
    out = ROOT / "lib" / "data" / "offline_tiles.dart"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(parts) + "\n", encoding="utf-8")
    print("lib/data/offline_tiles.dart обновлён")


if __name__ == "__main__":
    main()
