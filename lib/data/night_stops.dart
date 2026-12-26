// Ночные стоянки: сбор данных и отрисовка карты для печати.
//
// Зачем отдельный слой: штаб каждый вечер отдаёт в МЧС список «кто где стоит»,
// и бумага должна быть понятной без приложения — координаты, время и карта
// с пронумерованными точками. Всё считается на телефоне, без интернета:
// тайлы берутся из офлайн-набора внутри приложения.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import '../models/models.dart';

/// Одна строка печатной ведомости ночёвок.
class NightRow {
  const NightRow({
    required this.number,
    required this.team,
    required this.night,
    required this.arrival,
    required this.departure,
    required this.lat,
    required this.lng,
  });

  /// Сквозной номер — тот же, что на карте.
  final int number;
  final String team;

  /// «Ночёвка 1», «Ночёвка 2» — как на треке.
  final String night;
  final String arrival;
  final String departure;
  final double lat;
  final double lng;

  String get latDms => dms(lat, isLat: true);
  String get lngDms => dms(lng, isLat: false);
}

/// Координаты в градусах-минутах — так их диктуют по рации и так понятнее
/// спасателям, чем десятичные доли.
String dms(double value, {required bool isLat}) {
  final hemi = isLat
      ? (value >= 0 ? 'с.ш.' : 'ю.ш.')
      : (value >= 0 ? 'в.д.' : 'з.д.');
  final abs = value.abs();
  final deg = abs.floor();
  final minutes = ((abs - deg) * 60);
  return '$deg°${minutes.toStringAsFixed(1).padLeft(4, '0')}′ $hemi';
}

/// Все ночёвки всех команд, по времени прихода.
/// Снятые с дистанции команды тоже попадают — в МЧС нужны все, кто в поле.
List<NightRow> collectNightRows(List<Team> teams) {
  final raw = <({Team team, NightStop stop, int index})>[];
  for (final team in teams) {
    for (var i = 0; i < team.nights.length; i++) {
      raw.add((team: team, stop: team.nights[i], index: i));
    }
  }
  raw.sort((a, b) {
    final byTime = a.stop.arrival.compareTo(b.stop.arrival);
    if (byTime != 0) return byTime;
    return a.team.title.compareTo(b.team.title);
  });
  final rows = <NightRow>[];
  for (var i = 0; i < raw.length; i++) {
    final item = raw[i];
    rows.add(NightRow(
      number: i + 1,
      team: item.team.title,
      night: item.stop.label.isNotEmpty
          ? item.stop.label
          : 'Ночёвка ${item.index + 1}',
      arrival: item.stop.arrival,
      departure: item.stop.departure,
      lat: item.stop.position.latitude,
      lng: item.stop.position.longitude,
    ));
  }
  return rows;
}

/// Рамка карты: какой zoom выбрать и какие тайлы склеить.
class MapFrame {
  const MapFrame({
    required this.zoom,
    required this.x0,
    required this.x1,
    required this.y0,
    required this.y1,
    required this.originX,
    required this.originY,
    required this.width,
    required this.height,
  });

  final int zoom;
  final int x0, x1, y0, y1;

  /// Пиксельные координаты (в масштабе тайлов) левого верхнего угла картинки.
  final double originX, originY;
  final int width, height;

  bool containsTile(int z, int x, int y) =>
      z == zoom && x >= x0 && x <= x1 && y >= y0 && y <= y1;
}

const int kTileSize = 256;

double _lngToPx(double lng, int zoom) =>
    (lng + 180.0) / 360.0 * kTileSize * (1 << zoom);

/// Меркатор: перевод широты в пиксели тайлов.
double _latToPx(double lat, int zoom) {
  final clamped = lat.clamp(-85.0, 85.0);
  final sinLat = math.sin(clamped * math.pi / 180.0);
  final y = 0.5 - math.log((1 + sinLat) / (1 - sinLat)) / (4 * math.pi);
  return y * kTileSize * (1 << zoom);
}

