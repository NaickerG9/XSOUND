import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/track.dart';
import '../../services/download_manager.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import 'common.dart';
import 'cover_picker.dart';

/// Fila de canción al estilo Spotify (lista de resultados / biblioteca).
class TrackTile extends StatefulWidget {
  const TrackTile({
    super.key,
    required this.track,
    this.queueContext,
    this.contextLabel,
    this.showCover = true,
    this.showIndex = false,
    this.index,
    this.dense = false,
    this.trailing,
    this.onTap,
    this.onMore,
    this.onLongPress,

    /// Abre el perfil del artista (discografía) si se proporciona.
    this.onArtistTap,

    /// Carátula del álbum al que pertenece la canción, si aplica.
    this.coverUrl,

    /// En álbumes con preview animado de YouTube, muestra la carátula animada.
    this.animatedCovers = false,
  });

  final Track track;
  final List<Track>? queueContext;
  final String? contextLabel;
  final bool showCover;
  final bool showIndex;
  final int? index;
  final bool dense;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onMore;
  final VoidCallback? onLongPress;
  final VoidCallback? onArtistTap;
  final String? coverUrl;
  final bool animatedCovers;

  @override
  State<TrackTile> createState() => _TrackTileState();
}

class _TrackTileState extends State<TrackTile> {
  bool _hover = false;

  void _play() {
    if (widget.onTap != null) {
      widget.onTap!();
      return;
    }
    final player = context.read<PlayerService>();
    player.playTrack(
      widget.track,
      context: widget.queueContext ?? [widget.track],
      contextLabel: widget.contextLabel,
    );
  }

  void _like() {
    final library = context.read<LibraryStore>();
    final downloads = context.read<DownloadManager>();
    final liked = library.toggleLike(widget.track);
    if (liked && library.autoDownloadOnLike && !widget.track.id.isEmpty) {
      downloads.enqueue(widget.track);
      showToast(context, 'Guardada en Me gusta');
    } else if (liked) {
      showToast(context, 'Guardada en Me gusta');
    }
  }

  void _download() {
    final library = context.read<LibraryStore>();
    final downloads = context.read<DownloadManager>();
    final info = library.downloadOf(widget.track.id);
    if (info.isDone) {
      showToast(context, 'Ya está disponible sin conexión');
      return;
    }
    if (info.isBusy) {
      downloads.cancel(widget.track);
      showToast(context, 'Descarga cancelada');
      return;
    }
    downloads.enqueue(widget.track, force: true);
  }

  Future<void> _pickCover() async {
    final result = await CoverPickerSheet.show(context, widget.track);
    if (!mounted || result == null) return;
    final message = switch (result) {
      CoverPickResult.assigned => 'Portada actualizada',
      CoverPickResult.restored => 'Carátula original restaurada',
      CoverPickResult.failed => 'No se pudo cambiar la portada',
    };
    showToast(context, message, error: result == CoverPickResult.failed);
  }

