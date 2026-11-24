import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/collection.dart';
import '../../models/track.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import '../widgets/common.dart';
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

    return RefreshIndicator(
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
                      Icon(Icons.cloud_off_rounded, size: 18, color: XC.accent),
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
                        style: TextButton.styleFrom(foregroundColor: XC.accent),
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
                      padding: EdgeInsets.symmetric(horizontal: wide ? 32 : 18),
                      itemCount: library.collections.take(12).length,
                      separatorBuilder: (_, __) => const SizedBox(width: 12),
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
    );
  }
}

// ----------------------------------------------------------------- cabecera
class _Header extends StatelessWidget {
  const _Header({
    required this.greeting,
    required this.wide,
    required this.onOpenDownloads,
  });

  final String greeting;
  final bool wide;
  final VoidCallback onOpenDownloads;

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        wide ? 32 : 20,
        (wide ? 34 : 20) + topInset,
        wide ? 32 : 14,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const BrandMark(size: 24),
              const Spacer(),
              GestureDetector(
                onTap: onOpenDownloads,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.07),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: XC.accent,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'Beta',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: wide ? 26 : 20),
          Text(
            greeting,
            style: TextStyle(
              fontSize: wide ? 34 : 28,
              height: 1.02,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.2,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Tu música, sin límites.',
            style: TextStyle(
              fontSize: wide ? 15 : 13.5,
              fontWeight: FontWeight.w500,
              color: XC.textDim,
            ),
          ),
        ],
      ),
    );
  }
}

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

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.wide ? 28 : 24),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.045),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Stack(
          children: [
            // Portada difuminada como ambiente de la tarjeta.
            Positioned.fill(child: _HeroBackdrop(track: track)),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.black.withValues(alpha: 0.15),
                      XC.bg.withValues(alpha: 0.82),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                widget.wide ? 24 : 18,
                widget.wide ? 22 : 18,
                widget.wide ? 24 : 18,
                widget.wide ? 22 : 18,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isCurrent
                                  ? (state.playing
                                        ? Icons.graphic_eq_rounded
                                        : Icons.pause_rounded)
                                  : Icons.history_rounded,
                              size: 12,
                              color: XC.accent,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isCurrent
                                  ? 'REPRODUCIENDO AHORA'
                                  : 'SIGUE ESCUCHANDO',
                              style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.1,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      IconAction(
                        icon: Icons.search_rounded,
                        tooltip: 'Buscar',
                        size: 19,
                        color: Colors.white,
                        onPressed: widget.onSearch,
                      ),
                    ],
                  ),
                  SizedBox(height: widget.wide ? 34 : 26),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        width: widget.wide ? 132 : 96,
                        height: widget.wide ? 132 : 96,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black54,
                              blurRadius: 26,
                              offset: Offset(0, 12),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Artwork(
                            track: track,
                            size: widget.wide ? 132 : 96,
                            radius: 0,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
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
                                fontSize: widget.wide ? 26 : 20,
                                height: 1.08,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.7,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              track.cleanArtist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: XC.textSoft,
                              ),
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
                    Row(
                      children: [
                        Text(
                          'Escuchado hace poco',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.5),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          track.durationLabel,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.5),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _HeroPlay(
                        playing: isCurrent && state.playing,
                        loading: state.loading,
                        onTap: () {
                          if (isCurrent) {
                            FullPlayerPage.open(context);
                          } else {
                            player.playTrack(
                              track,
                              context: widget.library.recents.isNotEmpty
                                  ? widget.library.recents
                                  : [track],
                              contextLabel: 'Escuchado hace poco',
                            );
                          }
                        },
                      ),
                      const Spacer(),
                      _GlassPill(
                        icon: Icons.queue_music_rounded,
                        label: 'Cola',
                        onTap: () {
                          if (player.current == null) {
                            player.playTrack(track, context: [track]);
                          } else {
                            FullPlayerPage.open(context);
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

class _HeroBackdrop extends StatelessWidget {
  const _HeroBackdrop({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Artwork.colorFor(track.id), XC.bg],
        ),
      ),
    );
    if (track.thumbnail.isEmpty) return fallback;
    return RepaintBoundary(
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(
          sigmaX: 30,
          sigmaY: 30,
          tileMode: TileMode.decal,
        ),
        child: Image(
          image: ResizeImage.resizeIfNeeded(
            320,
            null,
            NetworkImage(track.thumbnail),
          ),
          fit: BoxFit.cover,
          filterQuality: FilterQuality.low,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => fallback,
          loadingBuilder: (context, child, progress) =>
              progress == null ? child : fallback,
        ),
      ),
    );
  }
}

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
        final value = duration.inMilliseconds <= 0
            ? 0.0
            : (pos.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
        return Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: value,
                minHeight: 3,
                backgroundColor: Colors.white12,
                valueColor: AlwaysStoppedAnimation(XC.accent),
              ),
            ),
            const SizedBox(height: 5),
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
    required this.onTap,
  });

  final bool playing;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(999),
          boxShadow: const [
            BoxShadow(
              color: Colors.black45,
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.black,
                ),
              )
            else
              Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 20,
                color: Colors.black,
              ),
            const SizedBox(width: 7),
            Text(
              playing ? 'Pausar' : 'Reproducir',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: Colors.black,
              ),
            ),
          ],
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: Colors.white),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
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
