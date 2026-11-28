import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/artist_portrait_service.dart';

/// Foto de perfil del artista (retrato), con carátula del disco como respaldo.
/// La imagen se descarga una sola vez y queda en el teléfono.
class ArtistPortrait extends StatelessWidget {
  const ArtistPortrait({
    super.key,
    required this.name,
    this.fallbackUrl,
    this.fallbackChild,
    this.size,
    this.fit = BoxFit.cover,
    this.radius = 0,
    this.expand = false,
  });

  final String name;
  final String? fallbackUrl;

  /// Respaldo local (por ejemplo la portada elegida por el usuario). Se muestra
  /// mientras llega el retrato o si no hay conexión.
  final Widget? fallbackChild;
  final double? size;
  final BoxFit fit;
  final double radius;

  /// Ocupa todo el padre (para la cabecera a sangre del perfil).
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final service = context.read<ArtistPortraitService>();
    return FutureBuilder<({File? file, String? url})?>(
      future: service.portraitFor(name),
      builder: (context, snapshot) {
        final portrait = snapshot.data;
        Widget image;
        if (portrait?.file != null) {
          image = Image.file(portrait!.file!, fit: fit, gaplessPlayback: true);
        } else if (portrait?.url != null && portrait!.url!.isNotEmpty) {
          image = Image.network(
            portrait.url!,
            fit: fit,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => _fallback(),
          );
        } else if (fallbackChild != null) {
          image = fallbackChild!;
        } else if (fallbackUrl != null && fallbackUrl!.isNotEmpty) {
          image = Image.network(
            fallbackUrl!,
            fit: fit,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => _fallback(),
          );
        } else {
          image = _fallback();
        }
        final child = expand ? SizedBox.expand(child: image) : image;
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: size == null
              ? child
              : SizedBox(width: size, height: size, child: child),
        );
      },
    );
  }

  Widget _fallback() {
    if (fallbackChild != null) return fallbackChild!;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [const Color(0xFF3D2B7A), XC.accent],
        ),
      ),
      child: Icon(
        Icons.person_rounded,
        color: Colors.white.withValues(alpha: 0.75),
        size: (size ?? 120) * 0.42,
      ),
    );
  }
}
