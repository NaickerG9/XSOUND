import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/track.dart';
import '../../services/library_store.dart';
import 'common.dart';

/// Extrae el color dominante de una portada y lo recuerda.
///
/// Se calcula una sola vez por canción/álbum: un promedio con peso para los
/// colores saturados, así el ambiente tiene vida en vez de quedarse gris.
class CoverColor {
  CoverColor._();

  static final Map<String, Color> _cache = {};
  static final Map<String, Future<Color?>> _pending = {};
  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );

  static Color? cached(String key) => _cache[key];

  /// Tinte suave y legible sobre fondo oscuro. Se comparte entre Inicio y
  /// Biblioteca para que el mismo color gobierne las distintas pantallas.
  static Color soft(Color color) {
    final hsl = HSLColor.fromColor(color);
    return hsl
        .withSaturation(hsl.saturation.clamp(0.20, 0.52))
        .withLightness(0.49)
        .toColor();
  }

  static Future<Color?> resolve(String key, {String? url, String? filePath}) {
    final hit = _cache[key];
    if (hit != null) return Future.value(hit);
    final pending = _pending[key];
    if (pending != null) return pending;

    final future = _compute(url: url, filePath: filePath).then((color) {
      if (color != null) _cache[key] = color;
      _pending.remove(key);
      return color;
    });
    _pending[key] = future;
    return future;
  }

  static Future<Color?> _compute({String? url, String? filePath}) async {
    try {
      Uint8List? bytes;
      if (filePath != null) {
        final file = File(filePath);
        if (await file.exists()) bytes = await file.readAsBytes();
      }
      if ((bytes == null || bytes.isEmpty) && url != null && url.isNotEmpty) {
        final res = await _dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            followRedirects: true,
            headers: {'User-Agent': 'Mozilla/5.0'},
          ),
        );
        final data = res.data;
        if (data != null && data.isNotEmpty) bytes = Uint8List.fromList(data);
      }
      if (bytes == null || bytes.isEmpty) return null;

      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 20,
        targetHeight: 20,
      );
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      frame.image.dispose();
      codec.dispose();
      if (data == null) return null;
      return _dominant(data.buffer.asUint8List());
    } catch (_) {
      return null;
    }
  }

  static Color _dominant(Uint8List rgba) {
    var r = 0.0, g = 0.0, b = 0.0, weight = 0.0;
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      final pr = rgba[i] / 255.0;
      final pg = rgba[i + 1] / 255.0;
      final pb = rgba[i + 2] / 255.0;
      final maxc = max(pr, max(pg, pb));
      final minc = min(pr, min(pg, pb));
      final sat = maxc - minc;
      final lum = 0.2126 * pr + 0.7152 * pg + 0.0722 * pb;
      // Los bordes negros o blancos no aportan color.
      if (lum < 0.05 || lum > 0.95) continue;
      final w =
          0.15 +
          sat * 2.4 +
          (1 - (lum - 0.55).abs() * 1.7).clamp(0.0, 1.0) * 0.4;
      r += pr * w;
      g += pg * w;
      b += pb * w;
      weight += w;
    }
    if (weight <= 0) return const Color(0xFF4A4A55);

    final raw = Color.fromARGB(
      255,
      (r / weight * 255).round().clamp(0, 255),
      (g / weight * 255).round().clamp(0, 255),
      (b / weight * 255).round().clamp(0, 255),
    );
    final hsl = HSLColor.fromColor(raw);
    return hsl
        .withSaturation((hsl.saturation * 1.15 + 0.14).clamp(0.3, 0.86))
        .withLightness(0.42)
        .toColor();
  }
}

