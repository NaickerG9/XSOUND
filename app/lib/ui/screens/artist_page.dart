import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/album.dart';
import '../../models/track.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import '../../services/youtube_service.dart';
import '../widgets/ambient.dart';
import '../widgets/artist_portrait.dart';
import '../widgets/common.dart';
import '../widgets/mini_player.dart';
import '../widgets/track_tile.dart';
import '../transitions.dart';
import 'album_page.dart';

/// Perfil de artista: retrato a sangre, botón de reproducir, tarjeta de radio,
/// canciones y discografía. El retrato se guarda en el teléfono la primera vez.
class ArtistPage extends StatefulWidget {
  const ArtistPage({
    super.key,
    required this.name,
    this.channelId = '',
    this.verified = false,
  });

  static Future<void> open(
    BuildContext context, {
    required String name,
    String channelId = '',
    bool verified = false,
  }) {
    return Navigator.of(context).push(
      XPage.route(
        page: ArtistPage(name: name, channelId: channelId, verified: verified),
      ),
    );
  }

  final String name;
  final String channelId;
  final bool verified;

  @override
  State<ArtistPage> createState() => _ArtistPageState();
}

class _ArtistPageState extends State<ArtistPage> {
  List<MusicAlbum> _albums = const [];
  List<Track> _tracks = const [];
  bool _loading = true;
  bool _radioLoading = false;
  bool _showAll = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final youtube = context.read<YouTubeService>();
    setState(() {
      _loading = true;
      _error = null;
    });

    final results = await Future.wait([
      youtube
          .searchAlbums(widget.name, limit: 14)
          .catchError((_) => <MusicAlbum>[]),
      youtube.search(widget.name, limit: 20).catchError((_) => <Track>[]),
    ]);

