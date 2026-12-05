import 'package:flutter/material.dart';

/// Colores institucionales UPS (mismos valores que usan los kernels GPU).
class Ups {
  static const navy = Color(0xFF102A5C);
  static const navyDark = Color(0xFF0A1C40);
  static const gold = Color(0xFFF2B724);
  static const goldDark = Color(0xFFD99A00);
  static const lightBlue = Color(0xFF3C7DC4);
  static const white = Colors.white;
  static const grey = Color(0xFF8E8E93);
  static const line = Color(0xFFE6E8EE);
  static const surface = Color(0xFFF6F7FA);

  /// Anillo tipo "historia": dorado → azul.
  static const ring = LinearGradient(
    colors: [gold, Color(0xFFF7D46A), lightBlue, navy],
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
  );

  static ThemeData theme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: navy,
      primary: navy,
      onPrimary: white,
      secondary: gold,
      onSecondary: navy,
      surface: white,
      brightness: Brightness.light,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: white,
      appBarTheme: const AppBarTheme(
        backgroundColor: white,
        foregroundColor: navy,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: TextStyle(color: navy, fontSize: 20, fontWeight: FontWeight.w700),
      ),
      dividerTheme: const DividerThemeData(color: line, thickness: 0.8, space: 0.8),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: navy,
          foregroundColor: white,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: navy,
          side: const BorderSide(color: line, width: 1.2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: navy, width: 1.4),
        ),
      ),
      sliderTheme: const SliderThemeData(
        activeTrackColor: navy,
        thumbColor: gold,
        inactiveTrackColor: line,
        overlayColor: Color(0x33F2B724),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? gold : white),
        trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? navy : line),
      ),
      chipTheme: ChipThemeData(
        selectedColor: navy,
        backgroundColor: surface,
        labelStyle: const TextStyle(color: navy, fontWeight: FontWeight.w600),
        secondaryLabelStyle: const TextStyle(color: white, fontWeight: FontWeight.w600),
        side: const BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        checkmarkColor: gold,
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: navy,
        contentTextStyle: TextStyle(color: white),
        behavior: SnackBarBehavior.floating,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: navy),
    );
  }
}

/// Logotipo "UPSGlam": UPS en azul, Glam en dorado.
class UpsLogo extends StatelessWidget {
  const UpsLogo({super.key, this.size = 26, this.onDark = false});

  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w900,
          fontStyle: FontStyle.italic,
          letterSpacing: -0.5,
        ),
        children: [
          TextSpan(text: 'UPS', style: TextStyle(color: onDark ? Ups.white : Ups.navy)),
          const TextSpan(text: 'Glam', style: TextStyle(color: Ups.gold)),
        ],
      ),
    );
  }
}

/// Ícono representativo de cada filtro.
IconData filterIcon(String code) => switch (code) {
      'media' => Icons.blur_on,
      'nitidez' => Icons.center_focus_strong,
      'laplaciano' => Icons.texture,
      'montaje_don_bosco' => Icons.face_retouching_natural,
      'firma_don_bosco' => Icons.draw,
      'comic' => Icons.auto_awesome_mosaic,
      'glitch' => Icons.graphic_eq,
      'neon' => Icons.flare,
      _ => Icons.auto_fix_high,
    };

/// "hace 5 min", "hace 2 h", "hace 3 d" o la fecha.
String timeAgo(DateTime? date) {
  if (date == null) return '';
  final d = DateTime.now().difference(date.toLocal());
  if (d.inSeconds < 60) return 'justo ahora';
  if (d.inMinutes < 60) return 'hace ${d.inMinutes} min';
  if (d.inHours < 24) return 'hace ${d.inHours} h';
  if (d.inDays < 7) return 'hace ${d.inDays} d';
  final l = date.toLocal();
  return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}/${l.year}';
}

/// 1550336 -> "1.55 M"
String compactNumber(num? n) {
  if (n == null) return '-';
  if (n >= 1e6) return '${(n / 1e6).toStringAsFixed(2)} M';
  if (n >= 1e3) return '${(n / 1e3).toStringAsFixed(1)} k';
  return n.toString();
}
