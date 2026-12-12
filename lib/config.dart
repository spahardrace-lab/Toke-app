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
  /// Предел опроса GPS на Android; запись в Supabase всё равно зависит от скорости.
  static const int riderFastIntervalSeconds = 20;
  static const int riderMediumIntervalSeconds = 25;
  static const double riderMediumSpeedMps = 3.0;
  static const double riderFastSpeedMps = 6.0;

  /// Версия сборки — показывается в шапке приложения.
  /// Меняйте вместе с version в pubspec.yaml!
  static const String appVersion = '1.9.9+37';

  /// Отпечаток сборки: меняется вместе с main.dart.
  /// Если в шапке «роли» нет — значит установлен старый main.dart.
  static const String buildStamp = 'SOS • ALERT';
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
  };

  static bool get isOnlineEnabled =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