    if (!mounted) return;
    final albums = results[0] as List<MusicAlbum>;
    final tracks = results[1] as List<Track>;
    final needle = _normalize(widget.name);
    final own = tracks
        .where((t) => _normalize(t.artist).contains(needle))
        .toList();
    setState(() {
      _albums = albums;
      _tracks = own.isEmpty ? tracks : own;
      _loading = false;
    });
    if (_albums.isEmpty && _tracks.isEmpty) {
      setState(() => _error = 'No encontramos música de este artista.');
    }
  }

  static String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'\s*-\s*topic$'), '')
      .replaceAll(RegExp(r'[^a-z0-9áéíóúñü ]'), '')
      .trim();

  String get _fallbackCover => _albums.isNotEmpty
      ? _albums.first.coverUrl
      : (_tracks.isNotEmpty ? _tracks.first.thumbnail : '');

  void _playAll(bool shuffle) {
    if (_tracks.isEmpty) return;
    final player = context.read<PlayerService>();
    final queue = [..._tracks];
    if (shuffle) queue.shuffle();
    player.playTrack(queue.first, context: queue, contextLabel: widget.name);
  }

  Future<void> _playRadio() async {
    if (_radioLoading) return;
    setState(() => _radioLoading = true);
    try {
      final results = await context.read<YouTubeService>().search(
        '${widget.name} mix',
        limit: 16,
      );
      if (!mounted) return;
      if (results.isEmpty) {
        showToast(context, 'No se pudo abrir la radio', error: true);
      } else {
        context.read<PlayerService>().playQueue(
          results,
          contextLabel: 'Radio · ${widget.name}',
        );
      }
    } catch (_) {
      if (mounted)
        showToast(context, 'Sin conexión para la radio', error: true);
    } finally {
      if (mounted) setState(() => _radioLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 780;
    final top = MediaQuery.paddingOf(context).top;
    final library = context.watch<LibraryStore>();
    final seconds = library.secondsForArtist(widget.name);
    final metric = seconds > 0
        ? _timeLabel(seconds)
        : (widget.verified ? 'Artista verificado' : 'Artista');
    final visible = _showAll ? _tracks : _tracks.take(5).toList();

    return Scaffold(
      backgroundColor: XC.bg,
      bottomNavigationBar: const SafeArea(top: false, child: MiniPlayer()),
      body: Stack(
        children: [
          Positioned.fill(
            child: AmbientBackground(
              imageUrl: _fallbackCover,
              intensity: 0.75,
              fadeBottom: true,
            ),
          ),
          Positioned.fill(
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverAppBar(
                  pinned: true,
                  floating: false,
                  expandedHeight: wide ? 520 : 460,
                  backgroundColor: XC.bg.withValues(alpha: 0.96),
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  automaticallyImplyLeading: false,
                  flexibleSpace: FlexibleSpaceBar(
                    collapseMode: CollapseMode.parallax,
                    background: _ArtistHero(
                      name: widget.name,
                      verified: widget.verified,
                      metric: metric,
                      coverUrl: _fallbackCover,
                      onPlay: _tracks.isEmpty ? null : () => _playAll(false),
                    ),
                  ),
                ),
                if (_error != null && _albums.isEmpty && _tracks.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 30),
                      child: EmptyState(
                        icon: Icons.person_off_rounded,
                        title: 'No se pudo cargar el artista',
                        subtitle: _error,
                        action: FilledButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Reintentar'),
                          style: FilledButton.styleFrom(
                            backgroundColor: XC.accent,
                            foregroundColor: Colors.black,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                else ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        wide ? 38 : 18,
                        6,
                        wide ? 38 : 18,
                        0,
                      ),
                      child: _RadioCard(
                        name: widget.name,
                        coverUrl: _fallbackCover,
                        loading: _radioLoading,
                        onTap: _playRadio,
                      ),
                    ),
                  ),
                  if (_loading)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(18, 26, 18, 0),
                        child: ShimmerBox(height: 120, radius: 16),
                      ),
                    )
                  else if (_tracks.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          wide ? 38 : 18,
                          26,
                          wide ? 38 : 18,
                          6,
                        ),
                        child: Row(
                          children: [
                            const Text(
                              'Canciones',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.09),
                              ),
                              child: IconButton(
                                icon: const Icon(
                                  Icons.shuffle_rounded,
                                  size: 17,
                                ),
                                tooltip: 'Reproducir en aleatorio',
                                onPressed: () => _playAll(true),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              icon: Icon(
                                _showAll
                                    ? Icons.expand_less_rounded
                                    : Icons.chevron_right_rounded,
                                color: XC.textSoft,
                              ),
                              tooltip: _showAll ? 'Ver menos' : 'Ver todas',
                              onPressed: () =>
                                  setState(() => _showAll = !_showAll),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        childCount: visible.length,
                        (context, i) => Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: wide ? 32 : 10,
                            vertical: 3,
                          ),
                          child: TrackTile(
                            track: visible[i],
                            queueContext: _tracks,
                            contextLabel: widget.name,
                            showIndex: true,
                            index: i,
                            onArtistTap: null,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (_albums.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: _SectionTitle(title: 'Discografía', wide: wide),
                    ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: wide ? 250 : 226,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          padding: EdgeInsets.symmetric(
                            horizontal: wide ? 32 : 18,
                          ),
                          itemCount: _albums.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 14),
                          itemBuilder: (context, i) => _AlbumPreview(
                            album: _albums[i],
                            width: wide ? 156 : 138,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 170)),
              ],
            ),
          ),
          Positioned(top: top + 6, left: wide ? 24 : 10, child: _BackButton()),
          Positioned(
            top: top + 6,
            right: wide ? 24 : 10,
            child: _TopActions(name: widget.name),
          ),
        ],
      ),
    );
  }

  static String _timeLabel(int seconds) {
    if (seconds >= 3600) {
      final h = seconds ~/ 3600;
      final m = (seconds % 3600) ~/ 60;
      return m > 0 ? '$h h $m min escuchados' : '$h h escuchados';
    }
    final m = seconds ~/ 60;
    return m > 0 ? '$m min escuchados' : 'menos de 1 min escuchado';
  }
}

