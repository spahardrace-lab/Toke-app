import '../models/models.dart';

/// Дни многодневной гонки.
///
/// Берутся из дат в отметках («15.12 10:12») — без настройки и без правок
/// базы: каждый телефон по одним и тем же данным покажет одни и те же дни.
/// Если отметки только без дат (старые данные), дней нет — переключатель
/// не показывается, таблица работает как раньше.

/// Дата отметки ('15.12') или null, если подпись без даты ('14:35').
String? labelDay(String? label) {
  if (label == null) return null;
  final m = RegExp(r'^(\d{2}\.\d{2})\s').firstMatch(label.trim());
  return m?.group(1);
}

/// Дата отметки команды: приход, иначе уход.
String? visitDay(Visit v) => labelDay(v.arrival) ?? labelDay(v.departure);

/// «15.12» → DateTime текущего года (через Новый год — прошлого);
/// null — не разобрано.
DateTime? dayDate(String ddMM) {
  final m = RegExp(r'^(\d{2})\.(\d{2})$').firstMatch(ddMM.trim());
  if (m == null) return null;
  final day = int.parse(m.group(1)!);
  final month = int.parse(m.group(2)!);
  if (day < 1 || day > 31 || month < 1 || month > 12) return null;
  final now = DateTime.now();
  // Месяц «из будущего» больше чем на два — видимо, прошлый год
  // (гонка через Новый год).
  final year = month > now.month + 2 ? now.year - 1 : now.year;
  return DateTime(year, month, day);
}

/// Все дни гонки по возрастанию ('15.12', '16.12', …).
List<String> raceDaysFromTeams(List<Team> teams) {
  final days = <String>{};
  for (final t in teams) {
    for (final v in t.visits) {
      final d = visitDay(v);
      if (d != null) days.add(d);
    }
  }
  final list = days.toList()
    ..sort((a, b) {
      final pa = dayDate(a);
      final pb = dayDate(b);
      if (pa == null || pb == null) return a.compareTo(b);
      return pa.compareTo(pb);
    });
  return list;
}

/// «14.12 21:10:41» → «14.12 21:10» — секунды в ячейке таблицы убираем.
///
/// Важно: replaceFirst(RegExp, r'$1') в Dart группу НЕ подставляет — на
/// выходе получался литерал «$1», и ячейка выглядела как «Д2 $1» вместо
/// времени. Правильная замена — replaceAllMapped.
String stripSeconds(String label) => label.replaceAllMapped(
      RegExp(r'^(.*\d{1,2}:\d{2}):\d{2}$'),
      (m) => m.group(1)!,
    );
