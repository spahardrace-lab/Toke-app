/// Конфигурация боевого режима (Supabase + PIN-коды судей по КП).
/// Пока URL пустой — приложение работает в локальном демо-режиме.
class AppConfig {
  static const String supabaseUrl = 'https://lhxliaumdfrhvjgfmgpc.supabase.co';
  static const String supabaseAnonKey = 'sb_publishable_hPJSqzNw_TvCHBQYHzf1YA_9qom2mvi';

  /// Мастер-PIN главного судьи (доступ ко всем КП)
  static const String masterJudgePin = '2025';

  /// PIN-коды для судей конкретных обслуживаемых КП:
  /// PIN -> ID контрольного пункта
  static const Map<String, int> cpPins = {
    '1001': 1,  // Повенец-1 (Старт)
    '1005': 5,  // Пяльма-1
    '1010': 10, // Кижи
    '1015': 15, // Пяльма-2
    '1019': 19, // Сигово
    '1020': 20, // Медвежьегорск
    '1021': 21, // Повенец-2 (Финиш)
  };

  static bool get isOnlineEnabled =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
