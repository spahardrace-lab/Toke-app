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
  int? tab; // null означает стартовый экран, выбранный для текущей роли.

  @override
  void dispose() {
    state.dispose();
    super.dispose();
  }

  /// Набор экранов и подписей зависит от роли устройства.
  /// Гонщик видит только своё, судья — свой КП, штаб — всё, зритель — общую картину.
  List<Widget> _pages(AppRole r, int activeTab) => switch (r) {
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
            JudgeScreen(state: state, isActive: activeTab == 2),
          ],
        AppRole.staff => [
            MapScreen(state: state),
            TableScreen(state: state),
            BarsScreen(state: state),
            AnalyticsScreen(state: state),
            JudgeScreen(state: state, isActive: activeTab == 4),
            SettingsScreen(state: state),
          ],
        AppRole.spectator => [
            MapScreen(state: state),
            TableScreen(state: state),
            BarsScreen(state: state),
            AnalyticsScreen(state: state, recordsOnly: true),
          ],
      };

  List<NavigationDestination> _destinations(AppRole r) => switch (r) {
        AppRole.rider => const [
            NavigationDestination(icon: Icon(Icons.my_location), label: "Моя команда"),
            NavigationDestination(icon: Icon(Icons.map_outlined), label: "Карта"),
            NavigationDestination(icon: Icon(Icons.table_chart_outlined), label: "Таблица"),
            NavigationDestination(icon: Icon(Icons.sensors), label: "Трекер"),
            NavigationDestination(icon: Icon(Icons.settings_outlined), label: "Настройки"),
          ],
        AppRole.judge => const [
            NavigationDestination(icon: Icon(Icons.map_outlined), label: "Карта"),
            NavigationDestination(icon: Icon(Icons.table_chart_outlined), label: "Таблица"),
            NavigationDestination(icon: Icon(Icons.gavel), label: "Судья"),
          ],
        AppRole.staff => const [
            NavigationDestination(icon: Icon(Icons.map_outlined), label: "Карта"),
            NavigationDestination(icon: Icon(Icons.table_chart_outlined), label: "Таблица"),
            NavigationDestination(icon: Icon(Icons.bar_chart), label: "График"),
            NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: "Штаб"),
            NavigationDestination(icon: Icon(Icons.gavel), label: "Судья"),
            NavigationDestination(icon: Icon(Icons.settings_outlined), label: "Настройки"),
          ],
        AppRole.spectator => const [
            NavigationDestination(icon: Icon(Icons.map_outlined), label: "Карта"),
            NavigationDestination(icon: Icon(Icons.table_chart_outlined), label: "Таблица"),
            NavigationDestination(icon: Icon(Icons.bar_chart), label: "График"),
            NavigationDestination(icon: Icon(Icons.emoji_events_outlined), label: "Рекорды"),
          ],
      };

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: "ТОКЕ — Trans-Onego Kite Enduro",
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0B2A4A),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF3F6F9),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0B2A4A),
          foregroundColor: Colors.white,
          elevation: 0,
          centerTitle: false,
        ),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Color(0xFF183A5B),
          contentTextStyle: TextStyle(color: Colors.white),
        ),
      ),
      home: AnimatedBuilder(
        animation: state,
        builder: (_, __) {
          if (state.needsLogin) {
            return LoginScreen(state: state);
          }
          final startTab = switch (state.role) {
            AppRole.judge => 2,
            AppRole.staff => 3,
            _ => 0,
          };
          final selectedTab = tab ?? startTab;
          final pages = _pages(state.role, selectedTab);
          final idx = selectedTab.clamp(0, pages.length - 1);
          final wideLayout = MediaQuery.sizeOf(context).width >= 1000;
          final destinations = _destinations(state.role);
          return Scaffold(
            appBar: AppBar(
              toolbarHeight: 66,
              titleSpacing: 14,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text("ТОКЕ-2026",
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                          letterSpacing: .2)),
                  const SizedBox(height: 2),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(.14),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(state.role.label,
                          style: const TextStyle(
                              fontSize: 10,
                              color: Colors.white,
                              fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 8),
                    const _MoscowClock(),
                  ]),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: "Выход",
                  onPressed: _logout,
                  icon: const Icon(Icons.logout),
                ),
                const SizedBox(width: 4),
              ],
            ),
            body: wideLayout
                ? Row(children: [
                    NavigationRail(
                      extended: true,
                      minExtendedWidth: 220,
                      groupAlignment: -1,
                      selectedIndex: idx,
                      onDestinationSelected: (i) => setState(() => tab = i),
                      backgroundColor: Colors.white,
                      indicatorColor: const Color(0xFFDCEAF5),
                      destinations: [
                        for (final destination in destinations)
                          NavigationRailDestination(
                            icon: destination.icon,
                            label: Text(destination.label),
                          ),
                      ],
                    ),
                    const VerticalDivider(width: 1, thickness: 1),
                    Expanded(child: IndexedStack(index: idx, children: pages)),
                  ])
                : IndexedStack(index: idx, children: pages),
            bottomNavigationBar: wideLayout
                ? null
                : NavigationBar(
                    height: 68,
                    selectedIndex: idx,
                    onDestinationSelected: (i) => setState(() => tab = i),
                    labelBehavior:
                        NavigationDestinationLabelBehavior.onlyShowSelected,
                    backgroundColor: Colors.white,
                    indicatorColor: const Color(0xFFDCEAF5),
                    destinations: destinations,
                  ),
          );
        },
      ),
    );
  }

  /// Выход срабатывает одним нажатием; очередь и локальные данные не удаляются.
  Future<void> _logout() async {
    setState(() => tab = null);
    await state.logout();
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
                if (mounted) setState(() => tab = null);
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


/// Updates only its own text every second; it does not rebuild every screen.
class _MoscowClock extends StatefulWidget {
  const _MoscowClock();

  @override
  State<_MoscowClock> createState() => _MoscowClockState();
}

class _MoscowClockState extends State<_MoscowClock> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    String two(int value) => value.toString().padLeft(2, '0');
    return Row(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.schedule, size: 13, color: Colors.white70),
      const SizedBox(width: 3),
      Text("МСК ${two(now.hour)}:${two(now.minute)}:${two(now.second)}",
          style: const TextStyle(
              fontSize: 10, color: Colors.white, fontWeight: FontWeight.w600)),
    ]);
  }
}
