/// Конфигурация боевого режима (Supabase + PIN-коды судей по КП).
/// Пока URL пустой — приложение работает в локальном демо-режиме.
class AppConfig {
  static const String supabaseUrl = 'https://lhxliaumdfrhvjgfmgpc.supabase.co';
  static const String supabaseAnonKey = 'sb_publishable_hPJSqzNw_TvCHBQYHzf1YA_9qom2mvi';

  /// Как часто приложение забирает новые точки и отметки из базы, секунд.
  /// 15 — быстро, но много трафика; 60 — экономично; 300 — минимум.
  static const int pollSeconds = 60;

  /// Базовый интервал GPS-записи при низкой скорости, секунды.
  /// На скорости выше 3 м/с — 25 сек, выше 6 м/с — 20 сек.
  static const int riderIntervalSeconds = 30;

  // ── энергосбережение (трек пишется всегда, но по-разному) ───────────────
  /// Стоим на месте (скорость ниже этого, м/с) — точки реже.
  static const double idleSpeedMps = 1.0;

  /// В режиме экономии: интервал точки, когда стоим. Чаще — незачем,
  /// реже нельзя: штаб должен видеть «на связи», а не «нет данных».
  static const int idlePointSeconds = 180;

  /// В режиме экономии: интервал точки в движении.
  static const int movingPointSeconds = 25;

  /// Опрос базы: в движении / на стоянке, секунды (режим экономии).
  static const int movingPollSeconds = 30;
  // 60 с: штаб и судья стоят на месте, а ждать отметку с чужого
  // телефона две минуты — выглядит как «синхронизация не работает».
  static const int idlePollSeconds = 60;

  /// Без экономии (максимальная точность на воде).
  static const int precisePointSeconds = 10;
  static const int precisePollSeconds = 20;

  /// Сколько точек отправлять одной пачкой. Один запрос вместо десяти —
  /// это главное, что экономит батарею: радиомодуль просыпается реже.
  static const int uploadBatchPoints = 20;
  /// Запись тем чаще, чем выше скорость: стоим — 60 с, медленно — 30 с,
  /// средне — 15 с, быстро — 8 с. На малой скорости экономим батарею,
  /// на скорости трек не «срезает» повороты и не теряет рывки.
  static const int riderStopIntervalSeconds = 60;
  static const int riderSlowIntervalSeconds = 30;
  static const int riderMediumIntervalSeconds = 15;
  static const int riderFastIntervalSeconds = 8;
  static const double riderStopSpeedMps = 0.6;   // ≈2 км/ч
  static const double riderSlowSpeedMps = 2.8;   // ≈10 км/ч
  /// Порог «быстро» для темпа записи (≈25 км/ч) — отдельно от legacy
  /// riderMediumSpeedMps, который остался для pointIntervalSeconds.
  static const double riderTierFastSpeedMps = 6.9;

  /// Legacy-пороги режима экономии (используются в pointIntervalSeconds).
  static const double riderMediumSpeedMps = 3.0;
  static const double riderFastSpeedMps = 6.0;

  /// Правдоподобный предел скорости, км/ч. Всё выше — ошибка GPS,
  /// в «максимальную скорость» такие значения не пишем.
  static const double maxPlausibleSpeedKmh = 120;

  /// Версия сборки — показывается в шапке приложения.
  /// Меняйте вместе с version в pubspec.yaml!
  /// Название гонки — печатается в шапке ведомостей и листа стоянок.
  /// Позже станет полем в «Настройке гонки» (вход организатора).
  static const String raceTitle = 'ТРАНС-ОНЕГО 2027';

  static const String appVersion = '1.10.11+99';

  /// Отпечаток сборки: меняется вместе с main.dart.
  /// Если в шапке «роли» нет — значит установлен старый main.dart.
  static const String buildStamp = 'ТРЕК БЕЗ ПРЯМЫХ • SOS ОТДЕЛЬНО';
  static const String buildTag = 'Связь • 26 КП • команды из базы';

  /// Мастер-PIN главного судьи (доступ ко всем КП)
  static const String masterJudgePin = '2025';

  /// Пароли на вход по ролям. Зритель входит без пароля.
  /// МЕНЯЙТЕ ПЕРЕД ГОНКОЙ — эти значения знают только организаторы.
  static const String staffPassword = '2025';
  static const String riderPassword = '2026';

  /// Контрольный порог для просьбы перепроверить отметку; не ограничивает
  /// статистику и не исключает переходы из расчёта скорости.
  static const int speedReviewThreshold = 55;

