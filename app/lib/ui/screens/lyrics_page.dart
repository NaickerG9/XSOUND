import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/track.dart';
import '../../services/library_store.dart';
import '../../services/lyrics_service.dart';
import '../../services/player_service.dart';
import '../widgets/common.dart';

/// Letras a pantalla completa, estilo Apple Music: portada desenfocada,
/// tipografía grande y la línea que suena resaltada.
class LyricsPage extends StatefulWidget {
  const LyricsPage({super.key, required this.track});

  final Track track;

  static Future<void> open(BuildContext context, Track track) {
    return Navigator.of(context).push(
      PageRouteBuilder(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 340),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, __, ___) => LyricsPage(track: track),
        transitionsBuilder: (context, animation, secondary, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.05),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  State<LyricsPage> createState() => _LyricsPageState();
}

class _LyricsPageState extends State<LyricsPage> {
  Lyrics? _lyrics;
  bool _loading = true;
  int _active = -1;
  int _loadGeneration = 0;
  late Track _track = widget.track;
  final Map<int, GlobalKey> _keys = {};
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool refresh = false}) async {
    // Si el usuario salta de canción mientras llega la letra anterior, esa
    // respuesta vieja no debe pintarse encima de la nueva.
    final requested = _track;
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
    });
    final service = context.read<LyricsService>();
    final lyrics = await service.forTrack(requested, refresh: refresh);
    if (!mounted || generation != _loadGeneration) return;
    if (_track.id != requested.id) return;
    setState(() {
      _lyrics = lyrics;
      _loading = false;
    });
  }

  GlobalKey _keyFor(int index) => _keys.putIfAbsent(index, () => GlobalKey());

  void _goTo(int index) {
    if (index < 0) return;
    final key = _keys[index];
    final ctx = key?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.42,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Solo la canción actual: el progreso no debe reconstruir la letra entera.
    final playing = context.select<PlayerService, Track?>((p) => p.current);
    final library = context.watch<LibraryStore>();
    final player = context.read<PlayerService>();
    // Si la radio o la cola cambian de canción, la letra acompaña.
    if (playing != null && playing.id != _track.id) {
      _track = playing;
      _active = -1;
      _keys.clear();
      // Limpiamos la letra anterior para que no se vea unos milisegundos con
      // la canción nueva mientras llega su respaldo.
      _lyrics = null;
      _loading = true;
      _loadGeneration++;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      final id = playing.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _track.id == id) _load();
      });
    }
    final track = _track;
    final isThis = player.current?.id == track.id;
    final offsetSeconds = library.lyricOffset(track.id);
    final offset = Duration(milliseconds: (offsetSeconds * 1000).round());

    return Scaffold(
      backgroundColor: XC.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _LyricsBackdrop(track: track),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 14, 0),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 30,
                        ),
                        color: Colors.white,
                        tooltip: 'Cerrar',
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              track.cleanArtist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.55),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_lyrics?.hasTimed ?? false)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Adelantar letra 0,5 s',
                              onPressed: () => library.setLyricOffset(
                                track.id,
                                offsetSeconds - 0.5,
                              ),
                              icon: Icon(
                                Icons.remove_circle_outline,
                                color: Colors.white.withValues(alpha: 0.7),
                                size: 18,
                              ),
                            ),
                            Text(
                              '${offsetSeconds.toStringAsFixed(1)} s',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: Colors.white.withValues(alpha: 0.7),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Retrasar letra 0,5 s',
                              onPressed: () => library.setLyricOffset(
                                track.id,
                                offsetSeconds + 0.5,
                              ),
                              icon: Icon(
                                Icons.add_circle_outline,
                                color: Colors.white.withValues(alpha: 0.7),
                                size: 18,
                              ),
                            ),
                          ],
                        ),
                      if (_lyrics != null)
                        IconButton(
                          tooltip: 'Actualizar letra',
                          onPressed: () => _load(refresh: true),
                          icon: Icon(
                            Icons.refresh_rounded,
                            color: Colors.white.withValues(alpha: 0.7),
                            size: 20,
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: _body(track, isThis ? player : null, offset: offset),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(Track track, PlayerService? player, {required Duration offset}) {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: Colors.white54,
          ),
        ),
      );
    }
    final lyrics = _lyrics;
    if (lyrics == null || lyrics.isEmpty) {
      return _NoLyrics(track: track, onRetry: () => _load(refresh: true));
    }

    if (!lyrics.hasTimed) {
      return SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(30, 24, 30, 90),
        child: Text(
          lyrics.plain.trim(),
          style: const TextStyle(
            fontSize: 22,
            height: 1.5,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: Colors.white,
          ),
        ),
      );
    }

    int indexAt(Duration position) => lyrics.indexAt(position, offset: offset);

    return StreamBuilder<int>(
      stream: player?.player.positionStream.map(indexAt).distinct(),
      initialData: player == null ? -1 : indexAt(player.player.position),
      builder: (context, snapshot) {
        final index = snapshot.data ?? -1;
        if (index != _active) {
          _active = index;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _goTo(index);
          });
        }
        return SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(30, 40, 30, 140),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < lyrics.synced.length; i++)
                Padding(
                  key: _keyFor(i),
                  padding: const EdgeInsets.only(bottom: 20),
                  child: GestureDetector(
                    onTap: player == null
                        ? null
                        : () => player.seek(lyrics.synced[i].time + offset),
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOut,
                      style: TextStyle(
                        fontSize: i == index ? 30 : 26,
                        height: 1.25,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                        color: i == index
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.34),
                      ),
                      child: AnimatedScale(
                        alignment: Alignment.centerLeft,
                        scale: i == index ? 1.0 : 0.97,
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOut,
                        child: Text(lyrics.synced[i].text),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Fondo: la portada muy difuminada con un degradado oscuro encima.
class _LyricsBackdrop extends StatelessWidget {
  const _LyricsBackdrop({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final side = MediaQuery.sizeOf(context).longestSide * 1.3;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: XC.bg),
        RepaintBoundary(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(
              sigmaX: 40,
              sigmaY: 40,
              tileMode: TileMode.decal,
            ),
            child: Opacity(
              opacity: 0.55,
              // Difuminado al máximo: no necesita la portada a resolución
              // completa, con 520 px de ancho se ve igual y pesa mucho menos.
              child: Artwork(
                track: track,
                size: min(side, 520),
                radius: 0,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                XC.bg.withValues(alpha: 0.45),
                XC.bg.withValues(alpha: 0.72),
                XC.bg,
              ],
              stops: const [0, 0.45, 1],
            ),
          ),
        ),
      ],
    );
  }
}

class _NoLyrics extends StatelessWidget {
  const _NoLyrics({required this.track, required this.onRetry});

  final Track track;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(34),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Artwork(track: track, size: 96, radius: 12),
            const SizedBox(height: 26),
            const Text(
              'Todavía no hay letra',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'No encontramos la letra de esta canción. '
              'Suele pasar con mixes, versiones en vivo o videos largos.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.5,
                color: Colors.white.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(height: 22),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Buscar de nuevo'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
