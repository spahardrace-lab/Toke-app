// Отдаление карты не должно вешать приложение.
//
// Причина зависания (найдена этим тестом): при отдалении flutter_map просит
// тайлы на «родном» зуме 7 и без ограничения запрашивает ВЕСЬ МИР.
// На зуме 2 это было 6695 тайлов за кадр, на зуме 0 — около 100 000.
// Лечится tileBounds + minZoom; тест не даёт этому вернуться.
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/screens/map_screen.dart';
import 'package:toke_app/state/app_state.dart';

void main() {
  testWidgets('При отдалении число тайлов не растёт (нет зависания)',
      (tester) async {
    SharedPreferences.setMockInitialValues({'toke_role_v1': 'staff'});
    final state = AppState(onlineOverride: false);
    final controller = MapController();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: MapScreen(state: state, controller: controller)),
    ));
    await tester.pump(const Duration(milliseconds: 500));

    int tiles() => find
        .byWidgetPredicate((w) => w.runtimeType.toString() == 'Tile')
        .evaluate()
        .length;

    const center = LatLng(62.35, 35.10);
    final counts = <double, int>{};
    final frames = <double, int>{};
    for (final z in [10.0, 8.0, 7.0, 6.0, 5.0, 3.0, 1.0]) {
      final sw = Stopwatch()..start();
      controller.move(center, z);
      await tester.pump(const Duration(milliseconds: 30));
      sw.stop();
      counts[z] = tiles();
      frames[z] = sw.elapsedMilliseconds;
    }
    // ignore: avoid_print
    print('тайлов по зумам: $counts');
    // ignore: avoid_print
    print('кадр, мс: $frames');

    for (final entry in counts.entries) {
      expect(entry.value, lessThan(400),
          reason: 'на зуме ${entry.key} запрошено ${entry.value} тайлов — '
              'это вешает телефон');
    }
    expect(tester.takeException(), isNull);

    // Гасим таймеры AppState (отложенное авто-возобновление трекера).
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    state.dispose();
  });

  testWidgets('Рельеф не удваивает нагрузку при отдалении', (tester) async {
    SharedPreferences.setMockInitialValues({'toke_role_v1': 'staff'});
    final state = AppState(onlineOverride: false);
    state.setMapLayer(MapLayerType.offlineRelief);
    final controller = MapController();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: MapScreen(state: state, controller: controller)),
    ));
    await tester.pump(const Duration(milliseconds: 600));

    int tiles() => find
        .byWidgetPredicate((w) => w.runtimeType.toString() == 'Tile')
        .evaluate()
        .length;

    controller.move(const LatLng(62.35, 35.10), 3.0);
    await tester.pump(const Duration(milliseconds: 50));
    // Два слоя (дороги + рельеф), но каждый ограничен своим прямоугольником.
    expect(tiles(), lessThan(800));
    expect(tester.takeException(), isNull);

    // Гасим таймеры AppState (отложенное авто-возобновление трекера).
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    state.dispose();
  });
}