  @override
  Widget build(BuildContext context) {
    // Selectores: esta fila solo se repinta cuando cambia algo suyo. Antes
    // escuchaba la biblioteca entera y cada progreso de descarga reconstruía
    // todas las canciones de la pantalla.
    final playback = context
        .select<PlayerService, ({bool current, bool playing})>((player) {
          final current = player.isCurrent(widget.track);
          return (current: current, playing: current && player.player.playing);
        });
    final isCurrent = playback.current;
    final isPlaying = playback.playing;
    final liked = context.select<LibraryStore, bool>(
      (library) => library.isLiked(widget.track.id),
    );
    final info = context.select<LibraryStore, DownloadInfo>(
      (library) => library.downloadOf(widget.track.id),
    );
    final narrow = MediaQuery.sizeOf(context).width < 520;

    // En listas numeradas la canción activa lleva un borde blanco: se ve de
    // un vistazo cuál está sonando, aunque el número ya esté reseñado.
    final marked = widget.showIndex && isCurrent;
    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      decoration: BoxDecoration(
        color: _hover
            ? Colors.white.withValues(alpha: 0.08)
            : marked
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: marked
            ? Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1.5)
            : null,
      ),
      padding: EdgeInsets.symmetric(
        horizontal: widget.dense ? 8 : 12,
        vertical: widget.dense ? 6 : 11,
      ),
      child: Row(
        children: [
          if (widget.showIndex && widget.index != null) ...[
            SizedBox(
              width: 26,
              child: _hover
                  ? Icon(Icons.play_arrow_rounded, size: 18, color: XC.text)
                  : Text(
                      '${widget.index! + 1}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: isCurrent ? XC.accent : XC.textDim,
                      ),
                    ),
            ),
            const SizedBox(width: 6),
          ],
          if (widget.showCover)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              // Mantener pulsada la portada abre el selector de carátulas.
              onLongPress: _pickCover,
              child: _Cover(
                track: widget.track,
                coverUrl: widget.coverUrl,
                animated: widget.animatedCovers,
                size: widget.dense ? 40 : 52,
                isCurrent: isCurrent,
                showPlay: _hover,
                isPlaying: isPlaying,
              ),
            ),
          if (widget.showCover) const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.track.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: widget.dense ? 13.5 : 15.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.1,
                          color: isCurrent ? XC.accent : XC.text,
                        ),
                      ),
                    ),
                  ],
                ),
                if (widget.track.cleanArtist.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onArtistTap,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            widget.track.cleanArtist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: widget.dense ? 12.5 : 13,
                              fontWeight: FontWeight.w500,
                              color: XC.textDim,
                            ),
                          ),
                        ),
                        if (widget.track.isVerified) ...[
                          const SizedBox(width: 5),
                          Icon(
                            Icons.verified_rounded,
                            size: 11,
                            color: XC.accent,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (widget.trailing != null) widget.trailing!,
          if (!narrow)
            Text(
              widget.track.durationLabel,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: XC.textDim,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          const SizedBox(width: 6),
          _DownloadButton(info: info, onPressed: _download),
          _LikeButton(liked: liked, onPressed: _like),
          if (widget.onMore != null)
            IconAction(
              icon: Icons.more_horiz_rounded,
              tooltip: 'Mas opciones',
              onPressed: widget.onMore,
            ),
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _play,
        onLongPress: widget.onLongPress,
        child: content,
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({
    required this.track,
    required this.size,
    required this.isCurrent,
    required this.showPlay,
    required this.isPlaying,
    this.coverUrl,
    this.animated = false,
  });

  final Track track;
  final double size;
  final bool isCurrent;
  final bool showPlay;
  final bool isPlaying;
  final String? coverUrl;
  final bool animated;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Artwork(
            track: track,
            size: size,
            radius: 5,
            animated: animated,
            forcedUrl: coverUrl,
            preferForced: coverUrl != null && coverUrl!.isNotEmpty,
          ),
          if (showPlay)
            Container(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Icon(
                isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: Colors.white,
                size: size * 0.55,
              ),
            ),
        ],
      ),
    );
  }
}

class _LikeButton extends StatelessWidget {
  const _LikeButton({required this.liked, required this.onPressed});

  final bool liked;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconAction(
      icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      tooltip: liked ? 'Quitar de Me gusta' : 'Me gusta (y descargar)',
      active: liked,
      onPressed: onPressed,
      size: 17,
    );
  }
}

class _DownloadButton extends StatelessWidget {
  const _DownloadButton({required this.info, required this.onPressed});

  final DownloadInfo info;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    switch (info.status) {
      case DownloadStatus.downloading:
      case DownloadStatus.queued:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: DownloadRing(
            progress: info.status == DownloadStatus.queued ? 0 : info.progress,
          ),
        );
      case DownloadStatus.done:
        return IconAction(
          icon: Icons.offline_pin_rounded,
          tooltip: 'Disponible sin conexión',
          active: true,
          onPressed: onPressed,
          size: 17,
        );
      case DownloadStatus.error:
        return IconAction(
          icon: Icons.error_outline_rounded,
          tooltip: 'Error de descarga. Toca para reintentar',
          color: XC.danger,
          onPressed: onPressed,
          size: 17,
        );
      case DownloadStatus.none:
        return IconAction(
          icon: Icons.download_rounded,
          tooltip: 'Descargar para offline',
          onPressed: onPressed,
          size: 17,
        );
    }
  }
}
