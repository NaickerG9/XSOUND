import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/album.dart';
import '../../models/track.dart';

import '../../services/player_service.dart';
import '../../services/youtube_service.dart';
import '../widgets/ambient.dart';
import '../widgets/common.dart';
import '../widgets/mini_player.dart';
import '../widgets/track_tile.dart';
import '../transitions.dart';
import 'album_page.dart';

/// Perfil de artista al estilo Spotify: cabecera grande, éxitos y
/// discografía (álbumes) con los últimos estrenos.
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
    // Nos quedamos con las canciones del propio artista: son sus estrenos.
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

  void _playAll(bool shuffle) {
    if (_tracks.isEmpty) return;
    final player = context.read<PlayerService>();
    final queue = [..._tracks];
    if (shuffle) queue.shuffle();
    player.playTrack(queue.first, context: queue, contextLabel: widget.name);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 780;
    final top = MediaQuery.paddingOf(context).top;
    final cover = _albums.isNotEmpty
        ? _albums.first.coverUrl
        : (_tracks.isNotEmpty ? _tracks.first.thumbnail : '');

    return Scaffold(
      backgroundColor: XC.bg,
      bottomNavigationBar: const SafeArea(top: false, child: MiniPlayer()),
      body: Stack(
        children: [
          Positioned.fill(
            child: AmbientBackground(
              imageUrl: cover,
              intensity: 0.9,
              fadeBottom: true,
            ),
          ),
          Positioned.fill(
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: _ArtistHeader(
                    name: widget.name,
                    verified: widget.verified,
                    cover: cover,
                    wide: wide,
                    top: top,
                    loading: _loading,
                    onPlay: _tracks.isEmpty ? null : () => _playAll(false),
                    onShuffle: _tracks.isEmpty ? null : () => _playAll(true),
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
                  if (_loading)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(18, 26, 18, 0),
                        child: ShimmerBox(height: 120, radius: 16),
                      ),
                    ),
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
                  if (_tracks.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: _SectionTitle(
                        title: 'Últimos estrenos',
                        wide: wide,
                      ),
                    ),
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        childCount: _tracks.length,
                        (context, i) => Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: wide ? 32 : 12,
                            vertical: 3,
                          ),
                          child: TrackTile(
                            track: _tracks[i],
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
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 170)),
              ],
            ),
          ),
          // Botón de volver flotante sobre la cabecera.
          Positioned(top: top + 6, left: wide ? 24 : 10, child: _BackButton()),
        ],
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: Material(
        color: Colors.black.withValues(alpha: 0.32),
        child: InkWell(
          onTap: () => Navigator.of(context).maybePop(),
          child: const SizedBox(
            width: 40,
            height: 40,
            child: Icon(Icons.arrow_back_rounded, size: 21),
          ),
        ),
      ),
    );
  }
}

class _ArtistHeader extends StatelessWidget {
  const _ArtistHeader({
    required this.name,
    required this.verified,
    required this.cover,
    required this.wide,
    required this.top,
    required this.loading,
    this.onPlay,
    this.onShuffle,
  });

  final String name;
  final bool verified;
  final String cover;
  final bool wide;
  final double top;
  final bool loading;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;

  @override
  Widget build(BuildContext context) {
    final avatar = wide ? 180.0 : 116.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 40 : 20, top + 58, wide ? 40 : 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                width: avatar,
                height: avatar,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.06),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.55),
                      blurRadius: 36,
                      offset: const Offset(0, 14),
                    ),
                  ],
                  image: cover.isEmpty
                      ? null
                      : DecorationImage(
                          image: NetworkImage(cover),
                          fit: BoxFit.cover,
                        ),
                ),
                child: cover.isEmpty
                    ? const Icon(
                        Icons.person_rounded,
                        size: 48,
                        color: Colors.white70,
                      )
                    : null,
              ),
              SizedBox(width: wide ? 24 : 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.verified_rounded,
                          size: 17,
                          color: XC.accent,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          verified ? 'ARTISTA VERIFICADO' : 'ARTISTA',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                            color: verified ? XC.accent : XC.textSoft,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: wide ? 46 : 28,
                        height: 1.02,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      loading
                          ? 'Cargando discografía…'
                          : 'Discografía · últimos estrenos',
                      style: const TextStyle(
                        fontSize: 12,
                        color: XC.textDim,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              FilledButton.icon(
                onPressed: onPlay,
                icon: const Icon(Icons.play_arrow_rounded, size: 22),
                label: const Text('Reproducir'),
                style: FilledButton.styleFrom(
                  backgroundColor: XC.accent,
                  foregroundColor: Colors.black,
                  disabledBackgroundColor: XC.surfaceHi,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 13,
                  ),
                  textStyle: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: onShuffle,
                icon: const Icon(Icons.shuffle_rounded, size: 19),
                label: const Text('Aleatorio'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: XC.text,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 13,
                  ),
                  textStyle: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ],
          ),
        ],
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
      padding: EdgeInsets.fromLTRB(wide ? 32 : 18, 26, wide ? 32 : 18, 12),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
    );
  }
}

/// Tarjeta de álbum en la discografía del artista.
class _AlbumPreview extends StatelessWidget {
  const _AlbumPreview({required this.album, required this.width});

  final MusicAlbum album;
  final double width;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: width,
      height: width,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Icon(Icons.album_rounded, size: 40, color: Colors.white54),
    );

    return SizedBox(
      width: width,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => AlbumPage.open(context, album),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: album.coverUrl.isNotEmpty
                      ? Image.network(
                          album.coverUrl,
                          width: width,
                          height: width,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          errorBuilder: (_, __, ___) => fallback,
                        )
                      : fallback,
                ),
                const SizedBox(height: 9),
                Text(
                  album.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  album.subtitle,
                  maxLines: 2,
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
