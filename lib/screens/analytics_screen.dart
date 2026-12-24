import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../models/models.dart';

/// ШТАБ: максимум данных для организатора на компьютере.
/// Скорости, переходы, отставания, лучшие результаты, подозрительные команды.
class AnalyticsScreen extends StatefulWidget {
  final AppState state;

  /// true = публичный режим для зрителей: только рекорды, без служебного.
  final bool recordsOnly;
  const AnalyticsScreen({super.key, required this.state, this.recordsOnly = false});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  int? _view;
  int get view => _view ?? _startView;
  set view(int v) => _view = v;
  int get _startView => widget.recordsOnly ? 4 : 0;

  /// Зачёт: all — общий, fem — женские, mix — смешанные, male — мужские.
  String cat = 'all';

  /// Второй зачёт для сравнения (null — сравнение выключено).
  String? catB;

  static const catLabels = {
    'all': 'Общий зачёт',
    'mix': 'Смешанные',
    'fem': 'Женские',
    'male': 'Мужские',
  };
  static const catColors = {
    'all': Color(0xFF0E4A7A),
    'mix': Color(0xFF8338EC),
    'fem': Color(0xFFC2185B),
    'male': Color(0xFF0A7AB8),
  };
  static const catShort = {
    'all': 'общий',
    'mix': 'смеш',
    'fem': 'жен',
    'male': 'муж',
  };

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final stats = state.teams.map((t) => state.statsFor(t)).toList()
          ..sort((a, b) => b.kmDone.compareTo(a.kmDone));
        final alerts = stats
            .where((s) =>
                s.isStale || s.status.contains('SOS') || s.suspiciousLegs.isNotEmpty)
            .toList();

        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            // ── сводка гонки ──
            Card(
              color: const Color(0xFF0B2A4A),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.recordsOnly
                            ? "ГОНКА • рекорды и переходы"
                            : "ШТАБ • полная картина гонки",
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16)),
                    const SizedBox(height: 6),
                    Text(
                        "${state.nowLabel} • команд на дистанции: "
                        "${state.teams.where((t) => !t.status.startsWith('Финиш') && !state.isWithdrawn(t)).length}"
                        " из ${stats.length}",
                        style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                    if (alerts.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      // Не просто надпись: тап открывает список тревог.
                      InkWell(
                        key: const Key('alerts-shortcut'),
                        onTap: () => setState(() => view = 3),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.warning_amber_rounded,
                                size: 16, color: Colors.orange.shade300),
                            const SizedBox(width: 4),
                            Text("проверьте: ${alerts.length} →",
                                style: TextStyle(
                                    color: Colors.orange.shade300,
                                    fontWeight: FontWeight.bold)),
                          ]),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Пять подписей на 360 px не влезали в SegmentedButton —
            // «Сводка» и «Тревоги» резались по буквам. Чипы переносятся
            // на вторую строку и показывают текст целиком.
            _viewTabs(alerts.length),
            const SizedBox(height: 12),
            if (view == 4) ..._protocol(state),
            if (view == 0) ..._summary(stats),
            if (view == 1) ..._legs(state),
            if (view == 2) ..._records(state, stats),
            if (view == 3 && !widget.recordsOnly) ..._alerts(alerts),
          ],
        );
      },
    );
  }

  /// Вкладки «Графика» чипами: подписи не обрезаются, перенос — в две строки.
  Widget _viewTabs(int alertsCount) {
    final items = widget.recordsOnly
        ? const [
            (4, "Итоги"),
            (2, "Рекорды"),
            (1, "Переходы"),
            (0, "Кто где"),
          ]
        : [
            (4, "Итоги"),
            (0, "Сводка"),
            (1, "Переходы"),
            (2, "Рекорды"),
            (3, alertsCount > 0 ? "Тревоги ($alertsCount)" : "Тревоги"),
          ];
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final item in items)
          ChoiceChip(
            key: Key('view-tab-${item.$1}'),
            label: Text(item.$2),
            selected: view == item.$1,
            showCheckmark: false,
            labelStyle: TextStyle(
              fontSize: 12.5,
              fontWeight: view == item.$1 ? FontWeight.bold : FontWeight.w500,
              color: item.$1 == 3 && alertsCount > 0
                  ? const Color(0xFF8A4B00)
                  : null,
            ),
            selectedColor: item.$1 == 3 && alertsCount > 0
                ? const Color(0xFFFFE0B2)
                : null,
            onSelected: (_) => setState(() => view = item.$1),
          ),
      ],
    );
  }

  // ───────────────────────── сводка ─────────────────────────
  List<Widget> _summary(List<TeamStats> stats) {
    final speedScale = stats.fold<double>(30, (scale, s) =>
        s.avgSpeed > scale ? s.avgSpeed : scale);
    final list = <Widget>[
      _head("Скорость и положение"),
      _rowHeader(['Команда', 'км', 'ср.', 'приб.', 'КП']),
    ];
    for (final s in stats) {
      list.add(Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
        child: Row(children: [
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.title,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(s.status,
                    style: TextStyle(
                        fontSize: 11,
                        color: s.status.contains('SOS')
                            ? Colors.red
                            : Colors.black54)),
              ],
            ),
          ),
          _cell("${s.kmDone}/${s.totalKm.toStringAsFixed(0)}", flex: 2),
          _cell("${s.avgSpeed.toStringAsFixed(1)}", flex: 2),
          _cell(
              s.etaHours == null ? '—' : "${s.etaHours!.toStringAsFixed(1)} ч",
              flex: 2,
              color: s.etaHours == null ? Colors.black45 : null),
          _cell("${s.cpDone}", flex: 1),
        ]),
      ));
    }
    list.add(const SizedBox(height: 16));
    list.add(_head("Средняя скорость в движении, км/ч"));
    for (final s in stats) {
      list.add(_bar(s.title, s.avgSpeed, speedScale,
          color: const Color(0xFF0E4A7A),
          labelRight: s.avgSpeed.toStringAsFixed(1)));
    }
    list.add(const SizedBox(height: 14));
    list.add(_head("Лучший переход у команды"));
    for (final s in stats) {
      list.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Expanded(
              flex: 3,
              child: Text(s.title,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(
              flex: 4,
              child: Text(
                  "${s.bestLegSpeed.toStringAsFixed(1)} км/ч\n${s.bestLegName}",
                  style: const TextStyle(fontSize: 12, color: Colors.black87))),
        ]),
      ));
    }
    return list;
  }

  // ───────────────────────── переходы ─────────────────────────
  List<Widget> _legs(AppState state) {
    final out = <Widget>[_head("Время на переходах между КП")];
    final owners = state.bestLegOwners();
    for (final t in state.teams) {
      final legs = state.legsOf(t);
      if (legs.isEmpty) continue;
      out.add(Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(t.title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
      ));
      for (final l in legs) {
        final best = owners[l.toCpId] == t.title;
        out.add(Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: best ? Colors.green.shade50 : Colors.white,
            border: Border.all(
                color: best ? Colors.green : Colors.grey.shade300),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("${l.fromName} → ${l.toName}",
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(
                      "${l.km.toStringAsFixed(0)} км • ${_hms(l.hours)}",
                      style: const TextStyle(
                          fontSize: 11.5, color: Colors.black54)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text("${l.speed.toStringAsFixed(1)} км/ч",
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: best
                            ? Colors.green.shade800
                            : const Color(0xFF0E4A7A))),
                if (best)
                  Text("лучшее время",
                      style: TextStyle(
                          fontSize: 10.5, color: Colors.green.shade800)),
              ],
            ),
          ]),
        ));
      }
    }
    return out;
  }

  // ───────────────────────── рекорды ─────────────────────────
  List<Widget> _records(AppState state, List<TeamStats> stats) {
    final stops = state.fastestCpStops();
    final fastest = [...stats]..sort((a, b) => b.bestLegSpeed.compareTo(a.bestLegSpeed));
    final lead = stats.isEmpty ? null : stats.first;

    return [
      _head("Лучшая скорость на переходе"),
      for (final s in fastest.take(5))
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.speed, color: Color(0xFF0E4A7A)),
          title: Text(s.title),
          subtitle: Text(s.bestLegName, style: const TextStyle(fontSize: 11.5)),
          trailing: Text("${s.bestLegSpeed.toStringAsFixed(1)} км/ч",
              style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      const SizedBox(height: 12),
      _head("Самая короткая стоянка на КП"),
      if (stops.isEmpty)
        const Text("Пока нет пар приход-уход",
            style: TextStyle(fontSize: 12, color: Colors.black54)),
      for (final e in stops.take(8))
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.timer_outlined, color: Color(0xFF0E4A7A)),
          title: Text(e.key),
          trailing: Text(_hms(e.value / 60),
              style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      const SizedBox(height: 12),
      _head("Лидер гонки"),
      if (lead != null)
        Card(
          color: Colors.green.shade50,
          child: ListTile(
            leading: const Icon(Icons.emoji_events, color: Colors.green),
            title: Text(lead.title,
                style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(
                "${lead.kmDone} км из ${lead.totalKm.toStringAsFixed(0)} • "
                "средняя ${lead.avgSpeed.toStringAsFixed(1)} км/ч"),
          ),
        ),
    ];
  }


  // ───────────────────────── протоколы награждения ─────────────────────────
  List<Widget> _protocol(AppState state) {
    final sorted = [...state.teams]..sort((a, b) {
      final km = state.kmFor(b).compareTo(state.kmFor(a));
      if (km != 0) return km;
      return a.startNumber.compareTo(b.startNumber);
    });
    final allPlaces = <String, int>{};
    for (var i = 0; i < sorted.length; i++) {
      allPlaces[sorted[i].id] = i + 1;
    }
    final inCat = cat == 'all'
        ? sorted
        : sorted.where((t) => t.cat == cat).toList();
    final catPlaces = <String, int>{};
    for (var i = 0; i < inCat.length; i++) {
      catPlaces[inCat[i].id] = i + 1;
    }
    final compared = catB == null
        ? <Team>[]
        : (catB == 'all'
            ? sorted
            : sorted.where((t) => t.cat == catB).toList());
    final comparedPlaces = <String, int>{};
    for (var i = 0; i < compared.length; i++) {
      comparedPlaces[compared[i].id] = i + 1;
    }

    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('ИТОГИ ПО ЗАЧЁТАМ',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
            const SizedBox(height: 3),
            const Text('Общий протокол включает все команды. Отдельные категории — для награждения.',
                style: TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final key in ['all', 'mix', 'fem', 'male'])
                ChoiceChip(
                  label: Text('${catLabels[key]}${key == 'all' ? '' : ' (${state.countInCat(key!)})'}'),
                  selected: cat == key,
                  selectedColor: catColors[key]!.withOpacity(.18),
                  onSelected: (_) => setState(() => cat = key),
                ),
            ]),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(catLabels[cat] ?? 'Зачёт',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900,
                    color: catColors[cat])),
            Text(cat == 'all'
                ? '${inCat.length} команд • абсолютный зачёт'
                : '${inCat.length} команд • место в общем зачёте указано в скобках',
                style: const TextStyle(fontSize: 11, color: Colors.black54)),
            const SizedBox(height: 8),
            if (inCat.isEmpty)
              const Text('В этой категории пока нет команд.'),
            for (var i = 0; i < inCat.length; i++)
              _protocolRow(state, inCat[i], catPlaces[inCat[i].id]!, allPlaces[inCat[i].id]!),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('СРАВНИТЬ ЗАЧЁТЫ',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
            const Text('Покажем рядом места команды в двух протоколах.',
                style: TextStyle(fontSize: 11, color: Colors.black54)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final key in ['all', 'mix', 'fem', 'male'])
                ChoiceChip(
                  label: Text(catShort[key]!),
                  selected: catB == key,
                  onSelected: (_) => setState(() => catB = catB == key ? null : key),
                ),
            ]),
            const SizedBox(height: 8),
            if (catB == null)
              const Text('Выберите второй зачёт для сравнения.',
                  style: TextStyle(fontSize: 12, color: Colors.black54))
            else ...[
              Row(children: [
                const Expanded(child: Text('Команда', style: TextStyle(fontWeight: FontWeight.bold))),
                SizedBox(width: 74, child: Text(catLabels[cat]!, textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
                const SizedBox(width: 20, child: Text('→', textAlign: TextAlign.center)),
                SizedBox(width: 74, child: Text(catLabels[catB]!, textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
              ]),
              const Divider(height: 12),
              for (final t in sorted)
                if (catPlaces.containsKey(t.id) || comparedPlaces.containsKey(t.id))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(children: [
                      Expanded(child: Text(t.title, overflow: TextOverflow.ellipsis)),
                      SizedBox(width: 74, child: Text(catPlaces[t.id]?.toString() ?? '—', textAlign: TextAlign.center)),
                      const SizedBox(width: 20, child: Text('→', textAlign: TextAlign.center)),
                      SizedBox(width: 74, child: Text(comparedPlaces[t.id]?.toString() ?? '—', textAlign: TextAlign.center)),
                    ]),
                  ),
            ],
          ]),
        ),
      ),
    ];
  }

  Widget _protocolRow(AppState state, Team team, int place, int overall) {
    final medalColor = place == 1
        ? const Color(0xFFD9A21B)
        : place == 2
            ? const Color(0xFF8A98A6)
            : place == 3
                ? const Color(0xFFB87443)
                : const Color(0xFF0E4A7A);
    final categoryLabel = catLabels[team.cat] ?? 'Смешанные';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE7EDF3)))),
      child: Row(children: [
        CircleAvatar(radius: 13, backgroundColor: medalColor,
            child: Text('$place', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold))),
        const SizedBox(width: 9),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(team.title, style: const TextStyle(fontWeight: FontWeight.w700)),
          Text('$categoryLabel • ${state.statusLabel(team)}', style: const TextStyle(fontSize: 10.5, color: Colors.black54), maxLines: 1, overflow: TextOverflow.ellipsis),
        ])),
        const SizedBox(width: 5),
        Text('${state.kmFor(team).toStringAsFixed(0)} км', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        if (cat != 'all') ...[
          const SizedBox(width: 8),
          Text('($overall)', style: const TextStyle(fontSize: 12, color: Colors.black54)),
        ],
      ]),
    );
  }

  // ───────────────────────── тревоги ─────────────────────────
  List<Widget> _alerts(List<TeamStats> alerts) {
    if (alerts.isEmpty) {
      return [
        const SizedBox(height: 30),
        const Icon(Icons.verified, size: 48, color: Colors.green),
        const SizedBox(height: 10),
        const Text("Все команды на связи, сигналов SOS нет",
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.bold)),
      ];
    }
    return [
      _head("Требуют вмешательства штаба"),
      for (final s in alerts)
        Card(
          color: s.status.contains('SOS') ? Colors.red.shade50 : Colors.orange.shade50,
          child: ListTile(
            leading: Icon(
                s.status.contains('SOS') ? Icons.sos : Icons.hourglass_bottom,
                color: s.status.contains('SOS') ? Colors.red : Colors.orange.shade900),
            title: Text(s.title, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(
              [
                if (s.status.contains('SOS'))
                  "🆘 Сигнал SOS — нужно связаться с командой"
                else if (s.isStale)
                  "Нет данных ${s.lastSeenHoursAgo.toStringAsFixed(1)} ч "
                      "(последнее: ${s.lastSeen})",
                if (s.suspiciousLegs.isNotEmpty)
                  "⚠ Проверьте время отметок: ${s.suspiciousLegs.join('; ')}",
              ].join('\n'),
            ),
            trailing: Text("${s.kmDone} км",
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ),
    ];
  }

  // ───────────────────────── мелкие виджеты ─────────────────────────
  Widget _head(String s) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(s,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
      );

  Widget _rowHeader(List<String> cells) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Expanded(flex: 4, child: Text(cells[0], style: _hdr)),
          for (var i = 1; i < cells.length; i++)
            _cell(cells[i], flex: i == 1 ? 2 : (i == 4 ? 1 : 2), header: true),
        ]),
      );

  static const _hdr = TextStyle(fontSize: 11, color: Colors.black54);

  Widget _cell(String s, {int flex = 1, Color? color, bool header = false}) =>
      Expanded(
        flex: flex,
        child: Text(s,
            textAlign: TextAlign.center,
            style: header
                ? _hdr
                : TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                    color: color)),
      );

  Widget _bar(String label, double value, double max,
      {Color color = Colors.blueGrey, String? labelRight}) {
    final f = max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        SizedBox(
            width: 130,
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12))),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: f,
              minHeight: 12,
              backgroundColor: Colors.grey.shade200,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
        ),
        SizedBox(
            width: 62,
            child: Text(labelRight ?? value.toStringAsFixed(1),
                textAlign: TextAlign.right,
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.bold))),
      ]),
    );
  }

  String _hms(double hours) {
    final total = (hours * 60).round();
    final h = total ~/ 60;
    final m = total % 60;
    return h > 0 ? "$h ч $m мин" : "$m мин";
  }
}
