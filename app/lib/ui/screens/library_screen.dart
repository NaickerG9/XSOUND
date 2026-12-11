import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/collection.dart';
import '../../models/track.dart';
import '../../services/download_manager.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';

import '../widgets/ambient.dart';
import '../widgets/common.dart';
import '../widgets/import_sheet.dart';
import '../widgets/playlist_share_sheet.dart';

import '../widgets/settings_dialog.dart';
import '../widgets/track_menu.dart';
import '../widgets/track_tile.dart';
import 'collection_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.filter,
    required this.onGoSearch,
  });

  /// 0 todo, 1 me gusta, 2 descargas, 3 playlists, 4 álbumes
  final ValueNotifier<int> filter;
  final VoidCallback onGoSearch;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final library = context.watch<LibraryStore>();
    final wide = MediaQuery.sizeOf(context).width > 780;
    final topInset = MediaQuery.paddingOf(context).top;

    return ValueListenableBuilder<int>(
      valueListenable: widget.filter,
      builder: (context, value, _) {
        // El botón de volver de Me gusta/Descargas (y el gesto de Android)
        // siempre regresan a la lista continua de la biblioteca.
        if (value != 0) {
          return PopScope<int>(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) widget.filter.value = 0;
            },
            child: _detailView(context, value, library, wide),
          );
        }
        return _libraryView(context, library, wide, topInset);
      },
    );
  }

  Widget _detailView(
    BuildContext context,
    int value,
    LibraryStore library,
    bool wide,
  ) {
    if (value == 1) {
      // Sin conexión solo se puede escuchar lo descargado.
      final liked = library.offlineMode
          ? library.liked.where((t) => library.isDownloaded(t.id)).toList()
          : library.liked;
      return _SongListView(
        kind: _SongListKind.liked,
        tracks: liked,
        onBack: () => widget.filter.value = 0,
        wide: wide,
      );
    }
    if (value == 2) {
      return _SongListView(
        kind: _SongListKind.downloads,
        tracks: library.downloadedTracks,
        onBack: () => widget.filter.value = 0,
        wide: wide,
      );
    }
    return const SizedBox.shrink();
  }

  /// Una sola lista continua: Me gusta, después tus playlists y álbumes
  /// mezclados por fecha. Sin pestañas ni filtros: todo a la vista.
  Widget _libraryView(
    BuildContext context,
    LibraryStore library,
    bool wide,
    double topInset,
  ) {
    final offline = library.offlineMode;
    bool hasDownload(MusicCollection c) =>
        c.tracks.any((t) => library.isDownloaded(t.id));

    // Una sola lista: playlists y álbumes juntos, como en Spotify.
    final collections =
        [
            ...library.playlists,
            ...library.albums,
          ].where((c) => !offline || hasDownload(c)).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final likes = offline
        ? library.liked.where((t) => library.isDownloaded(t.id)).toList()
        : library.liked;
    final downloads = library.downloadedTracks;
    final horizontal = wide ? 28.0 : 12.0;
    final edge = wide ? 34.0 : 18.0;
    final isEmpty = likes.isEmpty && downloads.isEmpty && collections.isEmpty;

    Widget collectionList(List<MusicCollection> items) => SliverList(
      delegate: SliverChildBuilderDelegate(childCount: items.length, (
        context,
        i,
      ) {
        final collection = items[i];
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontal),
          child: _CollectionRow(
            collection: collection,
            onTap: () => CollectionScreen.open(context, collection.id),
          ),
        );
      }),
    );

    return Column(
      children: [
        // Cabecera fija y transparente: usa el mismo blur ambiental que la
        // lista. Antes llevaba un relleno casi negro que se veía como una
        // banda de otro color.
        Padding(
          padding: EdgeInsets.fromLTRB(
            edge,
            topInset + 9,
            wide ? 26 : 10,
            wide ? 12 : 8,
          ),
          child: Row(
            children: [
              if (wide) ...[
                const BrandBadge(size: 36),
                const SizedBox(width: 10),
              ],
              Flexible(
                child: Text(
                  'Tu biblioteca',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: wide ? 32 : 24,
                    height: 1.02,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    shadows: const [
                      Shadow(
                        color: Colors.black54,
                        blurRadius: 14,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
              if (offline) ...[
                const SizedBox(width: 8),
                Flexible(
                  flex: 0,
                  child: _OfflineChip(
                    track: context.read<PlayerService>().current,
                  ),
                ),
              ],
              const Spacer(),
              IconAction(
                icon: Icons.search_rounded,
                tooltip: 'Buscar',
                size: 21,
                onPressed: widget.onGoSearch,
              ),
              IconAction(
                icon: Icons.add_rounded,
                tooltip: 'Crear',
                size: 23,
                color: XC.text,
                onPressed: () => _createMenu(context),
              ),
              IconAction(
                icon: Icons.settings_outlined,
                tooltip: 'Ajustes',
                size: 20,
                onPressed: () => SettingsDialog.show(context),
              ),
            ],
          ),
        ),
        Expanded(
          child: CustomScrollView(
            slivers: [
              // Me gusta siempre primero, anclado.
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: horizontal),
                  child: _LikedRow(
                    count: likes.length,
                    onTap: () => widget.filter.value = 1,
                  ),
                ),
              ),
              if (isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 46),
                    child: EmptyState(
                      icon: Icons.library_music_outlined,
                      title: 'Tu biblioteca está vacía',
                      subtitle: offline
                          ? 'No hay música descargada. Vuelve a conectarte para buscar y guardar canciones.'
                          : 'Busca una canción, dale al corazón y se guardará aquí y sin conexión.',
                      action: FilledButton.icon(
                        onPressed: widget.onGoSearch,
                        icon: const Icon(Icons.search_rounded, size: 18),
                        label: const Text('Buscar música'),
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              // Playlists y álbumes en una única lista continua, sin cabeceras ni
              // bloques separados. Cada fila dice solo qué es.
              if (collections.isNotEmpty) collectionList(collections),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(horizontal, 10, horizontal, 0),
                  child: _DownloadsRow(
                    count: downloads.length,
                    size: library.downloadsSize,
                    onTap: () => widget.filter.value = 2,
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

  Future<void> _createMenu(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: XC.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.queue_music_rounded),
              title: const Text('Nueva playlist'),
              onTap: () => Navigator.of(ctx).pop('playlist'),
            ),
            ListTile(
              leading: const Icon(Icons.album_outlined),
              title: const Text('Nuevo álbum'),
              onTap: () => Navigator.of(ctx).pop('album'),
            ),
            ListTile(
              leading: const Icon(Icons.qr_code_scanner_rounded),
              title: const Text('Escanear QR'),
              subtitle: const Text('Añade una playlist de otro XSOUND'),
              onTap: () => Navigator.of(ctx).pop('scan'),
            ),
            ListTile(
              leading: const Icon(Icons.cloud_download_outlined),
              title: const Text('Importar de Spotify'),
              subtitle: const Text(
                'Pega el enlace de una playlist o álbum público',
              ),
              onTap: () => Navigator.of(ctx).pop('import'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!context.mounted || choice == null) return;
    switch (choice) {
      case 'playlist':
        await _create(context, isAlbum: false);
      case 'album':
        await _create(context, isAlbum: true);
      case 'import':
        await _import(context);
      case 'scan':
        await _scan(context);
    }
  }

  Future<void> _scan(BuildContext context) async {
    final shared = await scanPlaylistQr(context);
    if (shared == null || !context.mounted) return;
    final saved = await importSharedCollection(context, shared);
    if (saved == null || !context.mounted) return;
    showToast(
      context,
      'Añadida "${saved.name}" · ${plural(saved.count, 'canción', 'canciones')}',
    );
    await CollectionScreen.open(context, saved.id);
  }

  Future<void> _create(BuildContext context, {required bool isAlbum}) async {
    final created = await promptNewCollection(context, isAlbum: isAlbum);
    if (created == null || !context.mounted) return;
    await CollectionScreen.open(context, created.id);
  }

  Future<void> _import(BuildContext context) async {
    final saved = await SpotifyImportSheet.show(context);
    if (saved == null || !context.mounted) return;
    showToast(
      context,
      'Importada "${saved.name}" · ${plural(saved.count, 'canción', 'canciones')}',
    );
    await CollectionScreen.open(context, saved.id);
  }
}

// ---------------------------------------------------------------- me gusta
class _LikedRow extends StatefulWidget {
  const _LikedRow({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  State<_LikedRow> createState() => _LikedRowState();
}

class _LikedRowState extends State<_LikedRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return _RowShell(
      hover: _hover,
      onTap: widget.onTap,
      onHover: (v) => setState(() => _hover = v),
      leading: Container(
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF5A2BFF), Color(0xFFB49BFF)],
          ),
        ),
        child: const Icon(
          Icons.favorite_rounded,
          color: Colors.white,
          size: 26,
        ),
      ),
      title: 'Me gusta',
      subtitle: 'Lista · ${plural(widget.count, 'canción', 'canciones')}',
      trailing: const Icon(
        Icons.chevron_right_rounded,
        size: 20,
        color: XC.textDim,
      ),
    );
  }
}

/// Acceso a las descargas dentro de la biblioteca, sin filtros arriba.
class _DownloadsRow extends StatelessWidget {
  const _DownloadsRow({
    required this.count,
    required this.size,
    required this.onTap,
  });

  final int count;
  final int size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _RowShell(
      hover: false,
      onTap: onTap,
      onHover: (_) {},
      leading: Container(
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1A1A1F), Color(0xFF3A3A42)],
          ),
        ),
        child: const Icon(
          Icons.offline_pin_rounded,
          color: Colors.white,
          size: 26,
        ),
      ),
      title: 'Descargas',
      subtitle:
          'Playlist · ${plural(count, 'canción', 'canciones')} · ${formatBytes(size)}',
      trailing: const Icon(
        Icons.chevron_right_rounded,
        size: 20,
        color: XC.textDim,
      ),
    );
  }
}

