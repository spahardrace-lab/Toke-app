import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../data/night_stops.dart';
import '../config.dart';
import '../data/night_stops.dart';
import '../models/models.dart';
import '../state/app_state.dart';

/// Сколько КП печатать на одном альбомном листе в сводной ведомости.
/// 26 КП в один лист не влезают, поэтому лист повторяется блоками.
const int kCpsPerSheet = 12;

/// Сколько строк ночных стоянок печатать на одном листе (шапка повторяется).
const int kNightRowsPerSheet = 14;

/// Staff-only: printable standings and a detailed checkpoint protocol.
class ResultsPrintScreen extends StatefulWidget {
  final AppState state;
  const ResultsPrintScreen({super.key, required this.state});

  @override
  State<ResultsPrintScreen> createState() => _ResultsPrintScreenState();
}

class _ResultsPrintScreenState extends State<ResultsPrintScreen> {
  /// Если документ собирают без экрана (проверка вида, будущая выгрузка в файл),
  /// состояние берётся отсюда: [widget] тогда не существует.
  AppState? _stateOverride;

  /// Откуда брать данные: с экрана или из [PrintPreview].
  AppState get _st => _stateOverride ?? widget.state;

  String _category = 'all';
  bool _detailed = false;
  bool _interim = true;
  bool _busy = false;

  static const Map<String, String> _categories = {
    'all': 'Общий зачёт',
    'mix': 'Смешанный',
    'fem': 'Женский',
    'male': 'Мужской',
  };

  List<Team> _orderedTeams(AppState state) {
    final teams = state.teams
        .where((team) => _category == 'all' || team.cat == _category)
        .toList();
    teams.sort((a, b) {
      final distance = state.kmFor(b).compareTo(state.kmFor(a));
      if (distance != 0) return distance;
      return a.startNumber.compareTo(b.startNumber);
    });
    return teams;
  }

  Visit? _visitFor(Team team, int cpId) {
    for (final visit in team.visits) {
      if (visit.cpId == cpId) return visit;
    }
    return null;
  }

  String _categoryName(Team team) => _categories[team.cat] ?? 'Смешанный';

  String _timestamp(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}.${value.month.toString().padLeft(2, '0')}.${value.year} '
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')} МСК';

  String _fileSuffix() {
    final date = widget.state.moscowNow;
    final day = '${date.year}${date.month.toString().padLeft(2, '0')}${date.day.toString().padLeft(2, '0')}';
    final category = _category == 'all' ? 'all' : _category;
    return '${_detailed ? 'checkpoint_matrix' : 'results'}_${category}_$day';
  }

