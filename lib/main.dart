import 'dart:async';

import 'package:flutter/material.dart';
import 'config.dart';
import 'state/app_state.dart';
import 'screens/map_screen.dart';
import 'screens/table_screen.dart';
import 'screens/bars_screen.dart';
import 'screens/judge_screen.dart';
import 'screens/rider_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/analytics_screen.dart';
import 'screens/my_team_screen.dart';
import 'screens/login_screen.dart';

void main() => runApp(const TokeApp());

class TokeApp extends StatefulWidget {
  const TokeApp({super.key});
  @override
  State<TokeApp> createState() => _TokeAppState();
}

class _TokeAppState extends State<TokeApp> {
  final state = AppState();
  int tab = 0;
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    // тикающие часы в шапке: видно, что время идёт и оно московское
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    state.dispose();
    super.dispose();
  }

  /// Набор экранов и подписей зависит от роли устройства.
  /// Гонщик видит только своё, судья — свой КП, штаб — всё, зритель — общую картину.
  List<Widget> _pages(AppRole r) => switch (r) {
        AppRole.rider => [
            MyTeamScreen(state: state),
            MapScreen(state: state),
            TableScreen(state: state),
            RiderScreen(state: state),
            SettingsScreen(state: state),
          ],
        AppRole.judge => [
            MapScreen(state: state),
            TableScreen(state: state),
            JudgeScreen(state: state),
          ],
        AppRole.staff => [
            MapScreen(state: state),
            TableScreen(state: state),
            BarsScreen(state: state),
            AnalyticsScreen(state: state),
            JudgeScreen(state: state),
            SettingsScreen(state: state),
          ],
        AppRole.spectator => [
            MapScreen(state: state),
            TableScreen(state: state),
            BarsScreen(state: state),
            AnalyticsScreen(state: state, recordsOnly: true),
          ],
      };

  List<BottomNavigationBarItem> _items(AppRole r) => switch (r) {
        AppRole.rider => const [
            BottomNavigationBarItem(
                icon: Icon(Icons.my_location), label: "Моя команда"),
            BottomNavigationBarItem(icon: Icon(Icons.map), label: "Карта"),
            BottomNavigationBarItem(
                icon: Icon(Icons.table_chart), label: "Таблица"),
            BottomNavigationBarItem(
                icon: Icon(Icons.sensors), label: "Трекер"),
            BottomNavigationBarItem(
                icon: Icon(Icons.settings), label: "Настройки"),
          ],
        AppRole.judge => const [
            BottomNavigationBarItem(icon: Icon(Icons.map), label: "Карта"),
            BottomNavigationBarItem(
                icon: Icon(Icons.table_chart), label: "Таблица"),
            BottomNavigationBarItem(icon: Icon(Icons.gavel), label: "Судья"),
          ],
        AppRole.staff => const [
            BottomNavigationBarItem(icon: Icon(Icons.map), label: "Карта"),
            BottomNavigationBarItem(
                icon: Icon(Icons.table_chart), label: "Таблица"),
            BottomNavigationBarItem(
                icon: Icon(Icons.bar_chart), label: "График"),
            BottomNavigationBarItem(
                icon: Icon(Icons.dashboard), label: "Штаб"),
            BottomNavigationBarItem(icon: Icon(Icons.gavel), label: "Судья"),
            BottomNavigationBarItem(
                icon: Icon(Icons.settings), label: "Настройки"),
          ],
        AppRole.spectator => const [
            BottomNavigationBarItem(icon: Icon(Icons.map), label: "Карта"),
            BottomNavigationBarItem(
                icon: Icon(Icons.table_chart), label: "Таблица"),
            BottomNavigationBarItem(
                icon: Icon(Icons.bar_chart), label: "График"),
            BottomNavigationBarItem(
                icon: Icon(Icons.emoji_events), label: "Рекорды"),
          ],
      };

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: "ТОКЕ — Trans-Onego Kite Enduro",
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0E4A7A)),
        scaffoldBackgroundColor: const Color(0xFFEEF3F8),
      ),
      home: AnimatedBuilder(
        animation: state,
        builder: (_, __) {
          if (state.needsLogin) {
            return LoginScreen(state: state);
          }
          final pages = _pages(state.role);
          final idx = tab.clamp(0, pages.length - 1);
          return Scaffold(
            appBar: AppBar(
              centerTitle: false,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text("ТОКЕ • Trans-Onego Kite Enduro",
                      style: TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16)),
                  Row(children: [
                    Text("v${AppConfig.appVersion}",
                        style: const TextStyle(
                            fontSize: 11, color: Colors.white70)),
                    const SizedBox(width: 8),
                    // Отпечаток сборки: сразу видно, какой main.dart стоит
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                          color: Colors.amber.shade600,
                          borderRadius: BorderRadius.circular(3)),
                      child: Text(AppConfig.buildStamp,
                          style: const TextStyle(
                              fontSize: 9.5,
                              color: Colors.black,
                              fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text("${state.role.label}",
                          style: const TextStyle(
                              fontSize: 10.5,
                              color: Colors.white,
                              fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 8),
                    // московское время, независимо от пояса телефона
                    Text("МСК ${state.moscowNowFull}",
                        style: const TextStyle(
                            fontSize: 10.5,
                            color: Colors.white,
                            fontWeight: FontWeight.bold)),
                  ]),
                ],
              ),
              backgroundColor: const Color(0xFF0B2A4A),
              foregroundColor: Colors.white,
              actions: [
                TextButton.icon(
                  style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10)),
                  onPressed: () => _logout(context),
                  icon: const Icon(Icons.switch_account, size: 18),
                  label: Text("Выход",
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            body: IndexedStack(index: idx, children: pages),
            bottomNavigationBar: BottomNavigationBar(
              currentIndex: idx,
              onTap: (i) => setState(() => tab = i),
              type: BottomNavigationBarType.fixed,
              selectedFontSize: 10,
              unselectedFontSize: 10,
              items: _items(state.role),
            ),
          );
        },
      ),
    );
  }

  Future<void> _logout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Выйти из приложения?"),
        content: const Text(
            "Понадобится снова выбрать роль и ввести пароль. "
            "Локальные данные и очередь отправки сохранятся."),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text("Отмена")),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text("Выйти")),
        ],
      ),
    );
    if (ok == true) await state.logout();
  }

  Future<void> _pickRole(BuildContext context) async {
    await showDialog<AppRole>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text("Роль этого устройства"),
        children: [
          for (final role in AppRole.values)
            SimpleDialogOption(
              onPressed: () {
                // сначала меняем роль, потом закрываем — так не зависит
                // от того, что вернёт Navigator
                state.setRole(role);
                if (mounted) setState(() => tab = 0);
                Navigator.pop(ctx);
              },
              child: Row(children: [
                Icon(role.icon,
                    color: role == state.role
                        ? const Color(0xFF0E4A7A)
                        : Colors.black45),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(role.label,
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: role == state.role
                                  ? const Color(0xFF0E4A7A)
                                  : Colors.black87)),
                      Text(role.hint,
                          style: const TextStyle(
                              fontSize: 11.5, color: Colors.black54)),
                    ],
                  ),
                ),
                if (role == state.role)
                  const Icon(Icons.check, size: 18, color: Color(0xFF0E4A7A)),
              ]),
            ),
        ],
      ),
    );
  }
}
