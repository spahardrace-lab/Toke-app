// Печать: сводная ведомость (вход-выход по КП) и лист ночных стоянок.
//
// Проверяем то, что можно проверить без принтера: разбивку КП на листы,
// формат координат, сбор строк стоянок и подбор рамки карты.
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:toke_app/data/night_stops.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/screens/results_print_screen.dart';

Team _team(String id, String name, List<NightStop> nights) => Team(
      id: id,
      name: name,
      colorValue: 0xFF2E7D32,
      progress: 0,
      status: 'На дистанции',
      cat: 'mix',
      startNumber: 0,
      nights: nights,
    );

NightStop _night(double lat, double lng, String arrival, {String label = ''}) =>
    NightStop(
      position: LatLng(lat, lng),
      arrival: arrival,
      departure: '—',
      label: label,
    );

void main() {
  test('Координаты печатаются градусами и минутами', () {
    expect(dms(62.0806, isLat: true), startsWith('62°'));
    expect(dms(62.0806, isLat: true), contains('с.ш.'));
    expect(dms(35.2267, isLat: false), contains('в.д.'));
    // 0.5 градуса = 30 минут — округление до десятых не должно «съедать» минуты.
    expect(dms(62.5, isLat: true), contains('62°30.0'));
    expect(dms(-62.5, isLat: true), contains('ю.ш.'));
  });

  test('Строки стоянок собираются по времени прихода', () {
    final teams = [
      _team('a', 'Северяне', [_night(62.1, 35.1, '21:40')]),
      _team('b', 'Ветерок', [
        _night(62.5, 35.9, '20:15', label: 'Ночёвка 1'),
        _night(62.9, 34.2, '22:05', label: 'Ночёвка 2'),
      ]),
    ];
    final rows = collectNightRows(teams);

    expect(rows.length, 3);
    // Нумерация сквозная и совпадает с номерами на карте.
    expect(rows.map((r) => r.number).toList(), [1, 2, 3]);
    expect(rows.first.team, 'Ветерок');
    expect(rows.first.arrival, '20:15');
    expect(rows[1].team, 'Северяне');
    expect(rows[2].night, 'Ночёвка 2');
    // Пустой ярлык заменяется понятным «Ночёвка 1».
    expect(rows[1].night, 'Ночёвка 1');
  });

  test('Рамка карты накрывает все точки и не выходит за допустимый zoom', () {
    final points = [
      (lat: 62.08, lng: 35.22),
      (lat: 62.90, lng: 34.20),
      (lat: 61.70, lng: 30.98),
    ];
    final frame = computeFrame(points, width: 1240, height: 560)!;

    expect(frame.zoom, inInclusiveRange(7, 14));
    for (final p in points) {
      final px = projectInFrame(frame, p.lat, p.lng);
      expect(px.x, inInclusiveRange(0, frame.width.toDouble()),
          reason: 'точка должна попасть в картинку по X');
      expect(px.y, inInclusiveRange(0, frame.height.toDouble()),
          reason: 'точка должна попасть в картинку по Y');
    }
  });

  test('Одна точка — тоже карта, а не пусто', () {
    final frame = computeFrame([(lat: 62.0, lng: 35.0)])!;
    expect(frame.zoom, 14, reason: 'для одной точки берём самый крупный масштаб');
  });

  test('Сводная ведомость режет КП на листы по 12 штук', () {
    // 26 КП → 3 листа: 12 + 12 + 2.
    final chunks = <int>[];
    for (var i = 0; i < 26; i += kCpsPerSheet) {
      chunks.add((i + kCpsPerSheet).clamp(0, 26) - i);
    }
    expect(kCpsPerSheet, 12);
    expect(chunks, [12, 12, 2]);
  });

  test('Пустой список стоянок не ломает карту', () {
    expect(computeFrame(const []), isNull);
  });
}
