// СГЕНЕРИРОВАНО tools/fill_offline_gaps.py, не редактировать вручную.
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

const List<OfflineTileArea> kRoadAreas = <OfflineTileArea>[
  OfflineTileArea(7, 75, 77, 34, 36),
  OfflineTileArea(8, 151, 154, 69, 72),
  OfflineTileArea(9, 303, 307, 139, 144),
  OfflineTileArea(10, 608, 614, 278, 288),
  OfflineTileArea(11, 1218, 1228, 557, 576),
  OfflineTileArea(12, 2437, 2457, 1115, 1152),
  OfflineTileArea(13, 4876, 4915, 2231, 2305),
  OfflineTileArea(14, 9754, 9831, 4462, 4611),
];

const List<OfflineTileArea> kReliefAreas = <OfflineTileArea>[
  OfflineTileArea(7, 76, 76, 34, 36),
  OfflineTileArea(8, 152, 153, 69, 72),
  OfflineTileArea(9, 304, 307, 139, 144),
  OfflineTileArea(10, 609, 614, 278, 288),
  OfflineTileArea(11, 1218, 1228, 557, 576),
  OfflineTileArea(12, 2443, 2454, 1115, 1152),
  OfflineTileArea(13, 4886, 4909, 2230, 2305),
];

const int kMinOfflineZoom = 7;
const int kMaxOfflineZoom = 14;

OfflineTileArea? areaFor(List<OfflineTileArea> areas, int z) {
  for (final area in areas) {
    if (area.z == z) return area;
  }
  return null;
}