/// Подбирает zoom так, чтобы все точки влезли в картинку [width]×[height].
/// Возвращает null, если точек нет.
MapFrame? computeFrame(
  List<({double lat, double lng})> points, {
  int width = 1240,
  int height = 620,
  int minZoom = 7,
  int maxZoom = 14,
  double padding = 60,
}) {
  if (points.isEmpty) return null;
  for (var z = maxZoom; z >= minZoom; z--) {
    final frame = frameAtZoom(points, z,
        width: width, height: height, padding: padding);
    if (frame == null) continue;
    if (_fits(points, z, frame, width, height, padding)) return frame;
  }
  return frameAtZoom(points, minZoom,
      width: width, height: height, padding: padding);
}

/// Рамка для конкретного масштаба — без подбора.
MapFrame? frameAtZoom(
  List<({double lat, double lng})> points,
  int zoom, {
  int width = 1240,
  int height = 620,
  double padding = 60,
}) {
  if (points.isEmpty) return null;
  var minLat = points.first.lat, maxLat = points.first.lat;
  var minLng = points.first.lng, maxLng = points.first.lng;
  for (final p in points) {
    if (p.lat < minLat) minLat = p.lat;
    if (p.lat > maxLat) maxLat = p.lat;
    if (p.lng < minLng) minLng = p.lng;
    if (p.lng > maxLng) maxLng = p.lng;
  }

  final px1 = _lngToPx(minLng, zoom), px2 = _lngToPx(maxLng, zoom);
  final py1 = _latToPx(maxLat, zoom), py2 = _latToPx(minLat, zoom);
  final centerX = (px1 + px2) / 2, centerY = (py1 + py2) / 2;
  final originX = centerX - width / 2, originY = centerY - height / 2;

  final x0 = (originX / kTileSize).floor();
  final y0 = (originY / kTileSize).floor();
  final x1 = ((originX + width) / kTileSize).ceil();
  final y1 = ((originY + height) / kTileSize).ceil();

  return MapFrame(
    zoom: zoom,
    x0: x0,
    x1: x1,
    y0: y0,
    y1: y1,
    originX: originX,
    originY: originY,
    width: width,
    height: height,
  );
}

/// Все ли точки влезают в картинку на этом масштабе.
bool _fits(
  List<({double lat, double lng})> points,
  int zoom,
  MapFrame frame,
  int width,
  int height,
  double padding,
) {
  for (final p in points) {
    final px = projectInFrame(frame, p.lat, p.lng);
    if (px.x < padding / 2 ||
        px.x > width - padding / 2 ||
        px.y < padding / 2 ||
        px.y > height - padding / 2) {
      return false;
    }
  }
  return true;
}

/// Тайлы, из которых складывается картинка.
List<({int x, int y})> tilesInFrame(MapFrame frame) => [
      for (var x = frame.x0; x <= frame.x1; x++)
        for (var y = frame.y0; y <= frame.y1; y++) (x: x, y: y),
    ];

/// Точка в пикселях картинки — чтобы поставить метку на карте.
({double x, double y}) projectInFrame(MapFrame frame, double lat, double lng) {
  return (
    x: _lngToPx(lng, frame.zoom) - frame.originX,
    y: _latToPx(lat, frame.zoom) - frame.originY,
  );
}

/// Путь тайла в офлайн-наборе приложения.
String tileAssetPath(int z, int x, int y) => 'assets/offline_map/$z/$x/$y.png';

