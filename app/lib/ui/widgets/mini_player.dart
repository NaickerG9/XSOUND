import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/track.dart';
import '../../services/download_manager.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import 'common.dart';
import 'full_player.dart';
import 'sleep_timer.dart';

/// Reproductor compacto para movil, encima de la barra de navegacion.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    // Selectores: este bloque solo se rehace cuando cambia la canción o el
    // estado de reproducción, no con cada evento interno del reproductor.
    final track = context.select<PlayerService, Track?>((p) => p.current);
    if (track == null) return const SizedBox.shrink();
    final playing = context.select<PlayerService, bool>(
      (p) => p.player.playing,
    );
    final loading = context.select<PlayerService, bool>((p) => p.loading);
    final liked = context.select<LibraryStore, bool>(
      (library) => library.isLiked(track.id),
    );

    return RepaintBoundary(
      child: GestureDetector(
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          FullPlayerPage.open(context);
        },
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) < -120) {
            FocusManager.instance.primaryFocus?.unfocus();
            FullPlayerPage.open(context);
          }
        },
        // Mantener pulsado el mini reproductor abre el temporizador de sueño.
        onLongPress: () => SleepTimerSheet.show(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xB80A0A0E),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.09),
                      width: 0.8,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Aísla el repintado de la barrita del blur del mini reproductor.
                      const RepaintBoundary(child: _MiniProgress()),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                        child: Row(
                          children: [
                            Hero(
                              tag: 'playing-art',
                              child: Artwork(
                                track: track,
                                size: 42,
                                radius: 7,
                                animated: true,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.1,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      if (loading) ...[
                                        SizedBox(
                                          width: 8,
                                          height: 8,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 1.5,
                                            color: XC.accent,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                      ],
                                      Expanded(
                                        child: Text(
                                          loading
                                              ? 'Cargando…'
                                              : track.cleanArtist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: XC.textDim,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            IconAction(
                              icon: liked
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              tooltip: 'Me gusta',
                              active: liked,
                              size: 19,
                              onPressed: () => _like(context),
                            ),
                            CirclePlayButton(
                              size: 36,
                              playing: playing,
                              loading: loading,
                              onPressed: () => context
                                  .read<PlayerService>()
                                  .togglePlayPause(),
                              background: Colors.white,
                            ),
                            IconAction(
                              icon: Icons.skip_next_rounded,
                              tooltip: 'Siguiente',
                              size: 22,
                              padding: 8,
                              color: XC.text,
                              onPressed: () =>
                                  context.read<PlayerService>().next(),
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
        ),
      ),
    );
  }

  void _like(BuildContext context) {
    final player = context.read<PlayerService>();
    final library = context.read<LibraryStore>();
    final downloads = context.read<DownloadManager>();
    final track = player.current;
    if (track == null) return;
    final liked = library.toggleLike(track);
    if (liked && library.autoDownloadOnLike) {
      downloads.enqueue(track);
      showToast(context, 'Guardada en Me gusta');
    } else if (liked) {
      showToast(context, 'Guardada en Me gusta');
    }
  }
}

/// Solo esta barrita se repinta con el progreso (8 veces por segundo); el
/// resto del mini reproductor se queda quieto.
class _MiniProgress extends StatelessWidget {
  const _MiniProgress();

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerService>();
    return SizedBox(
      height: 2,
      child: ValueListenableBuilder<Duration>(
        valueListenable: player.progress,
        builder: (context, pos, _) {
          final duration =
              player.player.duration ??
              Duration(seconds: player.current?.duration ?? 0);
          final value = duration.inMilliseconds <= 0
              ? 0.0
              : (pos.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
          return LinearProgressIndicator(
            value: value,
            minHeight: 2,
            backgroundColor: Colors.white.withValues(alpha: 0.06),
            valueColor: AlwaysStoppedAnimation(XC.accent),
          );
        },
      ),
    );
  }
}
