import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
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
import '../widgets/playlist_share_sheet.dart';
import '../widgets/track_menu.dart';
import '../widgets/track_tile.dart';
import '../transitions.dart';

/// Detalle de álbum: cabecera sencilla con carátula pequeña y título sobre el
/// fondo ambiental, y la lista de canciones debajo. Las guardadas se abren sin red.
class AlbumPage extends StatefulWidget {
  const AlbumPage({super.key, required this.album, this.collection});

  final MusicAlbum album;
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
  String _query = '';
  bool _searching = false;
  int _sort = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (widget.collection != null && widget.collection!.tracks.isNotEmpty) {
      if (!mounted) return;
      setState(() {
        _album = widget.album;
        _loading = false;
        _error = null;
      });
      _cacheCover(
        widget.album.coverUrl.isEmpty
            ? widget.collection!.coverUrl
            : widget.album.coverUrl,
      );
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
      _cacheCover(full.coverUrl);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  /// Guarda la carátula original en el teléfono para que el álbum se vea
  /// igual cuando no hay conexión. Se hace en segundo plano y no bloquea.
  void _cacheCover(String url) {
    if (url.isEmpty || !mounted) return;
    unawaited(
      context.read<DownloadManager>().cacheAlbumCover(_album.collectionId, url),
    );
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
    final saved = library.saveCollection(
      MusicCollection(
        id: _album.collectionId,
        name: _album.name,
        isAlbum: true,
        artist: _album.artist,
        coverUrl: _album.coverUrl,
        source: 'youtube',
        tracks: [..._album.tracks],
      ),
    );
    _cacheCover(_album.coverUrl);
    return saved;
  }

  List<Track> get _baseTracks {
    final saved = _saved;
    final list = saved?.tracks.isNotEmpty == true
        ? saved!.tracks
        : _album.tracks;
    return List<Track>.of(list);
  }

  List<Track> get _visibleTracks {
    final list = _baseTracks;
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? list
        : list
              .where(
                (t) =>
                    t.title.toLowerCase().contains(q) ||
                    t.cleanArtist.toLowerCase().contains(q),
              )
              .toList();
    if (_sort == 1) {
      filtered.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
    } else if (_sort == 2) {
      filtered.sort((a, b) => b.duration.compareTo(a.duration));
    }
    return filtered;
  }

  Future<void> _save() async {
    if (_saved != null) {
      showToast(context, 'Ya está en tus álbumes');
      return;
    }
    _ensureSaved();
    setState(() {});
    showToast(context, 'Guardado en tus álbumes');
  }

  Future<void> _share() async {
    final tracks = _baseTracks;
    if (tracks.isEmpty) {
      showToast(context, 'Este álbum aún no tiene canciones', error: true);
      return;
    }
    final collection =
        _saved ??
        MusicCollection(
          id: _album.collectionId,
          name: _album.name,
          isAlbum: true,
          artist: _album.artist,
          coverUrl: _album.coverUrl,
          source: 'youtube',
          tracks: tracks,
        );
    await showPlaylistShareSheet(context, collection);
  }

  Future<void> _showAlbumMenu() async {
    final saved = _saved;
    if (saved == null || !mounted) return;
    final library = context.read<LibraryStore>();
    final downloads = context.read<DownloadManager>();
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: XC.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.edit_rounded),
              title: const Text('Renombrar álbum'),
              onTap: () => Navigator.of(ctx).pop('rename'),
            ),
            ListTile(
              leading: const Icon(Icons.playlist_remove_rounded),
              title: const Text('Eliminar descargas del álbum'),
              onTap: () => Navigator.of(ctx).pop('clear'),
            ),
            ListTile(
              leading: const Icon(
                Icons.delete_outline_rounded,
                color: XC.danger,
              ),
              title: const Text(
                'Eliminar de la biblioteca',
                style: TextStyle(color: XC.danger),
              ),
              onTap: () => Navigator.of(ctx).pop('delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'rename':
        final controller = TextEditingController(text: saved.name);
        final name = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Renombrar álbum'),
            content: TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Nombre'),
              onSubmitted: (v) => Navigator.of(ctx).pop(v),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(controller.text),
                style: FilledButton.styleFrom(
                  backgroundColor: XC.accent,
                  foregroundColor: Colors.black,
                ),
                child: const Text('Guardar'),
              ),
            ],
          ),
        );
        if (name != null && mounted) {
          library.renameCollection(saved.id, name);
          setState(() {
            _album = MusicAlbum(
              browseId: _album.browseId,
              name: name.trim().isEmpty ? _album.name : name.trim(),
              artist: _album.artist,
              coverUrl: _album.coverUrl,
              year: _album.year,
              tracks: _album.tracks,
            );
          });
        }
      case 'clear':
        for (final t in saved.tracks) {
          if (library.isDownloaded(t.id)) {
            await downloads.remove(t);
          }
        }
        if (mounted) showToast(context, 'Descargas del álbum eliminadas');
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('¿Eliminar álbum?'),
            content: const Text(
              'Se quita de tu biblioteca. Las canciones descargadas se quedan en Descargas.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                style: FilledButton.styleFrom(backgroundColor: XC.danger),
                child: const Text('Eliminar'),
              ),
            ],
          ),
        );
        if (ok == true && mounted) {
          library.deleteCollection(saved.id);
          Navigator.of(context).maybePop();
        }
    }
  }

  Future<void> _downloadAll() async {
    if (_baseTracks.isEmpty) return;
    final downloads = context.read<DownloadManager>();
    _ensureSaved();
    final added = downloads.enqueueAll(_baseTracks);
    setState(() {});
    if (added == 0) showToast(context, 'Este álbum ya está descargado');
  }

  void _cycleSort() {
    setState(() => _sort = (_sort + 1) % 3);
    showToast(context, switch (_sort) {
      0 => 'Orden original',
      1 => 'Ordenado por título',
      _ => 'Ordenado por duración',
    });
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 780;
    final saved = _saved;
    final tracks = _visibleTracks;
    final total = _baseTracks;
    // En un álbum manda la carátula del disco, aunque la canción sea vieja y
    // traiga la miniatura de su vídeo. La portada elegida a mano sigue ganando.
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
              imageUrl: coverUrl,
              imageKey: _album.collectionId,
              intensity: 0.85,
            ),
          ),
          Positioned.fill(
            child: CustomScrollView(
              slivers: [
                // Cabecera anclada: la carátula y el nombre quedan arriba y
                // las canciones pasan por debajo. Al bajar se compacta en una
                // barra con el nombre del álbum y el botón de volver.
                SliverAppBar(
                  pinned: true,
                  primary: false,
                  expandedHeight:
                      (wide ? 360.0 : 330.0) +
                      MediaQuery.paddingOf(context).top,
                  toolbarHeight: 56 + MediaQuery.paddingOf(context).top,
                  backgroundColor: XC.bg.withValues(alpha: 0.96),
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  automaticallyImplyLeading: false,
                  flexibleSpace: LayoutBuilder(
                    builder: (context, constraints) {
                      final topInset = MediaQuery.paddingOf(context).top;
                      final heroHeight = (wide ? 360.0 : 330.0) + topInset;
                      final collapsedHeight = 56.0 + topInset;
                      final openness =
                          ((constraints.maxHeight - collapsedHeight) /
                                  (heroHeight - collapsedHeight))
                              .clamp(0.0, 1.0);
                      return Stack(
                        clipBehavior: Clip.hardEdge,
                        children: [
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 0,
                            height: heroHeight,
                            child: Opacity(
                              opacity: openness,
                              child: _AlbumHero(
                                album: _album,
                                coverUrl: coverUrl,
                              ),
                            ),
                          ),
                          Positioned(
                            top: topInset + 8,
                            left: 12,
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black.withValues(alpha: 0.42),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.16),
                                ),
                              ),
                              child: IconButton(
                                icon: const Icon(
                                  Icons.arrow_back_rounded,
                                  size: 21,
                                ),
                                color: Colors.white,
                                tooltip: 'Volver',
                                onPressed: () =>
                                    Navigator.of(context).maybePop(),
                              ),
                            ),
                          ),
                          Positioned(
                            top: topInset + 8,
                            left: 58,
                            right: 58,
                            height: 44,
                            child: IgnorePointer(
                              ignoring: openness > 0.45,
                              child: Opacity(
                                opacity: (1 - openness * 1.6).clamp(0.0, 1.0),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    _album.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      wide ? 38 : 18,
                      10,
                      wide ? 38 : 18,
                      0,
                    ),
                    child: _Controls(
                      album: _album,
                      tracks: total,
                      saved: saved,
                      loading: _loading,
                      searching: _searching,
                      onToggleSearch: () =>
                          setState(() => _searching = !_searching),
                      onSave: _save,
                      onMore: _showAlbumMenu,
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      wide ? 38 : 18,
                      14,
                      wide ? 38 : 18,
                      0,
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _Chip(
                            icon: saved == null
                                ? Icons.bookmark_add_rounded
                                : Icons.bookmark_added_rounded,
                            label: saved == null ? 'Guardar' : 'Guardado',
                            onPressed: _loading ? null : _save,
                          ),
                          const SizedBox(width: 9),
                          _Chip(
                            icon: Icons.swap_vert_rounded,
                            label: 'Ordenar',
                            onPressed: _loading ? null : _cycleSort,
                          ),
                          const SizedBox(width: 9),
                          _Chip(
                            icon: Icons.download_rounded,
                            label: 'Descargar',
                            onPressed: _loading || total.isEmpty
                                ? null
                                : _downloadAll,
                          ),
                          const SizedBox(width: 9),
                          _Chip(
                            icon: Icons.share_rounded,
                            label: 'Compartir',
                            onPressed: _loading || total.isEmpty
                                ? null
                                : _share,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_searching)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        wide ? 38 : 18,
                        14,
                        wide ? 38 : 18,
                        0,
                      ),
                      child: TextField(
                        onChanged: (value) => setState(() => _query = value),
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'Buscar en este álbum',
                          hintStyle: const TextStyle(
                            color: XC.textDim,
                            fontSize: 13,
                          ),
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 18,
                            color: XC.textDim,
                          ),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.07),
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      wide ? 40 : 20,
                      22,
                      wide ? 40 : 20,
                      4,
                    ),
                    child: Row(
                      children: [
                        Text(
                          _query.isEmpty
                              ? 'Canciones'
                              : 'Resultados (${tracks.length})',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          plural(tracks.length, 'canción', 'canciones'),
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
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(18, 30, 18, 0),
                      child: ShimmerBox(height: 120, radius: 16),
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
                          backgroundColor: Colors.white.withValues(alpha: 0.85),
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
                            queueContext: total,
                            contextLabel: 'Álbum · ${_album.name}',
                            coverUrl: coverUrl,
                            animatedCovers: true,
                            showIndex: true,
                            index: i,
                            onMore: () => showTrackMenu(
                              context,
                              track,
                              queue: total,
                              contextLabel: 'Álbum · ${_album.name}',
                              collectionId: saved?.id,
                            ),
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
}

/// Cabecera del álbum como al principio: carátula pequeña a la izquierda,
/// nombre y artista a la derecha, sobre el fondo ambiental de la app.
/// Sin degradados ni capas propias: el fondo ya viene difuminado, así que no
/// aparece la raya de corte ni se despega nada al scrollear.
class _AlbumHero extends StatelessWidget {
  const _AlbumHero({required this.album, required this.coverUrl});

  final MusicAlbum album;
  final String coverUrl;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 780;
    final size = wide ? 160.0 : 132.0;
    final meta = <String>[
      if (album.artist.isNotEmpty) album.artist,
      if (album.year > 0) '${album.year}',
    ].join(' · ');

    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 40 : 20, 0, wide ? 40 : 20, 14),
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
              child: _AlbumCover(
                albumId: album.collectionId,
                coverUrl: coverUrl,
                track: album.tracks.isNotEmpty ? album.tracks.first : null,
              ),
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
                    shadows: const [
                      Shadow(
                        color: Colors.black54,
                        blurRadius: 12,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                if (meta.isNotEmpty)
                  Text(
                    meta,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: XC.textSoft,
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  album.durationLabel,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AlbumCover extends StatelessWidget {
  const _AlbumCover({
    required this.albumId,
    required this.coverUrl,
    this.track,
  });

  final String albumId;
  final String coverUrl;
  final Track? track;

  @override
  Widget build(BuildContext context) {
    return AlbumArtwork(
      albumId: albumId,
      url: coverUrl,
      track: track,
      fit: BoxFit.cover,
      radius: 0,
    );
  }
}

/// Fila de controles: repetir, play/pause verde y búsqueda dentro del álbum.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.album,
    required this.tracks,
    required this.saved,
    required this.loading,
    required this.searching,
    required this.onToggleSearch,
    required this.onSave,
    required this.onMore,
  });

  final MusicAlbum album;
  final List<Track> tracks;
  final MusicCollection? saved;
  final bool loading;
  final bool searching;
  final VoidCallback onToggleSearch;
  final VoidCallback onSave;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerService>();
    final current = player.current;
    final playingHere =
        current != null &&
        tracks.any((t) => t.id == current.id) &&
        player.player.playing;

    IconData repeatIcon() => switch (player.loopMode) {
      LoopMode.off => Icons.repeat_rounded,
      LoopMode.all => Icons.repeat_rounded,
      LoopMode.one => Icons.repeat_one_rounded,
    };

    return Row(
      children: [
        IconButton(
          icon: Icon(
            repeatIcon(),
            color: player.loopMode == LoopMode.off ? XC.textSoft : Colors.white,
            size: 21,
          ),
          tooltip: 'Repetir',
          onPressed: player.cycleLoop,
        ),
        const SizedBox(width: 4),
        CirclePlayButton(
          size: 54,
          background: Colors.white,
          playing: playingHere,
          onPressed: loading || tracks.isEmpty
              ? null
              : playingHere
              ? player.togglePlayPause
              : () => player.playQueue(
                  tracks,
                  contextLabel: 'Álbum · ${album.name}',
                ),
        ),
        const Spacer(),
        IconButton(
          icon: Icon(
            saved == null
                ? Icons.folder_outlined
                : Icons.folder_special_outlined,
            size: 21,
            color: XC.textSoft,
          ),
          tooltip: saved == null ? 'Guardar álbum' : 'En tu biblioteca',
          onPressed: loading ? null : onSave,
        ),
        IconButton(
          icon: Icon(
            searching ? Icons.search_off_rounded : Icons.search_rounded,
            size: 21,
            color: searching ? Colors.white : XC.textSoft,
          ),
          tooltip: 'Buscar en el álbum',
          onPressed: onToggleSearch,
        ),
        if (saved != null)
          IconButton(
            icon: const Icon(Icons.more_horiz_rounded, size: 22),
            color: XC.textSoft,
            tooltip: 'Opciones del álbum',
            onPressed: loading ? null : onMore,
          ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(
            alpha: onPressed == null ? 0.04 : 0.09,
          ),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: onPressed == null ? XC.textDim : Colors.white,
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: onPressed == null ? XC.textDim : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
