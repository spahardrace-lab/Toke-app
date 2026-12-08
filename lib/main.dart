import 'package:flutter/material.dart';
import 'state/app_state.dart';
import 'screens/map_screen.dart';
import 'screens/table_screen.dart';
import 'screens/bars_screen.dart';
import 'screens/judge_screen.dart';
import 'screens/rider_screen.dart';
import 'screens/settings_screen.dart';

void main() => runApp(const TokeApp());

class TokeApp extends StatefulWidget {
  const TokeApp({super.key});
  @override
  State<TokeApp> createState() => _TokeAppState();
}

class _TokeAppState extends State<TokeApp> {
  final state = AppState();
  int tab = 0;

  @override
  void dispose() {
    state.dispose();
    super.dispose();
  }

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
      home: Scaffold(
        appBar: AppBar(
          title: const Text("ТОКЕ • Trans-Onego Kite Enduro",
              style: TextStyle(fontWeight: FontWeight.bold)),
          backgroundColor: const Color(0xFF0B2A4A),
          foregroundColor: Colors.white,
        ),
        body: IndexedStack(
          index: tab,
          children: [
            MapScreen(state: state),
            TableScreen(state: state),
            BarsScreen(state: state),
            RiderScreen(state: state),
            JudgeScreen(state: state),
            SettingsScreen(state: state),
          ],
        ),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: tab,
          onTap: (i) => setState(() => tab = i),
          type: BottomNavigationBarType.fixed,
          selectedFontSize: 10,
          unselectedFontSize: 10,
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.map), label: "Карта"),
            BottomNavigationBarItem(
                icon: Icon(Icons.table_chart), label: "Таблица"),
            BottomNavigationBarItem(
                icon: Icon(Icons.bar_chart), label: "График"),
            BottomNavigationBarItem(
                icon: Icon(Icons.my_location), label: "Гонщик"),
            BottomNavigationBarItem(icon: Icon(Icons.gavel), label: "Судья"),
            BottomNavigationBarItem(
                icon: Icon(Icons.cloud_sync), label: "Связь"),
          ],
        ),
      ),
    );
  }
}
