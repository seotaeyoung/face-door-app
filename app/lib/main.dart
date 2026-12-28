import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'pages/door_page.dart';
import 'pages/events_page.dart';
import 'pages/visitors_page.dart';
import 'pages/settings_page.dart';

const native = MethodChannel('door/native');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Api.instance.load();
  } catch (_) {}
  runApp(const DoorApp());
}

class DoorApp extends StatelessWidget {
  const DoorApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2E6B5E);
    return MaterialApp(
      title: '우리집 현관',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed, useMaterial3: true),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark, useMaterial3: true),
      home: const Home(),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  int tab = 0;
  static const tabs = ['door', 'events', 'visitors', 'settings'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!Api.instance.configured) tab = 3;
    _openFromNotification();
    if (Api.instance.configured) {
      native.invokeMethod('schedule').catchError((_) => null);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _openFromNotification();
  }

  /// 알림을 눌러 들어왔으면 해당 탭으로
  Future<void> _openFromNotification() async {
    try {
      final target = await native.invokeMethod<String>('openTarget');
      final i = tabs.indexOf(target ?? '');
      if (i >= 0 && mounted) setState(() => tab = i);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      DoorPage(active: tab == 0),
      EventsPage(active: tab == 1),
      VisitorsPage(active: tab == 2),
      SettingsPage(onSaved: () => setState(() => tab = 0)),
    ];
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: tab, children: pages)),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.door_front_door_outlined), selectedIcon: Icon(Icons.door_front_door), label: '현관'),
          NavigationDestination(icon: Icon(Icons.history), label: '기록'),
          NavigationDestination(icon: Icon(Icons.person_search_outlined), selectedIcon: Icon(Icons.person_search), label: '방문자'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: '설정'),
        ],
      ),
    );
  }
}
