import 'dart:convert';

import '../models/models.dart';
import '../state/app_state.dart';

/// Вид ведомости.
enum SheetKind {
  /// Промежуточная: кто сколько прошёл на текущий момент (этап не закрыт).
  interim,

  /// Итоговая: этап закрыт, места по времени прохождения.
  final_,
}

/// Одна строка ведомости: место в зачёте, время, статус.
class SheetRow {
  SheetRow({
    required this.place,
    required this.team,
    required this.category,
    required this.km,
    required this.status,
    required this.elapsed,
    required this.elapsedLabel,
    required this.missing,
    required this.arrivals,
  });

  final int place;
  final Team team;
  final String category;

  /// Пройдено километров до линии этапа (для итоговой — вся дистанция этапа).
  final int km;

  /// Подпись статуса для человека.
  final String status;

  /// Время от старта команды до финиша этапа; null — ещё не дошла.
  final Duration? elapsed;
  final String elapsedLabel;

  /// Непройденные КП этапа (для промежуточной ведомости).
  final List<String> missing;

  /// Время прихода на КП этапа: id КП → «чч:мм».
  final Map<int, String> arrivals;

  bool get finished => elapsed != null;
}

/// Готовая ведомость: заголовок, строки, примечания.
class RaceSheet {
  RaceSheet({
    required this.kind,
    required this.stageTitle,
    required this.stageKm,
    required this.categoryKey,
    required this.categoryName,
    required this.generated,
    required this.rows,
    required this.notes,
    required this.closed,
  });

  final SheetKind kind;
  final String stageTitle;
  final int stageKm;
  final String categoryKey;
  final String categoryName;
  final String generated;
  final List<SheetRow> rows;
  final List<String> notes;

  /// true — все команды зачёта уже финишировали: ведомость окончательная.
  final bool closed;

  int get finishedCount => rows.where((r) => r.finished).length;

  String get headline => kind == SheetKind.final_
      ? 'ИТОГОВАЯ ВЕДОМОСТЬ'
      : 'ПРОМЕЖУТОЧНАЯ ВЕДОМОСТЬ';
}

/// Считает ведомость по состоянию гонки: без интерфейса, поэтому покрывается
/// обычными тестами.
class SheetBuilder {
  SheetBuilder(this.state);

  final AppState state;

  static const Map<String, String> categories = {
    'all': 'Общий зачёт',
    'mix': 'Смешанный',
    'fem': 'Женский',
    'male': 'Мужской',
  };

  /// Команды выбранного зачёта.
  List<Team> teamsFor(String category) => state.teams
      .where((t) => category == 'all' || t.cat == category)
      .toList();

  /// Этап — участок маршрута до контрольного пункта номер [stageIndex]
  /// (0 — стартовый КП). Возвращает список КП, входящих в этап.
  List<Checkpoint> stageCheckpoints(int stageIndex) {
    final cps = state.checkpoints;
    if (cps.isEmpty) return const [];
    final end = stageIndex.clamp(0, cps.length - 1);
    return cps.sublist(0, end + 1);
  }

  String stageTitle(int stageIndex) {
    final cps = stageCheckpoints(stageIndex);
    if (cps.isEmpty) return '—';
    final last = cps.last;
    if (stageIndex >= state.checkpoints.length - 1) {
      return 'Вся дистанция • ${last.km} км • финиш ${last.shortName}';
    }
    return 'До КП ${last.shortName.isNotEmpty ? last.shortName : last.name} • ${last.km} км';
  }

  /// Итоговая ведомость уместна, когда этап закрыт: это финиш и все команды
  /// зачёта уже имеют статус «Финиш». Пока хоть кто-то на дистанции —
  /// ведомость промежуточная.
  bool stageClosed(List<Team> teams, int stageIndex) {
    final cps = state.checkpoints;
    if (cps.isEmpty || stageIndex < cps.length - 1) return false;
    if (teams.isEmpty) return false;
    for (final t in teams) {
      if (!t.status.startsWith('Финиш')) return false;
    }
    return true;
  }