/// Рисует карту с пронумерованными точками и возвращает PNG.
///
/// Тайлы, которых нет в наборе, просто пропускаются: лучше карта с дырками,
/// чем никакой карты. Точки и подписи рисуются всегда.
Future<Uint8List?> renderNightMap(
  List<({double lat, double lng, int number})> marks, {
  int width = 1240,
  int height = 620,
  AssetBundle? bundle,
  int minZoom = 7,
  int maxZoom = 14,
}) async {
  if (marks.isEmpty) return null;
  final points = marks.map((m) => (lat: m.lat, lng: m.lng)).toList();
  final assets = bundle ?? rootBundle;

  // Набор тайлов в приложении не полный: у разных масштабов разная «дырявость».
  // Поэтому пробуем масштабы от крупного к мелкому и берём самый крупный,
  // где карта закрыта хотя бы на [kCoverageOk]. Если таких нет — тот, у
  // которого покрытие лучше: лучше мелкая карта целиком, чем крупная с дырами.
  final loaded = <String, ui.Image>{};
  MapFrame? best;
  var bestCoverage = -1.0;
  for (var z = maxZoom; z >= minZoom; z--) {
    final frame =
        frameAtZoom(points, z, width: width, height: height);
    if (frame == null) continue;
    // Масштаб годится только если в кадр влезают ВСЕ точки: иначе получится
    // красивая карта пустого места, без единой стоянки.
    if (!_fits(points, z, frame, width, height, 60)) continue;
    final tiles = tilesInFrame(frame);
    var present = 0;
    for (final t in tiles) {
      final path = tileAssetPath(z, t.x, t.y);
      if (loaded.containsKey(path)) {
        present++;
        continue;
      }
      final data = await _tryLoad(assets, path);
      if (data == null) continue;
      final image = await _decode(data);
      if (image == null) continue;
      loaded[path] = image;
      present++;
    }
    final coverage = tiles.isEmpty ? 0.0 : present / tiles.length;
    if (coverage > bestCoverage) {
      bestCoverage = coverage;
      best = frame;
    }
    if (coverage >= kCoverageOk) break;
  }
  if (best == null) return null;

  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final rect = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  // Подложка в тон суше: если для части кадра нет офлайн-тайла, это
  // выглядит как «край листа», а не как сломанная карта.
  canvas.drawRect(rect, ui.Paint()..color = const ui.Color(0xFFF1EFE6));

  for (var tx = best.x0; tx <= best.x1; tx++) {
    for (var ty = best.y0; ty <= best.y1; ty++) {
      final image = loaded[tileAssetPath(best.zoom, tx, ty)];
      if (image == null) continue;
      final dx = tx * kTileSize - best.originX;
      final dy = ty * kTileSize - best.originY;
      canvas.drawImage(image, ui.Offset(dx, dy), ui.Paint());
    }
  }

  // Точки: белое кольцо + красный круг + номер.
  for (final mark in marks) {
    final p = projectInFrame(best, mark.lat, mark.lng);
    final center = ui.Offset(p.x, p.y);
    canvas.drawCircle(center, 14, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
    canvas.drawCircle(
        center, 11, ui.Paint()..color = const ui.Color(0xFFC62828));
    final painter = _numberPainter(mark.number, 12, const ui.Color(0xFFFFFFFF));
    // Ширина под текст задана заранее (kNumberBox), поэтому номер всегда
    // стоит ровно по центру кружка, независимо от цифры.
    canvas.drawParagraph(
      painter,
      center - ui.Offset(kNumberBox / 2, painter.height / 2),
    );
  }

  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes?.buffer.asUint8List();
}

/// Какую долю картинки должны закрывать тайлы, чтобы масштаб считался годным.
const double kCoverageOk = 0.97;

Future<ByteData?> _tryLoad(AssetBundle bundle, String path) async {
  try {
    return await bundle.load(path);
  } catch (_) {
    return null;
  }
}

Future<ui.Image?> _decode(ByteData data) async {
  try {
    final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    final frame = await codec.getNextFrame();
    return frame.image;
  } catch (_) {
    return null;
  }
}

/// Ширина рамки под номер на карте — для центровки по кружку.
const double kNumberBox = 30;

ui.Paragraph _numberPainter(int number, double size, ui.Color color) {
  final builder = ui.ParagraphBuilder(ui.ParagraphStyle(
      textAlign: ui.TextAlign.center, fontSize: size, fontWeight: ui.FontWeight.bold))
    ..pushStyle(ui.TextStyle(color: color, fontSize: size))
    ..addText('$number');
  return builder.build()
    ..layout(const ui.ParagraphConstraints(width: kNumberBox));
}
