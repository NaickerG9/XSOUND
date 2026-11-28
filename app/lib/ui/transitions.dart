import 'package:flutter/material.dart';

/// Transición común de XSOUND para entrar en álbumes, artistas, listas y
/// letras: fundido corto + un desplazamiento mínimo, solo con transform y
/// opacidad. Es más rápida que la transición de plataforma y no reconstruye la
/// pantalla de destino en cada frame.
class XPage {
  const XPage._();

  static Route<T> route<T>({
    required Widget page,
    bool opaque = true,
    Duration duration = const Duration(milliseconds: 175),
    Duration reverseDuration = const Duration(milliseconds: 130),
    bool fromBottom = false,
  }) {
    return PageRouteBuilder<T>(
      opaque: opaque,
      transitionDuration: duration,
      reverseTransitionDuration: reverseDuration,
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (context, animation, secondary, child) {
        final move = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        final fade = CurvedAnimation(
          parent: animation,
          curve: const Interval(0, 0.82, curve: Curves.easeOut),
          reverseCurve: const Interval(0.25, 1, curve: Curves.easeIn),
        );
        return FadeTransition(
          opacity: fade,
          child: Transform.translate(
            offset: Offset(
              fromBottom ? 0 : (1 - move.value) * 10,
              fromBottom ? (1 - move.value) * 16 : (1 - move.value) * 2,
            ),
            child: RepaintBoundary(child: child),
          ),
        );
      },
    );
  }
}
