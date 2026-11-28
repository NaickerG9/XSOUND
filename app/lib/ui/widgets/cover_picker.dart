import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/track.dart';
import '../../services/library_store.dart';
import 'common.dart';

/// Resultado de elegir una carátula.
enum CoverPickResult { assigned, restored, failed }

/// Hoja para corregir la portada de una canción usando las carátulas que ya
/// existen en la biblioteca (descargas, recientes y Me gusta).
///
/// Se abre con una pulsación larga sobre cualquier portada. No hay que subir
/// archivos ni conectarse a ningún servicio: las imágenes ya están en el
/// teléfono o se descargan una sola vez de la miniatura de YouTube.
class CoverPickerSheet {
  const CoverPickerSheet._();

  static Future<CoverPickResult?> show(BuildContext context, Track target) {
    return showModalBottomSheet<CoverPickResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => _CoverPicker(target: target),
    );
  }
}

class _CoverPicker extends StatefulWidget {
  const _CoverPicker({required this.target});

  final Track target;

  @override
  State<_CoverPicker> createState() => _CoverPickerState();
}

class _CoverPickerState extends State<_CoverPicker> {
  bool _busy = false;
  late final List<Track> _candidates = _collect();

  List<Track> _collect() {
    final library = context.read<LibraryStore>();
    final seen = <String>{widget.target.id};
    final tracks = <Track>[];
    void add(Track track) {
      if (track.id.isEmpty || !seen.add(track.id)) return;
      // Sin conexión solo tiene sentido ofrecer carátulas que ya están en
      // disco; una URL no se podría mostrar.
      if (library.coverFileOf(track.id) == null &&
          (library.offlineMode || track.thumbnail.isEmpty)) {
        return;
      }
      tracks.add(track);
    }

    for (final track in library.downloadedTracks) {
      add(track);
    }
    for (final track in library.recents) {
      add(track);
    }
    for (final track in library.liked) {
      add(track);
    }
    return tracks.take(90).toList();
  }

  Future<void> _assign(Track source) async {
    if (_busy) return;
    setState(() => _busy = true);
    final library = context.read<LibraryStore>();
    final ok = await library.assignCoverFrom(widget.target, source);
    if (!mounted) return;
    Navigator.of(context)
        .pop(ok ? CoverPickResult.assigned : CoverPickResult.failed);
  }

  Future<void> _restore() async {
    if (_busy) return;
    setState(() => _busy = true);
    await context.read<LibraryStore>().restoreCover(widget.target);
    if (!mounted) return;
    Navigator.of(context).pop(CoverPickResult.restored);
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final width = MediaQuery.sizeOf(context).width;
    final columns = width > 780 ? 6 : (width > 520 ? 4 : 3);
    final target = widget.target;

    return SizedBox(
      height: height * 0.84,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: Color(0xFF121217),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.20),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 10, 12),
              child: Row(
                children: [
                  Artwork(track: target, size: 54, radius: 10),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Elegir carátula',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          target.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: XC.textDim,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconAction(
                    icon: Icons.close_rounded,
                    tooltip: 'Cerrar',
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  Icon(
                    Icons.touch_app_rounded,
                    size: 14,
                    color: XC.accent.withValues(alpha: 0.9),
                  ),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Toca una portada de tu música guardada para usarla aquí.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: XC.textSoft,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _candidates.isEmpty
                  ? const _EmptyCovers()
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 10,
                        childAspectRatio: 0.70,
                      ),
                      itemCount: _candidates.length,
                      itemBuilder: (context, i) {
                        final track = _candidates[i];
                        return _CoverChoice(
                          track: track,
                          enabled: !_busy,
                          onTap: () => _assign(track),
                        );
                      },
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        onPressed: _busy ? null : _restore,
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: const Text('Restaurar la original'),
                        style: TextButton.styleFrom(
                          foregroundColor: XC.textSoft,
                          textStyle: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (_busy)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: XC.accent,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CoverChoice extends StatelessWidget {
  const _CoverChoice({
    required this.track,
    required this.enabled,
    required this.onTap,
  });

  final Track track;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Artwork(track: track, radius: 11),
            ),
            const SizedBox(height: 5),
            Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                height: 1.1,
              ),
            ),
            Text(
              track.cleanArtist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 9.5,
                color: XC.textDim,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyCovers extends StatelessWidget {
  const _EmptyCovers();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.photo_library_outlined,
              size: 38,
              color: XC.textDim.withValues(alpha: 0.8),
            ),
            const SizedBox(height: 12),
            const Text(
              'Todavía no hay otras carátulas guardadas',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 5),
            const Text(
              'Descarga algunas canciones y sus portadas aparecerán aquí '
              'para que puedas reutilizarlas.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: XC.textDim, height: 1.35),
            ),
          ],
        ),
      ),
    );
  }
}
