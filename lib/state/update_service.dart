import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../config.dart';

/// Статус автообновления — экран настроек показывает его как есть.
enum UpdateState {
  /// Проверка ещё не запускалась.
  idle,

  /// Идёт запрос к серверу.
  checking,

  /// Установлена последняя версия.
  upToDate,

  /// Есть новая сборка, но пользователь ещё не начал скачивание.
  available,

  /// Идёт скачивание APK.
  downloading,

  /// Файл скачан и проверен, установщик Android открыт.
  readyToInstall,

  /// Что-то не получилось — текст в [UpdateService.lastError].
  failed,
}

/// Автообновление APK.
///
/// Как работает:
/// 1. Раз в [AppConfig.updateCheckSeconds] смотрит, есть ли в
///    [AppConfig.knownBuilds] сборка новее установленной.
/// 2. Скачивает APK во временную папку приложения.
/// 3. Сверяет размер и SHA-256 с ожидаемыми. Не совпало — файл удаляется,
///    установка не предлагается (защита от подмены).
/// 4. Передаёт файл системному установщику Android через MethodChannel
///    `ru.transonego.toke/installer`. Установку подтверждает пользователь —
///    Android не разрешает приложению ставить APK молча.
class UpdateService extends ChangeNotifier {
  UpdateService({http.Client? client, Duration? minInterval})
      : _client = client ?? http.Client(),
        _minInterval = minInterval ?? _defaultMinInterval;

  final http.Client _client;

  static const MethodChannel _channel =
      MethodChannel('ru.transonego.toke/installer');

  UpdateState state = UpdateState.idle;

  /// Найденная новая сборка (version, name, sha256, fileId, bytes).
  Map<String, String>? availableBuild;

  /// Сколько процентов скачано (0..100), null — неизвестно.
  int? progress;

  String? lastError;

  /// Проверку нельзя запускать чаще, чем раз в [_minInterval].
  ///
  /// В тестах пауза снимается (`minInterval: Duration.zero`), иначе вторая
  /// проверка подряд просто не выполнится и проверить «после сбоя пришёл
  /// успех» было бы нельзя.
  DateTime? _lastCheck;
  final Duration _minInterval;
  static const Duration _defaultMinInterval = Duration(minutes: 2);

  Timer? _timer;
  bool _checking = false;

  /// Последний удачно прочитанный манифест лежит в файле: если на трассе
  /// пропала сеть, приложение всё равно знает про новую сборку и предложит
  /// её, когда связь вернётся.
  static const String _manifestCacheName = 'toke_update_manifest.json';

  @override
  void dispose() {
    _timer?.cancel();
    _client.close();
    super.dispose();
  }

  /// Запуск фоновой проверки: сразу после старта и далее по таймеру.
  void startPeriodicChecks() {
    if (!AppConfig.autoUpdateEnabled || kIsWeb) return;
    if (!Platform.isAndroid) return;
    _timer?.cancel();
    _timer = Timer.periodic(
      const Duration(seconds: AppConfig.updateCheckSeconds),
      (_) => checkForUpdate(silent: true),
    );
    // Первую проверку — не в момент старта, а через 20 секунд,
    // чтобы не мешать запуску и загрузке карты.
    Timer(const Duration(seconds: 20), () => checkForUpdate(silent: true));
  }

  /// Открыть папку со сборками в браузере — универсальный путь обновления,
  /// работает даже если автообновление не смогло скачать APK само.
  Future<bool> openUpdateFolder() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openUpdateFolder');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// Проверка наличия новой сборки.
  ///
  /// Источник — манифест по сети ([AppConfig.manifestUrl]): маленький JSON,
  /// который обновляется без пересборки приложения. Если манифест недоступен,
  /// берётся встроенный список [AppConfig.knownBuilds].
  ///
  /// [silent] — без сети не шуметь и не перебивать экран ошибкой.
  Future<bool> checkForUpdate({bool silent = false}) async {
    if (!AppConfig.autoUpdateEnabled) return false;
    if (_checking) return false;
    if (_lastCheck != null &&
        DateTime.now().difference(_lastCheck!) < _minInterval) {
      return false;
    }
    _checking = true;
    _lastCheck = DateTime.now();
    if (!silent) {
      state = UpdateState.checking;
      lastError = null;
      notifyListeners();
    }
    try {
      final build = await _findNewerBuild();
      if (build == null) {
        state = UpdateState.upToDate;
        availableBuild = null;
        notifyListeners();
        return false;
      }
      availableBuild = build;
      state = UpdateState.available;
      notifyListeners();
      return true;
    } catch (error) {
      lastError = 'Не удалось проверить обновление: $error';
      if (!silent) state = UpdateState.failed;
      notifyListeners();
      return false;
    } finally {
      _checking = false;
    }
  }

