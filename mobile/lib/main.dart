import 'package:material_ui/material_ui.dart';

import 'services/sanad_client.dart';
import 'ui/screens/auth_screen.dart';
import 'ui/screens/execute_screen.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/ledger_screen.dart';
import 'ui/screens/settings_screen.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SanadApp());
}

class SanadApp extends StatelessWidget {
  const SanadApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'سند — Sanad',
      debugShowCheckedModeBanner: false,
      theme: buildSanadTheme(),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: SanadShell(),
      ),
    );
  }
}

class SanadShell extends StatefulWidget {
  const SanadShell({super.key});

  @override
  State<SanadShell> createState() => _SanadShellState();
}

class _SanadShellState extends State<SanadShell> {
  final SanadClient _client = SanadClient();
  int _tab = 0;
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _dashboard;

  static const _titles = [
    'سند — الرئيسية',
    'التفويضات والحدود',
    'التنفيذ والتسوية',
    'سلامة السجل',
  ];

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _client.loadConfig();
      final dash = await _client.dashboard();
      if (!mounted) return;
      setState(() {
        _dashboard = dash;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _refresh() async {
    try {
      final dash = await _client.dashboard();
      if (!mounted) return;
      setState(() {
        _dashboard = dash;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر التحديث: $e')),
      );
    }
  }

  Future<void> _quickReconcile() async {
    try {
      final res = await _client.reconcile();
      final count = (res['settled_count'] as num?)?.toInt() ?? 0;
      await _refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count > 0
                ? 'تمت تسوية $count عملية من واقع المزوّد.'
                : 'لا توجد عمليات مجهولة تحتاج تسوية.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('فشلت التسوية: $e')),
      );
    }
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          client: _client,
          dashboardData: _dashboard,
          onConfigApplied: _boot,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_tab]),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'الإعدادات',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: _buildBody(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (idx) => setState(() => _tab = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard_rounded),
            label: 'الرئيسية',
          ),
          NavigationDestination(
            icon: Icon(Icons.draw_outlined),
            selectedIcon: Icon(Icons.draw_rounded),
            label: 'التفويضات',
          ),
          NavigationDestination(
            icon: Icon(Icons.play_circle_outline_rounded),
            selectedIcon: Icon(Icons.play_circle_rounded),
            label: 'التنفيذ',
          ),
          NavigationDestination(
            icon: Icon(Icons.verified_outlined),
            selectedIcon: Icon(Icons.verified_rounded),
            label: 'السجل',
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: SanadColors.navy),
            SizedBox(height: 14),
            Text(
              'جارٍ تشغيل محرك Sanad...',
              style: TextStyle(fontSize: 14, color: SanadColors.muted),
            ),
          ],
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SectionCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline_rounded, size: 42, color: SanadColors.err),
                const SizedBox(height: 12),
                const Text(
                  'تعذر الاتصال بمحرك Sanad',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12.5, color: SanadColors.muted),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton(
                      onPressed: _boot,
                      style: FilledButton.styleFrom(backgroundColor: SanadColors.navy),
                      child: const Text('إعادة المحاولة'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _openSettings,
                      child: const Text('الإعدادات'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    switch (_tab) {
      case 0:
        return HomeScreen(
          data: _dashboard ?? const {},
          config: _client.config,
          onRefresh: _refresh,
          onNavigateTab: (idx) => setState(() => _tab = idx),
          onQuickReconcile: _quickReconcile,
        );
      case 1:
        return AuthScreen(
          client: _client,
          onChanged: _refresh,
        );
      case 2:
        return ExecuteScreen(
          client: _client,
          onChanged: _refresh,
        );
      case 3:
        return LedgerScreen(
          client: _client,
          onChanged: _refresh,
        );
      default:
        return const SizedBox.shrink();
    }
  }
}
