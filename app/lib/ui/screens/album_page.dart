import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/album.dart';
import '../../models/collection.dart';
import '../../models/track.dart';
import '../../services/download_manager.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import '../../services/youtube_service.dart';
import '../widgets/ambient.dart';
import '../widgets/common.dart';
import '../widgets/mini_player.dart';
import '../widgets/track_tile.dart';
import '../transitions.dart';
import 'collection_screen.dart';

/// Álbum de YouTube Music: se puede escuchar, guardar y descargar entero.
class AlbumPage extends StatefulWidget {
  const AlbumPage({super.key, required this.album});

  final MusicAlbum album;

  static Future<void> open(BuildContext context, MusicAlbum album) {
    return Navigator.of(context)
        .push(XPage.route(page: AlbumPage(album: album)));
  }

  @override
  State<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends State<AlbumPage> {
  late MusicAlbum _album = widget.album;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final youtube = context.read<YouTubeService>();
    try {
      final full = await youtube.albumDetail(widget.album);
      if (!mounted) return;
      setState(() {
        _album = full;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  MusicCollection? get _saved {
    final library = context.read<LibraryStore>();
    for (final c in library.collections) {
      if (c.id == _album.collectionId) return c;
      if (c.isAlbum &&
          c.name.toLowerCase().trim() == _album.name.toLowerCase().trim() &&
          (c.artist.isEmpty ||
              _album.artist.isEmpty ||
              c.artist.toLowerCase().trim() ==
                  _album.artist.toLowerCase().trim())) {
        return c;
      }
    }
    return null;
  }

  MusicCollection _ensureSaved() {
    final existing = _saved;
    if (existing != null) return existing;
    final library = context.read<LibraryStore>();
    final collection = MusicCollection(
      id: _album.collectionId,
      name: _album.name,
      isAlbum: true,
      artist: _album.artist,
      coverUrl: _album.coverUrl,
      source: 'youtube',
      tracks: [..._album.tracks],
    );
    return library.saveCollection(collection);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 780;
    final saved = _saved;
    final tracks = saved?.tracks.isNotEmpty == true
        ? saved!.tracks
        : _album.tracks;

    return Scaffold(
      backgroundColor: XC.bg,
      bottomNavigationBar: const SafeArea(top: false, child: MiniPlayer()),
      body: Stack(
        children: [
          Positioned.fill(
            child: AmbientBackground(
              track: tracks.isNotEmpty ? tracks.first : null,
              imageUrl: _album.coverUrl,
              imageKey: _album.collectionId,
              intensity: 0.9,
            ),
          ),
          Positioned.fill(
            child: CustomScrollView(
              slivers: [
                SliverAppBar(
                  pinned: false,
                  floating: true,
                  expandedHeight: wide ? 360 : 330,
                  backgroundColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  leading: IconButton(
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  flexibleSpace: FlexibleSpaceBar(
                    background: _AlbumHero(album: _album),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      wide ? 40 : 20,
                      4,
                      wide ? 40 : 20,
                      0,
                    ),
                    child: _Actions(
                      album: _album,
                      tracks: tracks,
                      saved: saved,
                      loading: _loading,
                      onSave: _save,
                      onDownload: _downloadAll,
                    ),
                  ),
                ),
                if (_loading)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 40),
                      child: Center(
                        child: Column(
                          children: [
                            SizedBox(
                              width: 26,
                              height: 26,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: XC.accent,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'Cargando las canciones del álbum…',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: XC.textDim,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (_error != null)
                  SliverToBoxAdapter(
                    child: EmptyState(
                      icon: Icons.album_outlined,
                      title: 'No se pudo abrir el álbum',
                      subtitle: _error,
                      action: FilledButton.icon(
                        onPressed: () {
                          setState(() {
                            _loading = true;
                            _error = null;
                          });
                          _load();
                        },
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Reintentar'),
                        style: FilledButton.styleFrom(
                          backgroundColor: XC.accent,
                          foregroundColor: Colors.black,
                        ),
                      ),
                    ),
                  )
                else
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      childCount: tracks.length,
                      (context, i) {
                        final track = tracks[i];
                        return Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: wide ? 30 : 10,
                          ),
                          child: TrackTile(
                            track: track,
                            queueContext: tracks,
                            contextLabel: 'Álbum · ${_album.name}',
                            showIndex: true,
                            index: i,
                          ),
                        );
                      },
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 28)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    final collection = _ensureSaved();
    setState(() {});
    showToast(context, 'Guardado en tus álbumes');
    await CollectionScreen.open(context, collection.id);
  }

  Future<void> _downloadAll() async {
    final downloads = context.read<DownloadManager>();
    final collection = _ensureSaved();
    final added = downloads.enqueueAll(collection.tracks);
    setState(() {});
    if (added == 0) {
      showToast(context, 'Este álbum ya está descargado');
    }
  }
}

class _AlbumHero extends StatelessWidget {
  const _AlbumHero({required this.album});

  final MusicAlbum album;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 780;
    final size = wide ? 160.0 : 132.0;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Sin blur ni velos locales: el fondo ambiental global ya difumina la
        // portada de forma uniforme. Cualquier degradado aquí creaba una raya
        // al terminar y se veía descuadrado sobre el blur.
        Positioned(
          left: wide ? 40 : 20,
          right: wide ? 40 : 20,
          bottom: 14,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black87,
                      blurRadius: 30,
                      offset: Offset(0, 12),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: _AlbumCover(album: album),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'ÁLBUM',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.8,
                        color: XC.textSoft,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      album.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: wide ? 38 : 27,
                        height: 1.05,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      album.subtitle,
                      maxLines: 2,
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
        ),
      ],
    );
  }
}

class _AlbumCover extends StatelessWidget {
  const _AlbumCover({required this.album});

  final MusicAlbum album;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3D2B7A), XC.accent],
        ),
      ),
      child: const Icon(Icons.album_rounded, size: 48, color: Colors.white),
    );
    if (album.coverUrl.isEmpty) return fallback;
    return Image.network(
      album.coverUrl,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : fallback,
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.album,
    required this.tracks,
    required this.saved,
    required this.loading,
    required this.onSave,
    required this.onDownload,
  });

  final MusicAlbum album;
  final List<Track> tracks;
  final MusicCollection? saved;
  final bool loading;
  final VoidCallback onSave;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    final player = context.read<PlayerService>();
    final downloaded = tracks.where((t) => library.isDownloaded(t.id)).length;
    final allDownloaded = tracks.isNotEmpty && downloaded == tracks.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CirclePlayButton(
              size: 54,
              onPressed: loading || tracks.isEmpty
                  ? null
                  : () => player.playQueue(
                      tracks,
                      contextLabel: 'Álbum · ${album.name}',
                    ),
            ),
            const SizedBox(width: 12),
            IconAction(
              icon: Icons.shuffle_rounded,
              tooltip: 'Aleatorio',
              size: 24,
              padding: 10,
              onPressed: loading || tracks.isEmpty
                  ? null
                  : () {
                      player.playQueue(
                        tracks,
                        contextLabel: 'Álbum · ${album.name}',
                      );
                      if (!player.shuffle) player.toggleShuffle();
                    },
            ),
            const Spacer(),
            if (saved != null)
              OutlinedButton.icon(
                onPressed: () => CollectionScreen.open(context, saved!.id),
                icon: const Icon(Icons.library_music_rounded, size: 17),
                label: const Text('En tu biblioteca'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: XC.text,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              )
            else
              FilledButton.icon(
                onPressed: loading ? null : onSave,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Guardar'),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            FilledButton.icon(
              onPressed: loading || tracks.isEmpty ? null : onDownload,
              icon: Icon(
                allDownloaded
                    ? Icons.offline_pin_rounded
                    : Icons.download_rounded,
                size: 18,
              ),
              label: Text(
                allDownloaded
                    ? 'Descargado'
                    : downloaded > 0
                    ? 'Descargar ($downloaded/${tracks.length})'
                    : 'Descargar todo',
              ),
              style: FilledButton.styleFrom(
                backgroundColor: allDownloaded
                    ? XC.accent.withValues(alpha: 0.16)
                    : XC.accent,
                foregroundColor: allDownloaded ? XC.accent : Colors.black,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(width: 10),
            if (allDownloaded)
              const PillBadge(text: 'OFFLINE', icon: Icons.offline_pin_rounded),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