  /// Ищет сборку новее установленной: сначала в манифесте, потом встроенный
  /// список (на случай, если сети нет, а список уже обновлён).
  ///
  /// Манифест опрашивается по всем адресам из [AppConfig.manifestUrls]:
  /// основной, затем зеркала. Раньше брался только первый — один ответ 429
  /// от Диска, и проверка «молчала», хотя тот же файл открывался по другой
  /// ссылке. Последняя причина отказа сохраняется в [lastError], чтобы экран
  /// настроек показывал «проверить не удалось», а не «последняя версия».
  Future<Map<String, String>?> _findNewerBuild() async {
    final installed = int.tryParse(AppConfig.appVersion.split('+').last) ?? 0;

    List<Map<String, String>>? builds;
    String? failure;
    for (final url in AppConfig.manifestUrls) {
      try {
        final response = await _client
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) {
          failure = 'Манифест недоступен: ${response.statusCode}';
          continue;
        }
        final text = utf8.decode(response.bodyBytes);
        final parsed = parseManifest(text);
        if (parsed == null) {
          failure = 'Манифест обновлений прочитан, но формат не тот';
          continue;
        }
        builds = parsed;
        await _cacheManifest(text);
        break;
      } catch (error) {
        failure = 'Манифест недоступен: $error';
      }
    }

