import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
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
  bool tracking = false;
  Timer? _gpsTimer;
  LatLng? lastPos;
  int pointsCount = 0;
  String gpsStatus = "Трекер остановлен";

  @override
  void initState() {
    super.initState();
    teamId = widget.state.teams.first.id;
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final savedImei = prefs.getString('toke_rider_imei');
    final savedTeam = prefs.getString('toke_rider_team');
    if (savedImei != null) imeiCtrl.text = savedImei;
    if (savedTeam != null && widget.state.teams.any((t) => t.id == savedTeam)) {
      setState(() => teamId = savedTeam);
    }
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('toke_rider_imei', imeiCtrl.text.trim());
    if (teamId != null) await prefs.setString('toke_rider_team', teamId!);
  }

  Future<void> _toggleTracking() async {
    if (tracking) {
      _gpsTimer?.cancel();
      _gpsTimer = null;
      setState(() {
        tracking = false;
        gpsStatus = "Трекер остановлен (точек: $pointsCount)";
      });
      return;
    }

    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      setState(() => gpsStatus = "Нет разрешения на GPS");
      return;
    }

    await _saveSettings();
    setState(() {
      tracking = true;
      gpsStatus = "Запрос GPS...";
    });

    await _recordPoint();
    _gpsTimer = Timer.periodic(const Duration(seconds: 30), (_) => _recordPoint());
  }

  Future<void> _recordPoint() async {
    try {
      final pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high);
      final pt = LatLng(pos.latitude, pos.longitude);
      setState(() {
        lastPos = pt;
        pointsCount++;
        gpsStatus =
            "Точка #$pointsCount: ${pt.latitude.toStringAsFixed(5)}, ${pt.longitude.toStringAsFixed(5)}";
      });
      await widget.state.addTrackPoint(
        teamId: teamId!,
        imei: imeiCtrl.text.trim(),
        lat: pt.latitude,
        lng: pt.longitude,
      );
    } catch (e) {
      setState(() => gpsStatus = "Ошибка GPS: $e");
    }
  }

  @override
  void dispose() {
    _gpsTimer?.cancel();
    imeiCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return AnimatedBuilder(
      animation: state,
      builder: (_, __) => ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              const Expanded(
                child: Text("Режим гонщика (GPS-трекер)",
                    style:
                        TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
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
                .map((t) => DropdownMenuItem(value: t.id, child: Text(t.name)))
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
            onPressed: _toggleTracking,
            icon: Icon(tracking ? Icons.stop : Icons.play_arrow),
            label: Text(tracking ? "Остановить трекер" : "Запустить GPS-трекер"),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: tracking ? Colors.green.shade50 : Colors.grey.shade100,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                  color: tracking ? Colors.green : Colors.grey.shade300),
            ),
            child: Text(gpsStatus,
                style: const TextStyle(fontWeight: FontWeight.w500)),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: () async {
              await state.addNight(teamId!);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text("Ночёвка отмечена")));
              }
            },
            icon: const Icon(Icons.bedtime),
            label: const Text("Встали на ночёвку"),
          ),
        ],
      ),
    );
  }
}
