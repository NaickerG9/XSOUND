import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/track.dart';
import '../../services/library_store.dart';

/// Igual que [FileImage], pero con la versión de la carátula en la identidad.
/// Sin esto, reemplazar el .jpg no cambia la clave de caché y se sigue viendo
/// la portada anterior aunque el archivo ya sea otro.
class _VersionedFileImage extends FileImage {
  const _VersionedFileImage(File file, this.version) : super(file);

  final int version;

  @override
  bool operator ==(Object other) =>
      other is _VersionedFileImage &&
      version == other.version &&
      super == other;

  @override
  int get hashCode => Object.hash(super.hashCode, version);
}

/// Portada de una canción. Usa la copia local (offline) si existe.
class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.track,
    this.size,
    this.radius = 8,
    this.borderRadius,
    this.fit = BoxFit.cover,
    this.animated = false,
    this.forcedUrl,
    this.preferForced = false,
  });

  final Track track;
  final double? size;
  final double radius;
  final BorderRadius? borderRadius;
  final BoxFit fit;

  /// Usa el preview animado de YouTube (o su copia descargada). Solo conviene
  /// activarlo en el reproductor: en listas grandes gastaría batería.
  final bool animated;

  /// Carátula que manda en este contexto (por ejemplo la del álbum). Se usa
  /// en lugar de la miniatura antigua de la canción, pero una portada elegida
  /// por el usuario sigue teniendo prioridad.
  final String? forcedUrl;

  /// En un álbum, la carátula del disco manda sobre la miniatura vieja del
  /// vídeo. La portada que eligió el usuario sigue ganando.
  final bool preferForced;

  /// `FileImage` se compara solo por ruta: si copiamos otra imagen al mismo
  /// .jpg, Flutter reutiliza la vieja. Esta variante incluye la versión en la
  /// igualdad para que la nueva carátula se decode de verdad.
  static int _stamp(File file) {
    try {
      return file.lastModifiedSync().millisecondsSinceEpoch;
    } catch (_) {
      return 0;
    }
  }

  static Color colorFor(String id) {
    final hash = id.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff);
    final random = Random(hash);
    final hue = random.nextDouble() * 360;
    return HSLColor.fromAHSL(1, hue, 0.45, 0.32).toColor();
  }

  @override
  Widget build(BuildContext context) {
    // Solo se reconstruye si cambia la portada local de ESTA canción.
    final local = context.select<LibraryStore, File?>(
      (library) => library.coverFileOf(track.id),
    );
    // La versión cambia cuando se sustituye el .jpg: obliga a reconstruir y a
    // usar la imagen nueva aunque la ruta del archivo sea la misma.
    final version = context.select<LibraryStore, int>(
      (library) => library.coverVersion(track.id),
    );
    final customCover = context.select<LibraryStore, bool>(
      (library) => library.hasCustomCover(track.id),
    );
    final localAnimated = !animated
        ? null
        : context.select<LibraryStore, File?>(
            (library) => library.animatedCoverFileOf(track.id),
          );
    final offline = context.select<LibraryStore, bool>(
      (library) => library.offlineMode,
    );
    final br = borderRadius ?? BorderRadius.circular(radius);
    final fallbackColor = colorFor(track.id);
    final dpr = MediaQuery.devicePixelRatioOf(context);

    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Decodificamos a un ancho razonable. Nunca forzamos un cuadrado:
          // las carátulas rectangulares se estiraban y se veían borrosas.
          final double? target =
              size ??
              (constraints.hasBoundedWidth && constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : null);
          final int? decodeWidth = target == null
              ? null
              : (target * dpr).round().clamp(32, 2048);

          Widget placeholder() => Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  fallbackColor,
                  Color.lerp(fallbackColor, Colors.black, 0.55)!,
                ],
              ),
            ),
            child: Center(
              child: Icon(
                Icons.music_note_rounded,
                size: (size ?? 64) * 0.34,
                color: Colors.white.withValues(alpha: 0.35),
              ),
            ),
          );

          final forced = forcedUrl != null && forcedUrl!.isNotEmpty;
          final url = forced ? forcedUrl! : track.thumbnail;
          // Prioridad: carátula elegida por el usuario > carátula del álbum >
          // miniatura guardada al descargar > miniatura de YouTube.
          final useLocal =
              local != null &&
              !(forced && preferForced && !customCover && !offline);
          final Widget staticImage = useLocal
              ? Image(
                  image: ResizeImage.resizeIfNeeded(
                    decodeWidth,
                    null,
                    _VersionedFileImage(local, version),
                  ),
                  fit: fit,
                  gaplessPlayback: true,
                  key: ValueKey('cover-${track.id}-$version-${_stamp(local)}'),
                  errorBuilder: (_, __, ___) => placeholder(),
                )
              : Image.network(
                  url,
                  fit: fit,
                  gaplessPlayback: true,
                  cacheWidth: decodeWidth,
                  // hq720 no existe para todos los videos: usamos mqdefault
                  // como respaldo.
                  errorBuilder: (_, __, ___) => Image.network(
                    'https://i.ytimg.com/vi/${track.id}/mqdefault.jpg',
                    fit: fit,
                    gaplessPlayback: true,
                    cacheWidth: decodeWidth,
                    errorBuilder: (_, __, ___) => placeholder(),
                  ),
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return placeholder();
                  },
                );

          Widget image = staticImage;
          if (animated) {
            // Primero la copia animada descargada (funciona sin internet);
            // si no existe, el preview firmado de YouTube; y si falla, la
            // carátula estática de siempre.
            if (localAnimated != null) {
              image = Image.file(
                localAnimated,
                fit: fit,
                gaplessPlayback: true,
                key: ValueKey('anim-${track.id}-${_stamp(localAnimated)}'),
                errorBuilder: (_, __, ___) => staticImage,
              );
            } else if (!offline && track.animatedThumbnail.isNotEmpty) {
              image = Image.network(
                track.animatedThumbnail,
                fit: fit,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => staticImage,
                loadingBuilder: (context, child, progress) =>
                    progress == null ? child : staticImage,
              );
            }
          }

          if (url.isEmpty && !useLocal && localAnimated == null) {
            image = placeholder();
          }

          return SizedBox(
            width: size,
            height: size,
            child: ClipRRect(
              borderRadius: br,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(color: fallbackColor),
                  image,
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Logo de XSOUND: la X es el ícono y "SOUND" va pegado a su lado.
class BrandMark extends StatelessWidget {
  const BrandMark({
    super.key,
    this.size = 30,
    this.showText = true,
    this.gap = 2,
  });

  final double size;
  final bool showText;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Image.asset(
          'assets/images/logo.png',
          width: size * 1.12,
          height: size * 1.12,
          filterQuality: FilterQuality.medium,
        ),
        if (showText) ...[
          SizedBox(width: gap),
          Text(
            'SOUND',
            style: TextStyle(
              fontSize: size * 0.64,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              height: 1,
              color: XC.text,
            ),
          ),
        ],
      ],
    );
  }
}

