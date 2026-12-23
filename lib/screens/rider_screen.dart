import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config.dart';
import '../state/app_state.dart';

class RiderScreen extends StatefulWidget {
  final AppState state;
  const RiderScreen({super.key, required this.state});

  @override
  State<RiderScreen> createState() => _RiderScreenState();
}

class _RiderScreenState extends State<RiderScreen> {
  /// Удержание кнопки стопа:2 секунды — пауза, раньше — запись продолжается.
  Timer? _stopHoldTimer;
  bool _holdingStop = false;
  bool _odometerAsked = false;
  final imeiCtrl = TextEditingController();
  String? teamId;
  int memberIndex = 0;
  String? message;

  @override
  void initState() {
    super.initState();
    teamId = widget.state.teams.isNotEmpty ? widget.state.teams.first.id : null;
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final savedMember = prefs.getInt('toke_rider_member') ?? 0;
    final savedImei = prefs.getString('toke_rider_imei_$savedMember') ??
        (savedMember == 0 ? prefs.getString('toke_rider_imei') : null);
    final savedTeam = prefs.getString('toke_rider_team');
    if (savedImei != null) imeiCtrl.text = savedImei;
    final selectedMember = savedMember == 1 ? 1 : 0;
    final preferredTeam = savedTeam ?? widget.state.myTeamId;
    final selectedTeam = preferredTeam != null &&
            widget.state.teams.any((t) => t.id == preferredTeam)
        ? preferredTeam
        : teamId;
    if (mounted) {
      setState(() {
        teamId = selectedTeam;
        memberIndex = selectedMember;
      });
    }
    if (selectedTeam != null) {
      await widget.state.setMyTeam(selectedTeam);
      await widget.state.loadRiderOdometer(
          teamId: selectedTeam, memberIndex: selectedMember);
    }
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('toke_rider_imei', imeiCtrl.text.trim());
    await prefs.setString('toke_rider_imei_$memberIndex', imeiCtrl.text.trim());
    await prefs.setInt('toke_rider_member', memberIndex);
    if (teamId != null) await prefs.setString('toke_rider_team', teamId!);
  }

