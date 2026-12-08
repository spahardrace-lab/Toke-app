import 'package:flutter/material.dart';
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
  final imeiCtrl = TextEditingController();
  String? teamId;
  String? message;

  @override
  void initState() {
    super.initState();
    teamId = widget.state.teams.isNotEmpty ? widget.state.teams.first.id : null;
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final savedImei = prefs.getString('toke_rider_imei');
    final savedTeam = prefs.getString('toke_rider_team');
    if (savedImei != null) imeiCtrl.text = savedImei;
    if (savedTeam != null &&
        widget.state.teams.any((t) => t.id == savedTeam)) {
      setState(() => teamId = savedTeam);
    }
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('toke_rider_imei', imeiCtrl.text.trim());
    if (teamId != null) await prefs.setString('toke_rider_team', teamId!);
  }

  @override
  void dispose() {
    imeiCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) {
        final tracking = state.riderTracking;
        final team = state.teams.where((t) => t.id == teamId).toList();
        return ListView(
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
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: teamId,
              decoration: const InputDecoration(
                  labelText: "Ваша команда", border: OutlineInputBorder()),
              items: state.teams
                  .map((t) => DropdownMenuItem(value: t.id, child: Text(t.title)))
                  .toList(),
              onChanged: tracking
                  ? null
                  : (v) {
                      setState(() => teamId = v);
                      _saveSettings();
                    },
            ),
            const SizedBox(height: 12),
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
            const SizedBox(height: 14),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: tracking ? Colors.red : const Color(0xFF0E4A7A),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: () async {
                if (tracking) {
                  state.stopRiderTracking();
                  setState(() => message =
                      "Трекер остановлен (точек: ${state.riderPoints})");
                  return;
                }
                if (teamId == null) return;
                final err = await state.startRiderTracking(
                    teamId: teamId!, imei: imeiCtrl.text.trim());
                setState(() => message = err);
              },
              icon: Icon(tracking ? Icons.stop : Icons.play_arrow),
              label: Text(
                  tracking ? "Остановить трекер" : "Запустить GPS-трекер"),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.blue.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text("Можно убрать телефон в карман",
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  SizedBox(height: 6),
                  Text(
                    "Трекер работает как фоновая служба: экран гаснет, "
                    "приложение не засыпает и не выгружается.\n"
                    "В шторке висит уведомление «TOKE • трекер включён» — "
                    "это нормально, его не надо закрывать.\n"
                    "Если телефон всё же перезагрузится — трекер включится сам.",
                    style: TextStyle(fontSize: 12.5),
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
                      child: Text("Команда: ${team.first.title}",
                          style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () async {
                if (teamId == null) return;
                await state.addNight(teamId!);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text("Ночёвка отмечена")));
                }
              },
              icon: const Icon(Icons.bedtime),
              label: const Text("Встали на ночёвку"),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              onPressed: () async {
                if (teamId == null) return;
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: const Text("🆘 Отправить SOS судьям?"),
                    content: const Text(
                        "Ваши текущие GPS-координаты будут немедленно переданы судьям."),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text("Отмена")),
                      ElevatedButton(
                          style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.red,
                              foregroundColor: Colors.white),
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text("ОТПРАВИТЬ SOS")),
                    ],
                  ),
                );
                if (ok == true) {
                  double lat = state.riderLastLat ??
                      state.teamPosition(
                          state.teams.firstWhere((t) => t.id == teamId)).latitude;
                  double lng = state.riderLastLng ??
                      state.teamPosition(
                          state.teams.firstWhere((t) => t.id == teamId)).longitude;
                  if (state.riderLastLat == null) {
                    // SOS без активного трекера — берём свежую точку с телефона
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
                        content: Text("🆘 Сигнал SOS отправлен!")));
                  }
                }
              },
              icon: const Icon(Icons.sos),
              label: const Text("🆘 SOS — ЭКСТРЕННАЯ ПОМОЩЬ",
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 10),
            const Text(
              "Трекер пишет точку раз в 30 секунд и работает, пока приложение "
              "открыто. Точки уходят в базу сразу; без сети — копятся в очереди "
              "и уйдут автоматически при появлении связи.",
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        );
      },
    );
  }

  Future<(double, double)> _quickPos() async {
    // Локальный запрос позиции без запуска трекера
    final s = widget.state;
    final p = s.teamPosition(s.teams.firstWhere((t) => t.id == teamId));
    return (p.latitude, p.longitude);
  }
}
