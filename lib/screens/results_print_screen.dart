import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';
import '../state/app_state.dart';

/// Staff-only: printable standings and a detailed checkpoint protocol.
class ResultsPrintScreen extends StatefulWidget {
  final AppState state;
  const ResultsPrintScreen({super.key, required this.state});

  @override
  State<ResultsPrintScreen> createState() => _ResultsPrintScreenState();
}

class _ResultsPrintScreenState extends State<ResultsPrintScreen> {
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
    return '${_detailed ? 'checkpoint_protocol' : 'results'}_${category}_$day';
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
                  const Text('Параметры ведомости', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  const SizedBox(height: 10),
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
                      ButtonSegment(value: true, icon: Icon(Icons.fact_check_outlined), label: Text('Подробно по КП')),
                    ],
                    selected: {_detailed},
                    onSelectionChanged: _busy ? null : (selection) => setState(() => _detailed = selection.first),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _detailed
                        ? 'Полный список отметок прихода и ухода каждой команды на каждом КП.'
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
                  const SizedBox(height: 14),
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
                  const SizedBox(height: 4),
                  const Text('Сортировка: пройденные км по убыванию; при равенстве — стартовый номер.',
                      style: TextStyle(fontSize: 11, color: Colors.black54)),
                  const Divider(),
                  if (teams.isEmpty)
                    const Text('В выбранном зачёте пока нет команд.'),
                  for (var i = 0; i < teams.length && i < 12; i++)
                    _previewRow(state, teams[i], i + 1),
                  if (teams.length > 12)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('И ещё ${teams.length - 12} команд попадут в файл.',
                          style: const TextStyle(color: Colors.black54, fontSize: 12)),
                    ),
                  if (_detailed && checkpoints.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text('В подробный протокол войдут отметки по ${checkpoints.length} КП для каждой команды.',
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

  Widget _previewRow(AppState state, Team team, int place) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          SizedBox(width: 34, child: Text('$place.', style: const TextStyle(fontWeight: FontWeight.bold))),
          Expanded(child: Text(team.title, style: const TextStyle(fontWeight: FontWeight.w600))),
          Text('${state.kmFor(team).toStringAsFixed(0)} км'),
          const SizedBox(width: 10),
          SizedBox(width: 100, child: Text(state.statusLabel(team), textAlign: TextAlign.end, overflow: TextOverflow.ellipsis)),
        ]),
      );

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
    final state = widget.state;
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
    final detailed = _detailed;
    final generated = _timestamp(state.moscowNow);
    final headers = detailed
        ? ['Место', '№', 'Команда', 'Зачёт', 'КП', 'Приход', 'Уход', 'Статус']
        : ['Место', '№', 'Команда', 'Участники', 'Зачёт', 'км', 'Статус'];
    final rows = <List<String>>[];
    for (var i = 0; i < teams.length; i++) {
      final team = teams[i];
      if (!detailed) {
        rows.add([
          '${i + 1}',
          team.startNumber > 0 ? '${team.startNumber}' : '—',
          team.name,
          team.members.isEmpty ? '—' : team.members,
          _categoryName(team),
          state.kmFor(team).toStringAsFixed(1),
          state.statusLabel(team),
        ]);
      } else {
        for (final cp in state.checkpoints) {
          final visit = _visitFor(team, cp.id);
          rows.add([
            '${i + 1}',
            team.startNumber > 0 ? '${team.startNumber}' : '—',
            team.title,
            _categoryName(team),
            cp.shortName.isNotEmpty ? cp.shortName : cp.name,
            visit?.arrival ?? '—',
            visit?.departure ?? '—',
            state.statusLabel(team),
          ]);
        }
      }
    }
    final widths = detailed
        ? <int, pw.TableColumnWidth>{
            0: const pw.FixedColumnWidth(34),
            1: const pw.FixedColumnWidth(34),
            2: const pw.FlexColumnWidth(1.7),
            3: const pw.FlexColumnWidth(1.0),
            4: const pw.FlexColumnWidth(1.6),
            5: const pw.FixedColumnWidth(72),
            6: const pw.FixedColumnWidth(72),
            7: const pw.FlexColumnWidth(1.2),
          }
        : <int, pw.TableColumnWidth>{
            0: const pw.FixedColumnWidth(36),
            1: const pw.FixedColumnWidth(36),
            2: const pw.FlexColumnWidth(1.3),
            3: const pw.FlexColumnWidth(1.8),
            4: const pw.FlexColumnWidth(0.9),
            5: const pw.FixedColumnWidth(50),
            6: const pw.FlexColumnWidth(1.0),
          };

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
        pw.Text(
          detailed ? 'Подробная ведомость отметок на КП' : 'Ведомость результатов',
          style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
        ),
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
            columnWidths: widths,
            headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF0B2A4A)),
            cellStyle: pw.TextStyle(fontSize: detailed ? 7 : 8, font: regular),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            cellAlignment: pw.Alignment.centerLeft,
            headerAlignment: pw.Alignment.centerLeft,
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
          ),
        if (!detailed) ...[
          pw.SizedBox(height: 18),
          pw.Text('Главный судья: __________________________     Подпись: __________________     Дата: ______________',
              style: const pw.TextStyle(fontSize: 9)),
        ],
      ],
    ));
    return Uint8List.fromList(await pdf.save());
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
    final state = widget.state;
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