  /// Время прохождения этапа командой: от старта команды до прихода на
  /// последний КП этапа. Время отметок в приложении хранится подписью
  /// «дд.мм чч:мм:сс» (МСК), поэтому разбираем её с учётом года.
  Duration? elapsedFor(Team team, int stageIndex) {
    final cps = stageCheckpoints(stageIndex);
    if (cps.isEmpty) return null;
    final start = state.teamStartTimes[team.id];
    final lastCp = cps.last;
    Visit? visit;
    for (final v in team.visits) {
      if (v.cpId == lastCp.id) visit = v;
    }
    final rawFinish = visit?.arrival ?? visit?.departure;
    if (start == null || rawFinish == null) return null;
    // Отметки в приложении — подпись МОСКОВСКОГО времени (UTC+3), поэтому
    // старт тоже приводим к МСК, иначе разница «уезжает» на 3 часа.
    final startMsk = start.toUtc().add(const Duration(hours: 3));
    final finish = parseStamp(rawFinish, around: startMsk);
    if (finish == null) return null;
    final delta = finish.difference(startMsk);
    if (delta.isNegative) return null;
    return delta;
  }

  /// «дд.мм чч:мм:сс» → момент времени. Год берём от опорной даты, при
  /// переходе через Новый год — следующий.
  static DateTime? parseStamp(String raw, {DateTime? around}) {
    final m = RegExp(r'(\d{1,2})\.(\d{1,2})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?')
        .firstMatch(raw.trim());
    if (m == null) return null;
    final day = int.parse(m.group(1)!);
    final month = int.parse(m.group(2)!);
    final hour = int.parse(m.group(3)!);
    final minute = int.parse(m.group(4)!);
    final second = m.group(5) == null ? 0 : int.parse(m.group(5)!);
    final base = around ?? DateTime.utc(2000);
    var year = base.year;
    if (month < base.month - 6) year += 1; // декабрь → январь
    return DateTime.utc(year, month, day, hour, minute, second);
  }

  static String formatElapsed(Duration? d) {
    if (d == null) return '—';
    final total = d.inMinutes;
    final days = total ~/ (24 * 60);
    final hh = (total % (24 * 60)) ~/ 60;
    final mm = total % 60;
    final head = days > 0 ? '$days д ' : '';
    return '$head${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}';
  }

  RaceSheet build({
    required String category,
    required int stageIndex,
    required bool forceFinal,
  }) {
    final teams = teamsFor(category);
    final cps = stageCheckpoints(stageIndex);
    final closed = stageClosed(teams, stageIndex);
    final kind = (forceFinal && closed) ? SheetKind.final_ : SheetKind.interim;
    final lastCp = cps.isEmpty ? null : cps.last;

    final rows = <SheetRow>[];
    for (final team in teams) {
      final arrivals = <int, String>{};
      var km = 0;
      final missing = <String>[];
      for (final cp in cps) {
        Visit? visit;
        for (final v in team.visits) {
          if (v.cpId == cp.id) visit = v;
        }
        final stamp = visit?.arrival ?? visit?.departure;
        if (stamp != null) {
          arrivals[cp.id] = shortStamp(stamp, keepDay: state.multiDay);
          km = cp.km;
        } else if (cp.km > 0) {
          missing.add(cp.shortName.isNotEmpty ? cp.shortName : cp.name);
        }
      }
      // Сход: считаем по сохранённому КП, дальше команда не двигалась.
      final withdrawn = state.isWithdrawn(team);
      final kmForTeam = withdrawn ? state.kmFor(team) : km;
      final elapsed = kind == SheetKind.final_ ? elapsedFor(team, stageIndex) : null;
      rows.add(SheetRow(
        place: 0, // проставим после сортировки
        team: team,
        category: categories[team.cat] ?? 'Смешанный',
        km: kmForTeam,
        status: _statusText(team, kind, lastCp),
        elapsed: elapsed,
        elapsedLabel: formatElapsed(elapsed),
        missing: missing,
        arrivals: arrivals,
      ));
    }

    rows.sort((a, b) {
      if (kind == SheetKind.final_) {
        // На финише — по времени, кто не дошёл, тот ниже по километрам.
        final af = a.elapsed, bf = b.elapsed;
        if (af != null && bf != null) return af.compareTo(bf);
        if (af != null) return -1;
        if (bf != null) return 1;
      }
      final km = b.km.compareTo(a.km);
      if (km != 0) return km;
      return a.team.startNumber.compareTo(b.team.startNumber);
    });
    for (var i = 0; i < rows.length; i++) {
      rows[i] = SheetRow(
        place: i + 1,
        team: rows[i].team,
        category: rows[i].category,
        km: rows[i].km,
        status: rows[i].status,
        elapsed: rows[i].elapsed,
        elapsedLabel: rows[i].elapsedLabel,
        missing: rows[i].missing,
        arrivals: rows[i].arrivals,
      );
    }

    final notes = <String>[];
    if (kind == SheetKind.interim) {
      notes.add('Промежуточная ведомость: места — по пройденным километрам до линии этапа. '
          'Время не считается, пока этап не закрыт.');
      if (forceFinal && !closed) {
        notes.add('Итоговую ведомость сформировать нельзя: не все команды зачёта на финише '
            '(финишировали ${teams.where((t) => t.status.startsWith('Финиш')).length} из ${teams.length}). '
            'Показываю промежуточную.');
      }
    } else {
      notes.add('Итоговая ведомость: этап закрыт, места — по времени прохождения дистанции.');
      final noTime = rows.where((r) => r.finished == false).length;
      if (noTime > 0) {
        notes.add('Без времени на финише: $noTime команд (нет отметки или старта) — они в конце таблицы.');
      }
    }

    return RaceSheet(
      kind: kind,
      stageTitle: stageTitle(stageIndex),
      stageKm: lastCp?.km ?? 0,
      categoryKey: category,
      categoryName: categories[category] ?? 'Общий зачёт',
      generated: _nowLabel(),
      rows: rows,
      notes: notes,
      closed: closed,
    );
  }

