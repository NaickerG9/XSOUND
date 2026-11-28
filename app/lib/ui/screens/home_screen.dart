import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/collection.dart';
import '../../models/track.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import '../widgets/ambient.dart';
import '../widgets/common.dart';
import '../widgets/cover_picker.dart';
import '../widgets/full_player.dart';
import '../widgets/media_card.dart';
import '../widgets/recommendation_shelf.dart';
import 'collection_screen.dart';

/// Inicio de XSOUND: ambiente vivo, tarjeta "sigue escuchando" y estantes.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.onGoSearch,
    required this.onOpenLibrary,
    required this.onOpenDownloads,
  });

  final ValueChanged<String> onGoSearch;
  final ValueChanged<int> onOpenLibrary;
  final VoidCallback onOpenDownloads;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 6) return 'Buenas noches';
    if (hour < 12) return 'Buenos días';
    if (hour < 19) return 'Buenas tardes';
    return 'Buenas noches';
  }

  Track? _heroTrack(Track? current, LibraryStore library) {
    if (current != null) return current;
    final pool = library.offlineMode
        ? library.downloadedTracks
        : library.recents;
    if (pool.isNotEmpty) return pool.first;
    if (!library.offlineMode && library.liked.isNotEmpty)
      return library.liked.first;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final library = context.watch<LibraryStore>();
    // Inicio solo se rehace cuando cambia la canción que suena, no con cada
    // evento del reproductor. La tarjeta grande escucha por su cuenta.
    final current = context.select<PlayerService, Track?>((p) => p.current);
    final wide = MediaQuery.sizeOf(context).width > 780;
    final hero = _heroTrack(current, library);

    return Stack(
      children: [
        // Mancha de color de la portada: Inicio se siente más cálido y menos
        // "noche". Es un degradado estático, no un blur, así no cuesta frames.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 440,
          child: RepaintBoundary(
            child: _HomeGlow(trackId: hero?.id ?? 'xsound-home'),
          ),
        ),
        RefreshIndicator(
          onRefresh: () async {},
          color: Colors.black,
          backgroundColor: XC.accent,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: _Header(
                  greeting: _greeting,
                  wide: wide,
                  onSearch: () => widget.onGoSearch(''),
                  onOpenDownloads: widget.onOpenDownloads,
                ),
              ),
              if (library.offlineMode)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      wide ? 32 : 18,
                      4,
                      wide ? 32 : 18,
                      8,
                    ),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.07),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.cloud_off_rounded,
                            size: 18,
                            color: XC.accent,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Modo sin conexión · ${plural(library.downloadsCount, 'canción disponible', 'canciones disponibles')}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => library.setOfflineMode(false),
                            style: TextButton.styleFrom(
                              foregroundColor: XC.accent,
                            ),
                            child: const Text('Conectar'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (hero != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      wide ? 32 : 18,
                      8,
                      wide ? 32 : 18,
                      4,
                    ),
                    child: _HeroCard(
                      track: hero,
                      wide: wide,
                      library: library,
                      onSearch: () => widget.onGoSearch(''),
                    ),
                  ),
                )
              else
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      wide ? 32 : 18,
                      8,
                      wide ? 32 : 18,
                      4,
                    ),
                    child: _EmptyHero(onSearch: () => widget.onGoSearch('')),
                  ),
                ),
              // "Hecho para ti": recomendaciones calculadas en el teléfono con tus
              // gustos (recientes, me gusta y descargas), como Spotify.
              SliverToBoxAdapter(child: RecommendationShelf(wide: wide)),
              if (library.offlineMode && library.downloadedTracks.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(0, 26, 0, 0),
                    child: _Shelf(
                      title: 'Disponible sin conexión',
                      onSeeAll: widget.onOpenDownloads,
                      horizontalPadding: wide ? 32 : 18,
                      child: _TrackShelf(
                        tracks: library.downloadedTracks,
                        label: 'Descargas',
                        width: wide ? 172 : 152,
                        padding: wide ? 32 : 18,
                      ),
                    ),
                  ),
                ),
              if (!library.offlineMode && library.collections.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 26),
                    child: _Shelf(
                      title: 'Tu música guardada',
                      onSeeAll: () => widget.onOpenLibrary(0),
                      horizontalPadding: wide ? 32 : 18,
                      child: SizedBox(
                        height: 206,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: EdgeInsets.symmetric(
                            horizontal: wide ? 32 : 18,
                          ),
                          itemCount: library.collections.take(12).length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 12),
                          itemBuilder: (context, i) {
                            final collection = library.collections[i];
                            return _CollectionCard(
                              collection: collection,
                              onTap: () =>
                                  CollectionScreen.open(context, collection.id),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 168)),
            ],
          ),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------------- cabecera
