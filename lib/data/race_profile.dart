import 'dart:convert';

/// Настройки мероприятия: то, что организатор задаёт один раз перед гонкой.
///
/// Зачем отдельно от `AppConfig`: в `AppConfig` значения вкомпилированы в
/// сборку, и чтобы поменять название гонки или PIN организатора, пришлось бы
/// собирать новый APK. Здесь всё живёт на телефоне: организатор вводит
/// название и ставит свой PIN, и это переживает перезапуск. Название
/// печатается в шапке ведомостей и листа стоянок.
///
/// Тот же PIN открывает «Штаб организатора»: добавление и правку команд, КП,
/// участников и сброс журнала. В поле эти кнопки не нужны — и опасны.
class RaceProfile {
  const RaceProfile({
    this.title = defaultTitle,
    this.organizerPin = defaultOrganizerPin,
  });

  /// Название по умолчанию — как было в сборке до появления настроек.
  static const String defaultTitle = 'ТРАНС-ОНЕГО 2027';

  /// PIN организатора по умолчанию совпадает с прежним паролем штаба,
  /// чтобы обновление не заперло людей вне настроек.
  static const String defaultOrganizerPin = '2025';

  /// Сколько символов максимум в названии (шапка A4 не резиновая).
  static const int maxTitleLength = 42;

  final String title;

  /// PIN организатора: 4–8 цифр. Открывает «Штаб организатора».
  final String organizerPin;

  RaceProfile copyWith({
    String? title,
    String? organizerPin,
  }) =>
      RaceProfile(
        title: title ?? this.title,
        organizerPin: organizerPin ?? this.organizerPin,
      );

  /// Название, пригодное к печати: обрезано по длине, без пустоты.
  String get safeTitle {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return defaultTitle;
    if (trimmed.length <= maxTitleLength) return trimmed;
    return trimmed.substring(0, maxTitleLength).trimRight();
  }

  /// Верный ли PIN. Пробелы по краям не считаем ошибкой (мобильная клавиатура).
  bool checkPin(String input) => input.trim() == organizerPin;

  /// PIN задаётся только цифрами: организатор диктует его голосом по телефону,
  /// и буквы в такой ситуации путаются.
  static bool validPin(String pin) {
    final text = pin.trim();
    if (text.length < 4 || text.length > 8) return false;
    return RegExp(r'^\d+$').hasMatch(text);
  }

  /// Нормализация перед сохранением: пустое название → по умолчанию,
  /// недопустимый PIN → остаётся прежний.
  RaceProfile normalized() {
    var result = this;
    if (title.trim().isEmpty) {
      result = result.copyWith(title: defaultTitle);
    }
    if (!validPin(organizerPin)) {
      result = result.copyWith(organizerPin: defaultOrganizerPin);
    }
    return result;
  }

  Map<String, dynamic> toJson() => {
        'title': title,
        'organizerPin': organizerPin,
      };

  String encode() => jsonEncode(toJson());

  /// Прочитать настройки. Битый или чужой файл — `null`, а не падение:
  /// настройки приходят и из файла, который выбирает человек.
  static RaceProfile? parse(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return null;
      return fromMap(decoded);
    } catch (_) {
      return null;
    }
  }

  static RaceProfile fromMap(Map<dynamic, dynamic> map) {
    final title = (map['title'] ?? '').toString();
    final pin = (map['organizerPin'] ?? '').toString();
    return RaceProfile(
      title: title.trim().isEmpty ? defaultTitle : title,
      organizerPin: validPin(pin) ? pin.trim() : defaultOrganizerPin,
    );
  }
}
