import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../data/race_sheet.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'cp_editor.dart';
import 'results_print_screen.dart';
import 'team_editor.dart';

class TableScreen extends StatefulWidget {
  final AppState state;
  const TableScreen({super.key, required this.state});

  @override
  State<TableScreen> createState() => _TableScreenState();
}

class _TableScreenState extends State<TableScreen> {
  /// Выбранный день для чипов: null — «Все дни» (по умолчанию).
  String? _day;

  AppState get state => widget.state;

  /// Даты приходов по всем командам, по порядку.
  List<String> get _dayDates {
    final dates = <String>{};
    for (final t in state.teams) {
      for (final v in t.visits) {
        final m = RegExp(r'^(\d{2}\.\d{2}) ')
            .firstMatch((v.arrival ?? '').trim());
        if (m != null) dates.add(m.group(1)!);
      }
    }
    final list = dates.toList()
      ..sort((a, b) {
        DateTime parse(String s) {
          final p = s.split('.');
          return DateTime(2000, int.parse(p[1]), int.parse(p[0]));
        }
        return parse(a).compareTo(parse(b));
      });
    return list;
  }

  /// Момент из метки вида «дд.мм чч:мм(:сс)» или «чч:мм».
  DateTime? _csvStamp(String s) {
    final tm =
        RegExp(r'(\d{2}):(\d{2})(?::(\d{2}))?').firstMatch(s);
    if (tm == null) return null;
    final h = int.parse(tm.group(1)!);
    final mi = int.parse(tm.group(2)!);
    final se = int.parse(tm.group(3) ?? '0');
    final dm = RegExp(r'^(\d{2})\.(\d{2})').firstMatch(s.trim());
    if (dm != null) {
      return DateTime(2000, int.parse(dm.group(2)!), int.parse(dm.group(1)!),
          h, mi, se);
    }
    return DateTime(2000, 1, 1, h, mi, se);
  }