/// Halo de color de la portada que ilumina la parte alta de Inicio.
class _HomeGlow extends StatelessWidget {
  const _HomeGlow({required this.trackId});

  final String trackId;

  @override
  Widget build(BuildContext context) {
    final base = CoverColor.cached(trackId) ?? Artwork.colorFor(trackId);
    final hsl = HSLColor.fromColor(base);
    final wash = hsl.withSaturation(0.58).withLightness(0.50).toColor();
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              wash.withValues(alpha: 0.42),
              wash.withValues(alpha: 0.13),
              Colors.transparent,
            ],
            stops: const [0, 0.44, 1],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.greeting,
    required this.wide,
    required this.onSearch,
    required this.onOpenDownloads,
  });

  final String greeting;
  final bool wide;
  final VoidCallback onSearch;
  final VoidCallback onOpenDownloads;

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        wide ? 32 : 20,
        (wide ? 30 : 18) + topInset,
        wide ? 32 : 20,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const BrandMark(size: 24),
              const SizedBox(width: 9),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: XC.accent,
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Text(
                      'BETA',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              IconAction(
                icon: Icons.download_for_offline_outlined,
                tooltip: 'Descargas',
                size: 21,
                onPressed: onOpenDownloads,
              ),
            ],
          ),
          SizedBox(height: wide ? 24 : 18),
          Text(
            greeting,
            style: TextStyle(
              fontSize: wide ? 36 : 29,
              height: 1.02,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.3,
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Text(
                'Tu música, sin límites.',
                style: TextStyle(
                  fontSize: wide ? 15 : 13.5,
                  fontWeight: FontWeight.w500,
                  color: XC.textSoft,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Buscador de verdad desde Inicio: una sola pulsación para escribir.
          GestureDetector(
            onTap: onSearch,
            behavior: HitTestBehavior.opaque,
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.search_rounded,
                    size: 19,
                    color: XC.textSoft,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Busca canciones, artistas o álbumes',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: XC.textSoft,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.mic_none_rounded,
                    size: 17,
                    color: XC.textDim.withValues(alpha: 0.85),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------------- hero
// --------------------------------------------------------------------- hero
class _HeroCard extends StatefulWidget {
  const _HeroCard({
    required this.track,
    required this.wide,
    required this.library,
    required this.onSearch,
  });

  final Track track;
  final bool wide;
  final LibraryStore library;
  final VoidCallback onSearch;

  @override
  State<_HeroCard> createState() => _HeroCardState();
}

class _HeroCardState extends State<_HeroCard> {
  Color? _tint;

  @override
  void initState() {
    super.initState();
    _syncTint();
  }

  @override
  void didUpdateWidget(covariant _HeroCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.id != widget.track.id) _syncTint();
  }

  /// Color real de la portada: la tarjeta se tiñe con la música que muestra.
  void _syncTint() {
    final id = widget.track.id;
    final cached = CoverColor.cached(id);
    if (cached != null) {
      if (_tint != cached) setState(() => _tint = cached);
      return;
    }
    final cover = widget.library.coverFileOf(id);
    CoverColor.resolve(
      id,
      url: widget.track.thumbnail,
      filePath: cover?.path,
    ).then((color) {
      if (!mounted || widget.track.id != id || color == null) return;
      setState(() => _tint = color);
    });
  }

  Future<void> _pickCover(Track track) async {
    final result = await CoverPickerSheet.show(context, track);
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
    final track = widget.track;
    final player = context.read<PlayerService>();
    final state = context
        .select<PlayerService, ({bool current, bool playing, bool loading})>(
          (p) => (
            current: p.isCurrent(track),
            playing: p.isCurrent(track) && p.player.playing,
            loading: p.isCurrent(track) && p.loading,
          ),
        );
    final isCurrent = state.current;
    final liked = widget.library.isLiked(track.id);
    // Con textos muy grandes los controles se acercan demasiado: en ese caso
    // el botón de la cola queda solo con el icono para que nada se desborde.
    final compact = MediaQuery.textScalerOf(context).scale(1) > 1.15;

    final base = _tint ?? Artwork.colorFor(track.id);
    final hsl = HSLColor.fromColor(base);
    final glow = hsl.withSaturation(0.62).withLightness(0.38).toColor();
    final deep = hsl.withSaturation(0.34).withLightness(0.14).toColor();

    void openPlayer() => FullPlayerPage.open(context);
    void playHero() {
      if (isCurrent) {
        player.togglePlayPause();
        return;
      }
      player.playTrack(
        track,
        context: widget.library.recents.isNotEmpty
            ? widget.library.recents
            : [track],
        contextLabel: 'Escuchado hace poco',
      );
    }

    return _HeroFrame(
      radius: widget.wide ? 30 : 26,
      accent: glow,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(glow, Colors.white, 0.14)!,
              Color.lerp(glow, deep, 0.58)!,
              const Color(0xFF121216),
            ],
            stops: const [0, 0.52, 1],
          ),
        ),
        child: Stack(
          children: [
            // Halo que da volumen sin desenfocar la portada ni gastar frames.
            Positioned(
              right: -70,
              top: -100,
              child: IgnorePointer(
                child: Container(
                  width: 250,
                  height: 250,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        Colors.white.withValues(alpha: 0.15),
                        glow.withValues(alpha: 0.10),
                        glow.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.white.withValues(alpha: 0.06),
                        Colors.transparent,
                      ],
                      stops: const [0, 0.42],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                widget.wide ? 26 : 20,
                widget.wide ? 22 : 18,
                widget.wide ? 26 : 20,
                widget.wide ? 24 : 20,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _HeroBadge(current: isCurrent, playing: state.playing),
                      const Spacer(),
                      Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.black.withValues(alpha: 0.18),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.16),
                          ),
                        ),
                        child: IconAction(
                          icon: Icons.search_rounded,
                          tooltip: 'Buscar',
                          size: 19,
                          color: Colors.white,
                          padding: 10,
                          onPressed: widget.onSearch,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: widget.wide ? 26 : 20),
                  Row(
                    children: [
                      GestureDetector(
                        onTap: () {
                          if (isCurrent) {
                            openPlayer();
                          } else {
                            playHero();
                          }
                        },
                        // Pulsación larga en la portada: corregir la carátula.
                        onLongPress: () => _pickCover(track),
                        child: _HeroCover(
                          track: track,
                          wide: widget.wide,
                          playing: isCurrent && state.playing,
                        ),
                      ),
                      SizedBox(width: widget.wide ? 20 : 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              track.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: widget.wide ? 29 : 22,
                                height: 1.06,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.9,
                                shadows: const [
                                  Shadow(
                                    color: Colors.black38,
                                    blurRadius: 12,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 7),
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    track.cleanArtist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white.withValues(
                                        alpha: 0.78,
                                      ),
                                    ),
                                  ),
                                ),
                                if (track.isVerified) ...[
                                  const SizedBox(width: 5),
                                  Icon(
                                    Icons.verified_rounded,
                                    size: 13,
                                    color: XC.accent,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 9),
                            Row(
                              children: [
                                if (isCurrent) ...[
                                  _Equalizer(
                                    color: Colors.white.withValues(alpha: 0.8),
                                    size: 10,
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Expanded(
                                  child: Text(
                                    isCurrent
                                        ? player.contextLabel
                                        : 'Escuchado hace poco',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.1,
                                      color: Colors.white.withValues(
                                        alpha: 0.58,
                                      ),
                                    ),
                                  ),
                                ),
                                if (!isCurrent)
                                  Text(
                                    track.durationLabel,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white.withValues(
                                        alpha: 0.52,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (isCurrent)
                    _HeroProgress(player: player, track: track)
                  else
                    Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _HeroPlay(
                        playing: isCurrent && state.playing,
                        loading: state.loading,
                        current: isCurrent,
                        compact: compact,
                        onTap: playHero,
                      ),
                      const SizedBox(width: 10),
                      _HeroLike(
                        liked: liked,
                        onTap: () => widget.library.toggleLike(track),
                      ),
                      const Spacer(),
                      _GlassPill(
                        icon: Icons.queue_music_rounded,
                        label: compact ? '' : 'Cola',
                        onTap: () {
                          if (player.current == null) {
                            player.playTrack(track, context: [track]);
                          } else {
                            openPlayer();
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Marco exterior con borde degradado y un brillo suave del color de acento.
class _HeroFrame extends StatelessWidget {
  const _HeroFrame({
    required this.radius,
    required this.accent,
    required this.child,
  });

  final double radius;
  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(1.2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.62),
            Colors.white.withValues(alpha: 0.18),
            Colors.white.withValues(alpha: 0.05),
            accent.withValues(alpha: 0.40),
          ],
          stops: const [0, 0.34, 0.64, 1],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 34,
            offset: const Offset(0, 18),
          ),
          BoxShadow(
            color: accent.withValues(alpha: 0.20),
            blurRadius: 46,
            spreadRadius: -10,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - 1.2),
        child: child,
      ),
    );
  }
}

class _HeroBadge extends StatelessWidget {
  const _HeroBadge({required this.current, required this.playing});

  final bool current;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.black.withValues(alpha: 0.42),
            Colors.black.withValues(alpha: 0.24),
          ],
        ),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (current && playing)
            _Equalizer(color: XC.accent, size: 11)
          else
            Icon(
              current ? Icons.pause_rounded : Icons.history_rounded,
              size: 12,
              color: XC.accent,
            ),
          const SizedBox(width: 6),
          Text(
            current
                ? (playing ? 'REPRODUCIENDO AHORA' : 'EN PAUSA')
                : 'SIGUE ESCUCHANDO',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.15,
              color: Colors.white.withValues(alpha: 0.94),
            ),
          ),
        ],
      ),
    );
  }
}

/// Portada con entrada suave, brillo diagonal y un pequeño ecualizador.
class _HeroCover extends StatefulWidget {
  const _HeroCover({
    required this.track,
    required this.wide,
    required this.playing,
  });

  final Track track;
  final bool wide;
  final bool playing;

  @override
  State<_HeroCover> createState() => _HeroCoverState();
}

class _HeroCoverState extends State<_HeroCover> {
  @override
  Widget build(BuildContext context) {
    final size = widget.wide ? 152.0 : 120.0;
    final radius = widget.wide ? 22.0 : 18.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.92, end: 1),
      duration: const Duration(milliseconds: 480),
      curve: Curves.easeOutBack,
      builder: (context, value, child) =>
          Transform.scale(scale: value, child: child),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.22),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.55),
              blurRadius: 30,
              offset: const Offset(0, 16),
            ),
            BoxShadow(
              color: XC.accent.withValues(alpha: 0.18),
              blurRadius: 26,
              spreadRadius: -8,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius - 1),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Artwork(track: widget.track, size: size, radius: 0),
              // Brillo diagonal: la portada se ve más viva y con volumen.
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: 0.18),
                        Colors.white.withValues(alpha: 0.0),
                        Colors.black.withValues(alpha: 0.20),
                      ],
                      stops: const [0, 0.44, 1],
                    ),
                  ),
                ),
              ),
              // Disco que gira mientras suena: el detalle que hace que esta
              // tarjeta no parezca otro reproductor cualquiera.
              Positioned(
                right: 7,
                bottom: 7,
                child: _VinylBadge(
                  track: widget.track,
                  spinning: widget.playing,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mini disco con la carátula dentro. Solo gira cuando la música suena.
class _VinylBadge extends StatefulWidget {
  const _VinylBadge({required this.track, required this.spinning});

  final Track track;
  final bool spinning;

  @override
  State<_VinylBadge> createState() => _VinylBadgeState();
}

class _VinylBadgeState extends State<_VinylBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  );

  @override
  void initState() {
    super.initState();
    if (widget.spinning) _spin.repeat();
  }

  @override
  void didUpdateWidget(covariant _VinylBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spinning == oldWidget.spinning) return;
    if (widget.spinning) {
      _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF0B0B0E),
        border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: RotationTransition(
        turns: _spin,
        child: ClipOval(child: Artwork(track: widget.track, radius: 999)),
      ),
    );
  }
}