    // Сети нет — берём последний прочитанный манифест с диска.
    if (builds == null) {
      final cached = await _readCachedManifest();
      if (cached != null) builds = parseManifest(cached);
    }
    if (builds == null) {
      if (failure != null) lastError = failure;
      return AppConfig.newerBuildThan(AppConfig.appVersion);
    }
    // Манифест прочитан: он главнее встроенного списка, а старая ошибка
    // проверки больше не актуальна — иначе «Доступна версия 1.10.10+99»
    // выглядело бы как «Проверить не удалось».
    lastError = null;
    return pickNewer(builds, installed);
  }

  /// Самая новая сборка из списка, если она новее [installed].
  /// Сравнение идёт по числовому `code`, а не по строке версии.
  static Map<String, String>? pickNewer(
      List<Map<String, String>> builds, int installed) {
    Map<String, String>? best;
    var bestCode = installed;
    for (final build in builds) {
      final code = int.tryParse(build['code'] ?? '') ?? 0;
      if (code > bestCode) {
        bestCode = code;
        best = build;
      }
    }
    return best;
  }

  /// Разбирает манифест: `{"builds":[{...}]}` или просто список записей.
  /// Возвращает null, если это не JSON нужной формы (например, HTML-страница).
  @visibleForTesting
  static List<Map<String, String>>? parseManifest(String text) {
    try {
      final decoded = jsonDecode(text);
      final raw = (decoded is Map && decoded['builds'] is List)
          ? decoded['builds'] as List
          : (decoded is List ? decoded : null);
      if (raw == null) return null;
      final result = <Map<String, String>>[];
      for (final item in raw) {
        if (item is! Map) continue;
        result.add(item.map(
            (key, value) => MapEntry(key.toString(), value.toString())));
      }
      return result;
    } catch (_) {
      return null;
    }
  }

  Future<File?> _manifestCacheFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}/$_manifestCacheName');
    } catch (_) {
      return null;
    }
  }

  Future<void> _cacheManifest(String text) async {
    final file = await _manifestCacheFile();
    if (file == null) return;
    try {
      await file.writeAsString(text);
    } catch (_) {}
  }

  Future<String?> _readCachedManifest() async {
    final file = await _manifestCacheFile();
    if (file == null) return null;
    try {
      if (await file.exists()) return await file.readAsString();
    } catch (_) {}
    return null;
  }

  /// Скачать и проверить новую сборку, затем передать установщику Android.
  Future<bool> downloadAndInstall() async {
    final build = availableBuild;
    if (build == null) {
      lastError = 'Нет данных о новой сборке. Начните проверку заново.';
      state = UpdateState.failed;
      notifyListeners();
      return false;
    }
    // Прямая ссылка из манифеста надёжнее: по ней отдаётся сам APK.
    final directUrl = build['url'] ?? '';
    final fileId = build['fileId'] ?? '';
    if (directUrl.isEmpty && fileId.isEmpty) {
      lastError = 'В данных сборки нет ни ссылки, ни идентификатора файла.';
      state = UpdateState.failed;
      notifyListeners();
      return false;
    }

    state = UpdateState.downloading;
    progress = null;
    lastError = null;
    notifyListeners();

    File? temp;
    try {
      final dir = await getTemporaryDirectory();
      final name = build['name'] ?? 'toke-update.apk';
      temp = File('${dir.path}/$name');
      if (await temp.exists()) await temp.delete();

      final url = Uri.parse(
          directUrl.isNotEmpty ? directUrl : AppConfig.downloadUrl(fileId));
      var response = await _client
          .send(http.Request('GET', url))
          .timeout(const Duration(seconds: 30));
      // Если прямая ссылка не сработала, пробуем зеркало на Диске.
      if (response.statusCode != 200 && fileId.isNotEmpty && directUrl.isNotEmpty) {
        response = await _client
            .send(http.Request('GET', Uri.parse(AppConfig.downloadUrl(fileId))))
            .timeout(const Duration(seconds: 30));
      }
      if (response.statusCode != 200) {
        throw 'сервер ответил ${response.statusCode}. '
            'Проверьте, что ссылка на APK отдаёт файл, а не страницу входа';
      }
      // Страница вместо файла: Drive на приватный файл отдаёт HTML-логин.
      final contentType = response.headers['content-type'] ?? '';
      if (contentType.contains('text/html')) {
        throw 'вместо APK пришла веб-страница. Обычно это значит, что файл '
            'на Диске закрыт для всех или ссылка без confirm=t. Нужна прямая '
            'ссылка на файл';
      }
      final total = response.contentLength ?? 0;
      final sink = temp.openWrite();
      var received = 0;
      var lastPercent = -1;
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          final percent = (received * 100 / total).floor();
          if (percent != lastPercent) {
            lastPercent = percent;
            progress = percent;
            notifyListeners();
          }
        }
      }
      await sink.flush();
      await sink.close();

      final expectedBytes = int.tryParse(build['bytes'] ?? '');
      if (expectedBytes != null && received != expectedBytes) {
        throw 'Размер файла не совпал: получено $received, ожидалось $expectedBytes';
      }
      final digest = sha256.convert(await temp.readAsBytes()).toString();
      final expectedSha = (build['sha256'] ?? '').toLowerCase();
      if (expectedSha.isNotEmpty && digest != expectedSha) {
        throw 'Контрольная сумма не совпала: файл повреждён или подменён';
      }

      final ok = await _requestInstall(temp.path);
      state = ok ? UpdateState.readyToInstall : UpdateState.failed;
      if (!ok) {
        lastError = 'Android не открыл установщик. APK сохранён: ${temp.path}';
      }
      notifyListeners();
      return ok;
    } catch (error) {
      // Недокачанный или битый файл не оставляем: иначе его можно
      // случайно установить вручную.
      try {
        if (temp != null && await temp.exists()) await temp.delete();
      } catch (_) {}
      lastError = 'Не удалось скачать обновление: $error';
      state = UpdateState.failed;
      notifyListeners();
      return false;
    }
  }

  /// Передаёт APK системному установщику. Пользователь подтверждает установку
  /// сам — Android не даёт ставить пакет без согласия.
  Future<bool> _requestInstall(String path) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final result = await _channel.invokeMethod<bool>('installApk', {
        'path': path,
      });
      return result ?? false;
    } on PlatformException catch (error) {
      if (error.code == 'NEED_PERMISSION') {
        lastError = 'Разрешите приложению «Установка неизвестных приложений» '
            'и повторите.';
      }
      return false;
    } on MissingPluginException {
      lastError = 'Установщик недоступен в этой сборке.';
      return false;
    }
  }

  /// Человеческая подпись статуса для экрана настроек.
  String get statusText {
    // Ошибка проверки важнее «последней версии»: иначе недоступный
    // манифест выглядит как «обновлений нет» (жалоба пользователей).
    final err = lastError;
    if (err != null &&
        err.isNotEmpty &&
        state != UpdateState.failed &&
        state != UpdateState.downloading &&
        state != UpdateState.readyToInstall) {
      // Всегда показываем, какая версия известна: ошибка проверки —
      // не повод молчать об установленной сборке.
      final known = '${AppConfig.appVersion.split('+').first}'
          '+${AppConfig.latestKnownCode}';
      return 'Проверить не удалось — $err · последняя известная $known';
    }
    return switch (state) {
        UpdateState.idle => 'Проверка ещё не выполнялась',
        UpdateState.checking => 'Проверяю обновления…',
        UpdateState.upToDate => 'Установлена последняя версия',
        UpdateState.available => 'Доступна версия '
            '${availableBuild?['version'] ?? ''}',
        UpdateState.downloading => progress == null
            ? 'Скачиваю обновление…'
            : 'Скачиваю обновление… $progress %',
        UpdateState.readyToInstall => 'Файл готов, подтвердите установку',
        UpdateState.failed => lastError ?? 'Ошибка обновления',
      };
  }

  /// Для отладки и тестов: разбор ответа сервера не нужен, но полезно
  /// видеть, что ожидаемая сборка действительно новее.
  Map<String, String>? get pendingBuild => availableBuild;

  /// Кодировка для лога (не используется в интерфейсе).
  static String describe(Map<String, String> build) =>
      '${build['version']} (${build['name']}, ${build['bytes']} байт, '
      'sha256 ${build['sha256']?.substring(0, 12)}…)';

  /// Пустое состояние для тестов.
  @visibleForTesting
  void resetForTest() {
    state = UpdateState.idle;
    availableBuild = null;
    progress = null;
    lastError = null;
    _lastCheck = null;
  }

  /// Совместимость: некоторые места ожидают jsonEncode (см. отладку).
  static String asJson(Map<String, String> build) => jsonEncode(build);
}
