import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// Cabecera que se queda pegada arriba mientras el contenido pasa por debajo.
///
/// [builder] recibe un valor de 1 (expandida) a 0 (compacta) para que cada
/// pantalla pueda desvanecer el saludo o el subtítulo sin reconstruir la lista.
class PinnedHeader extends StatelessWidget {
  const PinnedHeader({
    super.key,
    required this.minExtent,
    required this.maxExtent,
    required this.builder,
  });

  final double minExtent;
  final double maxExtent;
  final Widget Function(BuildContext context, double openness) builder;

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _PinnedHeaderDelegate(
        minExtent: minExtent,
        maxExtent: maxExtent,
        builder: builder,
      ),
    );
  }
}

class _PinnedHeaderDelegate extends SliverPersistentHeaderDelegate {
  _PinnedHeaderDelegate({
    required this.minExtent,
    required this.maxExtent,
    required this.builder,
  });

  @override
  final double minExtent;

  @override
  final double maxExtent;

  final Widget Function(BuildContext context, double openness) builder;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final span = maxExtent - minExtent;
    final openness = span <= 0
        ? 1.0
        : ((maxExtent - shrinkOffset) / span).clamp(0.0, 1.0);
    return DecoratedBox(
      decoration: BoxDecoration(
        // Arriba se funde con el ambiente; al compactarse se vuelve opaca para
        // que las canciones no tapen la hora ni la batería.
        color: Color.lerp(
          XC.bg.withValues(alpha: 0.96),
          XC.bg.withValues(alpha: 0.72),
          openness,
        ),
        border: Border(
          bottom: BorderSide(
            color: Colors.white.withValues(alpha: 0.06 * (1 - openness)),
            width: 0.7,
          ),
        ),
      ),
      child: ClipRect(child: builder(context, openness)),
    );
  }

  @override
  bool shouldRebuild(covariant _PinnedHeaderDelegate oldDelegate) =>
      oldDelegate.minExtent != minExtent ||
      oldDelegate.maxExtent != maxExtent ||
      oldDelegate.builder != builder;
}