/// Tres barras animadas mientras suena la canción.
class _Equalizer extends StatefulWidget {
  const _Equalizer({required this.color, this.size = 12});

  final Color color;
  final double size;

  @override
  State<_Equalizer> createState() => _EqualizerState();
}

class _EqualizerState extends State<_Equalizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(3, (i) {
              final phase = (_controller.value + i * 0.28) % 1.0;
              final wave = phase < 0.5 ? phase * 2 : (1 - phase) * 2;
              return Container(
                width: widget.size * 0.2,
                height: widget.size * (0.32 + 0.68 * wave),
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(2),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}

/// Progreso de la canción actual. También permite tocar o arrastrar para
/// saltar a otro punto sin abrir el reproductor completo.
class _HeroProgress extends StatelessWidget {
  const _HeroProgress({required this.player, required this.track});

  final PlayerService player;
  final Track track;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: player.progress,
      builder: (context, pos, _) {
        final duration =
            player.player.duration ?? Duration(seconds: track.duration);
        final total = duration.inMilliseconds;
        final value = total <= 0
            ? 0.0
            : (pos.inMilliseconds / total).clamp(0.0, 1.0);
        return Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                void seekTo(Offset local) {
                  if (total <= 0) return;
                  final ratio = (local.dx / width).clamp(0.0, 1.0);
                  player.seek(Duration(milliseconds: (total * ratio).round()));
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => seekTo(d.localPosition),
                  onHorizontalDragStart: (d) => seekTo(d.localPosition),
                  onHorizontalDragUpdate: (d) => seekTo(d.localPosition),
                  child: SizedBox(
                    height: 16,
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        Container(
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        FractionallySizedBox(
                          widthFactor: value,
                          child: Container(
                            height: 4,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  XC.accent,
                                  Color.lerp(XC.accent, Colors.white, 0.4)!,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(999),
                              boxShadow: [
                                BoxShadow(
                                  color: XC.accent.withValues(alpha: 0.45),
                                  blurRadius: 10,
                                ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          left: (width * value).clamp(
                            0.0,
                            width > 10 ? width - 10 : 0.0,
                          ),
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white,
                              boxShadow: [
                                BoxShadow(
                                  color: XC.accent.withValues(alpha: 0.6),
                                  blurRadius: 10,
                                  spreadRadius: 1,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 3),
            Row(
              children: [
                Text(
                  formatDuration(pos),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.55),
                  ),
                ),
                const Spacer(),
                Text(
                  formatDuration(duration),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _HeroPlay extends StatelessWidget {
  const _HeroPlay({
    required this.playing,
    required this.loading,
    required this.current,
    required this.compact,
    required this.onTap,
  });

  final bool playing;
  final bool loading;
  final bool current;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 46,
        padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Colors.white, Color(0xFFEDEDF2)],
          ),
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 20,
              spreadRadius: -4,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.black,
                ),
              )
            else
              Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 21,
                color: Colors.black,
              ),
            const SizedBox(width: 7),
            Text(
              playing ? 'Pausar' : (current ? 'Seguir' : 'Reproducir'),
              style: TextStyle(
                fontSize: compact ? 11.5 : 12.5,
                fontWeight: FontWeight.w800,
                color: Colors.black,
                letterSpacing: -0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroLike extends StatelessWidget {
  const _HeroLike({required this.liked, required this.onTap});

  final bool liked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: liked
              ? XC.accent.withValues(alpha: 0.20)
              : Colors.black.withValues(alpha: 0.20),
          border: Border.all(
            color: liked
                ? XC.accent.withValues(alpha: 0.55)
                : Colors.white.withValues(alpha: 0.20),
          ),
        ),
        child: Icon(
          liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          size: 20,
          color: liked ? XC.accent : Colors.white.withValues(alpha: 0.86),
        ),
      ),
    );
  }
}

class _GlassPill extends StatelessWidget {
  const _GlassPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.20),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: Colors.white),
            if (label.isNotEmpty) ...[
              const SizedBox(width: 7),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyHero extends StatelessWidget {
  const _EmptyHero({required this.onSearch});

  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            XC.accent.withValues(alpha: 0.16),
            Colors.white.withValues(alpha: 0.03),
          ],
        ),
      ),
      child: Row(
        children: [
          const BrandMark(size: 40, showText: false),
          const SizedBox(width: 16),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tu música empieza aquí',
                  style: TextStyle(
                    fontSize: 18,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                SizedBox(height: 5),
                Text(
                  'Busca una canción o un álbum y guárdalo en tu biblioteca.',
                  style: TextStyle(
                    fontSize: 12,
                    color: XC.textSoft,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          IconAction(
            icon: Icons.search_rounded,
            tooltip: 'Buscar',
            size: 22,
            color: XC.text,
            onPressed: onSearch,
          ),
        ],
      ),
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({
    required this.title,
    required this.child,
    required this.horizontalPadding,
    this.onSeeAll,
  });

  final String title;
  final Widget child;
  final double horizontalPadding;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            0,
            horizontalPadding - 6,
            0,
          ),
          child: SectionHeader(title: title, onSeeAll: onSeeAll),
        ),
        child,
      ],
    );
  }
}

class _TrackShelf extends StatelessWidget {
  const _TrackShelf({
    required this.tracks,
    required this.label,
    required this.width,
    required this.padding,
  });

  final List<Track> tracks;
  final String label;
  final double width;
  final double padding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: width + 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: padding),
        itemCount: tracks.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) => MediaCard(
          track: tracks[i],
          width: width,
          queueContext: tracks,
          contextLabel: label,
        ),
      ),
    );
  }
}

