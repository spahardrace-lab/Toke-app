// Автообновление: приложение должно принимать только ту сборку, которая
// совпала по контрольной сумме, и не предлагать старую версию как новую.
//
// ВАЖНО про схему обновлений:
// список сборок берётся с манифеста (AppConfig.manifestUrl) — файл на Диске,
// который правится без пересборки приложения. Встроенный knownBuilds пуст
// намеренно: номер и SHA-256 финального APK узнаются только после сборки,
// то есть уже после того, как код вкомпилирован. Поэтому тесты проверяют
// разбор манифеста и выбор версии, а не содержимое встроенного списка.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:toke_app/config.dart';
import 'package:toke_app/state/update_service.dart';
import 'package:toke_app/widgets/update_banner.dart';

/// Ровно та запись, что лежит в update_manifest.json для 1.10.8+46.
Map<String, String> build46() => {
      'version': '1.10.8+46',
      'code': '46',
      'name': 'TOKE-1.10.8-46-release.apk',
      'bytes': '51908167',
      'sha256':
          '16def59863f9086a749cc9313c7f595d190168879dc6486fb0206e3e3f550a88',
      'url': AppConfig.downloadUrl('1Boxwm4TNY68b8NqMJfVD1hJjU8AmU9O8'),
    };

void main() {
  test('Новая сборка определяется по номеру, а не по строке', () {
    final builds = [build46()];
    // Установлена та же или более новая — обновление не предлагается.
    expect(UpdateService.pickNewer(builds, 46), isNull);
    expect(UpdateService.pickNewer(builds, 99), isNull);
    // А более старая — предлагается именно последняя известная сборка.
    expect(UpdateService.pickNewer(builds, 45)?['code'], '46');
    expect(UpdateService.pickNewer(const [], 45), isNull);
  });

  test('Из списка берётся самая новая сборка', () {
    final old = {...build46(), 'version': '1.10.7+45', 'code': '45'};
    final newest = {...build46(), 'version': '1.10.9+47', 'code': '47'};
    final picked = UpdateService.pickNewer([old, newest, build46()], 46);
    expect(picked?['code'], '47');
  });

  test('Манифест читается в обеих формах, страница-ошибка отбраковывается', () {
    final list = UpdateService.parseManifest(
        jsonEncode({'builds': [build46()]}));
    expect(list, isNotNull);
    expect(list!.single['code'], '46');
    expect(list.single['bytes'], '51908167');

    final plain = UpdateService.parseManifest(jsonEncode([build46()]));
    expect(plain?.single['version'], '1.10.8+46');

    // Диск умеет отдавать HTML вместо JSON — такую «сборку» брать нельзя.
    expect(UpdateService.parseManifest('<html>login</html>'), isNull);
    expect(UpdateService.parseManifest('{"files":[]}'), isNull);
  });

  test('Запись сборки заполнена полностью и ссылка ведёт на файл', () {
    final build = build46();
    expect(build['name'], endsWith('.apk'));
    expect(int.tryParse(build['bytes']!), isNotNull);
    expect(build['sha256']!.length, 64, reason: 'SHA-256 должен быть полным');
    // Без confirm=t Диск отдаёт страницу «проверка на вирусы», а не APK.
    expect(build['url'], contains('id=1Boxwm4TNY68b8NqMJfVD1hJjU8AmU9O8'));
    expect(build['url'], contains('confirm=t'));
    expect(build['url'], startsWith('https://'));
  });

  test('Ссылка на файл по id строится одинаково для любой сборки', () {
    final url = AppConfig.downloadUrl('abc123');
    expect(url, contains('id=abc123'));
    expect(url, contains('export=download'));
    expect(url, startsWith('https://'));
  });

  test('Встроенный список не мешает обновлению и не содержит мусора', () {
    // Источник правды — манифест. Встроенный список нужен только как «мост»
    // для очень старых сборок: там запись без sha256/url, и скачивать по ней
    // нельзя (см. AppConfig.needsManualInstall). Поэтому проверяем не
    // «64 символа суммы», а то, что такая запись не выглядит проверяемой.
    expect(AppConfig.newerBuildThan(AppConfig.appVersion), isNull,
        reason: 'текущей сборке не должно предлагаться обновление на себя');
    for (final build in AppConfig.knownBuilds) {
      expect(int.tryParse(build['code'] ?? ''), isNotNull);
      if ((build['sha256'] ?? '').isEmpty) {
        expect(AppConfig.needsManualInstall(build), isTrue,
            reason: 'запись без суммы обязана требовать ручной установки');
      } else {
        expect(build['sha256']!.length, 64);
      }
    }
  });

  test('Манифест доступен без входа в аккаунт', () {
    // Ссылка на манифест должна быть прямой (confirm=t) — иначе Диск отдаст
    // страницу вместо JSON и проверка обновлений будет всегда падать.
    expect(AppConfig.manifestUrl, startsWith('https://'));
    expect(AppConfig.manifestUrl, contains('confirm=t'));
  });

  test('Статусы говорят человеку понятное', () {
    final service = UpdateService();
    expect(service.statusText, contains('не выполнялась'));
    service.resetForTest();
    service.state = UpdateState.downloading;
    service.progress = 42;
    expect(service.statusText, contains('42'));
    service.state = UpdateState.failed;
    service.lastError = 'не удалось скачать обновление: нет сети';
    expect(service.statusText, contains('нет сети'));
    service.dispose();
  });

  // ── Устойчивость обновления ─────────────────────────────────────────────
  // Жалоба: «не даёт обновления, у людей старые версии». Причины: один
  // источник манифеста и «последняя версия» вместо честного «проверить
  // не удалось».

  test('Есть несколько источников манифеста: один упал — читаем другой', () {
    expect(AppConfig.manifestMirrors, isNotEmpty);
    for (final url in AppConfig.manifestMirrors) {
      expect(url, startsWith('https://'));
      expect(url, contains('confirm=t'));
      expect(url, contains('1IouavGO70nGZS9h16sxpXkMKONVC0RzZ'),
          reason: 'все зеркала — один и тот же файл манифеста');
    }
  });

  test('Старая сборка видит новую даже без манифеста (мост в knownBuilds)', () {
    // Телефон на 1.10.9+47 и раньше: манифеста тогда не было вообще.
    // Встроенная запись должна подсказать, что есть версия новее.
    for (final installed in [47, 48, 50, 53]) {
      final found = AppConfig.newerBuildThan('1.10.9+$installed');
      expect(found, isNotNull,
          reason: 'сборка +$installed должна видеть, что вышла новая');
      expect(int.parse(found!['code']!), greaterThan(installed));
    }
    // И не навязывать обновление тому, кто уже на последней.
    expect(AppConfig.newerBuildThan(AppConfig.appVersion), isNull);
  });

  test('Сборку без контрольной суммы нельзя скачать — только вручную', () {
    // Запись-«мост» без sha256 существует, чтобы старая сборка узнала о новой
    // версии, но скачивать по ней APK нельзя: нечем проверить подмену.
    final bridge = AppConfig.newerBuildThan('1.10.9+47')!;
    expect(AppConfig.needsManualInstall(bridge), isTrue);

    final proper = {
      'version': '1.10.9+54',
      'code': '54',
      'bytes': '52322441',
      'sha256': 'a' * 64,
      'url': 'https://example.org/a.apk',
    };
    expect(AppConfig.needsManualInstall(proper), isFalse);
    // Половинчатая запись (размер есть, суммы нет) — тоже вручную.
    expect(
        AppConfig.needsManualInstall({...proper, 'sha256': ''}), isTrue);
  });

  test('«Нет ответа от сервера» не выдаётся за «последняя версия»', () {
    final service = UpdateService();
    service.state = UpdateState.upToDate;
    service.lastError = 'Манифест недоступен: 429';
    expect(service.statusText, contains('Проверить не удалось'));
    expect(service.statusText, isNot(contains('Установлена последняя версия')));
    // Префикс версии не должен быть зашит в тесте: при выпуске меняется
    // только хвост (+97), и тест обязан пережить смену версии.
    final prefix = AppConfig.appVersion.split('+').first;
    expect(service.statusText,
        contains('$prefix+${AppConfig.latestKnownCode}'));
    service.dispose();
  });

  // ── Манифест: несколько источников и честный статус ─────────────────────
  // Жалоба: «телефон говорит, что обновлений нет, хотя они есть». Причина —
  // один адрес манифеста: Диск отвечает 429 (или отдаёт не тот формат),
  // проверка молчит, и человек остаётся на старой сборке.

  test('Манифест читается с зеркала, если основной адрес ответил 429', () async {
    final client = MockClient((request) async {
      // Основной адрес — «слишком много запросов», как у Диска при частых
      // проверках с десятков телефонов.
      if (request.url.host == 'drive.usercontent.google.com') {
        return http.Response('Too Many Requests', 429);
      }
      return http.Response(
          jsonEncode({
            'builds': [
              {
                'version': '1.10.10+99',
                'code': '99',
                'name': 'TOKE-1.10.10-99-release.apk',
                'bytes': '44000000',
                'sha256': 'b' * 64,
                'url': AppConfig.downloadUrl('fileIdOf99'),
                'fileId': 'fileIdOf99',
              }
            ],
          }),
          200);
    });
    final service = UpdateService(client: client, minInterval: Duration.zero);

    final found = await service.checkForUpdate();

    expect(found, isTrue, reason: 'зеркало должно спасти проверку');
    expect(service.state, UpdateState.available);
    expect(service.availableBuild?['code'], '99');
    expect(service.availableBuild?['url'], contains('fileIdOf99'));
    expect(service.lastError, isNull,
        reason: 'ошибка основного адреса не должна оставаться в статусе');
    expect(service.statusText, contains('99'));
    service.dispose();
  });

  test('Ни один адрес не ответил — статус «проверить не удалось», а не «последняя версия»',
      () async {
    final client = MockClient((request) async => http.Response('nope', 503));
    final service = UpdateService(client: client, minInterval: Duration.zero);

    final found = await service.checkForUpdate();

    expect(found, isFalse);
    expect(service.lastError, contains('503'));
    expect(service.statusText, contains('Проверить не удалось'));
    expect(service.statusText, isNot(contains('Установлена последняя версия')));
    expect(service.statusText, contains('+${AppConfig.latestKnownCode}'));
    service.dispose();
  });

  test('После неудачной проверки удачная убирает старую ошибку из статуса',
      () async {
    // Сбой на трассе — обычное дело. Если ошибка останется висеть, то при
    // следующей удачной проверке человек увидит «проверить не удалось»
    // вместо «доступна версия 99».
    var fail = true;
    final client = MockClient((request) async {
      if (fail) return http.Response('nope', 503);
      return http.Response(
          jsonEncode({
            'builds': [
              {
                'version': '1.10.10+99',
                'code': '99',
                'bytes': '44000000',
                'sha256': 'c' * 64,
                'url': AppConfig.downloadUrl('another'),
              }
            ],
          }),
          200);
    });
    final service = UpdateService(client: client, minInterval: Duration.zero);

    await service.checkForUpdate();
    expect(service.lastError, isNotNull);

    fail = false;
    await service.checkForUpdate();

    expect(service.availableBuild?['code'], '99');
    expect(service.lastError, isNull);
    expect(service.statusText, isNot(contains('Проверить не удалось')));
    service.dispose();
  });

  testWidgets('В полосе обновления нет кнопки «Позже»', (tester) async {
    // Одно нажатие «Позже» раньше глушило напоминание про версию НАВСЕГДА:
    // телефон оставался на старой сборке и был уверен, что обновлений нет.
    final service = UpdateService()
      ..state = UpdateState.available
      ..availableBuild = {
        'version': '1.10.10+97',
        'code': '97',
        'bytes': '44440204',
        'sha256': 'a' * 64,
        'url': 'https://example.org/a.apk',
      };

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: UpdateBanner(updates: service)),
    ));
    await tester.pump();

    expect(find.text('Позже'), findsNothing,
        reason: 'отложить версию навсегда больше нельзя');
    expect(find.textContaining('Обновить'), findsWidgets,
        reason: 'предложение обновиться остаётся на виду');

    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });
}
