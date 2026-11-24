import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/track.dart';
import '../../services/player_service.dart';
import 'common.dart';

/// Tarjeta vertical con portada (estilo "album" de Spotify).
class MediaCard extends StatefulWidget {
  const MediaCard({
    super.key,
    required this.track,
    this.width = 168,
    this.queueContext,
    this.contextLabel,
    this.subtitle,
    this.onOpen,
  });

  final Track track;
  final double width;
  final List<Track>? queueContext;
  final String? contextLabel;
  final String? subtitle;
  final VoidCallback? onOpen;

  @override
  State<MediaCard> createState() => _MediaCardState();
}

class _MediaCardState extends State<MediaCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerService>();
    // Solo nos interesa si ESTA tarjeta es la que suena y en qué estado está.
    // Con select evitamos reconstruir cientos de tarjetas cuando cambia el
    // volumen, la cola o el temporizador.
    final state = context
        .select<PlayerService, ({bool current, bool playing, bool loading})>(
          (p) => (
            current: p.isCurrent(widget.track),
            playing: p.isCurrent(widget.track) && p.player.playing,
            loading: p.isCurrent(widget.track) && p.loading,
          ),
        );
    final isCurrent = state.current;
    final isPlaying = state.playing;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: () {
          if (widget.onOpen != null) {
            widget.onOpen!();
            return;
          }
          player.playTrack(
            widget.track,
            context: widget.queueContext ?? [widget.track],
            contextLabel: widget.contextLabel,
          );
        },
        child: Align(
          alignment: Alignment.topLeft,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: widget.width,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _hover ? XC.surfaceHi : XC.surface.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    AspectRatio(
                      aspectRatio: 1,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(7),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Artwork(track: widget.track, radius: 7),
                            if (isCurrent)
                              Container(
                                color: Colors.black.withValues(alpha: 0.45),
                                child: Icon(
                                  isPlaying
                                      ? Icons.graphic_eq_rounded
                                      : Icons.pause_rounded,
                                  color: XC.accent,
                                  size: 34,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: AnimatedSlide(
                        offset: _hover || isCurrent
                            ? Offset.zero
                            : const Offset(0, 0.25),
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        child: AnimatedOpacity(
                          opacity: _hover || isCurrent ? 1 : 0,
                          duration: const Duration(milliseconds: 160),
                          child: CirclePlayButton(
                            size: 40,
                            playing: isPlaying,
                            loading: state.loading,
                            onPressed: () {
                              if (isCurrent) {
                                player.togglePlayPause();
                              } else {
                                player.playTrack(
                                  widget.track,
                                  context:
                                      widget.queueContext ?? [widget.track],
                                  contextLabel: widget.contextLabel,
                                );
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  widget.track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: isCurrent ? XC.accent : XC.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.subtitle ?? widget.track.cleanArtist,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: XC.textDim,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Fila compacta usada en "accesos rápidos" del inicio.
class QuickAccessTile extends StatefulWidget {
  const QuickAccessTile({
    super.key,
    required this.track,
    this.queueContext,
    this.contextLabel,
    this.onOpen,
  });

  final Track track;
  final List<Track>? queueContext;
  final String? contextLabel;
  final VoidCallback? onOpen;

  @override
  State<QuickAccessTile> createState() => _QuickAccessTileState();
}

class _QuickAccessTileState extends State<QuickAccessTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerService>();
    final state = context
        .select<PlayerService, ({bool current, bool playing, bool loading})>(
          (p) => (
            current: p.isCurrent(widget.track),
            playing: p.isCurrent(widget.track) && p.player.playing,
            loading: p.isCurrent(widget.track) && p.loading,
          ),
        );
    final isCurrent = state.current;
    final isPlaying = state.playing;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap:
            widget.onOpen ??
            () => player.playTrack(
              widget.track,
              context: widget.queueContext ?? [widget.track],
              contextLabel: widget.contextLabel,
            ),
        child: Container(
          height: 64,
          decoration: BoxDecoration(
            color: _hover
                ? Colors.white.withValues(alpha: 0.13)
                : Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(6),
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              Artwork(track: widget.track, size: 64, radius: 0),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.track.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    color: isCurrent ? XC.accent : XC.text,
                  ),
                ),
              ),
              AnimatedOpacity(
                opacity: _hover || isCurrent ? 1 : 0,
                duration: const Duration(milliseconds: 140),
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: CirclePlayButton(
                    size: 36,
                    playing: isPlaying,
                    loading: state.loading,
                    onPressed: () {
                      if (isCurrent) {
                        player.togglePlayPause();
                      } else {
                        player.playTrack(
                          widget.track,
                          context: widget.queueContext ?? [widget.track],
                          contextLabel: widget.contextLabel,
                        );
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