/// Fondo ambiental: la portada de la canción que suena se convierte en un
/// degradado difuminado. Nada se anima a 60 fps: el color hace un fundido
/// lento al cambiar de canción, así la app se siente fluida y gasta menos.
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({
    super.key,
    this.track,
    this.imageUrl,
    this.imageKey,
    this.fallbackSeed = 'xsound',
    this.intensity = 1,
    this.fadeBottom = true,
  });

  final Track? track;
  final String? imageUrl;
  final String? imageKey;
  final String fallbackSeed;
  final double intensity;
  final bool fadeBottom;

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground> {
  Color? _tint;
  ImageProvider? _image;
  String _key = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant AmbientBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track?.id != widget.track?.id ||
        oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.imageKey != widget.imageKey) {
      _sync();
    }
  }

  void _sync() {
    final key = widget.imageKey ?? widget.track?.id ?? widget.fallbackSeed;
    if (key == _key) return;
    _key = key;

    final library = context.read<LibraryStore>();
    final track = widget.track;
    // La carátula del álbum guardada en el teléfono vale tanto como la de la
    // canción: así el fondo y la cabecera se ven bien sin conexión.
    final albumKey = widget.imageKey;
    final cover = track != null
        ? library.coverFileOf(track.id)
        : (albumKey == null ? null : library.albumCoverFileOf(albumKey));
    // Ojo: una URL vacía no debe tapar la carátula de la canción.
    final explicitUrl = widget.imageUrl;
    final url = (explicitUrl != null && explicitUrl.isNotEmpty)
        ? explicitUrl
        : (track?.thumbnail ?? '');

    // Al fondo se le aplica un desenfoque muy fuerte, así que no hace falta
    // decodificar la portada a tamaño completo: una versión pequeña ahorra
    // memoria y tiempo de decodificación en cada cambio de canción.
    ImageProvider? provider = cover != null
        ? FileImage(cover)
        : (url.isNotEmpty ? NetworkImage(url) : null);
    if (provider != null) {
      provider = ResizeImage.resizeIfNeeded(220, null, provider);
    }
    _image = provider;

    final cached = CoverColor.cached(key);
    _tint = cached ?? Artwork.colorFor(key);
    if (cached != null) return;

    CoverColor.resolve(key, url: url, filePath: cover?.path).then((color) {
      if (!mounted || _key != key || color == null) return;
      setState(() => _tint = color);
    });
  }

  @override
  Widget build(BuildContext context) {
    // Modo negro mate: ni portada difuminada ni degradados, solo negro sólido.
    if (context.select<LibraryStore, bool>((l) => l.matteMode)) {
      return const RepaintBoundary(child: ColoredBox(color: XC.bg));
    }
    final base = _tint ?? Artwork.colorFor(widget.fallbackSeed);
    final hsl = HSLColor.fromColor(base);
    final wash = hsl
        .withSaturation(max(hsl.saturation, 0.62))
        .withLightness(0.47)
        .toColor();
    final deep = hsl.withLightness(0.16).toColor();
    final strength = widget.intensity.clamp(0.0, 1.0);

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: XC.bg),
          // Mancha de color principal: cambia con un fundido suave.
          AnimatedContainer(
            duration: const Duration(milliseconds: 800),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.55, -0.85),
                radius: 1.4,
                colors: [
                  wash.withValues(alpha: 0.8 * strength),
                  deep.withValues(alpha: 0.36 * strength),
                  XC.bg.withValues(alpha: 0),
                ],
                stops: const [0, 0.58, 1],
              ),
            ),
          ),
          // La portada difuminada ocupa toda la pantalla. Antes se dibujaba
          // en un rectángulo más alto que ancho y con TileMode.decal: en
          // pantallas largas se veía el borde del desenfoque como una banda
          // de otro color. Ahora se estira a pantalla completa y el filtro
          // usa clamp, así el blur es continuo de arriba a abajo.
          if (_image != null)
            Positioned.fill(
              child: IgnorePointer(
                // RepaintBoundary propio: el desenfoque se calcula una vez y
                // se reutiliza mientras se hace scroll o se abren hojas; sin
                // esto se volvía a difuminar en cada frame.
                child: RepaintBoundary(
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: 16,
                      sigmaY: 16,
                      tileMode: TileMode.clamp,
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 420),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeIn,
                      // SizedBox.expand fuerza a la imagen a ocupar toda la
                      // pantalla; si no, el AnimatedSwitcher la deja con su
                      // tamaño natural (16:9) y el desenfoque se corta.
                      child: SizedBox.expand(
                        key: ValueKey(_key),
                        child: Opacity(
                          opacity: 0.54 * strength,
                          child: Image(
                            image: _image!,
                            fit: BoxFit.cover,
                            alignment: Alignment.center,
                            gaplessPlayback: true,
                            filterQuality: FilterQuality.low,
                            errorBuilder: (_, __, ___) =>
                                const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          // Un velo oscuro suave: con el blur a pantalla completa el texto
          // sigue teniendo contraste sin que la app se vea nocturna.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x0D08080A), Color(0x4D08080A)],
              ),
            ),
          ),
          // Sin soplo verde: antes teñía la barra de estado y creaba un
          // degradado distinto sobre el blur ambiental.
          if (widget.fadeBottom)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x0008080A),
                    Color(0x3308080A),
                    Color(0xE608080A),
                  ],
                  stops: [0, 0.42, 1],
                ),
              ),
            ),
          // Velo neutro bajo la barra de estado. La barra es transparente y,
          // sin esto, el wash ambiental (a veces verde) se ve a través de ella.
          // Con este degradado se intuye el blur, pero sin ningún tinte.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: MediaQuery.paddingOf(context).top + 26,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x7808080A), Color(0x0008080A)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