/// Portada de un álbum o playlist. Prioriza la copia original guardada en el
/// teléfono (funciona sin conexión) y, si no existe, usa la URL de YouTube.
class AlbumArtwork extends StatelessWidget {
  const AlbumArtwork({
    super.key,
    required this.albumId,
    required this.url,
    this.track,
    this.size,
    this.radius = 8,
    this.fit = BoxFit.cover,
  });

  final String albumId;
  final String url;
  final Track? track;
  final double? size;
  final double radius;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final local = context.select<LibraryStore, File?>(
      (library) => library.albumCoverFileOf(albumId),
    );
    final version = context.select<LibraryStore, int>(
      (library) => library.albumCoverVersion(albumId),
    );
    final radiusValue = BorderRadius.circular(radius);
    final dpr = MediaQuery.devicePixelRatioOf(context);

    Widget fallback() {
      final t = track;
      if (t != null) {
        return Artwork(track: t, size: size, radius: radius, fit: fit);
      }
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFF24242C),
          borderRadius: radiusValue,
        ),
        child: Icon(
          Icons.album_rounded,
          size: (size ?? 64) * 0.34,
          color: XC.textSoft,
        ),
      );
    }

    Widget image;
    if (local != null) {
      final decodeWidth = size == null ? null : (size! * dpr).round();
      image = Image(
        image: ResizeImage.resizeIfNeeded(
          decodeWidth,
          null,
          _VersionedFileImage(local, version),
        ),
        fit: fit,
        gaplessPlayback: true,
        key: ValueKey('album-cover-$albumId-$version'),
        errorBuilder: (_, __, ___) => fallback(),
      );
    } else if (url.isNotEmpty) {
      final decodeWidth = size == null ? null : (size! * dpr).round();
      image = Image.network(
        url,
        fit: fit,
        gaplessPlayback: true,
        cacheWidth: decodeWidth,
        errorBuilder: (_, __, ___) => fallback(),
        loadingBuilder: (context, child, progress) =>
            progress == null ? child : fallback(),
      );
    } else {
      image = fallback();
    }

    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: ClipRRect(borderRadius: radiusValue, child: image),
      ),
    );
  }
}

/// Solo la X blanca de XSOUND: ni círculo ni fondo negro. El archivo ya trae
/// el recorte transparente, así que se ve igual sobre cualquier pantalla.
class BrandBadge extends StatelessWidget {
  const BrandBadge({super.key, this.size = 34});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        'assets/images/logo.png',
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
      ),
    );
  }
}

/// Boton circular (play / pause) con hover agradable.
class CirclePlayButton extends StatefulWidget {
  const CirclePlayButton({
    super.key,
    required this.onPressed,
    this.size = 48,
    this.playing = false,
    this.loading = false,
    this.icon = Icons.play_arrow_rounded,
    this.background,
    this.foreground = Colors.black,
    this.showShadow = true,
  });