  /// PIN-коды для судей конкретных обслуживаемых КП (ТОКЕ-2026):
  /// PIN -> ID контрольного пункта
  static const Map<String, int> cpPins = {
    // Обслуживаемые КП (есть судья) — основной набор.
    '1001': 1,  // СТАРТ Петрозаводск
    '1003': 3,  // ЯЛГУБА
    '1010': 10, // КИЖИ
    '1012': 12, // ВОРОНИЙ ОСТРОВ
    '1013': 13, // ПЕСЧАНОЕ
    '1015': 15, // ПЯЛЬМА
    '1016': 16, // ЧЁЛМУЖИ ДЕЛЬТА
    '1018': 18, // ЧЁЛМУЖИ МЫС
    '1021': 21, // ПИГМАТКА
    '1023': 23, // МЕДВЕЖЬЕГОРСК
    '1026': 26, // ФИНИШ ПОВЕНЕЦ

    // Остальные КП дистанции — чтобы судья мог открыть любой пункт
    // (подмена судьи, проверка, необслуживаемый КП).
    '1002': 2,  // ИВАНОВСКИЙ МАЯК
    '1004': 4,  // МОНАК МАЯК
    '1005': 5,  // ГАРНИЦКИЙ МАЯК
    '1006': 6,  // ОБХОД ЛЭП
    '1007': 7,  // ПАРК КИЖИ
    '1008': 8,  // КИЖИ 1
    '1009': 9,  // КИЖИ 2
    '1011': 11, // КИЖИ АУТ
    '1014': 14, // ПУДОЖГУБА
    '1017': 17, // ПАРК 1
    '1019': 19, // ПАРК 2
    '1020': 20, // ВОЗРИЦЫ
    '1022': 22, // СИГОВО
    '1024': 24, // ТОЧКА G
    '1025': 25, // МАЯК БЫЧОК
  };

  /// PIN-код судьи для конкретного КП (для памяток и проверок).
  static String pinForCheckpoint(int cpId) {
    for (final entry in cpPins.entries) {
      if (entry.value == cpId) return entry.key;
    }
    return '—';
  }

  /// ─────────────── автообновление ───────────────
  /// Приложение само проверяет, не вышла ли новая сборка, и предлагает
  /// скачать APK. Установку подтверждает Android (обычное окно системы):
  /// поставить без единого нажатия нельзя без права системного установщика.
  ///
  /// Защита от вредных подмен: сборка принимается, только если совпали
  /// имя файла, размер и SHA-256 из этого файла. Правка config.dart требует
  /// новой сборки, поэтому злоумышленник не сможет подсунуть APK через базу.
  static const bool autoUpdateEnabled = true;

  /// Как часто проверять обновления, секунд (10 минут).
  static const int updateCheckSeconds = 600;

  /// Как часто приложение перечитывает справочник команд и КП из базы.
  /// 60 секунд: штаб вносит команду на одном телефоне — второй телефон
  /// видит её примерно через минуту, без кнопки «Принять из базы».
  static const int dirsSyncSeconds = 60;

  /// Манифест обновлений: маленький JSON со списком сборок. Обновляется без
  /// пересборки приложения — достаточно заменить файл по этой ссылке.
  /// Прямая ссылка на update_manifest.json в папке сборок на Диске.
  /// Файл открыт «всем, у кого есть ссылка», поэтому читается без входа.
  static const String manifestUrl =
      'https://drive.usercontent.google.com/download'
      '?id=1IouavGO70nGZS9h16sxpXkMKONVC0RzZ&export=download&confirm=t';

  /// Зеркала того же манифеста. Если одна ссылка не открылась (Drive иногда
  /// отвечает 429 «слишком много запросов» или меняет формат), проверка идёт
  /// по следующей. Раньше источник был один: не прочитался — обновление
  /// «молчит», и человек думает, что новых версий нет.
  static const List<String> manifestMirrors = [
    'https://drive.google.com/uc?export=download&id=1IouavGO70nGZS9h16sxpXkMKONVC0RzZ&confirm=t',
    'https://drive.usercontent.google.com/download'
        '?id=1IouavGO70nGZS9h16sxpXkMKONVC0RzZ&export=download&confirm=t',
  ];

  /// Все адреса манифеста в порядке обхода: основной, затем зеркала.
  ///
  /// Список собирается здесь, а не в сервисе, чтобы порядок и состав
  /// источников были видны в одном месте. Повторы убираются: зеркала
  /// исторически дублируют основной адрес, и опрашивать его дважды незачем.
  static List<String> get manifestUrls {
    final urls = <String>[];
    for (final url in [manifestUrl, ...manifestMirrors]) {
      if (url.isNotEmpty && !urls.contains(url)) urls.add(url);
    }
    return urls;
  }

  /// Номер последней известной сборки — на случай, если манифест не читается
  /// вообще (нет сети, Drive закрыл доступ). Служит только для ПОДСКАЗКИ:
  /// «ваша версия старая, обновитесь из папки». Скачать по этому номеру
  /// нельзя: у файла нет проверенной контрольной суммы.
  /// Обновляется при каждом релизе.
  static const int latestKnownCode = 99;

  /// Куда идти за сборками, если скачивание не удалось.
  static const String updateFolderUrl =
      'https://drive.google.com/drive/folders/1NX6vsIgMjfAC_jXnlkvq-85qbRXekKUx';

  /// Проверка обновлений при открытии приложения. Роли «Судья по PIN»
  /// и «Гонщик» с главного экрана убраны: на телефонах участников роль
  /// закреплена, переключают её только с мастер-телефона штаба.
  static const bool rolesVisibleOnStart = false;