  Future<void> _addComment(BuildContext context, AppState state) async {
    final id = teamId;
    if (id == null) return;
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("Сообщение штабу"),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 4,
          maxLength: 300,
          decoration: const InputDecoration(
            hintText: "Что случилось (полынья, травма…)?",
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text("Отмена"),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            icon: const Icon(Icons.send),
            label: const Text("Отправить"),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || text.trim().isEmpty || !mounted) return;
    await state.sendRiderComment(
      teamId: id,
      memberIndex: memberIndex,
      comment: text,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text("Комментарий отправлен штабу (без сети сохранён в очереди)."),
      ));
    }
  }

  @override
  void dispose() {
    _stopHoldTimer?.cancel();
    imeiCtrl.dispose();
    super.dispose();
  }

  @override
  Future<void> _exportMyGpx(BuildContext context, AppState state) async {
    final id = teamId;
    if (id == null) return;
    final team = state.teams.where((t) => t.id == id).toList();
    if (team.isEmpty) return;
    final now = state.moscowNow;
    final day = DateTime(now.year, now.month, now.day);
    try {
      final result = await state.exportDailyTrackGpx(team.first, day,
          onlyMember: memberIndex);
      if (!context.mounted) return;
      if (result.pointCount == 0) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('За выбранный день GPS-точек не найдено.')));
        return;
      }
      final date = '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
      final filename = 'toke_my_track_$date.gpx';
      await Share.shareXFiles(
        [XFile.fromData(Uint8List.fromList(utf8.encode(result.gpx)),
            mimeType: 'application/gpx+xml', name: filename)],
        subject: 'GPS-трек за $date',
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Трек в GPX: ${result.pointCount} точек, ${result.kilometers.toStringAsFixed(2)} км.'),
          duration: const Duration(seconds: 5)));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось экспортировать GPX: $e')));
    }
  }

  Widget build(BuildContext context) {
    final state = widget.state;
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final tracking = state.riderTracking;
        final team = state.teams.where((t) => t.id == teamId).toList();
        if (!_odometerAsked && teamId != null) {
          // При открытии вкладки сразу показываем накопленный километраж,
          // а не 0.00 до первого запуска трекера.
          _odometerAsked = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            state.loadRiderOdometer(teamId: teamId!, memberIndex: memberIndex);
          });
        }
        return Stack(
          children: [
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
            Row(
              children: [
                const Expanded(
                  child: Text("Режим гонщика (GPS-трекер)",
                      style: TextStyle(
                          fontSize: 19, fontWeight: FontWeight.bold)),
                ),
                Chip(
                  avatar: Icon(
                    AppConfig.isOnlineEnabled
                        ? Icons.cloud_done
                        : Icons.cloud_off,
                    size: 16,
                  ),
                  label: Text("Очередь: ${state.pendingQueue.length}"),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _buildSosControl(context, state),
            const SizedBox(height: 8),
            _buildStaffNotices(context, state),
            const SizedBox(height: 12),
            Card(
              child: ExpansionTile(
                initiallyExpanded: false,
                leading: const Icon(Icons.phone_android),
                title: const Text("Настройка этого телефона"),
                subtitle: Text(team.isEmpty
                    ? "Выберите команду и участника"
                    : "${team.first.title} • участник ${memberIndex + 1}"),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                children: [
                  DropdownButtonFormField<String>(
                    value: teamId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: "Ваша команда", border: OutlineInputBorder()),
                    items: state.teams
                        .map((t) => DropdownMenuItem(value: t.id, child: Text(t.title)))
                        .toList(),
                    onChanged: tracking ? null : (v) async {
                      if (v == null) return;
                      setState(() => teamId = v);
                      await state.setMyTeam(v);
                      await _saveSettings();
                      await state.loadRiderOdometer(teamId: v, memberIndex: memberIndex);
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    value: memberIndex,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: "Участник на этом телефоне",
                        border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text("Участник 1")),
                      DropdownMenuItem(value: 1, child: Text("Участник 2")),
                    ],
                    onChanged: tracking ? null : (v) async {
                      if (v == null) return;
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setString('toke_rider_imei_$memberIndex', imeiCtrl.text.trim());
                      setState(() {
                        memberIndex = v;
                        imeiCtrl.text = prefs.getString('toke_rider_imei_$v') ?? '';
                      });
                      await _saveSettings();
                      if (teamId != null) {
                        await state.loadRiderOdometer(teamId: teamId!, memberIndex: v);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: imeiCtrl,
                    enabled: !tracking,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: "IMEI или ID устройства",
                      hintText: "Например: 861234567890123",
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => _saveSettings(),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 7),
                    child: Text(
                      "Для второго участника выберите его номер и укажите ID его телефона. GPS-точки участников учитываются отдельно.",
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            // Сам список заканчивается над липкой кнопкой, чтобы её не перекрывать.
            const SizedBox(height: 76),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE5F2FA),
                  child: Icon(Icons.route, color: Color(0xFF0E4A7A)),
                ),
                title: const Text("Пройдено по GPS",
                    style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text("Накоплено с первого запуска трекера; сохраняется после остановки и перезапуска"),
                trailing: Text(
                  "${state.riderDistanceKm.toStringAsFixed(2)} км",
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              child: ExpansionTile(
                dense: true,
                leading: const Icon(Icons.info_outline, size: 20),
                title: const Text("Как работает трекер",
                    style: TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 14)),
                subtitle: const Text(
                    "Работает с погашенным экраном; уведомление в шторке — норма",
                    style: TextStyle(fontSize: 11.5)),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      "• Можно убрать телефон в карман: экран гаснет, "
                      "приложение не засыпает и не выгружается.\n"
                      "• В шторке висит уведомление «TOKE • трекер включён» — "
                      "его не надо закрывать.\n"
                      "• Запись возобновляется автоматически, если трекер был "
                      "включён до перезапуска телефона.\n"
                      "• Запись идёт в фоне. Запись не зависит от роли и экрана.\n"
                      "• Километраж считается с начала гонки и сохраняется.",
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Без ограничений батареи'),
                        content: const Text(
                            'Android может останавливать GPS в фоне. Разрешите '
                            'приложению работать без ограничений батареи:\n\n'
                            'Настройки телефона → Приложения → TOKE → Батарея → '
                            '«Без ограничений» (или «Не ограничивать»).\n\n'
                            'После этого уведомление трекера не будет гаснуть.'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('Понятно')),
                        ],
                      ),
                    ),
                    icon: const Icon(Icons.battery_saver_outlined, size: 18),
                    label: const Text(
                        'Разрешить работу без ограничений батареи',
                        style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tracking ? Colors.green.shade50 : Colors.grey.shade100,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: tracking ? Colors.green : Colors.grey.shade300),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tracking
                        ? "Трекер работает • точек отправлено: ${state.riderPoints}"
                        : "Трекер остановлен",
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (state.riderLastLat != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                          "Последняя точка: ${state.riderLastLat!.toStringAsFixed(5)}, "
                          "${state.riderLastLng!.toStringAsFixed(5)}",
                          style: const TextStyle(fontSize: 12)),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                          'Сохранять трек: каждые '
                          '${AppConfig.riderIntervalSeconds} с'
                          ' (ускоренно ${AppConfig.riderFastIntervalSeconds} с)'
                          ' · опрос базы ${AppConfig.pollSeconds} с',
                          style: const TextStyle(fontSize: 12)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Отправлять в облако',
                          style: TextStyle(fontSize: 13)),
                      subtitle: const Text(
                          'GPS-точки уходят в базу — их видно на карте штаба',
                          style: TextStyle(fontSize: 11)),
                      value: state.uploadTrackEnabled,
                      onChanged: state.setUploadTrack,
                    ),
                  if (message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(message!,
                          style: const TextStyle(
                              fontSize: 12, color: Colors.red)),
                    ),
                  if (team.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                          "Команда: ${team.first.title} • ${state.statusLabel(team.first)}",
                          style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            OutlinedButton.icon(
              onPressed: teamId == null ? null : () => _addComment(context, state),
              icon: const Icon(Icons.comment_outlined),
              label: const Text("Сообщить штабу"),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed:
                  teamId == null ? null : () => _exportMyGpx(context, state),
              icon: const Icon(Icons.download_outlined),
              label: const Text("Скачать мой трек за день (GPX)"),
            ),
            const SizedBox(height: 8),
            const Text(
              "Без сети точки и сообщения копятся в очереди и уходят сами, "
              "как только появится связь.",
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
            // ── липкая кнопка: не надо листать вверх, чтобы управлять трекером ──
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.96),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withOpacity(.10),
                        blurRadius: 10,
                        offset: const Offset(0, -3)),
                  ],
                ),
                child: Row(
                  children: [
                    if (team.isNotEmpty) ...[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(team.first.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13)),
                            Text(
                                "У${memberIndex + 1} • ${state.riderPoints} т. • "
                                "${state.riderDistanceKm.toStringAsFixed(2)} км"
                                "${state.riderPaused && !tracking ? " • Запись на паузе" : ""}",
                                style: const TextStyle(
                                    fontSize: 11, color: Colors.black54)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    GestureDetector(
                      onLongPressStart: tracking
                          ? (_) {
                              // Удержание2 секунды = пауза (флаг riderPaused:
                              // авто-возобновления не будет). Раньше отпустили —
                              // запись продолжается.
                              setState(() => _holdingStop = true);
                              _stopHoldTimer =
                                  Timer(const Duration(seconds: 2), () {
                                _stopHoldTimer = null;
                                state.pauseRiderTracking();
                                setState(() {
                                  _holdingStop = false;
                                  message = "Трекер поставлен на паузу "
                                      "(точек: ${state.riderPoints})";
                                });
                              });
                            }
                          : null,
                      onLongPressEnd: tracking
                          ? (_) {
                              if (_stopHoldTimer != null) {
                                _stopHoldTimer!.cancel();
                                _stopHoldTimer = null;
                                setState(() => _holdingStop = false);
                              }
                            }
                          : null,
                      child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            tracking ? Colors.red : const Color(0xFF0E4A7A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 15),
                      ),
                      onPressed: () async {
                        // Стоп — не здесь: короткое касание ничего не
                        // делает, запись останавливает только удержание.
                        if (tracking) return;
                        if (teamId == null) return;
                        final err = await state.startRiderTracking(
                            teamId: teamId!,
                            imei: imeiCtrl.text.trim(),
                            memberIndex: memberIndex);
                        setState(() => message = err);
                      },
                      icon: Icon(tracking ? Icons.stop : Icons.play_arrow),
                      label: Text(
                          tracking
                              ? (_holdingStop
                                  ? "Отпустите, чтобы продолжить запись"
                                  : "Остановить трекер • удерживать 2 с")
                              : (state.riderPaused && !tracking)
                                  ? "Вернуть запись (продолжить)"
                                  : "Запустить GPS-трекер",
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13)),
                    ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSosControl(BuildContext context, AppState state) {
    final selectedTeam = state.teams.where((team) => team.id == teamId).toList();
    final sosOn = selectedTeam.isNotEmpty && selectedTeam.first.status.contains('SOS');
    if (sosOn) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.red.shade50,
          border: Border.all(color: Colors.red.shade500, width: 2),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.sos, color: Colors.red.shade800, size: 26),
            const SizedBox(width: 10),
            const Expanded(
              child: Text('SOS ПОДАН • штаб уведомлён',
                  style: TextStyle(fontWeight: FontWeight.w900, color: Colors.red)),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.red.shade900),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Снять сигнал SOS?'),
                    content: const Text('Снимайте SOS только если помощь больше не нужна. Штаб получит сообщение.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Оставить')),
                      ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('СНЯТЬ SOS')),
                    ],
                  ),
                );
                if (ok == true && teamId != null) await state.clearSos(teamId!);
              },
              child: const Text('Снять'),
            ),
          ],
        ),
      );
    }
    return SizedBox(
      width: double.infinity,
      child: _HoldToSosButton(
        compact: false,
        enabled: teamId != null,
        onHeld: () async {
          if (teamId == null || selectedTeam.isEmpty) return;
          double lat = state.riderLastLat ?? state.teamPosition(selectedTeam.first).latitude;
          double lng = state.riderLastLng ?? state.teamPosition(selectedTeam.first).longitude;
          if (state.riderLastLat == null) {
            try {
              final pos = await _quickPos();
              lat = pos.$1;
              lng = pos.$2;
            } catch (_) {}
          }
          await state.sendSos(teamId: teamId!, lat: lat, lng: lng);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              backgroundColor: Colors.red,
              content: Text('🆘 Сигнал SOS отправлен!'),
            ));
          }
        },
      ),
    );
  }

  Widget _buildStaffNotices(BuildContext context, AppState state) {
    if (teamId == null) return const SizedBox.shrink();
    final notices = state.noticesForTeam(teamId!);
    if (notices.isEmpty) return const SizedBox.shrink();
    final pendingUrgent = notices.where((notice) =>
        notice.urgent && !state.noticeAcknowledged(notice.id, teamId!)).toList();
    final allUrgent = notices.where((notice) => notice.urgent).toList();
    final regular = notices.where((notice) => !notice.urgent).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final notice in pendingUrgent)
          Card(
            color: Colors.red.shade50,
            shape: RoundedRectangleBorder(
                side: BorderSide(color: Colors.red.shade400, width: 2),
                borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(Icons.notification_important, color: Colors.red.shade800),
                    const SizedBox(width: 8),
                    Expanded(child: Text('СРОЧНОЕ СООБЩЕНИЕ ШТАБА • ${notice.timeLabel}',
                        style: TextStyle(fontWeight: FontWeight.w900, color: Colors.red.shade900))),
                  ]),
                  const SizedBox(height: 8),
                  Text(notice.text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade800, foregroundColor: Colors.white),
                      onPressed: () async {
                        final ok = await state.acknowledgeStaffNotice(
                            messageId: notice.id, teamId: teamId!);
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(ok ? 'Штаб получил подтверждение.' : 'Не удалось отправить подтверждение.')));
                      },
                      icon: const Icon(Icons.done_all),
                      label: const Text('ПРИНЯЛ • ПОДТВЕРДИТЬ'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (allUrgent.where((notice) =>
                state.noticeAcknowledged(notice.id, teamId!)).isNotEmpty || regular.isNotEmpty)
          Card(
            child: ExpansionTile(
              leading: const Icon(Icons.campaign_outlined),
              title: Text('Сообщения штаба (${notices.length})'),
              children: [
                for (final notice in notices.take(20))
                  ListTile(
                    dense: true,
                    leading: Icon(
                      notice.urgent ? Icons.priority_high : Icons.info_outline,
                      color: notice.urgent ? Colors.deepOrange : Colors.blueGrey,
                    ),
                    title: Text(notice.urgent ? 'СРОЧНО • ${notice.timeLabel}' : notice.timeLabel),
                    subtitle: Text(notice.text),
                    trailing: notice.urgent
                        ? Icon(state.noticeAcknowledged(notice.id, teamId!) ? Icons.check_circle : Icons.mark_email_unread,
                            color: state.noticeAcknowledged(notice.id, teamId!) ? Colors.green : Colors.red)
                        : null,
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Future<(double, double)> _quickPos() async {
    // Локальный запрос позиции без запуска трекера
    final s = widget.state;
    final p = s.teamPosition(s.teams.firstWhere((t) => t.id == teamId));
    return (p.latitude, p.longitude);
  }
}


/// Кнопка SOS, которую нужно УДЕРЖИВАТЬ 2 секунды.
/// Случайное касание в перчатке не отправит ложный сигнал.
class _HoldToSosButton extends StatefulWidget {
  final bool enabled;
  final bool compact;
  final Future<void> Function() onHeld;
  const _HoldToSosButton({required this.enabled, required this.onHeld, this.compact = false});

  @override
  State<_HoldToSosButton> createState() => _HoldToSosButtonState();
}

class _HoldToSosButtonState extends State<_HoldToSosButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2000));
  bool _done = false;

  @override
  void initState() {
    super.initState();
    // слушатель ставим один раз: иначе каждая попытка добавляла новый
    _c.addStatusListener(_onStatus);
  }

  Future<void> _onStatus(AnimationStatus st) async {
    if (st != AnimationStatus.completed || _done) return;
    _done = true;
    await widget.onHeld();
    if (mounted) {
      _done = false;
      _c.reset();
    }
  }

  @override
  void dispose() {
    _c.removeStatusListener(_onStatus);
    _c.dispose();
    super.dispose();
  }

  void _start() {
    if (!widget.enabled || _done) return;
    _c.forward(from: 0);
  }

  void _cancel() {
    if (_done) return;
    _c.reset();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _start(),
      onTapUp: (_) => _cancel(),
      onTapCancel: _cancel,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final p = _c.value;
          return Container(
            height: widget.compact ? 38 : 56,
            decoration: BoxDecoration(
              color: Color.lerp(
                  Colors.red.shade300, Colors.red.shade900, p),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Stack(
              children: [
                // заполнение по мере удержания
                FractionallySizedBox(
                  widthFactor: p,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.22),
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.sos, color: Colors.white, size: widget.compact ? 16 : 20),
                      SizedBox(width: widget.compact ? 4 : 8),
                      Text(
                        p > 0
                            ? "ДЕРЖИТЕ… ${(2 - 2 * p).toStringAsFixed(1)} с"
                            : "SOS • удерживать 2 с",
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: widget.compact ? 11 : 14),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
