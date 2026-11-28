import 'dart:math';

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

/// Álbum de YouTube Music: se puede escuchar, guardar y descargar entero.
class AlbumPage extends StatefulWidget {
  const AlbumPage({super.key, required this.album, this.collection});

  final MusicAlbum album;

  /// Álbum ya guardado en la biblioteca. Se abre sin red y con el diseño del
  /// álbum, no con el de colección antiguo.
  final MusicCollection? collection;

  static Future<void> open(BuildContext context, MusicAlbum album) {
    return Navigator.of(context)
        .push(XPage.route(page: AlbumPage(album: album)));
  }

  static Future<void> openCollection(
    BuildContext context,
    MusicCollection collection,
  ) {
    final album = MusicAlbum(
      browseId: collection.id.startsWith('yt_')
          ? collection.id.substring(3)
          : collection.id,
      name: collection.name,
      artist: collection.artist,
      coverUrl: collection.coverUrl,
      tracks: collection.tracks,
    );
    return Navigator.of(context).push(
      XPage.route(
        page: AlbumPage(album: album, collection: collection),
      ),
    );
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
    // Un álbum guardado ya tiene sus canciones y su carátula en el teléfono:
    // no hace falta (ni conviene) volver a YouTube al abrirlo.
    if (widget.collection != null && widget.collection!.tracks.isNotEmpty) {
      if (!mounted) return;
      setState(() {
        _album = widget.album;
        _loading = false;
        _error = null;
      });
      return;
    }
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
    // Las canciones pueden ser viejas y traer la miniatura de su vídeo. En un
    // álbum manda siempre la carátula del disco (salvo una portada elegida a
    // mano por el usuario, que gana en Artwork).
    final coverUrl = _album.coverUrl.isNotEmpty
        ? _album.coverUrl
        : (saved?.coverUrl ?? '');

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
                  expandedHeight: wide ? 520 : 470,
                  backgroundColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  leadingWidth: 64,
                  leading: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Center(
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.black.withValues(alpha: 0.34),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: IconButton(
                          icon: const Icon(Icons.arrow_back_rounded, size: 21),
                          color: Colors.white,
                          tooltip: 'Volver',
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ),
                    ),
                  ),
                  flexibleSpace: FlexibleSpaceBar(
                    collapseMode: CollapseMode.parallax,
                    background: _AlbumHero(album: _album),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      wide ? 40 : 20,
                      8,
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
                if (!_loading && tracks.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        wide ? 34 : 18,
                        22,
                        wide ? 34 : 18,
                        2,
                      ),
                      child: Row(
                        children: [
                          const Text(
                            'Canciones',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            tracks.length == 1
                                ? '1 canción'
                                : '${tracks.length} canciones',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: XC.textDim,
                            ),
                          ),
                        ],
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
                            horizontal: wide ? 30 : 8,
                          ),
                          child: TrackTile(
                            track: track,
                            queueContext: tracks,
                            contextLabel: 'Álbum · ${_album.name}',
                            coverUrl: coverUrl,
                            showIndex: true,
                            index: i,
                            dense: !wide,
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
    _ensureSaved();
    setState(() {});
    showToast(context, 'Guardado en tus álbumes');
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
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > 780;
    final cover = min(size.width * (wide ? 0.34 : 0.56), wide ? 300.0 : 230.0);
    // La cabecera deja sitio al botón de volver y respira sobre el ambiente.
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight + 10;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Sin blur local: el fondo ambiental global ya difumina la portada.
        // Un degradado suave ayuda a que el texto tenga contraste al bajar.
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x0008080A), Color(0x3D08080A)],
                stops: [0.45, 1],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, top, 20, 10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              // Portada protagonista, centrada, como en Apple Music.
              Container(
                width: cover,
                height: cover,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                    width: 0.8,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.55),
                      blurRadius: 34,
                      offset: const Offset(0, 18),
                    ),
                    BoxShadow(
                      color: XC.accent.withValues(alpha: 0.10),
                      blurRadius: 40,
                      spreadRadius: -10,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(19),
                  child: _AlbumCover(album: album),
                ),
              ),
              SizedBox(height: wide ? 20 : 16),
              Text(
                album.tracks.length == 1 ? 'SENCILLO' : 'ÁLBUM',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.9,
                  color: Colors.white.withValues(alpha: 0.66),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                album.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: wide ? 34 : 25,
                  height: 1.06,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.9,
                  shadows: const [
                    Shadow(
                      color: Colors.black38,
                      blurRadius: 14,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 7),
              Text(
                album.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withValues(alpha: 0.62),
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

    final totalSeconds = tracks.fold<int>(0, (sum, t) => sum + t.duration);
    final summary = <String>[
      tracks.length == 1 ? '1 canción' : '${tracks.length} canciones',
      if (totalSeconds > 0) formatDuration(Duration(seconds: totalSeconds)),
    ].join(' · ');

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CirclePlayButton(
              size: 58,
              onPressed: loading || tracks.isEmpty
                  ? null
                  : () => player.playQueue(
                      tracks,
                      contextLabel: 'Álbum · ${album.name}',
                    ),
            ),
            const SizedBox(width: 6),
            _AlbumAction(
              icon: Icons.shuffle_rounded,
              tooltip: 'Aleatorio',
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
            _AlbumAction(
              icon: allDownloaded
                  ? Icons.offline_pin_rounded
                  : Icons.download_rounded,
              tooltip: allDownloaded ? 'Descargado' : 'Descargar todo',
              active: allDownloaded,
              onPressed: loading || tracks.isEmpty ? null : onDownload,
            ),
            _AlbumAction(
              icon: saved != null
                  ? Icons.library_music_rounded
                  : Icons.add_rounded,
              tooltip: saved != null ? 'En tu biblioteca' : 'Guardar álbum',
              active: saved != null,
              onPressed: loading || saved != null ? null : onSave,
            ),
          ],
        ),
        const SizedBox(height: 9),
        Text(
          summary,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: XC.textDim,
          ),
        ),
        if (downloaded > 0 && !allDownloaded) ...[
          const SizedBox(height: 9),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: tracks.isEmpty ? 0 : downloaded / tracks.length,
              minHeight: 3,
              backgroundColor: Colors.white.withValues(alpha: 0.08),
              valueColor: AlwaysStoppedAnimation(XC.accent),
            ),
          ),
        ],
        const SizedBox(height: 4),
      ],
    );
  }
}

/// Acción redonda del álbum: misma altura que el botón de play para que la
/// fila quede alineada como en Apple Music.
class _AlbumAction extends StatelessWidget {
  const _AlbumAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: Icon(icon, size: 20),
        style: IconButton.styleFrom(
          foregroundColor: active ? XC.accent : XC.text,
          backgroundColor: active
              ? XC.accent.withValues(alpha: 0.15)
              : Colors.white.withValues(alpha: 0.06),
          disabledForegroundColor: XC.textDim.withValues(alpha: 0.45),
          side: BorderSide(
            color: active
                ? XC.accent.withValues(alpha: 0.42)
                : Colors.white.withValues(alpha: 0.10),
          ),
          minimumSize: const Size(44, 44),
          maximumSize: const Size(44, 44),
          padding: EdgeInsets.zero,
          shape: const CircleBorder(),
        ),
      ),
    );
  }
}
