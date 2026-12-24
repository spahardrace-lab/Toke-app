import 'dart:async';

import 'package:flutter/material.dart';
import 'state/app_state.dart';
import 'state/update_service.dart';
import 'widgets/update_banner.dart';
import 'widgets/connection_banner.dart';
import 'screens/map_screen.dart';
import 'screens/table_screen.dart';
import 'screens/my_team_screen.dart';
import 'screens/bars_screen.dart';
import 'screens/judge_screen.dart';
import 'screens/rider_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/analytics_screen.dart';
import 'screens/login_screen.dart';
import 'screens/race_screen.dart';
import 'screens/people_screen.dart';
import 'screens/start_screen.dart';

void main() => runApp(const TokeApp());

class TokeApp extends StatefulWidget {
  const TokeApp({super.key});
  @override
  State<TokeApp> createState() => _TokeAppState();
}

class _TokeAppState extends State<TokeApp> {
  final state = AppState();

  /// Автообновление: проверка новых сборок и передача APK установщику.
  final updates = UpdateService();

  @override
  void initState() {
    super.initState();
    // Фоновая проверка: через 20 с после старта и далее по таймеру.
    updates.startPeriodicChecks();
    // Один раз спрашиваем, рабочий ли это телефон штаба: от ответа зависит,
    // показывать ли смену роли и настройку людей.
    state.addListener(_maybeAskMaster);
    Future.delayed(const Duration(seconds: 2), _maybeAskMaster);
  }

  /// Контекст навигатора приложения. Диалоги нужно открывать изнутри MaterialApp:
  /// контекст самого TokeApp лежит выше и Navigator там не находится —
  /// из-за этого кнопка «Выход» на телефоне ничего не делала.
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  NavigatorState? get _nav => _navKey.currentState;
  BuildContext? get _dialogContext => _navKey.currentContext;

  int? tab; // null означает стартовый экран, выбранный для текущей роли.

  @override
  void dispose() {
    updates.dispose();
    state.removeListener(_maybeAskMaster);
    state.dispose();
    super.dispose();
  }

