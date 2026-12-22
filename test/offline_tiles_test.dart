// Проверка офлайн-карт: внутри прямоугольников покрытия не должно быть
// ни одного отсутствующего файла — иначе на телефоне появляется серый квадрат.
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:toke_app/screens/map_screen.dart'
    show kMinOnlineZoom, kTileSources;
import 'package:image/image.dart' as img;
import 'package:toke_app/data/offline_tiles.dart';

void _checkLayer(String label, String folder, List<OfflineTileArea> areas) {
  test('$label: все тайлы покрытия существуют на диске', () {
    var checked = 0;
    final missing = <String>[];
    for (final area in areas) {
      for (var x = area.x0; x <= area.x1; x++) {
        for (var y = area.y0; y <= area.y1; y++) {
          final file = File('assets/$folder/${area.z}/$x/$y.png');
          checked++;
          if (!file.existsSync() || file.lengthSync() < 100) {
            missing.add(file.path);
          }
        }
      }
    }
    expect(checked, greaterThan(1000), reason: "проверено тайлов: $checked");
    expect(missing, isEmpty,
        reason: 'нет файлов (первые 10): ${missing.take(10).join(', ')}');
  });
}

void main() {
  _checkCheckpoints();
  _checkLayer('Офлайн · дороги', 'offline_map', kRoadAreas);
  _checkLayer('Офлайн · рельеф', 'offline_topography', kReliefAreas);

  test('Каждый зум 7..14 покрыт, зумы идут по порядку', () {
    expect(kRoadAreas.map((a) => a.z).toList(),
        List<int>.generate(8, (i) => 7 + i));
    expect(kReliefAreas.map((a) => a.z).toList(),
        List<int>.generate(7, (i) => 7 + i));
    for (final area in kRoadAreas) {
      expect(area.x0, lessThanOrEqualTo(area.x1));
      expect(area.y0, lessThanOrEqualTo(area.y1));
    }
  });

  test('Зажим координат не выходит за пределы покрытия', () {
    final area = kRoadAreas.last;
    expect(area.clampX(area.x0 - 500), area.x0);
    expect(area.clampY(area.y1 + 500), area.y1);
    expect(area.clampX(area.x0 + 1), area.x0 + 1);
    expect(areaFor(kRoadAreas, 14), isNotNull);
    expect(areaFor(kRoadAreas, 3), isNull);
  });

  test('Рельеф не содержит сплошных заливок (иначе «сектора» поверх карты)',
      () {
    // Симптом с телефона: поверх карты появлялись сплошные бежевые клинья.
    // Причина — крупные залитые области в исходных тайлах рельефа: при
    // полупрозрачном слое они превращаются в плотное пятно. В готовом пакете
    // рельеф — только ТОНКИЕ ЛИНИИ: ни один тайл не закрашен больше 60 %.
    final offenders = <String>[];
    var checked = 0;
    for (final area in kReliefAreas) {
      for (var x = area.x0; x <= area.x1; x++) {
        for (var y = area.y0; y <= area.y1; y++) {
          final f = File('assets/offline_topography/${area.z}/$x/$y.png');
          if (!f.existsSync()) continue;
          checked++;
          final decoded = img.decodePng(f.readAsBytesSync());
          if (decoded == null) continue;
          var visible = 0;
          for (final p in decoded) {
            if (p.a > 0) visible++;
          }
          final ratio = visible / (decoded.width * decoded.height);
          if (ratio > 0.6) offenders.add('${f.path} (${(ratio * 100).round()}%)');
        }
      }
    }
    expect(checked, greaterThan(500));
    expect(offenders, isEmpty,
        reason: 'заливки в рельефе: ${offenders.take(5).join(', ')}');
  });
}

// ─────────────────────────────────────────────────────────────────────────
// Тайлы на маршруте: раньше КП 1–3 и 23–24 стояли ЗА границей пакета, и на
// телефоне на их месте были обрезанные пятна («КП не двигаются и обрезаны»).
// Тест проверяет по координатам КП: под каждым КП и вокруг него файл есть на
// всех зумах 7…14.

void _checkCheckpoints() {
  test('Под каждым КП есть карта на всех зумах (7…14)', () {
    final text = File('lib/data/toke_data.dart').readAsStringSync();
    final points = RegExp(r'id:\s*(\d+)[\s\S]{0,200}?lat:\s*([0-9.]+),\s*lng:\s*([0-9.]+)')
        .allMatches(text)
        .map((m) => (int.parse(m.group(1)!), double.parse(m.group(2)!),
            double.parse(m.group(3)!)))
        .toList();
    expect(points.length, greaterThan(20));

    (int, int) tileOf(double lat, double lng, int z) {
      final n = 1 << z;
      final x = ((lng + 180) / 360 * n).floor();
      final r = lat * pi / 180;
      final y = ((1 - log(tan(r) + 1 / cos(r)) / pi) / 2 * n).floor();
      return (x, y);
    }

    final missing = <String>[];
    for (final (id, lat, lng) in points) {
      for (var z = 7; z <= 14; z++) {
        // сам КП и его соседи: маркер должен стоять на карте, а не на её краю
        final (x, y) = tileOf(lat, lng, z);
        for (var dx = -1; dx <= 1; dx++) {
          for (var dy = -1; dy <= 1; dy++) {
            final f = File('assets/offline_map/$z/${x + dx}/${y + dy}.png');
            if (!f.existsSync()) missing.add('КП$id z$z ${x + dx}/${y + dy}');
          }
        }
      }
    }
    expect(missing, isEmpty,
        reason: 'нет карты (первые 12): ${missing.take(12).join(', ')}');
  });

  test('Онлайн-карта масштабируется на весь мир, офлайн — только пакет', () {
    // Жалоба: «масштаб онлайн карты должен быть на весь мир». Онлайн-слои
    // (схема, топо, спутник) отдаются до масштаба страны, офлайн-пакет
    // ограничен своим прямоугольником — иначе десятки тысяч запросов.
    expect(kMinOnlineZoom, lessThan(kMinOfflineZoom));
    expect(kMinOnlineZoom, lessThanOrEqualTo(3));

    final online = kTileSources.values.where((t) => !t.bundled).toList();
    expect(online, isNotEmpty);
    for (final source in online) {
      expect(source.name.contains('онлайн'), isTrue,
          reason: 'онлайн-слой: ${source.name}');
    }
    // Офлайн-пакет по-прежнему не ниже своего родного зума: ниже тайлов нет.
    final offline = kTileSources.values.where((t) => t.bundled).toList();
    expect(offline, isNotEmpty);
    for (final source in offline) {
      expect(source.minNativeZoom, kMinOfflineZoom);
    }
  });
}