  String _statusText(Team team, SheetKind kind, Checkpoint? lastCp) {
    if (team.status.startsWith('Финиш')) return 'Финиш';
    if (team.status.contains('SOS')) return state.statusLabel(team);
    if (state.isWithdrawn(team)) return state.statusLabel(team);
    if (lastCp != null) {
      final done = team.visits.any((v) =>
          v.cpId == lastCp.id && (v.arrival != null || v.departure != null));
      if (done) return 'На этапе';
    }
    return 'На дистанции';
  }

  /// «дд.мм чч:мм:сс» → «чч:мм» — для колонок прихода на КП.
  /// В многодневной гонке (keepDay) оставляем дату без секунд:
  /// колонка одного КП содержит приходы разных дней.
  static String shortStamp(String raw, {bool keepDay = false}) {
    if (keepDay) {
      final dated = RegExp(r'^(\d{2}\.\d{2} \d{1,2}:\d{2}):\d{2}$')
          .firstMatch(raw.trim());
      return dated != null ? dated.group(1)! : raw;
    }
    final m = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(raw);
    if (m == null) return raw;
    return '${m.group(1)!.padLeft(2, '0')}:${m.group(2)}';
  }

  String _nowLabel() {
    final d = state.moscowNow;
    return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')} МСК';
  }
}

/// Имя файла: понятно, что за ведомость и за какой этап.
String sheetFileName(RaceSheet sheet) {
  final stage = sheet.stageKm.toString().padLeft(3, '0');
  final kind = sheet.kind == SheetKind.final_ ? 'final' : 'interim';
  final cat = sheet.categoryKey;
  final now = DateTime.now();
  final day =
      '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
  return 'toke_${kind}_${cat}_${stage}km_$day';
}

/// Строка «этап» для шапки документа.
String sheetSubtitle(RaceSheet sheet) =>
    '${sheet.categoryName} • ${sheet.stageTitle} • сформировано ${sheet.generated}';

/// Небольшой помощник для отладки: сериализация в JSON (используется тестами
/// и, при желании, для выгрузки во внешние системы).
String sheetToJson(RaceSheet sheet) => jsonEncode({
      'kind': sheet.kind.name,
      'stage': sheet.stageKm,
      'category': sheet.categoryKey,
      'closed': sheet.closed,
      'rows': [
        for (final r in sheet.rows)
          {
            'place': r.place,
            'team': r.team.title,
            'km': r.km,
            'time': r.elapsedLabel,
            'status': r.status,
          }
      ],
    });