  /// Набор экранов и подписей зависит от роли устройства.
  /// Гонщик видит GPS, карту и общую таблицу; MyTeamScreen заменён домашним экраном трекера.
  /// Судья — свой КП, штаб — всё, зритель — общую картину.
  List<Widget> _pages(AppRole r) => switch (r) {
        // Гонщик: трекер, карта и «Моя команда» (свои отметки, сообщения
        // штаба, выгрузка своего трека). Общей таблицы у него нет — только
        // своя команда и карта.
        AppRole.rider => [
            RiderScreen(state: state),
            MapScreen(state: state),
            MyTeamScreen(state: state),
          ],
        AppRole.judge => [
            MapScreen(state: state),
            TableScreen(state: state),
            JudgeScreen(state: state),
          ],
        AppRole.staff => [
            RaceScreen(state: state),
            RaceTableScreen(state: state),
            AnalyticsScreen(state: state),
            JudgeScreen(state: state),
            SettingsScreen(state: state, updates: updates),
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
            NavigationDestination(icon: Icon(Icons.sensors), label: "Трекер"),
            NavigationDestination(icon: Icon(Icons.map_outlined), label: "Карта"),
            NavigationDestination(icon: Icon(Icons.groups_outlined), label: "Команда"),
          ],
        AppRole.judge => const [
            NavigationDestination(icon: Icon(Icons.map_outlined), label: "Карта"),
            NavigationDestination(icon: Icon(Icons.table_chart_outlined), label: "Таблица"),
            NavigationDestination(icon: Icon(Icons.gavel), label: "Судья"),
          ],
        // Штаб: «Гонка» — карта, сообщения и скорость одним экраном;
        // «Отметки» — таблица отметок и прогресс по маршруту.
        AppRole.staff => const [
            NavigationDestination(icon: Icon(Icons.map_outlined), label: "Гонка"),
            NavigationDestination(icon: Icon(Icons.table_chart_outlined), label: "Отметки"),
            NavigationDestination(icon: Icon(Icons.bar_chart), label: "График"),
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
      navigatorKey: _navKey,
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
        // context здесь — от AnimatedBuilder, он НИЖЕ MaterialApp, то есть
        // с Navigator. Старый `(_, __)` выбрасывал его, и замыкания ниже
        // брали context самого TokeApp (выше Navigator): нажатия в меню «⋮»
        // и кнопки «Старт/Участники» падали молча и ничего не открывали.
        builder: (context, __) {
          _onRoleChanged();
          if (!state.ready) {
            // Пока читаются настройки телефона — не показываем экран входа,
            // иначе при запомненном входе на секунду мелькает «выберите роль».
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          if (state.needsLogin) {
            return LoginScreen(state: state);
          }
          final startTab = switch (state.role) {
            AppRole.judge => 2,
            AppRole.staff => 0,
            _ => 0,
          };
          final selectedTab = tab ?? startTab;
          final pages = _pages(state.role);
          final idx = selectedTab.clamp(0, pages.length - 1);
          final wideLayout = MediaQuery.sizeOf(context).width >= 1000;
          // На телефоне в шапке не хватает места: с подписями кнопки уезжали
          // за край экрана, и «смены роли» было просто не видно. На узком
          // экране оставляем только главное, остальное — в меню «⋮».
          final compact = MediaQuery.sizeOf(context).width < 760;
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
                    if (!compact) ...[
                      const SizedBox(width: 8),
                      const _MoscowClock(),
                    ],
                  ]),
                ],
              ),
              actions: [
                // Быстрый доступ штаба: «Старт» и участники. На узком экране
                // они уезжают в меню «⋮», иначе шапка не влезает.
                if (state.role == AppRole.staff && !compact) ...[
                  IconButton(
                    tooltip: 'Старт команд',
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => StartScreen(state: state)),
                    ),
                    icon: const Icon(Icons.flag_outlined, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Участники гонки',
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => PeopleScreen(state: state)),
                    ),
                    icon: const Icon(Icons.groups_outlined, size: 20),
                  ),
                ],
                // Смена роли и выход. «Сменить роль» — кнопкой: её искали и
                // не находили. Выход у гонщика/судьи — в меню «⋮», чтобы
                // нельзя было выйти случайным нажатием, но тупика не было.
                // Не-штаб: «Другая роль» — выход из тупика закреплённой роли.
                if (state.role != AppRole.staff) ...[
                  TextButton.icon(
                    onPressed: _switchRole,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.symmetric(
                          horizontal: compact ? 6 : 12, vertical: 4),
                    ),
                    icon: const Icon(Icons.swap_horiz, size: 18),
                    label: const Text("Другая роль",
                        style: TextStyle(fontSize: 12)),
                  ),
                ],
                if (state.role == AppRole.staff) ...[
                  TextButton.icon(
                    onPressed: _switchRole,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.symmetric(
                          horizontal: compact ? 6 : 12, vertical: 4),
                    ),
                    icon: const Icon(Icons.swap_horiz, size: 18),
                    label: const Text("Сменить роль",
                        style: TextStyle(fontSize: 12)),
                  ),
                  if (!compact)
                    TextButton.icon(
                      onPressed: _logout,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.logout, size: 18),
                      label: const Text("Выход", style: TextStyle(fontSize: 12)),
                    ),
                ],
                // Меню «⋮»: есть у всех, кто вошёл. Здесь выход (и у штаба —
                // быстрые экраны). Так с любой роли можно вернуться к выбору.
                if (state.canLogout || (state.role == AppRole.staff && compact))
                  PopupMenuButton<String>(
                    tooltip: 'Ещё',
                    icon: const Icon(Icons.more_vert, size: 20),
                    onSelected: (value) {
                      switch (value) {
                        case 'start':
                          Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => StartScreen(state: state)));
                        case 'people':
                          Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => PeopleScreen(state: state)));
                        case 'switch':
                          _switchRole();
                        case 'logout':
                          _logout();
                      }
                    },
                    // Пункты без ListTile: ListTile внутри PopupMenuItem
                    // перехватывает нажатие, и пункт «не работает».
                    itemBuilder: (_) => [
                      if (state.role == AppRole.staff) ...const [
                        PopupMenuItem(
                          value: 'start',
                          child: _MenuRow(
                              icon: Icons.flag_outlined, text: 'Старт команд'),
                        ),
                        PopupMenuItem(
                          value: 'people',
                          child: _MenuRow(
                              icon: Icons.groups_outlined,
                              text: 'Участники гонки'),
                        ),
                        PopupMenuDivider(),
                      ],
                      if (state.role != AppRole.staff)
                        const PopupMenuItem(
                          value: 'switch',
                          child: _MenuRow(
                              icon: Icons.swap_horiz, text: 'Сменить роль'),
                        ),
                      const PopupMenuItem(
                        value: 'logout',
                        child: _MenuRow(
                            icon: Icons.logout, text: 'Выход'),
                      ),
                    ],
                  ),
                // Запись трека идёт независимо от роли — это должно быть
                // видно на любом экране, иначе кажется, что после смены роли
                // телефон перестал писать.
                if (state.trackIsRecording && !compact) ...[
                  const SizedBox(width: 4),
                  _RecordingChip(state: state),
                ],
                if (state.trackIsRecording && compact) ...[
                  const SizedBox(width: 2),
                  _RecordingChip(state: state, compact: true),
                ],
                const SizedBox(width: 6),
              ],
            ),
            body: Column(children: [
              // Полоса «доступно обновление» — над содержимым, не поверх.
              UpdateBanner(updates: updates),
              // Полоса «нет связи / события копятся» — над всеми вкладками.
              ConnectionBanner(state: state),
              Expanded(
                child: wideLayout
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
              ),
            ]),
            bottomNavigationBar: wideLayout
                ? null
                : NavigationBarTheme(
                    data: NavigationBarThemeData(
                      // 5 подписей на 360 px: 10 px хватает, чтобы
                      // «Настройки» не ломались на две строки.
                      labelTextStyle: WidgetStateProperty.resolveWith((states) =>
                          TextStyle(
                            fontSize: 10,
                            fontWeight: states.contains(WidgetState.selected)
                                ? FontWeight.bold
                                : FontWeight.w500,
                            color: states.contains(WidgetState.selected)
                                ? const Color(0xFF0B2A4A)
                                : Colors.black54,
                          )),
                    ),
                    child: NavigationBar(
                    // Подписи у всех вкладок: раньше название видел только
                    // выбранный пункт, и штаб «терялся», куда нажимать.
                    height: 68,
                    selectedIndex: idx,
                    onDestinationSelected: (i) => setState(() => tab = i),
                    labelBehavior:
                        NavigationDestinationLabelBehavior.alwaysShow,
                    backgroundColor: Colors.white,
                    indicatorColor: const Color(0xFFDCEAF5),
                    destinations: destinations,
                  )),
          );
        },
      ),
    );
  }

  /// Выход с подтверждением: одно нажатие на «Выход» не должно
  /// выкидывать гонщика с трекера во время гонки.
  Future<void> _logout() async {
    final tracking = state.riderTracking;
    final host = _dialogContext;
    if (host == null) {
      // Навигатор ещё не готов — выходим без диалога, но всегда.
      setState(() => tab = null);
      state.logoutLocal();
      await state.logout();
      return;
    }
    final ok = await showDialog<bool>(
      context: host,
      builder: (ctx) => AlertDialog(
        title: const Text("Выйти из приложения?"),
        content: Text(
          "Роль, сессия и выбранная команда будут сняты с этого устройства. "
          "Отметки, GPS-километраж и очередь на отправку сохранятся.\n\n"
          "${tracking ? "ВНИМАНИЕ: GPS-трекер сейчас включён — при выходе запись остановится. Если нужно просто сменить роль, используйте «Роль»: запись при этом продолжается." : ""}",
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text("Остаться")),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text("Выйти")),
        ],
      ),
    );
    if (ok != true) return;
    // Сначала интерфейс: даже если хранилище телефона тормозит,
    // экран входа появится мгновенно.
    setState(() => tab = null);
    state.logoutLocal();
    await state.logout();
  }

  /// Смена роли без выхода: новый выбор роли и пароля поверх текущей сессии.
  ///
  /// ВАЖНО: GPS-трекер при смене роли НЕ останавливается. Раньше здесь
  /// вызывался stopRiderTracking, и телефон посреди гонки терял запись —
  /// если человек зашёл посмотреть карту под ролью штаба, трек обрывался.
  /// Теперь роль меняет только интерфейс; запись продолжается, а о том, что
  /// она идёт, видно в шапке (красная кнопка «трек идёт»).
  Future<void> _switchRole() async {
    final tracking = state.riderTracking;
    final host = _dialogContext;
    if (tracking && host != null) {
      // Не подтверждение остановки, а предупреждение: запись останется.
      await showDialog<void>(
        context: host,
        builder: (ctx) => AlertDialog(
          title: const Text("Сменить роль?"),
          content: const Text(
              "GPS-трекер продолжит запись — смена роли его не остановит. "
              "Остановить запись можно кнопкой в шапке или на экране «Трекер»."),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text("Понятно")),
          ],
        ),
      );
    }
    setState(() => tab = null);
    await state.logout();
  }

  /// Один раз за установку: «это рабочий телефон штаба?» Окно не всплывает
  /// поверх экрана входа — ждём, пока роль выбрана.
  bool _askingMaster = false;

  Future<void> _maybeAskMaster() async {
    if (!mounted) return;
    if (_askingMaster) return;
    // Спрашиваем один раз и только на телефоне штаба: гонщику этот вопрос
    // не нужен, на экране входа — тоже.
    if (state.askMasterConfirm == false) return;
    if (state.role != AppRole.staff) return;
    if (state.masterPromptHandled) return;
    if (state.needsLogin) return;
    _askingMaster = true;
    final host = _dialogContext ?? context;
    final answer = await showDialog<bool>(
      context: host,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text("Это телефон штаба?"),
        content: const Text(
            "На телефоне штаба доступны смена роли, настройка команд и людей.\n\n"
            "На телефоне гонщика роль закреплена: выйти в штаб случайно нельзя."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("Телефон гонщика"),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Да, телефон штаба"),
          ),
        ],
      ),
    );
    if (answer == null) {
      _askingMaster = false;
      return;
    }
    // Сначала помечаем «спросили», иначе уведомление от setMasterDevice
    // снова вызовет это окно — и оно всплывёт вторым слоем.
    state.markMasterPromptHandled(true);
    await state.setMasterDevice(answer);
    _askingMaster = false;
  }

  /// Роль сменилась (например, после входа) — сбрасываем номер вкладки:
  /// у каждой роли свой набор экранов, и старый номер мог указывать за границу.
  void _onRoleChanged() {
    if (!mounted) return;
    if (_tabRole == state.role) return;
    _tabRole = state.role;
    // Во время сборки setState нельзя — переносим на конец кадра.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => tab = null);
    });
  }

  AppRole? _tabRole;

}


