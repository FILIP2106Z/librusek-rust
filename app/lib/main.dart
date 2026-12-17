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
    print("Warning: Native bridge not loaded: $e");
  }
  runApp(const LibrusekApp());
}

class LibrusekApp extends StatelessWidget {
  const LibrusekApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Dynamic Color (Monet) implementation
    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        ColorScheme lightColorScheme;
        ColorScheme darkColorScheme;

        if (lightDynamic != null && darkDynamic != null) {
          lightColorScheme = lightDynamic.harmonized();
          darkColorScheme = darkDynamic.harmonized();
        } else {
          // Fallback if platform does not support Monet (e.g. older Android, or some desktops)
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

  @override
  void initState() {
    super.initState();
    // In a real app, we would check for saved credentials here
  }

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
        _luckyNumber = jsonDecode(lucky)['data']?['LuckyNumber']?.toString() ?? "Brak";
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
    final isDesktop = MediaQuery.of(context).size.width > 600;

    if (!_isLoggedIn) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32.0),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.school, size: 64),
                  const SizedBox(height: 24),
                  const Text('Zaloguj się do Librusek', textAlign: TextAlign.center, style: TextStyle(fontSize: 24)),
                  const SizedBox(height: 32),
                  TextField(
                    controller: _loginController,
                    decoration: const InputDecoration(labelText: 'Login', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _passwordController,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Hasło', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _loading ? null : _handleLogin,
                    child: _loading ? const CircularProgressIndicator() : const Text('Zaloguj'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final pages = [
      _buildDashboard(),
      _buildGradesView(),
      _buildTimetableView(),
      _buildSettingsView(),
    ];

    if (isDesktop) {
      // Desktop Layout (Navigation Rail for fast navigation)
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

    // Mobile Layout (Material You Bottom Navigation)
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

  Widget _buildDashboard() {
    return Scaffold(
      appBar: AppBar(title: const Text('Librusek')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            color: Theme.of(context).colorScheme.surfaceVariant,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text('Szczęśliwy Numerek', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(_luckyNumber, style: Theme.of(context).textTheme.headlineLarge?.copyWith(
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
      appBar: AppBar(title: const Text('Oceny (Pełne API)')),
      body: Center(child: Text(_gradesJson.isEmpty ? 'Brak danych' : 'Dane pobrane!')),
    );
  }

  Widget _buildTimetableView() {
    return Scaffold(
      appBar: AppBar(title: const Text('Plan Lekcji')),
      body: const Center(child: Text('Plan Lekcji')),
    );
  }

  Widget _buildSettingsView() {
    return Scaffold(
      appBar: AppBar(title: const Text('Ustawienia')),
      body: const Center(child: Text('Ustawienia konta')),
    );
  }
}
