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
                      'От первой команды и ниже — как в печатной ведомости.',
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
        ? ['Место', '№', 'Команда', 'Зачёт', 'КП', 'Приход', 'Уход', 'Судья', 'Статус']
        : ['Место', '№', 'Команда', 'Участники', 'Зачёт', 'км', 'Отст.', 'Статус'];
    final leaderKm =
        teams.isEmpty ? 0.0 : state.kmFor(teams.first).toDouble();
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
          _gapLabel(leaderKm - state.kmFor(team).toDouble()),
          state.statusLabel(team),
        ]);
      } else {
        var firstRow = true;
        for (final cp in state.checkpoints) {
          final visit = _visitFor(team, cp.id);
          rows.add([
            // Место, номер, команда и зачёт печатаются один раз на блок:
            // раньше они повторялись в каждой строке КП и забивали лист.
            firstRow ? '${i + 1}' : '',
            firstRow ? (team.startNumber > 0 ? '${team.startNumber}' : '—') : '',
            firstRow ? team.title : '',
            firstRow ? _categoryName(team) : '',
            cp.shortName.isNotEmpty ? cp.shortName : cp.name,
            visit?.arrival ?? '—',
            visit?.departure ?? '—',
            visit == null
                ? '—'
                : (visit.departureJudge ?? visit.arrivalJudge ?? '—'),
            firstRow ? state.statusLabel(team) : '',
          ]);
          firstRow = false;
        }
      }
    }
    final widths = detailed
        ? <int, pw.TableColumnWidth>{
            0: const pw.FixedColumnWidth(32),
            1: const pw.FixedColumnWidth(30),
            2: const pw.FlexColumnWidth(1.6),
            3: const pw.FlexColumnWidth(0.9),
            4: const pw.FlexColumnWidth(1.5),
            5: const pw.FixedColumnWidth(66),
            6: const pw.FixedColumnWidth(66),
            7: const pw.FlexColumnWidth(1.1),
            8: const pw.FlexColumnWidth(1.0),
          }
        : <int, pw.TableColumnWidth>{
            0: const pw.FixedColumnWidth(36),
            1: const pw.FixedColumnWidth(36),
            2: const pw.FlexColumnWidth(1.5),
            3: const pw.FlexColumnWidth(1.7),
            4: const pw.FlexColumnWidth(0.9),
            5: const pw.FixedColumnWidth(48),
            6: const pw.FixedColumnWidth(44),
            7: const pw.FlexColumnWidth(1.0),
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
            // Первые три места — жирным: на печати сразу видно призёров.
            textStyleBuilder: (column, value, rowNum) {
              final place = (rowNum - 1).clamp(0, 999);
              final top = !detailed && place < 3;
              return pw.TextStyle(
                fontSize: detailed ? 7 : 8,
                font: top ? bold : regular,
                color: top ? const PdfColor.fromInt(0xFF0B2A4A) : null,
              );
            },
            oddRowDecoration:
                const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF4F7FA)),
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
