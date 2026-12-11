import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/library_store.dart';
import 'common.dart';

/// Abre el regalo navideño. Se muestra una sola vez por año: la reclamación
/// se guarda en [LibraryStore] para no regalar monedas dos veces.
Future<void> showChristmasGift(
  BuildContext context, {
  required int year,
  int amount = 365,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Regalo de Navidad',
    barrierColor: Colors.black.withValues(alpha: 0.84),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (_, __, ___) =>
        ChristmasGiftDialog(year: year, amount: amount),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween(begin: 0.92, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class ChristmasGiftDialog extends StatefulWidget {
  const ChristmasGiftDialog({
    super.key,
    required this.year,
    required this.amount,
  });

  final int year;
  final int amount;

  @override
  State<ChristmasGiftDialog> createState() => _ChristmasGiftDialogState();
}

class _ChristmasGiftDialogState extends State<ChristmasGiftDialog>
    with TickerProviderStateMixin {
  late final AnimationController _snow = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 16),
  )..repeat();
  late final AnimationController _unwrap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 780),
  );

  bool _opening = false;
  bool _opened = false;
  bool _claimed = false;

  @override
  void dispose() {
    _snow.dispose();
    _unwrap.dispose();
    super.dispose();
  }

  Future<void> _openGift() async {
    if (_opening || _opened) return;
    setState(() => _opening = true);
    await _unwrap.forward();
    if (!mounted) return;
    final library = context.read<LibraryStore>();
    final claimed = library.claimChristmasGift(
      widget.year,
      amount: widget.amount,
    );
    if (!mounted) return;
    setState(() {
      _opening = false;
      _opened = true;
      _claimed = claimed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < 670;
    return PopScope(
      canPop: false,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 390),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF13251A),
                    Color(0xFF090D0A),
                    Color(0xFF160B0B),
                  ],
                  stops: [0, 0.56, 1],
                ),
                border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _snow,
                        builder: (context, _) =>
                            CustomPaint(painter: _SnowPainter(_snow.value)),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      24,
                      compact ? 22 : 30,
                      24,
                      compact ? 20 : 26,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.10),
                            ),
                          ),
                          child: Text(
                            '${widget.year} · 25 DE DICIEMBRE',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.1,
                              color: Colors.white.withValues(alpha: 0.72),
                            ),
                          ),
                        ),
                        SizedBox(height: compact ? 12 : 18),
                        Text(
                          _opened ? '¡Feliz Navidad!' : 'Tienes un regalo',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: compact ? 25 : 29,
                            height: 1.05,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          _opened
                              ? 'XSOUND te desea unas fiestas llenas de buena música.'
                              : 'Ábrelo para empezar el día con 365 monedas.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: XC.textSoft,
                          ),
                        ),
                        SizedBox(height: compact ? 14 : 22),
                        if (!_opened)
                          _GiftBox(
                            controller: _unwrap,
                            onTap: _openGift,
                            opening: _opening,
                          )
                        else
                          _GiftResult(coins: widget.amount, claimed: _claimed),
                        SizedBox(height: compact ? 14 : 22),
                        if (!_opened)
                          Text(
                            'Toca el regalo para desenvolverlo',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.5),
                            ),
                          )
                        else
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: () => Navigator.of(context).maybePop(),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFFFE08A),
                                foregroundColor: Colors.black,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              child: const Text(
                                'Seguir escuchando',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GiftBox extends StatelessWidget {
  const _GiftBox({
    required this.controller,
    required this.onTap,
    required this.opening,
  });

  final AnimationController controller;
  final VoidCallback onTap;
  final bool opening;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final t = Curves.easeInCubic.transform(controller.value);
          final scale = 1 + sin(t * pi) * 0.12;
          final angle = sin(t * pi) * 0.08;
          return Opacity(
            opacity: (1 - t).clamp(0.0, 1.0),
            child: Transform.rotate(
              angle: angle,
              child: Transform.scale(
                scale: scale,
                child: SizedBox(
                  width: 176,
                  height: 158,
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      // Sombra cálida del regalo.
                      Positioned(
                        bottom: 0,
                        child: Container(
                          width: 132,
                          height: 16,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFFF6B5E)
                                    .withValues(alpha: 0.32),
                                blurRadius: 26,
                                spreadRadius: 4,
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Cuerpo de la caja.
                      Positioned(
                        bottom: 8,
                        child: Container(
                          width: 132,
                          height: 96,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFFE94B4B), Color(0xFF9E2028)],
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                          ),
                        ),
                      ),
                      // Lazo vertical.
                      Positioned(
                        bottom: 8,
                        child: Container(
                          width: 18,
                          height: 96,
                          color: const Color(0xFFFFD86B),
                        ),
                      ),
                      // Tapa.
                      Positioned(
                        top: 34,
                        child: Container(
                          width: 148,
                          height: 34,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            gradient: const LinearGradient(
                              colors: [Color(0xFFF25E5E), Color(0xFFB72A33)],
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.18),
                            ),
                          ),
                        ),
                      ),
                      // Lazo de arriba.
                      Positioned(
                        top: 8,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Transform.rotate(angle: -0.5, child: _bow()),
                            const SizedBox(width: 2),
                            Transform.rotate(angle: 0.5, child: _bow()),
                          ],
                        ),
                      ),
                      Positioned(
                        bottom: 30,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: const BoxDecoration(
                            color: Color(0xFFFFE8A8),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.favorite_rounded,
                            size: 12,
                            color: Color(0xFF9E2028),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _bow() => Container(
    width: 34,
    height: 22,
    decoration: BoxDecoration(
      color: const Color(0xFFFFD86B),
      borderRadius: BorderRadius.circular(14),
    ),
  );
}

class _GiftResult extends StatelessWidget {
  const _GiftResult({required this.coins, required this.claimed});

  final int coins;
  final bool claimed;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 620),
      curve: Curves.easeOutBack,
      builder: (context, value, child) => Transform.scale(
        scale: value,
        child: Opacity(opacity: value.clamp(0.0, 1.0), child: child),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                center: Alignment(-0.35, -0.4),
                radius: 0.9,
                colors: [
                  Color(0xFFFFF1B8),
                  Color(0xFFF5B92E),
                  Color(0xFF9A6508),
                ],
                stops: [0, 0.62, 1],
              ),
              border: Border.all(color: const Color(0xFFFFF3C4), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFF5B92E).withValues(alpha: 0.38),
                  blurRadius: 28,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Center(child: BrandBadge(size: 38)),
          ),
          const SizedBox(height: 12),
          Text(
            '+$coins',
            style: const TextStyle(
              fontSize: 34,
              height: 1,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.5,
              color: Color(0xFFFFE8A8),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            claimed ? 'monedas añadidas' : 'monedas',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: XC.textSoft,
            ),
          ),
        ],
      ),
    );
  }
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (var i = 0; i < 36; i++) {
      final seed = i * 37.13;
      final drift = sin(progress * 2 * pi + i * 0.7) * 10;
      final x = ((seed * 13.7) % size.width) + drift;
      final y =
          ((seed + progress * size.height * 1.4) % (size.height + 24)) - 12;
      final radius = 0.9 + (i % 3) * 0.7;
      paint.color = Colors.white.withValues(alpha: 0.22 + (i % 4) * 0.08);
      canvas.drawCircle(Offset(x, y), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