  /// Запасной встроенный список сборок.
  ///
  /// Основной источник — манифест по [manifestUrl]: он лежит на Диске и
  /// правится без пересборки приложения. Встроенный список нужен только на
  /// случай, если манифест вдруг недоступен, и по своей природе всегда
  /// отстаёт на один выпуск (номер и SHA-256 финального APK становятся
  /// известны только после сборки, то есть после того, как строка записана).
  /// Поэтому по умолчанию он пуст: обновления идут через манифест.
  ///
  /// Если понадобится «прибить» версию в код — добавьте запись сюда:
  /// {'version': '1.10.9+48', 'code': '48', 'name': 'TOKE-1.10.9-48-release.apk',
  ///  'bytes': '52234385', 'sha256': '<64 hex>',
  ///  'url': AppConfig.downloadUrl('<fileId новой сборки>')}
  static const List<Map<String, String>> knownBuilds = [
    // ── мост для очень старых сборок ────────────────────────────────────
    // Телефон на сборке 1.10.9+47 и раньше не видит манифеста на Диске
    // (его тогда просто не было). Ему нужна одна понятная запись — иначе
    // обновиться изнутри приложения невозможно в принципе.
    // sha256/bytes здесь не заполняются, скачивание запрещено: показываем
    // «обновитесь из папки», без риска принять подменённый файл.
    {'version': '1.10.9+82', 'code': '82', 'name': 'TOKE-1.10.9-82-release.apk'},
    {'version': '1.10.9+81', 'code': '81', 'name': 'TOKE-1.10.9-81-release.apk'},
    {'version': '1.10.9+80', 'code': '80', 'name': 'TOKE-1.10.9-80-release.apk'},
    {'version': '1.10.9+79', 'code': '79', 'name': 'TOKE-1.10.9-79-release.apk'},
    {'version': '1.10.9+78', 'code': '78', 'name': 'TOKE-1.10.9-78-release.apk'},
    {'version': '1.10.9+77', 'code': '77', 'name': 'TOKE-1.10.9-77-release.apk'},
    {'version': '1.10.9+76', 'code': '76', 'name': 'TOKE-1.10.9-76-release.apk'},
    {'version': '1.10.9+75', 'code': '75', 'name': 'TOKE-1.10.9-75-release.apk'},
    {'version': '1.10.9+74', 'code': '74', 'name': 'TOKE-1.10.9-74-release.apk'},
    {'version': '1.10.9+73', 'code': '73', 'name': 'TOKE-1.10.9-73-release.apk'},
    {'version': '1.10.9+72', 'code': '72', 'name': 'TOKE-1.10.9-72-release.apk'},
    {'version': '1.10.9+71', 'code': '71', 'name': 'TOKE-1.10.9-71-release.apk'},
    {'version': '1.10.9+70', 'code': '70', 'name': 'TOKE-1.10.9-70-release.apk'},
    {'version': '1.10.9+69', 'code': '69', 'name': 'TOKE-1.10.9-69-release.apk'},
    {'version': '1.10.9+68', 'code': '68', 'name': 'TOKE-1.10.9-68-release.apk'},
    {'version': '1.10.9+67', 'code': '67', 'name': 'TOKE-1.10.9-67-release.apk'},
    {'version': '1.10.9+66', 'code': '66', 'name': 'TOKE-1.10.9-66-release.apk'},
    {'version': '1.10.9+65', 'code': '65', 'name': 'TOKE-1.10.9-65-release.apk'},
    {'version': '1.10.9+64', 'code': '64', 'name': 'TOKE-1.10.9-64-release.apk'},
    {'version': '1.10.9+63', 'code': '63', 'name': 'TOKE-1.10.9-63-release.apk'},
    {'version': '1.10.9+62', 'code': '62', 'name': 'TOKE-1.10.9-62-release.apk'},
  ];

  /// Сборка, у которой неизвестны размер и SHA-256: её нельзя скачивать
  /// внутри приложения, только вручную из папки со сборками.
  static bool needsManualInstall(Map<String, String> build) {
    final sha = (build['sha256'] ?? '').trim();
    final bytes = int.tryParse(build['bytes'] ?? '');
    return sha.length != 64 || bytes == null || bytes <= 0;
  }

  /// Сборка новее установленной? Возвращает описание или null.
  static Map<String, String>? newerBuildThan(String installedVersion) {
    final installed = int.tryParse(installedVersion.split('+').last) ?? 0;
    for (final build in knownBuilds) {
      final code = int.tryParse(build['code'] ?? '') ?? 0;
      if (code > installed) return build;
    }
    return null;
  }

  /// Прямая ссылка на скачивание конкретной сборки.
  /// Прямая ссылка на файл, лежащий на Google Диске.
  ///
  /// `confirm=t` обязателен: без него Диск для больших файлов отдаёт не APK,
  /// а страницу «Не удалось проверить на вирусы». С ним приходит сам файл
  /// (проверено: content-type application/octet-stream, content-length = размер).
  static String downloadUrl(String fileId) =>
      'https://drive.usercontent.google.com/download'
      '?id=$fileId&export=download&confirm=t';

  static bool get isOnlineEnabled =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