class _CollectionRow extends StatefulWidget {
  const _CollectionRow({required this.collection, required this.onTap});

  final MusicCollection collection;
  final VoidCallback onTap;

  @override
  State<_CollectionRow> createState() => _CollectionRowState();
}

class _CollectionRowState extends State<_CollectionRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final collection = widget.collection;
    final library = context.watch<LibraryStore>();
    final radius = BorderRadius.circular(collection.isAlbum ? 7 : 8);
    final fullyDownloaded =
        collection.tracks.isNotEmpty &&
        collection.tracks.every((t) => library.isDownloaded(t.id));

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
        size: 24,
        color: Colors.white.withValues(alpha: 0.9),
      ),
    );

    // Prioriza la carátula original guardada en el teléfono; sin internet
    // sigue viéndose la portada del álbum en vez de un hueco gris.
    final cover = collection.coverUrl.isEmpty && collection.tracks.isEmpty
        ? fallback()
        : AlbumArtwork(
            albumId: collection.id,
            url: collection.coverUrl,
            track: collection.tracks.isNotEmpty
                ? collection.tracks.first
                : null,
            size: 58,
            radius: 0,
          );

    return _RowShell(
      hover: _hover,
      onTap: widget.onTap,
      onHover: (v) => setState(() => _hover = v),
      leading: SizedBox(
        width: 58,
        height: 58,
        child: ClipRRect(borderRadius: radius, child: cover),
      ),
      title: collection.name,
      subtitle:
          '${collection.isAlbum ? 'Álbum' : 'Playlist'} · ${plural(collection.count, 'canción', 'canciones')}',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (fullyDownloaded)
            Padding(
              padding: EdgeInsets.only(right: 6),
              child: Icon(
                Icons.offline_pin_rounded,
                size: 16,
                color: XC.accent,
              ),
            ),
          const Icon(Icons.chevron_right_rounded, size: 20, color: XC.textDim),
        ],
      ),
    );
  }
}