/// Tarjeta de playlist/álbum en Inicio.
class _CollectionCard extends StatefulWidget {
  const _CollectionCard({required this.collection, required this.onTap});

  final MusicCollection collection;
  final VoidCallback onTap;

  @override
  State<_CollectionCard> createState() => _CollectionCardState();
}

class _CollectionCardState extends State<_CollectionCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final collection = widget.collection;
    final radius = BorderRadius.circular(collection.isAlbum ? 8 : 10);

    Widget fallback() => Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3D2B7A), XC.accent],
        ),
        borderRadius: radius,
      ),
      child: Icon(
        collection.isAlbum ? Icons.album_rounded : Icons.queue_music_rounded,
        size: 44,
        color: Colors.white.withValues(alpha: 0.9),
      ),
    );

    Widget cover;
    if (collection.coverUrl.isNotEmpty) {
      cover = Image.network(
        collection.coverUrl,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => collection.tracks.isNotEmpty
            ? Artwork(track: collection.tracks.first, size: 148, radius: 0)
            : fallback(),
      );
    } else if (collection.tracks.isNotEmpty) {
      cover = Artwork(track: collection.tracks.first, size: 148, radius: 0);
    } else {
      cover = fallback();
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hover ? 1.02 : 1,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          child: SizedBox(
            width: 148,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 148,
                  height: 148,
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black45,
                        blurRadius: 15,
                        offset: Offset(0, 7),
                      ),
                    ],
                  ),
                  child: ClipRRect(borderRadius: radius, child: cover),
                ),
                const SizedBox(height: 10),
                Text(
                  collection.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  plural(collection.count, 'canción', 'canciones'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: XC.textDim),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
