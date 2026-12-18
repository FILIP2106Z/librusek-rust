import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:ffi/ffi.dart';
import 'ffi.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    NativeBridge.init();
  } catch (e) {
    // Native bridge may be unavailable in dev/test environments.
  }
  runApp(const LibrusekApp());
}

class LibrusekApp extends StatelessWidget {
  const LibrusekApp({super.key});

  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        ColorScheme lightColorScheme;
        ColorScheme darkColorScheme;

        if (lightDynamic != null && darkDynamic != null) {
          lightColorScheme = lightDynamic.harmonized();
          darkColorScheme = darkDynamic.harmonized();
        } else {
          lightColorScheme = ColorScheme.fromSeed(seedColor: Colors.deepPurple);
          darkColorScheme = ColorScheme.fromSeed(
            seedColor: Colors.deepPurple,
            brightness: Brightness.dark,
          );
        }

        return MaterialApp(
          title: 'Librusek',
          theme: ThemeData(
            colorScheme: lightColorScheme,
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            colorScheme: darkColorScheme,
            useMaterial3: true,
          ),
          themeMode: ThemeMode.system,
          home: const MainNavigationScreen(),
        );
      },
    );
  }
}

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _selectedIndex = 0;
  String _luckyNumber = "Ładowanie...";
  String _gradesJson = "";
  bool _loading = false;
  bool _isLoggedIn = false;

  final _loginController = TextEditingController();
  final _passwordController = TextEditingController();

  void _handleLogin() async {
    setState(() => _loading = true);
    try {
      final loginPtr = _loginController.text.toNativeUtf8();
      final passPtr = _passwordController.text.toNativeUtf8();
      
      final resPtr = NativeBridge.login(loginPtr, passPtr);
      final resStr = resPtr.toDartString();
      NativeBridge.freeString(resPtr);
      
      malloc.free(loginPtr);
      malloc.free(passPtr);

      final data = jsonDecode(resStr);
      if (data['success'] == true) {
        setState(() => _isLoggedIn = true);
        _loadData();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Błąd: ${data['error']}')),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Błąd połączenia: $e')),
      );
    } finally {
      setState(() => _loading = false);
    }
  }

  void _loadData() {
    setState(() => _loading = true);
    try {
      final lucky = NativeBridge.callAndFree(() => NativeBridge.getLuckyNumber());
      final grades = NativeBridge.callAndFree(() => NativeBridge.getGrades());
      setState(() {
        final decoded = jsonDecode(lucky);
        _luckyNumber = decoded['data']?[0]?['LuckyNumber']?.toString() ?? "Brak";
        _gradesJson = grades;
      });
    } catch (e) {
      setState(() {
        _luckyNumber = "Błąd FFI";
      });
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_isLoggedIn) {
      return _buildLoginScreen();
    }

    final isDesktop = MediaQuery.of(context).size.width > 600;

    final pages = [
      _buildDashboard(),
      _buildGradesView(),
      _buildTimetableView(),
      _buildSettingsView(),
    ];

    if (isDesktop) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (i) => setState(() => _selectedIndex = i),
              labelType: NavigationRailLabelType.all,
              destinations: const [
                NavigationRailDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: Text('Start')),
                NavigationRailDestination(icon: Icon(Icons.grade_outlined), selectedIcon: Icon(Icons.grade), label: Text('Oceny')),
                NavigationRailDestination(icon: Icon(Icons.calendar_today_outlined), selectedIcon: Icon(Icons.calendar_today), label: Text('Plan')),
                NavigationRailDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: Text('Ustawienia')),
              ],
            ),
            const VerticalDivider(thickness: 1, width: 1),
            Expanded(child: pages[_selectedIndex]),
          ],
        ),
      );
    }

    return Scaffold(
      body: pages[_selectedIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (i) => setState(() => _selectedIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: 'Start'),
          NavigationDestination(icon: Icon(Icons.grade_outlined), selectedIcon: Icon(Icons.grade), label: 'Oceny'),
          NavigationDestination(icon: Icon(Icons.calendar_today_outlined), selectedIcon: Icon(Icons.calendar_today), label: 'Plan'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Ustawienia'),
        ],
      ),
    );
  }

  Widget _buildLoginScreen() {
    return Scaffold(
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 400),
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.school, size: 80, color: Colors.deepPurple),
              const SizedBox(height: 24),
              Text(
                'Librusek',
                style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              TextField(
                controller: _loginController,
                decoration: const InputDecoration(
                  labelText: 'Login Synergia',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _passwordController,
                decoration: const InputDecoration(
                  labelText: 'Hasło',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.lock_outline),
                ),
                obscureText: true,
              ),
              const SizedBox(height: 24),
              _loading
                ? const Center(child: CircularProgressIndicator())
                : FilledButton(
                    onPressed: _handleLogin,
                    child: const Text('Zaloguj'),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDashboard() {
    return Scaffold(
      appBar: AppBar(title: const Text('Start')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text('Szczęśliwy Numerek', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(_luckyNumber, style: Theme.of(context).textTheme.displayLarge?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  )),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _loadData,
            icon: const Icon(Icons.refresh),
            label: const Text('Odśwież dane'),
          ),
        ],
      ),
    );
  }

  Widget _buildGradesView() {
    return Scaffold(
      appBar: AppBar(title: const Text('Oceny')),
      body: Center(child: Text(_gradesJson.isEmpty ? 'Brak danych' : 'Dane pobrane pomyślnie!')),
    );
  }

  Widget _buildTimetableView() {
    return Scaffold(
      appBar: AppBar(title: const Text('Plan Lekcji')),
      body: const Center(child: Text('Moduł w budowie')),
    );
  }

  Widget _buildSettingsView() {
    return Scaffold(
      appBar: AppBar(title: const Text('Ustawienia')),
      body: const Center(child: Text('Wersja 1.0.0 (Rust Core)')),
    );
  }
}