  /// Ведомость в CSV (точка с запятой — Excel открывает без настроек).
  Future<void> _exportCsv() async {
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    final b = StringBuffer('\uFEFF');
    b.writeln('Команда;№;КП;Приход;Уход;Минуты;Правка;Комментарий;Судья;Сход');
    var rows = 0;
    for (final t in state.teams) {
      final visits = [...t.visits]
        ..sort((a, c) {
          final ia = state.checkpoints.indexWhere((x) => x.id == a.cpId);
          final ic = state.checkpoints.indexWhere((x) => x.id == c.cpId);
          return ia.compareTo(ic);
        });
      for (final v in visits) {
        final idx = state.checkpoints.indexWhere((x) => x.id == v.cpId);
        final cpName =
            idx >= 0 ? state.checkpoints[idx].name : 'КП ${v.cpId}';
        var mins = '';
        final a = _csvStamp(v.arrival ?? '');
        final d = _csvStamp(v.departure ?? '');
        if (a != null && d != null) {
          var dd = d;
          if (dd.isBefore(a)) dd = dd.add(const Duration(days: 1));
          mins = dd.difference(a).inMinutes.toString();
        }
        b.writeln([
          esc(t.title),
          '${t.startNumber}',
          esc(cpName),
          esc(v.arrival ?? ''),
          esc(v.departure ?? ''),
          mins,
          (v.arrivalManual || v.departureManual) ? 'ручная' : '',
          esc(v.comment ?? ''),
          esc(v.arrivalJudge ?? ''),
          (t.withdrawalCpId == v.cpId) ? 'сход' : '',
        ].join(';'));
        rows++;
      }
    }
    if (rows == 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Отметок пока нет — экспортировать нечего.')));
      return;
    }
    final now = state.moscowNow;
    final date =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    try {
      await Share.shareXFiles(
        [
          XFile.fromData(Uint8List.fromList(utf8.encode(b.toString())),
              mimeType: 'text/csv', name: 'toke_vedomost_$date.csv'),
        ],
        subject: 'Ведомость ТОКЕ за $date',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось отправить CSV: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final serviced = state.servicedCheckpoints;
        final sorted = [...state.teams]
          ..sort((a, b) => state.kmFor(b).compareTo(state.kmFor(a)));
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(children: [
                Expanded(
                  child: Text(
                      (state.role == AppRole.spectator ||
                              state.role == AppRole.rider
                          ? "Гонка • команд ${state.teams.length}\n"
                          : "Таблица отметок • команд ${state.teams.length}\n") +
                          "Тап по строке — выделить команду на карте" +
                          (state.canEdit
                              ? "\nДолгое нажатие по времени — исправить отметку"
                              : ""),
                      style: const TextStyle(fontSize: 12.5)),
                ),
                if (state.canEdit)
                  IconButton(
                    key: const Key('open-print-sheet'),
                    tooltip: 'Ведомость на печать (PDF/Excel)',
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => ResultsPrintScreen(state: state)),
                    ),
                    icon: const Icon(Icons.print_outlined, size: 20),
                  ),
                if (state.canEdit)
                  IconButton(
                    tooltip: 'Ведомость в файл (CSV)',
                    onPressed: _exportCsv,
                    icon: const Icon(Icons.save_alt, size: 20),
                  ),
                if (state.selectedTeamIds.isNotEmpty)
                  TextButton(
                      onPressed: state.clearTeamFilter,
                      child: const Text("Снять")),
              ]),
            ),
            if (state.multiDay && _dayDates.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: Row(children: [
                  const Icon(Icons.calendar_month, size: 16),
                  const SizedBox(width: 8),
                  DropdownButton<String?>(
                    value: _day,
                    underline: const SizedBox.shrink(),
                    items: [
                      const DropdownMenuItem<String?>(
                          value: null, child: Text('Все дни')),
                      for (var i = 0; i < _dayDates.length; i++)
                        DropdownMenuItem<String?>(
                          value: _dayDates[i],
                          child: Text(
                              'Д${state.dayNumberFor('${_dayDates[i]} 12:00') ?? i + 1} · ${_dayDates[i]}'),
                        ),
                    ],
                    onChanged: (v) => setState(() => _day = v),
                  ),
                ]),
              ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
                child: SingleChildScrollView(
                  child: DataTable(
                    headingRowHeight: 38,
                    dataRowMinHeight: 40,
                    columnSpacing: 10,
                    horizontalMargin: 10,
                    columns: [
                      const DataColumn(label: Text("Команда")),
                      for (final c in serviced)
                        DataColumn(
                            label: GestureDetector(
                          onTap: state.canEdit
                              ? () => showCpSheet(context, state, c.id)
                              : null,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(c.shortName,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              Text("${c.km} км",
                                  style: const TextStyle(fontSize: 10)),
                            ],
                          ),
                        )),
                    ],
                    rows: [
                      for (final t in sorted)
                        DataRow(
                          selected: state.selectedTeamIds.contains(t.id),
                          onSelectChanged: (_) => state.toggleTeamFilter(t.id),
                          cells: [
                            DataCell(GestureDetector(
                              onTap: state.canEdit
                                  ? () => showTeamSheet(context, state, t.id)
                                  : null,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('${t.title} • ${state.kmFor(t)} км',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13)),
                                  Text(state.statusLabel(t),
                                      style: TextStyle(
                                          fontSize: 10.5,
                                          color: state.isWithdrawn(t)
                                              ? Colors.deepOrange.shade800
                                              : Colors.black54)),
                                ],
                              ),
                            )),
                            for (final c in serviced)
                              DataCell(_cell(t, c.id)),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  String? _dateOf(String? raw) {
    final m = RegExp(r'^(\d{2}\.\d{2}) ').firstMatch((raw ?? '').trim());
    return m?.group(1);
  }

  /// Метка времени для ячейки: в многодневке — «Д2 · дд.мм чч:мм»
  /// (номер дня, дата и время), в обычной гонке — только «чч:мм».
  String _stamp(String raw) {
    if (state.multiDay) {
      final d = _dateOf(raw);
      final base = SheetBuilder.shortStamp(raw, keepDay: true);
      if (d == null) return base;
      final n = state.dayNumberFor('$d 12:00');
      return n == null ? base : 'Д$n $base';
    }
    return SheetBuilder.shortStamp(raw);
  }

  Widget _cell(dynamic team, int cpId) {
    var visits = team.visits.where((v) => v.cpId == cpId).toList();
    if (_day != null) {
      visits = visits.where((v) => _dateOf(v.arrival) == _day).toList();
    }
    if (visits.isEmpty) return const Text("—");
    final v = visits.first;
    final done = v.departure != null;
    return GestureDetector(
      onLongPress:
          state.canEdit ? () => _timeSheet(team, cpId) : null,
      child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: done ? Colors.green.shade50 : Colors.orange.shade50,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_stamp(v.arrival ?? "—"), style: const TextStyle(fontSize: 11)),
          Text(v.departure == null ? "…" : _stamp(v.departure!),
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: done ? Colors.green.shade900 : Colors.orange.shade900)),
          // Чья это отметка: имя судьи с его устройства. Видно, если время
          // поставил не ты — «снял другой судья» больше не загадка.
          if ((v.arrivalJudge ?? '').isNotEmpty)
            Text(v.arrivalJudge!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 9, color: Colors.black45)),
        ],
        ),
      ),
    );
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 3),
      ));
  }

  /// Долгое нажатие по ячейке времени: выбрать приход или уход для правки.
  Future<void> _timeSheet(Team team, int cpId) async {
    final visits = team.visits.where((v) => v.cpId == cpId).toList();
    if (visits.isEmpty) return;
    final v = visits.first;
    final cpName = state.checkpoints
        .where((c) => c.id == cpId)
        .map((c) => c.shortName)
        .join();
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              'Исправить время\n${team.title} · КП $cpName',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          ListTile(
            dense: true,
            title: Text(
              'Время записано: приход ${v.arrival ?? "—"} · '
              'уход ${v.departure ?? "—"}',
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.schedule),
            title: const Text('Исправить приход'),
            onTap: () => Navigator.pop(sheetContext, 'arr'),
          ),
          ListTile(
            leading: const Icon(Icons.edit),
            title: const Text('Поставить / поправить уход'),
            onTap: () => Navigator.pop(sheetContext, 'dep'),
          ),
        ]),
      ),
    );
    if (action == null || !mounted) return;
    await _editTimeDialog(team, cpId, isArrival: action == 'arr');
  }

  Future<void> _editTimeDialog(Team team, int cpId,
      {required bool isArrival}) async {
    final ctrl = TextEditingController();
    var nowMode = false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(isArrival
              ? 'Исправить приход'
              : 'Поставить / поправить уход'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Сейчас по Москве: ${state.liveClockLabel}',
                style:
                    const TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Время',
                  hintText: '14:35 или 15.12 14:35',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 6, children: [
                ChoiceChip(
                  label: const Text('Время: сейчас'),
                  selected: nowMode,
                  onSelected: (_) => setDialogState(() {
                    nowMode = true;
                    ctrl.text = state.liveClockLabel;
                  }),
                ),
                ChoiceChip(
                  label: const Text('Время: вручную'),
                  selected: !nowMode,
                  onSelected: (_) => setDialogState(() => nowMode = false),
                ),
              ]),
              const SizedBox(height: 6),
              const Text(
                'Так пишут время в ведомости: команда пришла в 14:35',
                style: TextStyle(fontSize: 11.5, color: Colors.black45),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Отмена')),
            ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Сохранить')),
          ],
        ),
      ),
    );
    final raw = ctrl.text;
    ctrl.dispose();
    if (saved != true || !mounted) return;
    if (raw.trim().isEmpty) {
      _snack('Время не изменено.');
      return;
    }
    final err = await state.recordVisitTime(
      cpId: cpId,
      teamId: team.id,
      isArrival: isArrival,
      timeLabel: raw.trim(),
      allowCorrect: true,
    );
    if (!mounted) return;
    _snack(err ?? 'Время записано: ${raw.trim()}');
  }
}
