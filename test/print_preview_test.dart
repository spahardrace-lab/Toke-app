// Снимки для просмотра: собираем настоящие печатные документы приложения и
// складываем их в папку `preview/` в корне проекта, чтобы посмотреть глазами
// до сборки.
//
// Путь именно относительный: раньше здесь стоял абсолютный /home/user/preview,
// и на любой другой машине (в том числе на сборщике GitHub Actions) тест падал
// на createSync — права на запись в /home/user есть только в одной песочнице.
// Переопределить папку можно переменной окружения TOKE_PREVIEW_DIR.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toke_app/data/night_stops.dart';
import 'package:toke_app/models/models.dart';
import 'package:toke_app/screens/results_print_screen.dart';
import 'package:toke_app/state/app_state.dart';

void main() {
  testWidgets('Печатные документы: итоги, сводная ведомость, ночные стоянки',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(onlineOverride: false);
    await tester.pump(const Duration(milliseconds: 300));

    // Данные «как на гонке»: у команд есть приход/уход по пройденным КП.
    final cps = state.checkpoints;
    const progress = {
      'severyane': 26,
      'veterok': 23,
      'ginger': 21,
      'polar': 18,
      'loko': 15,
      'gusi': 11,
    };
    var seedHour = 8;
    for (final team in state.teams) {
      final count = progress[team.id] ?? 10;
      team.visits.clear();
      for (var i = 0; i < count && i < cps.length; i++) {
        final hour = (seedHour + i).toString().padLeft(2, '0');
        final minute = ((i * 7) % 60).toString().padLeft(2, '0');
        final outMinute = ((i * 7 + 12) % 60).toString().padLeft(2, '0');
        team.visits.add(Visit(
          cpId: cps[i].id,
          arrival: '$hour:$minute',
          departure: i == cps.length - 1 ? null : '$hour:$outMinute',
        ));
      }
      seedHour += 1;
    }

    // Ночёвки: у части команд по две ночи.
    const nightSpots = <List<int>>[
      [10, 15],
      [12, 18],
      [13, 20],
      [10],
      [15],
      [12],
    ];
    for (var t = 0; t < state.teams.length; t++) {
      final team = state.teams[t];
      team.nights.clear();
      final spots = nightSpots[t % nightSpots.length];
      for (var n = 0; n < spots.length; n++) {
        final cp = cps.firstWhere((c) => c.id == spots[n]);
        team.nights.add(NightStop(
          position: LatLng(cp.lat + 0.004 * n, cp.lng - 0.003 * n),
          arrival: n == 0 ? '21:40' : '22:15',
          departure: n == 0 ? '06:10' : '05:50',
          label: 'Ночёвка ${n + 1}',
        ));
      }
    }

    final outDir = Directory(
        Platform.environment['TOKE_PREVIEW_DIR'] ?? 'preview');
    outDir.createSync(recursive: true);

    // runAsync — потому что внутри настоящая работа с ассетами и растеризация
    // карты, а не только перерисовка кадров.
    final itogi = await tester.runAsync(() => PrintPreview.race(state));
    expect(itogi, isNotNull);
    File('${outDir.path}/itogi.pdf').writeAsBytesSync(itogi!);

    final matrix =
        await tester.runAsync(() => PrintPreview.race(state, detailed: true));
    expect(matrix, isNotNull);
    File('${outDir.path}/svodnaya-vhod-vyhod.pdf').writeAsBytesSync(matrix!);

    // Отдельно — сама карта, чтобы видеть, что она нарисовалась.
    final map = await tester.runAsync(() => renderNightMap(
          state.teams
              .expand((t) => t.nights)
              .toList()
              .asMap()
              .entries
              .map((e) => (
                    lat: e.value.position.latitude,
                    lng: e.value.position.longitude,
                    number: e.key + 1,
                  ))
              .toList(),
          width: 1520,
          height: 848,
        ));
    print('КАРТА: ${map?.length} байт');
    if (map != null) {
      File('${outDir.path}/karta.png').writeAsBytesSync(map);
    }

    final nights = await tester.runAsync(() => PrintPreview.nights(state));
    expect(nights, isNotNull);
    File('${outDir.path}/nochnye-stoyanki.pdf').writeAsBytesSync(nights!);

    expect(itogi!.length, greaterThan(2000));
    expect(matrix!.length, greaterThan(2000));
    expect(nights!.length, greaterThan(2000));

    state.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 8));
  }, timeout: const Timeout(Duration(minutes: 4)));
}