  final VoidCallback? onPressed;
  final double size;
  final bool playing;
  final bool loading;
  final IconData icon;
  final Color? background;
  final Color foreground;
  final bool showShadow;

  @override
  State<CirclePlayButton> createState() => _CirclePlayButtonState();
}

class _CirclePlayButtonState extends State<CirclePlayButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _hover && enabled ? 1.07 : 1.0,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          child: Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: enabled ? widget.background ?? XC.accent : XC.surfaceHi,
              shape: BoxShape.circle,
              boxShadow: widget.showShadow && enabled
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.4),
                        blurRadius: widget.size * 0.3,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: widget.loading
                ? Padding(
                    padding: EdgeInsets.all(widget.size * 0.3),
                    child: const CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.black,
                    ),
                  )
                : Icon(
                    widget.playing ? Icons.pause_rounded : widget.icon,
                    size: widget.size * 0.58,
                    color: enabled ? widget.foreground : XC.textDim,
                  ),
          ),
        ),
      ),
    );
  }
}

/// Icono con tooltip y estado hover.
class IconAction extends StatefulWidget {
  const IconAction({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.size = 18,
    this.color = XC.textSoft,
    this.active = false,
    this.activeColor,
    this.padding = 8,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final Color color;
  final bool active;
  final Color? activeColor;
  final double padding;

  @override
  State<IconAction> createState() => _IconActionState();
}

class _IconActionState extends State<IconAction> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.active
        ? widget.activeColor ?? XC.accent
        : _hover
        ? Colors.white
        : widget.color;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: EdgeInsets.all(widget.padding),
            child: Icon(widget.icon, size: widget.size, color: color),
          ),
        ),
      ),
    );
  }
}

/// Anillo de progreso para descargas.
class DownloadRing extends StatelessWidget {
  const DownloadRing({
    super.key,
    required this.progress,
    this.size = 22,
    this.color,
  });

  final double progress;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? XC.accent;
    return SizedBox(
      width: size,
      height: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: progress),
        duration: const Duration(milliseconds: 250),
        builder: (context, value, _) => Stack(
          alignment: Alignment.center,
          children: [
            CircularProgressIndicator(
              value: value,
              strokeWidth: 2.4,
              backgroundColor: Colors.white.withValues(alpha: 0.14),
              valueColor: AlwaysStoppedAnimation(accent),
            ),
            Icon(Icons.arrow_downward_rounded, size: size * 0.5, color: accent),
          ],
        ),
      ),
    );
  }
}

/// Badge pequeno tipo "OFFLINE".
class PillBadge extends StatelessWidget {
  const PillBadge({super.key, required this.text, this.icon, this.color});

  final String text;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? XC.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: accent.withValues(alpha: 0.35), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 10, color: accent),
            const SizedBox(width: 3),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 9,
              height: 1.2,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.onSeeAll,
    this.trailing,
  });

  final String title;
  final VoidCallback? onSeeAll;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14, top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: XC.text,
              ),
            ),
          ),
          if (trailing != null) trailing!,
          if (onSeeAll != null)
            TextButton(
              onPressed: onSeeAll,
              style: TextButton.styleFrom(
                foregroundColor: XC.textDim,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Ver todo',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }
}

/// Shimmer simple para estados de carga.
class ShimmerBox extends StatefulWidget {
  const ShimmerBox({super.key, this.width, this.height, this.radius = 8});

  final double? width;
  final double? height;
  final double radius;

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(-1 + t * 2, 0),
              end: Alignment(1 + t * 2, 0),
              colors: const [
                Color(0xFF1B1B20),
                Color(0xFF27272E),
                Color(0xFF1B1B20),
              ],
            ),
          ),
        );
      },
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: XC.surfaceHi,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 32, color: XC.textDim),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: XC.text,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 8),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: XC.textDim,
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// Muestra un mensaje (snackbar) con estilo XSOUND.
void showToast(
  BuildContext context,
  String message, {
  bool error = false,
  IconData? icon,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  // El mini reproductor y la barra inferior viven en la parte de abajo: el
  // aviso se coloca por encima para no taparlos (antes quedaba encima de la
  // lista y del propio reproductor).
  final bottomInset = MediaQuery.maybePaddingOf(context)?.bottom ?? 0;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(12, 0, 12, 78 + bottomInset),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        duration: const Duration(seconds: 3),
        content: Row(
          children: [
            Icon(
              icon ??
                  (error
                      ? Icons.error_outline_rounded
                      : Icons.check_circle_rounded),
              size: 18,
              color: error ? XC.danger : XC.accent,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
}

bool isDesktop(BuildContext context) => MediaQuery.sizeOf(context).width >= 900;

class NetworkImageFile extends StatelessWidget {
  const NetworkImageFile({super.key, required this.file});

  final File file;

  @override
  Widget build(BuildContext context) => Image.file(file, fit: BoxFit.cover);
}