class _RowShell extends StatelessWidget {
  const _RowShell({
    required this.hover,
    required this.onTap,
    required this.onHover,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final bool hover;
  final VoidCallback onTap;
  final ValueChanged<bool> onHover;
  final Widget leading;
  final String title;
  final String subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onHover(true),
      onExit: (_) => onHover(false),
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: hover
                ? Colors.white.withValues(alpha: 0.055)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: XC.textDim),
                    ),
                  ],
                ),
              ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------- me gusta/descargas
enum _SongListKind { liked, downloads }

class _SongListView extends StatelessWidget {
  const _SongListView({
    required this.kind,
    required this.tracks,
    required this.onBack,
    required this.wide,
  });

  final _SongListKind kind;
  final List<Track> tracks;
  final VoidCallback onBack;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerService>();
    final library = context.watch<LibraryStore>();
    final downloads = context.read<DownloadManager>();
    final isLiked = kind == _SongListKind.liked;
    final label = isLiked ? 'Me gusta' : 'Descargas';
    final topInset = MediaQuery.paddingOf(context).top;

    return Column(
      children: [
        // Barra fija transparente: volver y el nombre de la lista siempre
        // visibles, sobre el mismo blur del fondo, sin banda de color.
        Padding(
          padding: EdgeInsets.fromLTRB(
            wide ? 34 : 12,
            topInset + 8,
            wide ? 34 : 10,
            4,
          ),
          child: Row(
            children: [
              IconAction(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Volver',
                size: 22,
                color: Colors.white,
                onPressed: onBack,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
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
              if (tracks.isNotEmpty)
                IconAction(
                  icon: Icons.play_arrow_rounded,
                  tooltip: 'Reproducir',
                  size: 23,
                  color: Colors.white,
                  onPressed: () =>
                      player.playQueue(tracks, contextLabel: label),
                ),
            ],
          ),
        ),
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Container(
                  // Sin velos locales: el blur ambiental global es el único fondo.
                  padding: EdgeInsets.fromLTRB(
                    wide ? 34 : 18,
                    8,
                    wide ? 34 : 18,
                    18,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Container(
                            width: wide ? 130 : 96,
                            height: wide ? 130 : 96,
                            decoration: BoxDecoration(
                              // Icono de categoría sobre un velo oscuro uniforme.
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.12),
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black54,
                                  blurRadius: 24,
                                  offset: Offset(0, 8),
                                ),
                              ],
                            ),
                            child: Icon(
                              isLiked
                                  ? Icons.favorite_rounded
                                  : Icons.offline_pin_rounded,
                              size: wide ? 50 : 38,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 18),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isLiked ? 'PLAYLIST' : 'OFFLINE',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.6,
                                    color: XC.textSoft,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: wide ? 42 : 30,
                                    height: 1.05,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -1.3,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  isLiked
                                      ? '${plural(tracks.length, 'canción', 'canciones')} · se descargan solas'
                                      : '${plural(tracks.length, 'canción', 'canciones')} · ${formatBytes(library.downloadsSize)}',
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
                          if (tracks.isNotEmpty) ...[
                            CirclePlayButton(
                              size: 50,
                              onPressed: () =>
                                  player.playQueue(tracks, contextLabel: label),
                            ),
                            const SizedBox(width: 10),
                            IconAction(
                              icon: Icons.shuffle_rounded,
                              tooltip: 'Aleatorio',
                              size: 24,
                              padding: 10,
                              onPressed: () {
                                player.playQueue(tracks, contextLabel: label);
                                if (!player.shuffle) player.toggleShuffle();
                              },
                            ),
                          ],
                          const Spacer(),
                          if (isLiked &&
                              tracks.any((t) => !library.isDownloaded(t.id)))
                            TextButton.icon(
                              onPressed: () {
                                for (final t in tracks) {
                                  if (!library.isDownloaded(t.id))
                                    downloads.enqueue(t);
                                }
                              },
                              icon: const Icon(
                                Icons.download_rounded,
                                size: 17,
                              ),
                              label: const Text('Descargar todo'),
                              style: TextButton.styleFrom(
                                foregroundColor: XC.accent,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (tracks.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 60),
                    child: EmptyState(
                      icon: isLiked
                          ? Icons.favorite_border_rounded
                          : Icons.download_for_offline_outlined,
                      title: isLiked
                          ? 'Aún no tienes favoritas'
                          : 'Nada descargado todavía',
                      subtitle: isLiked
                          ? 'Toca el corazón en cualquier canción. Se guarda aquí y se descarga sola.'
                          : 'Dale Me gusta a una canción y se guardará automáticamente.',
                    ),
                  ),
                )
              else
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    childCount: tracks.length,
                    (context, i) => Padding(
                      padding: EdgeInsets.symmetric(horizontal: wide ? 26 : 12),
                      child: TrackTile(
                        track: tracks[i],
                        queueContext: tracks,
                        contextLabel: label,
                        showIndex: true,
                        index: i,
                        onMore: () => showTrackMenu(
                          context,
                          tracks[i],
                          queue: tracks,
                          contextLabel: label,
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

/// El rayo de «Sin conexión» toma el color de la carátula que suena, para que
/// cambie con el fondo en vez de quedarse siempre verde.
class _OfflineChip extends StatefulWidget {
  const _OfflineChip({required this.track});

  final Track? track;

  @override
  State<_OfflineChip> createState() => _OfflineChipState();
}

class _OfflineChipState extends State<_OfflineChip> {
  Color _tint = CoverColor.soft(Artwork.colorFor('xsound-offline'));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _OfflineChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track?.id != widget.track?.id) _resolve();
  }

  Future<void> _resolve() async {
    final track = widget.track;
    if (track == null) {
      if (!mounted) return;
      setState(
        () => _tint = CoverColor.soft(Artwork.colorFor('xsound-offline')),
      );
      return;
    }
    final cached = CoverColor.cached(track.id);
    if (cached != null) {
      if (!mounted) return;
      setState(() => _tint = CoverColor.soft(cached));
      return;
    }
    final resolved = await CoverColor.resolve(track.id, url: track.thumbnail);
    if (!mounted) return;
    setState(() {
      _tint = CoverColor.soft(resolved ?? Artwork.colorFor(track.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: _tint.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _tint.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.offline_bolt_rounded, size: 11, color: _tint),
          const SizedBox(width: 4),
          Text(
            'Sin conexión',
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              color: _tint,
            ),
          ),
        ],
      ),
    );
  }
}