  int _finishedCount(List<Team> teams) =>
      teams.where((t) => t.status.startsWith('Финиш')).length;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.state,
      builder: (context, _) {
        final state = widget.state;
        final teams = _orderedTeams(state);
        final checkpoints = state.checkpoints;
        final finished = _finishedCount(teams);
        final allDone = finished >= teams.length;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              color: const Color(0xFF0B2A4A),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  const Icon(Icons.print_outlined, color: Colors.white, size: 30),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('ПЕЧАТЬ РЕЗУЛЬТАТОВ',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                        const SizedBox(height: 4),
                        Text('Сформировано ${_timestamp(state.moscowNow)}',
                            style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  // Параметры свёрнуты: на телефоне сразу виден рейтинг,
                  // а не форма настроек. Кому нужно — раскрывает.
                  Theme(
                    data: Theme.of(context)
                        .copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      key: const Key('sheet-params'),
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(bottom: 8),
                      initiallyExpanded: false,
                      title: const Text('Параметры ведомости',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                      subtitle: const Text(
                          'Зачёт, подробность, промежуточная/итоговая',
                          style: TextStyle(fontSize: 11.5)),
                      children: [
                        Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                  DropdownButtonFormField<String>(
                    value: _category,
                    decoration: const InputDecoration(labelText: 'Зачёт', border: OutlineInputBorder(), isDense: true),
                    items: _categories.entries
                        .map((entry) => DropdownMenuItem(value: entry.key, child: Text(entry.value)))
                        .toList(),
                    onChanged: _busy ? null : (value) => setState(() => _category = value ?? 'all'),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, icon: Icon(Icons.leaderboard_outlined), label: Text('Итоги')),
                      ButtonSegment(value: true, icon: Icon(Icons.fact_check_outlined), label: Text('Сводная: вход-выход')),
                    ],
                    selected: {_detailed},
                    onSelectionChanged: _busy ? null : (selection) => setState(() => _detailed = selection.first),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _detailed
                        ? 'Команды — в строку, КП — в столбцы. В клетке приход сверху, '
                            'уход снизу. Лист альбомный; КП, которые не влезли, '
                            'переносятся на следующие страницы.'
                        : 'Место, номер, команда, участники, зачёт, пройденное расстояние и статус.',
                    style: const TextStyle(color: Colors.black54, fontSize: 12),
                  ),
                  const SizedBox(height: 6),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Промежуточная ведомость',
                        style: TextStyle(fontSize: 13.5)),
                    subtitle: Text(
                      _interim
                          ? 'Для промежуточной ведомости данные берутся по состоянию на сейчас.'
                          : 'Итоговая: все команды зачёта должны быть на финише.',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    value: _interim,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _interim = v ?? true),
                  ),
                  if (!_interim && !allDone)
                    Text(
                      'Итоговая станет доступна, когда все команды зачёта на финише. '
                      'Сейчас: $finished из ${teams.length}.',
                      style: TextStyle(
                          color: Colors.orange.shade900, fontSize: 12),
                    ),
                        ]),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    FilledButton.icon(
                      onPressed: _busy ||
                              teams.isEmpty ||
                              (!_interim && !allDone)
                          ? null
                          : () => _run(_printPdf),
                      icon: const Icon(Icons.print),
                      label: const Text('Печать / PDF'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ||
                              teams.isEmpty ||
                              (!_interim && !allDone)
                          ? null
                          : () => _run(_sharePdf),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('Отправить PDF'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ||
                              teams.isEmpty ||
                              (!_interim && !allDone)
                          ? null
                          : () => _run(_shareExcel),
                      icon: const Icon(Icons.table_view_outlined),
                      label: const Text('Выгрузить Excel'),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  // Отдельный документ: ночные стоянки с координатами и картой.
                  // Его каждый вечер отдают в МЧС, к рейтингу он не относится.
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2F7FB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFCFE0EE)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Ночные стоянки • для МЧС',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14)),
                        const SizedBox(height: 2),
                        const Text(
                            'Отдельный лист: команда, ночь, время, координаты '
                            'и карта с пронумерованными точками.',
                            style: TextStyle(
                                fontSize: 11.5, color: Colors.black54)),
                        const SizedBox(height: 8),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          FilledButton.icon(
                            onPressed: _busy ? null : () => _run(_printNights),
                            icon: const Icon(Icons.night_shelter, size: 18),
                            label: const Text('Печать стоянок'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : () => _run(_shareNights),
                            icon: const Icon(Icons.picture_as_pdf_outlined,
                                size: 18),
                            label: const Text('Отправить PDF'),
                          ),
                        ]),
                      ],
                    ),
                  ),
                  if (_busy) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ],
                ]),
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    '${_categories[_category]} • ${teams.length} команд',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                      'От первой команды и ниже — как в печатной ведомости. '
                      'Сводная вход-выход печатается отдельным листом.',
                      style: TextStyle(fontSize: 11.5, color: Colors.black54)),
                  const SizedBox(height: 8),
                  if (teams.isEmpty)
                    const Text('В выбранном зачёте пока нет команд.')
                  else ...[
                    _previewHeader(),
                    for (var i = 0; i < teams.length; i++)
                      _previewRow(state, teams[i], i + 1,
                          state.kmFor(teams.first).toDouble()),
                  ],
                  if (_detailed && checkpoints.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text('В сводную ведомость войдут отметки по ${checkpoints.length} КП '
                          'для каждой команды, по ${kCpsPerSheet} КП на страницу.',
                          style: const TextStyle(color: Colors.black54, fontSize: 12)),
                    ),
                ]),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Шапка таблицы рейтинга (те же колонки, что и в файле на печать).
  Widget _previewHeader() => Container(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        decoration: const BoxDecoration(color: Color(0xFF0B2A4A)),
        child: const Row(children: [
          SizedBox(
              width: 26,
              child: Text('№',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold))),
          SizedBox(width: 8),
          Expanded(
              child: Text('Команда • зачёт • отставание • статус',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold))),
          SizedBox(width: 6),
          Text('км',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold)),
        ]),
      );

  /// Одна строка рейтинга: место от первого и ниже. Имя команды — во всю
  /// ширину, цифры второй строкой: на телефоне ничего не обрезается.
  Widget _previewRow(
      AppState state, Team team, int place, double leaderKm) {
    final km = state.kmFor(team).toDouble();
    final gap = leaderKm - km;
    final top = place <= 3;
    final badgeColor = place == 1
        ? const Color(0xFFD4AF37)
        : place == 2
            ? const Color(0xFF9AA9B8)
            : place == 3
                ? const Color(0xFFB87333)
                : const Color(0xFFE8EDF2);
    final status = state.statusLabel(team);
    // «На дистанции» — обычное состояние: в строке не показываем,
    // чтобы не обрезать важное (SOS, сход, финиш).
    final shortStatus = status.startsWith('На дистанции') ? '' : status.toLowerCase();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
      decoration: BoxDecoration(
        color: top ? const Color(0xFFF1F6FB) : null,
        border: Border(
            bottom: BorderSide(color: Colors.grey.shade300, width: 0.6)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration:
              BoxDecoration(color: badgeColor, shape: BoxShape.circle),
          child: Text('$place',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: top ? Colors.white : const Color(0xFF0B2A4A))),
        ),
        const SizedBox(width: 8),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(team.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: 2),
            Text(
                '${_categoryName(team)} • ${km.toStringAsFixed(0)} км'
                '${gap <= 0.05 ? '' : ' • +${gap.toStringAsFixed(0)}'}'
                '${shortStatus.isEmpty ? '' : ' • $shortStatus'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 10.5,
                    color: gap <= 0.05
                        ? Colors.black54
                        : const Color(0xFF8A5A00))),
          ]),
        ),
        const SizedBox(width: 6),
        Text('${km.toStringAsFixed(0)}',
            style:
                const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
      ]),
    );
  }

  /// Отставание от лидера: «—» у первой команды, иначе «+N».
  String _gapLabel(double gap) =>
      gap <= 0.05 ? '—' : '+${gap.toStringAsFixed(1)}';

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось сформировать ведомость: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Uint8List> _buildPdf() async {
    final state = _st;
    final teams = _orderedTeams(state);
    final regularData = await rootBundle.load('assets/fonts/DejaVuSans.ttf');
    final boldData = await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf');
    final regular = pw.Font.ttf(regularData);
    final bold = pw.Font.ttf(boldData);
    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      title: 'TOKE — ${_categories[_category]}',
      author: 'TOKE race staff',
    );
    final generated = _timestamp(state.moscowNow);
    if (_detailed) {
      _addMatrixPages(pdf, state, teams, generated);
    } else {
      _addSummaryPage(pdf, state, teams, generated);
    }
    return Uint8List.fromList(await pdf.save());
  }

  /// Итоговая таблица: место, команда, участники, километры, статус.
  void _addSummaryPage(
      pw.Document pdf, AppState state, List<Team> teams, String generated) {
    final headers = ['Место', '№', 'Команда', 'Участники', 'Зачёт', 'км', 'Отст.', 'Статус'];
    final leaderKm = teams.isEmpty ? 0.0 : state.kmFor(teams.first).toDouble();
    final rows = <List<String>>[];
    for (var i = 0; i < teams.length; i++) {
      final team = teams[i];
      rows.add([
        '${i + 1}',
        team.startNumber > 0 ? '${team.startNumber}' : '—',
        team.name,
        team.members.isEmpty ? '—' : team.members,
        _categoryName(team),
        state.kmFor(team).toStringAsFixed(1),
        _gapLabel(leaderKm - state.kmFor(team).toDouble()),
        state.statusLabel(team),
      ]);
    }
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.fromLTRB(22, 24, 22, 28),
      maxPages: 300,
      header: (context) => pw.Container(
        alignment: pw.Alignment.centerRight,
        padding: const pw.EdgeInsets.only(bottom: 8),
        child: pw.Text('TOKE • ${_categories[_category]} • $generated',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
      ),
      footer: (context) => pw.Container(
        alignment: pw.Alignment.centerRight,
        padding: const pw.EdgeInsets.only(top: 8),
        child: pw.Text('Страница ${context.pageNumber}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
      ),
      build: (context) => [
        pw.Text('Ведомость результатов',
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text(
          '${_categories[_category]} • ${teams.length} команд • сформировано $generated',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
        ),
        pw.SizedBox(height: 12),
        if (rows.isEmpty)
          pw.Text('В выбранном зачёте нет команд.')
        else
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: rows,
            columnWidths: <int, pw.TableColumnWidth>{
              0: const pw.FixedColumnWidth(36),
              1: const pw.FixedColumnWidth(36),
              2: const pw.FlexColumnWidth(1.5),
              3: const pw.FlexColumnWidth(1.7),
              4: const pw.FlexColumnWidth(0.9),
              5: const pw.FixedColumnWidth(48),
              6: const pw.FixedColumnWidth(44),
              7: const pw.FlexColumnWidth(1.0),
            },
            headerStyle: pw.TextStyle(
                fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF0B2A4A)),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            cellAlignment: pw.Alignment.centerLeft,
            headerAlignment: pw.Alignment.centerLeft,
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
            textStyleBuilder: (column, value, rowNum) {
              final place = (rowNum - 1).clamp(0, 999);
              final top = place < 3;
              return pw.TextStyle(
                fontSize: 8,
                fontWeight: top ? pw.FontWeight.bold : pw.FontWeight.normal,
                color: top ? const PdfColor.fromInt(0xFF0B2A4A) : null,
              );
            },
            oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF4F7FA)),
          ),
        if (rows.isNotEmpty) ...[
          pw.SizedBox(height: 18),
          pw.Text(
              'Главный судья: __________________________     '
              'Подпись: __________________     Дата: ______________',
              style: const pw.TextStyle(fontSize: 9)),
        ],
      ],
    ));
  }

  /// Сводная ведомость отметок: команды в строку, КП в столбцы.
  ///
  /// В клетке КП две строки: сверху приход, снизу уход. На финишном КП ухода
  /// нет (в гонке он не ставится) — там одна строка.
  /// 26 КП на один альбомный лист не влезают, поэтому КП режутся на группы
  /// по [kCpsPerSheet]; на каждой странице повторяются шапка и список команд.
  void _addMatrixPages(
      pw.Document pdf, AppState state, List<Team> teams, String generated) {
    final cps = state.checkpoints;
    if (cps.isEmpty || teams.isEmpty) {
      pdf.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4.landscape,
        build: (context) =>
            pw.Center(child: pw.Text('Нет данных для сводной ведомости.')),
      ));
      return;
    }

    final chunks = <List<Checkpoint>>[];
    for (var i = 0; i < cps.length; i += kCpsPerSheet) {
      chunks.add(cps.sublist(i, (i + kCpsPerSheet).clamp(0, cps.length)));
    }

    for (var chunkIndex = 0; chunkIndex < chunks.length; chunkIndex++) {
      final chunk = chunks[chunkIndex];
      final columns = <int, pw.TableColumnWidth>{
        0: const pw.FixedColumnWidth(24), // место
        1: const pw.FixedColumnWidth(20), // номер
        2: const pw.FixedColumnWidth(128), // команда
        3: const pw.FixedColumnWidth(40), // зачёт
        4: const pw.FixedColumnWidth(26), // км
      };
      // Вся свободная ширина листа делится на столбцы КП: так «Ивановский»
      // печатается целиком, без разрыва посреди слова.
      final cpWidth = (506 / chunk.length).clamp(30.0, 44.0);
      for (var i = 0; i < chunk.length; i++) {
        columns[5 + i] = pw.FixedColumnWidth(cpWidth);
      }
      columns[5 + chunk.length] = const pw.FixedColumnWidth(56); // статус

      final headerRow = pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF0B2A4A)),
        children: [
          _headCell('Место'),
          _headCell('№'),
          _headCell('Команда'),
          _headCell('Зачёт'),
          _headCell('км'),
          for (final cp in chunk)
            _headCell(
                '${cp.id}\n${cp.shortName.isNotEmpty ? cp.shortName : cp.name}',
                size: 5.6),
          _headCell('Статус'),
        ],
      );

      final tableRows = <pw.TableRow>[];
      for (var i = 0; i < teams.length; i++) {
        final team = teams[i];
        tableRows.add(pw.TableRow(
          decoration: i < 3
              ? const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF4F7FA))
              : null,
          children: [
            _cell('${i + 1}', center: true),
            _cell(team.startNumber > 0 ? '${team.startNumber}' : '—', center: true),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 1.5),
              child: pw.Text(team.title,
                  style: pw.TextStyle(
                      fontSize: 6.4,
                      fontWeight: i < 3
                          ? pw.FontWeight.bold
                          : pw.FontWeight.normal)),
            ),
            _cell(_categoryName(team), size: 5.8),
            _cell(state.kmFor(team).toStringAsFixed(0), center: true),
            for (final cp in chunk) _visitCell(_visitFor(team, cp.id), cp),
            _cell(state.statusLabel(team), size: 5.6),
          ],
        ));
      }

      pdf.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.fromLTRB(18, 22, 18, 24),
        maxPages: 60,
        header: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text(
              'СВОДНАЯ ВЕДОМОСТЬ ОТМЕТОК НА КП',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 2),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                    '${_categories[_category]} • ${teams.length} команд • '
                    'КП ${chunk.first.id}–${chunk.last.id} '
                    '(${chunkIndex + 1} из ${chunks.length}) • '
                    '${AppConfig.raceTitle}',
                    style: const pw.TextStyle(
                        fontSize: 7.5, color: PdfColors.grey800)),
                pw.Text('сформировано $generated',
                    style: const pw.TextStyle(
                        fontSize: 7.5, color: PdfColors.grey800)),
              ],
            ),
            pw.SizedBox(height: 4),
            pw.Table(
                columnWidths: columns,
                border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.4),
                children: [headerRow]),
            pw.SizedBox(height: 1),
          ],
        ),
        footer: (context) => pw.Column(
          children: [
            pw.SizedBox(height: 4),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                    'В клетке КП: сверху приход, снизу уход. «—» — отметки нет.',
                    style: const pw.TextStyle(
                        fontSize: 6.5, color: PdfColors.grey800)),
                pw.Text('Страница ${context.pageNumber}',
                    style: const pw.TextStyle(
                        fontSize: 6.5, color: PdfColors.grey800)),
              ],
            ),
            pw.SizedBox(height: 6),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Главный судья ______________________',
                    style: const pw.TextStyle(fontSize: 7.5)),
                pw.Text('Подпись ______________',
                    style: const pw.TextStyle(fontSize: 7.5)),
              ],
            ),
          ],
        ),
        build: (context) => [
          pw.Table(
              columnWidths: columns,
              border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.4),
              children: tableRows),
        ],
      ));
    }
  }

  pw.Widget _headCell(String text, {double size = 6.2}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 1.5, vertical: 2),
        child: pw.Text(text,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
                fontSize: size,
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold)),
      );

  pw.Widget _cell(String text, {double size = 6.2, bool center = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 1.5),
        child: pw.Text(text,
            textAlign: center ? pw.TextAlign.center : pw.TextAlign.left,
            style: pw.TextStyle(fontSize: size)),
      );

  /// Клетка одного КП: приход сверху, уход снизу.
  pw.Widget _visitCell(Visit? visit, Checkpoint cp) {
    final isFinish =
        _st.checkpoints.isNotEmpty && cp.id == _st.checkpoints.last.id;
    final arrival = visit?.arrival;
    final departure = visit?.departure;
    if (arrival == null && departure == null) {
      return _cell('—', center: true);
    }
    // Один текст с переводом строки, а не столбик: так высота клетки
    // считается сразу для двух строк и время не наезжает друг на друга.
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2.5, horizontal: 1),
      child: pw.RichText(
        textAlign: pw.TextAlign.center,
        text: pw.TextSpan(children: [
          pw.TextSpan(
              text: arrival ?? '—',
              style:
                  pw.TextStyle(fontSize: 6, fontWeight: pw.FontWeight.bold)),
          if (!isFinish)
            pw.TextSpan(
                text: '\n${departure ?? '—'}',
                style:
                    const pw.TextStyle(fontSize: 6, color: PdfColors.grey800)),
        ]),
      ),
    );
  }

  // ───────────── ночные стоянки: отдельный документ для МЧС ─────────────

  Future<Uint8List> _buildNightsPdf() async {
    final state = _st;
    final rows = collectNightRows(state.teams);
    final regularData = await rootBundle.load('assets/fonts/DejaVuSans.ttf');
    final boldData = await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf');
    final regular = pw.Font.ttf(regularData);
    final bold = pw.Font.ttf(boldData);
    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      title: 'TOKE — ночные стоянки',
      author: 'TOKE race staff',
    );
    final generated = _timestamp(state.moscowNow);

    // Карта рисуется из офлайн-набора тайлов: интернет не нужен.
    Uint8List? mapPng;
    if (rows.isNotEmpty) {
      mapPng = await renderNightMap(
        rows.map((r) => (lat: r.lat, lng: r.lng, number: r.number)).toList(),
        // 2× от печатных 760×396 — чтобы при увеличении карта не мылилась.
        width: 1520,
        height: 792,
      );
    }

    const margins = pw.EdgeInsets.fromLTRB(22, 22, 22, 24);

    pw.Widget headerLine(String line) => pw.Container(
          alignment: pw.Alignment.centerRight,
          padding: const pw.EdgeInsets.only(bottom: 6),
          child: pw.Text('TOKE • ночные стоянки • $line',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
        );

    pw.Widget footerLine(pw.Context context) => pw.Container(
          alignment: pw.Alignment.centerRight,
          padding: const pw.EdgeInsets.only(top: 6),
          child: pw.Text('Страница ${context.pageNumber} из ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
        );

    pw.Widget headCell(String text, {double size = 8}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: pw.Text(text,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                  fontSize: size,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.white)),
        );

    pw.Widget cell(String text,
            {double size = 8, bool bold = false, bool center = false}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: pw.Text(text,
              textAlign: center ? pw.TextAlign.center : pw.TextAlign.left,
              style: pw.TextStyle(
                  fontSize: size,
                  fontWeight:
                      bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        );

    if (rows.isEmpty) {
      pdf.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: margins,
        header: (context) => headerLine(generated),
        footer: footerLine,
        build: (context) => [
          pw.Text('НОЧНЫЕ СТОЯНКИ',
              style:
                  pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 10),
          pw.Text('Ночёвки ещё не отмечены: на экране гонщика это кнопка '
              '«Ночёвка». Как только команды отметятся, здесь появятся '
              'координаты и карта.'),
        ],
      ));
      return Uint8List.fromList(await pdf.save());
    }

    // Лист 1 — карта целиком. Заголовок в колонтитуле, иначе карта не
    // помещается и уезжает на пустую страницу.
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: margins,
      header: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Text('НОЧНЫЕ СТОЯНКИ',
              style:
                  pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 2),
          pw.Text(
              '${AppConfig.raceTitle} • стоянок: ${rows.length} • '
              'команд: ${rows.map((r) => r.team).toSet().length} • $generated',
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800)),
          pw.SizedBox(height: 4),
        ],
      ),
      footer: footerLine,
      build: (context) => [
        if (mapPng != null) ...[
          pw.Text('Карта стоянок • номера совпадают с таблицей',
              style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.Container(
            decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey500, width: 0.6)),
            child: pw.Image(pw.MemoryImage(mapPng),
                width: 760, height: 396, fit: pw.BoxFit.cover),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
              'Красный круг с номером — стоянка команды. Время и координаты — '
              'в таблице на следующих страницах. Ровный светлый фон — места, '
              'которых нет в офлайн-наборе карт.',
              style:
                  const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey800)),
        ] else
          pw.Text(
              'Карту нарисовать не удалось: в приложении нет тайлов для этих '
              'мест. Таблица с координатами — на следующей странице.',
              style: const pw.TextStyle(fontSize: 9)),
      ],
    ));

    // Дальше таблица: по [kNightRowsPerSheet] строк на лист, шапка повторяется.
    final chunks = <List<NightRow>>[];
    for (var i = 0; i < rows.length; i += kNightRowsPerSheet) {
      chunks.add(rows.sublist(i, (i + kNightRowsPerSheet).clamp(0, rows.length)));
    }

    for (var chunkIndex = 0; chunkIndex < chunks.length; chunkIndex++) {
      final chunk = chunks[chunkIndex];
      final isLast = chunkIndex == chunks.length - 1;
      pdf.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: margins,
        header: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('НОЧНЫЕ СТОЯНКИ • таблица',
                    style: pw.TextStyle(
                        fontSize: 12, fontWeight: pw.FontWeight.bold)),
                pw.Text('${AppConfig.raceTitle} • $generated',
                    style: const pw.TextStyle(
                        fontSize: 8, color: PdfColors.grey700)),
              ],
            ),
            pw.SizedBox(height: 2),
            pw.Text(
                'стоянки ${chunk.first.number}–${chunk.last.number} '
                '(${chunkIndex + 1} из ${chunks.length}) • карта — первый лист',
                style:
                    const pw.TextStyle(fontSize: 8, color: PdfColors.grey800)),
            pw.SizedBox(height: 6),
          ],
        ),
        footer: footerLine,
        build: (context) => [
          pw.Table(
            columnWidths: const <int, pw.TableColumnWidth>{
              0: pw.FixedColumnWidth(26),
              1: pw.FlexColumnWidth(1.6),
              2: pw.FlexColumnWidth(1.1),
              3: pw.FixedColumnWidth(44),
              4: pw.FixedColumnWidth(44),
              5: pw.FlexColumnWidth(1.5),
              6: pw.FlexColumnWidth(1.5),
              7: pw.FlexColumnWidth(1.5),
            },
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(
                    color: PdfColor.fromInt(0xFF0B2A4A)),
                children: [
                  headCell('№'),
                  headCell('Команда'),
                  headCell('Ночь'),
                  headCell('Приход'),
                  headCell('Уход'),
                  headCell('Широта\nградусы-минуты / доли'),
                  headCell('Долгота\nградусы-минуты / доли'),
                  headCell('Примечание'),
                ],
              ),
              for (var i = 0; i < chunk.length; i++)
                pw.TableRow(
                  decoration: i.isOdd
                      ? const pw.BoxDecoration(
                          color: PdfColor.fromInt(0xFFF4F7FA))
                      : null,
                  children: [
                    cell('${chunk[i].number}', center: true),
                    cell(chunk[i].team, bold: true),
                    cell(chunk[i].night),
                    cell(chunk[i].arrival, center: true),
                    cell(chunk[i].departure, center: true),
                    cell('${chunk[i].latDms}\n'
                        '${chunk[i].lat.toStringAsFixed(5)}'),
                    cell('${chunk[i].lngDms}\n'
                        '${chunk[i].lng.toStringAsFixed(5)}'),
                    cell(''),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 10),
          pw.Text(
              'В клетке координат: верхняя строка — градусы и минуты (так их '
              'передают голосом), нижняя — доли градуса (так их вводят в '
              'навигатор). Время московское.',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey800)),
          if (isLast) ...[
            pw.SizedBox(height: 14),
            pw.Text(
                'Дежурный штаба ____________________     '
                'Телефон ______________     '
                'Дата «___» __________ 20___ г.',
                style: const pw.TextStyle(fontSize: 9)),
          ],
        ],
      ));
    }
    return Uint8List.fromList(await pdf.save());
  }

  Future<void> _printNights() async {
    final bytes = await _buildNightsPdf();
    await Printing.layoutPdf(
      name: 'nights_${_fileSuffix()}.pdf',
      format: PdfPageFormat.a4.landscape,
      dynamicLayout: false,
      onLayout: (_) async => bytes,
    );
  }

  Future<void> _shareNights() async {
    final bytes = await _buildNightsPdf();
    await Printing.sharePdf(bytes: bytes, filename: 'nights_${_fileSuffix()}.pdf');
  }

  Future<void> _printPdf() async {
    final bytes = await _buildPdf();
    await Printing.layoutPdf(
      name: '${_fileSuffix()}.pdf',
      format: PdfPageFormat.a4.landscape,
      dynamicLayout: false,
      onLayout: (_) async => bytes,
    );
  }

  Future<void> _sharePdf() async {
    final bytes = await _buildPdf();
    await Printing.sharePdf(bytes: bytes, filename: '${_fileSuffix()}.pdf');
  }

  Future<void> _shareExcel() async {
    final state = _st;
    final teams = _orderedTeams(state);
    final workbook = xl.Excel.createExcel();
    workbook.rename('Sheet1', 'Результаты');
    final summary = workbook['Результаты'];
    final details = workbook['Отметки КП'];

    void append(xl.Sheet sheet, List<xl.CellValue?> values, {bool header = false}) {
      sheet.appendRow(values);
      if (header) {
        final row = sheet.maxRows - 1;
        for (var column = 0; column < values.length; column++) {
          sheet
              .cell(xl.CellIndex.indexByColumnRow(rowIndex: row, columnIndex: column))
              .cellStyle = xl.CellStyle(bold: true);
        }
      }
    }

    append(summary, ['Место', 'Стартовый номер', 'Команда', 'Участники', 'Зачёт', 'Пройдено, км', 'Статус']
        .map((value) => xl.TextCellValue(value)).toList(), header: true);
    for (var i = 0; i < teams.length; i++) {
      final team = teams[i];
      append(summary, [
        xl.IntCellValue(i + 1),
        team.startNumber > 0 ? xl.IntCellValue(team.startNumber) : null,
        xl.TextCellValue(team.name),
        xl.TextCellValue(team.members),
        xl.TextCellValue(_categoryName(team)),
        xl.DoubleCellValue(state.kmFor(team).toDouble()),
        xl.TextCellValue(state.statusLabel(team)),
      ]);
    }

    append(details, ['Место', 'Стартовый номер', 'Команда', 'Зачёт', 'КП', 'Км КП', 'Приход', 'Уход', 'Статус']
        .map((value) => xl.TextCellValue(value)).toList(), header: true);
    for (var i = 0; i < teams.length; i++) {
      final team = teams[i];
      for (final cp in state.checkpoints) {
        final visit = _visitFor(team, cp.id);
        append(details, [
          xl.IntCellValue(i + 1),
          team.startNumber > 0 ? xl.IntCellValue(team.startNumber) : null,
          xl.TextCellValue(team.title),
          xl.TextCellValue(_categoryName(team)),
          xl.TextCellValue(cp.name),
          xl.IntCellValue(cp.km),
          visit?.arrival == null ? null : xl.TextCellValue(visit!.arrival!),
          visit?.departure == null ? null : xl.TextCellValue(visit!.departure!),
          xl.TextCellValue(state.statusLabel(team)),
        ]);
      }
    }

    final encoded = workbook.encode();
    if (encoded == null) throw StateError('Excel-файл не сформирован');
    final filename = '${_fileSuffix()}.xlsx';
    await Share.shareXFiles(
      [
        XFile.fromData(
          Uint8List.fromList(encoded),
          name: filename,
          mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        ),
      ],
      subject: 'Ведомость TOKE — ${_categories[_category]}',
    );
  }
}


/// Собирает документы без экрана: ведомость (итоги или вход-выход) и лист
/// ночных стоянок. То же самое, что печатают кнопки «Отправить PDF»; нужно для
/// проверки вида до сборки приложения и для будущей выгрузки в файл.
class PrintPreview {
  /// Ведомость: [detailed] = true — команды в строку, КП в столбцы.
  static Future<Uint8List> race(
    AppState state, {
    bool detailed = false,
    String category = 'all',
  }) {
    final screen = _ResultsPrintScreenState()
      .._stateOverride = state
      .._detailed = detailed
      .._category = category;
    return screen._buildPdf();
  }

  /// Лист ночных стоянок с координатами и картой.
  static Future<Uint8List> nights(AppState state) {
    final screen = _ResultsPrintScreenState().._stateOverride = state;
    return screen._buildNightsPdf();
  }
}