/// Плашка «трек пишется»: видна во всех ролях, нажатие открывает экран
/// «Трекер» (у гонщика это вкладка, у штаба/судьи — отдельный экран поверх,
/// чтобы смена роли не мешала записи).
class _RecordingChip extends StatelessWidget {
  const _RecordingChip({required this.state, this.compact = false});
  final AppState state;

  /// На узком экране остаётся только точка + число: подпись «трек идёт»
  /// вылезала за край шапки.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final points = state.riderPoints;
    return Tooltip(
      message: 'GPS-трек пишется с этого телефона (${state.riderTeamId}): '
          '$points точек. Запись не останавливается при смене роли.',
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(title: const Text('Трекер')),
              body: Column(children: [
                ConnectionBanner(state: state),
                Expanded(child: RiderScreen(state: state)),
              ]),
            ),
          ),
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.red.shade600,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.sensors, size: 13, color: Colors.white),
            const SizedBox(width: 4),
            Text(compact ? '$points' : 'трек идёт · $points',
                style: const TextStyle(
                    fontSize: 10.5,
                    color: Colors.white,
                    fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

/// Строка пункта меню «⋮»: иконка + подпись, без ListTile (он перехватывает
/// нажатие внутри PopupMenuItem).
class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Icon(icon, size: 20),
      const SizedBox(width: 12),
      Text(text),
    ]);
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
