import 'package:material_ui/material_ui.dart';

class SanadColors {
  static const Color navy = Color(0xFF0E2A3A);
  static const Color navyLight = Color(0xFF1A4357);
  static const Color teal = Color(0xFF146C78);
  static const Color surface = Color(0xFFF4F6F8);
  static const Color card = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFDDE4EB);
  static const Color ink = Color(0xFF16222E);
  static const Color muted = Color(0xFF5D6B7A);

  static const Color ok = Color(0xFF13795B);
  static const Color okBg = Color(0xFFE7F5F0);
  static const Color warn = Color(0xFFB4690E);
  static const Color warnBg = Color(0xFFFDF3E3);
  static const Color err = Color(0xFFB42318);
  static const Color errBg = Color(0xFFFDECEB);
  static const Color info = Color(0xFF1D4ED8);
  static const Color infoBg = Color(0xFFEFF4FF);
}

ThemeData buildSanadTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: SanadColors.navy,
    primary: SanadColors.navy,
    secondary: SanadColors.teal,
    surface: SanadColors.surface,
    error: SanadColors.err,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: SanadColors.surface,
    appBarTheme: const AppBarTheme(
      backgroundColor: SanadColors.card,
      foregroundColor: SanadColors.ink,
      elevation: 0,
      scrolledUnderElevation: 1,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        color: SanadColors.ink,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
    ),
    cardTheme: CardThemeData(
      color: SanadColors.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: SanadColors.border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: SanadColors.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: SanadColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: SanadColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: SanadColors.teal, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: SanadColors.card,
      indicatorColor: const Color(0xFFE1EEF2),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? SanadColors.navy : SanadColors.muted,
        );
      }),
    ),
  );
}

String formatMinor(num? minor, String? currency) {
  final m = (minor ?? 0).toDouble() / 100.0;
  final cur = (currency ?? 'USD').toUpperCase();
  return '${m.toStringAsFixed(2)} $cur';
}

String shortHash(String? hash) {
  if (hash == null || hash.isEmpty) return '—';
  if (hash.length <= 12) return hash;
  return '${hash.substring(0, 12)}…';
}

Color stateFg(String state) {
  final s = state.toUpperCase();
  if (s.contains('EXECUTED') || s == 'SIGNED' || s == 'GRANTED' || s == 'SEALED' || s == 'VALID' || s == 'AUTO') {
    return SanadColors.ok;
  }
  if (s.contains('DENIED') || s.contains('MISMATCH') || s.contains('REJECTED') || s == 'REFUSE' || s == 'BROKEN' || s == 'ALTERED_ROW') {
    return SanadColors.err;
  }
  if (s == 'UNKNOWN' || s.contains('ESCALATE') || s == 'PENDING' || s == 'UNRESOLVED' || s == 'UNSIGNED') {
    return SanadColors.warn;
  }
  return SanadColors.info;
}

Color stateBg(String state) {
  final fg = stateFg(state);
  if (fg == SanadColors.ok) return SanadColors.okBg;
  if (fg == SanadColors.err) return SanadColors.errBg;
  if (fg == SanadColors.warn) return SanadColors.warnBg;
  return SanadColors.infoBg;
}

class SanadStamp extends StatelessWidget {
  final String label;
  const SanadStamp(this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    final fg = stateFg(label);
    final bg = stateBg(label);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: fg.withValues(alpha: 0.65)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          fontFamily: 'monospace',
        ),
      ),
    );
  }
}

class SectionCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const SectionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(padding: padding, child: child),
    );
  }
}