class _BackButton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withValues(alpha: 0.42),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: IconButton(
        icon: const Icon(Icons.chevron_left_rounded, size: 22),
        color: Colors.white,
        tooltip: 'Volver',
        onPressed: () => Navigator.of(context).maybePop(),
      ),
    );
  }
}

class _TopActions extends StatelessWidget {
  const _TopActions({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    final following = library.isFollowing(name);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: Icon(
              following ? Icons.star_rounded : Icons.star_border_rounded,
              size: 19,
              color: following ? XC.accent : Colors.white,
            ),
            tooltip: following ? 'Dejar de seguir' : 'Seguir artista',
            onPressed: () {
              final now = library.toggleFollow(name);
              showToast(
                context,
                now ? 'Siguiendo a $name' : 'Ya no sigues a $name',
              );
            },
          ),
          PopupMenuButton<String>(
            color: XC.surface,
            icon: const Icon(Icons.more_horiz_rounded, size: 20),
            iconColor: Colors.white,
            tooltip: 'Más opciones',
            onSelected: (value) {
              if (value == 'shuffle') {
                context.read<PlayerService>().toggleShuffle();
                showToast(context, 'Reproducción aleatoria activada');
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'shuffle', child: Text('Aleatorio')),
            ],
          ),
        ],
      ),
    );
  }
}

class _ArtistHero extends StatelessWidget {
  const _ArtistHero({
    required this.name,
    required this.verified,
    required this.metric,
    required this.coverUrl,
    required this.onPlay,
  });

  final String name;
  final bool verified;
  final String metric;
  final String coverUrl;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ArtistPortrait(
          name: name,
          fallbackUrl: coverUrl,
          expand: true,
          fit: BoxFit.cover,
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x3A000000), Color(0x9909090B), XC.bg],
              stops: [0.0, 0.68, 1.0],
            ),
          ),
        ),
        Positioned(
          left: 20,
          right: 20,
          bottom: 18,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.38),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: const Text(
                        'ARTISTA',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 34,
                              height: 1.02,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1.3,
                              shadows: [
                                Shadow(
                                  color: Colors.black54,
                                  blurRadius: 12,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (verified) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.verified_rounded,
                            size: 16,
                            color: XC.accent,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      metric,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: XC.textSoft,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black45,
                      blurRadius: 18,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                child: CirclePlayButton(
                  size: 58,
                  background: Colors.white,
                  foreground: XC.bg,
                  onPressed: onPlay,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RadioCard extends StatelessWidget {
  const _RadioCard({
    required this.name,
    required this.coverUrl,
    required this.loading,
    required this.onTap,
  });

  final String name;
  final String coverUrl;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: loading ? null : onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: XC.surface.withValues(alpha: 0.86),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 62,
                height: 62,
                child: ArtistPortrait(
                  name: name,
                  fallbackUrl: coverUrl,
                  size: 62,
                  radius: 12,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    loading ? 'CARGANDO…' : 'RADIO',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                      color: XC.accent,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'Radio del artista',
                    style: TextStyle(fontSize: 11.5, color: XC.textDim),
                  ),
                ],
              ),
            ),
            Icon(
              loading ? Icons.hourglass_top_rounded : Icons.play_arrow_rounded,
              color: Colors.white,
              size: 26,
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.wide});

  final String title;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 38 : 18, 26, wide ? 38 : 18, 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
    );
  }
}

class _AlbumPreview extends StatelessWidget {
  const _AlbumPreview({required this.album, required this.width});

  final MusicAlbum album;
  final double width;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => AlbumPage.open(context, album),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: width,
                height: width,
                child: album.coverUrl.isNotEmpty
                    ? Image.network(
                        album.coverUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            const ColoredBox(color: XC.surface),
                      )
                    : const ColoredBox(color: XC.surface),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              album.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10.5, color: XC.textDim),
            ),
          ],
        ),
      ),
    );
  }
}
