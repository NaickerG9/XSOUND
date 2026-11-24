import 'package:flutter/material.dart';

/// Paleta de XSOUND (inspirada en Spotify, con identidad propia).
class XC {
  static const bg = Color(0xFF08080A);
  static const bgSoft = Color(0xFF101013);
  static const sidebar = Color(0xFF070708);
  static const surface = Color(0xFF17171B);
  static const surfaceHi = Color(0xFF232329);
  static const surfaceHover = Color(0xFF2A2A31);
  static const border = Color(0xFF2E2E36);

  /// Se actualiza según el icono elegido (y al activar el modo negro mate).
  static Color accent = const Color(0xFF1ED760);
  static Color accentDark = const Color(0xFF149C45);
  static bool matte = false;
  static String _iconVariant = '';

  /// Aplica la paleta del icono activo. En modo mate el fondo es negro sólido
  /// y el color de acento es el del icono (blanco para el clásico).
  static void applyPalette({
    required String iconVariant,
    required bool matteMode,
  }) {
    if (_iconVariant == iconVariant && matte == matteMode) return;
    _iconVariant = iconVariant;
    matte = matteMode;
    // Con blur ambiental se mantiene el verde de siempre: el color del icono
    // solo tiñe la interfaz cuando el usuario activa el negro mate.
    if (!matteMode) {
      accent = const Color(0xFF1ED760);
      accentDark = const Color(0xFF149C45);
      return;
    }
    accent = switch (iconVariant) {
      'classic' => Colors.white,
      'neon' => const Color(0xFF1ED760),
      'aurora' => const Color(0xFF9C7BFF),
      'gold' => const Color(0xFFE9C46A),
      'ice' => const Color(0xFF7FE3FF),
      'ruby' => const Color(0xFFFF7A9A),
      _ => const Color(0xFF1ED760),
    };
    accentDark = switch (iconVariant) {
      'classic' => const Color(0xFFB9B9C2),
      'neon' => const Color(0xFF149C45),
      'aurora' => const Color(0xFF6E4FD1),
      'gold' => const Color(0xFF9A7B2B),
      'ice' => const Color(0xFF3E9BB5),
      'ruby' => const Color(0xFFB84D6D),
      _ => const Color(0xFF149C45),
    };
  }

  static const text = Color(0xFFFFFFFF);
  static const textSoft = Color(0xFFB9B9C2);
  static const textDim = Color(0xFF8A8A95);
  static const danger = Color(0xFFFF5C5C);
  static const warning = Color(0xFFFFC107);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.dark(
    primary: XC.accent,
    onPrimary: Colors.black,
    secondary: XC.accent,
    onSecondary: Colors.black,
    surface: XC.surface,
    onSurface: XC.text,
    error: XC.danger,
    onError: Colors.black,
    surfaceContainerHighest: XC.surfaceHi,
  );

  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    fontFamily: 'Manrope',
    scaffoldBackgroundColor: XC.bg,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: Colors.transparent,
    canvasColor: XC.bg,
    dividerColor: XC.border,
    visualDensity: VisualDensity.standard,
  );

  return base.copyWith(
    // Transiciones de ventana suaves: fundido + un deslizamiento muy corto.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: SoftPageTransitionsBuilder(),
        TargetPlatform.linux: SoftPageTransitionsBuilder(),
        TargetPlatform.macOS: SoftPageTransitionsBuilder(),
        TargetPlatform.windows: SoftPageTransitionsBuilder(),
        TargetPlatform.iOS: SoftPageTransitionsBuilder(),
      },
    ),
    textTheme: base.textTheme
        .apply(bodyColor: XC.text, displayColor: XC.text)
        .copyWith(
          displayLarge: const TextStyle(
            fontWeight: FontWeight.w800,
            letterSpacing: -1.5,
          ),
          displayMedium: const TextStyle(
            fontWeight: FontWeight.w800,
            letterSpacing: -1.2,
          ),
          headlineMedium: const TextStyle(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.8,
          ),
          headlineSmall: const TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
          titleLarge: const TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
          titleMedium: const TextStyle(fontWeight: FontWeight.w600),
          bodyMedium: const TextStyle(fontWeight: FontWeight.w500),
        ),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: XC.text,
      inactiveTrackColor: Colors.white.withValues(alpha: 0.18),
      thumbColor: XC.text,
      overlayColor: Colors.white.withValues(alpha: 0.08),
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.black : Colors.white,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? XC.accent : XC.surfaceHi,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? XC.accent : XC.border,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: XC.surfaceHi,
      hintStyle: const TextStyle(
        color: XC.textDim,
        fontWeight: FontWeight.w500,
      ),
      prefixIconColor: XC.textSoft,
      suffixIconColor: XC.textSoft,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: const BorderSide(color: Colors.white54, width: 1.2),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: XC.surfaceHi,
      contentTextStyle: const TextStyle(
        color: XC.text,
        fontWeight: FontWeight.w600,
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      insetPadding: const EdgeInsets.all(16),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(Colors.white.withValues(alpha: 0.16)),
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: XC.surfaceHi,
        borderRadius: BorderRadius.circular(6),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12)],
      ),
      textStyle: const TextStyle(
        color: XC.text,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      waitDuration: const Duration(milliseconds: 500),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: XC.bgSoft,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
  );
}

/// Entrada de pantalla tipo iOS pero con más aire: la página aparece con un
/// fundido y se desliza apenas 4 px. Al volver, el gesto se siente inmediato.
class SoftPageTransitionsBuilder extends PageTransitionsBuilder {
  const SoftPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final slide = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final fade = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.0, 0.78, curve: Curves.easeOut),
    );
    return FadeTransition(
      opacity: fade,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0.035, 0.012),
          end: Offset.zero,
        ).animate(slide),
        child: child,
      ),
    );
  }
}
