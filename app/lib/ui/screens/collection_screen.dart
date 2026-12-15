import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/collection.dart';
import '../../services/download_manager.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import '../widgets/ambient.dart';
import '../widgets/common.dart';
import '../widgets/mini_player.dart';
import '../widgets/playlist_share_sheet.dart';
import '../widgets/reorder_sheet.dart';
import '../widgets/track_menu.dart';
import '../widgets/track_tile.dart';
import '../transitions.dart';
import 'album_page.dart';

/// Detalle de una playlist o álbum guardado.
class CollectionScreen extends StatelessWidget {
  const CollectionScreen({super.key, required this.collectionId});

  final String collectionId;

  static Future<void> open(BuildContext context, String id) {
    // Los álbumes guardados tienen su propia pantalla (portada grande, nombre
    // y canciones debajo). Solo las listas siguen usando esta.
    final collection = context.read<LibraryStore>().collectionById(id);
    if (collection != null && collection.isAlbum) {
      return AlbumPage.openCollection(context, collection);
    }
    return Navigator.of(context)
        .push(XPage.route(page: CollectionScreen(collectionId: id)));
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    final player = context.read<PlayerService>();
    final downloads = context.read<DownloadManager>();
    final collection = library.collectionById(collectionId);
    final wide = MediaQuery.sizeOf(context).width > 780;

    if (collection == null) {
      return Scaffold(
        backgroundColor: XC.bg,
        appBar: AppBar(backgroundColor: Colors.transparent),
        body: const EmptyState(
          icon: Icons.playlist_remove_rounded,
          title: 'Esta lista ya no existe',
        ),
      );
    }

    final tracks = collection.tracks;
    final downloaded = tracks.where((t) => library.isDownloaded(t.id)).length;
    final allDownloaded = tracks.isNotEmpty && downloaded == tracks.length;

    return Scaffold(
      backgroundColor: XC.bg,
      bottomNavigationBar: const SafeArea(top: false, child: MiniPlayer()),
      body: Stack(
        children: [
          Positioned.fill(
            child: AmbientBackground(
              track: tracks.isNotEmpty ? tracks.first : null,
              imageUrl: collection.coverUrl,
              imageKey: collection.coverUrl.isNotEmpty
                  ? collection.id
                  : '${collection.id}-${tracks.isNotEmpty ? tracks.first.id : ''}',
              intensity: 0.9,
            ),
          ),
          Positioned.fill(
            child: CustomScrollView(
              slivers: [
                SliverAppBar(
                  pinned: true,
                  floating: false,
                  backgroundColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  leading: IconButton(
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  actions: [
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_horiz_rounded),
                      color: XC.surfaceHi,
                      onSelected: (value) async {
                        switch (value) {
                          case 'share':
                            await showPlaylistShareSheet(context, collection);
                          case 'cover_gallery':
                            final picked = await FilePicker.pickFiles(type: FileType.image);
                            if (picked.isEmpty) return;
                            final path = picked.first.path;
                            if (path == null) return;
                            final src = File(path);
                            final dest = File(library.albumCoverPath(collection.id));
                            await dest.parent.create(recursive: true);
                            await src.copy(dest.path);
                            library.notifyAlbumCoverChanged(collection.id);
                            if (context.mounted) showToast(context, 'Portada actualizada');
                          case 'cover_remove':
                            final file = library.albumCoverFileOf(collection.id);
                            if (file != null) {
                              try { await file.delete(); } catch (_) {}
                            }
                            library.notifyAlbumCoverChanged(collection.id);
                            if (context.mounted) showToast(context, 'Portada quitada');
                          case 'rename':
                            final controller = TextEditingController(
                              text: collection.name,
                            );
                            final name = await showDialog<String>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text(
                                  collection.isAlbum
                                      ? 'Renombrar álbum'
                                      : 'Renombrar playlist',
                                ),
                                content: TextField(
                                  controller: controller,
                                  autofocus: true,
                                  decoration: const InputDecoration(
                                    hintText: 'Nombre',
                                  ),
                                  onSubmitted: (v) => Navigator.of(ctx).pop(v),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.of(ctx).pop(),
                                    child: const Text('Cancelar'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(controller.text),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: XC.accent,
                                      foregroundColor: Colors.black,
                                    ),
                                    child: const Text('Guardar'),
                                  ),
                                ],
                              ),
                            );
                            if (name != null)
                              library.renameCollection(collection.id, name);
                          case 'clear_downloads':
                            for (final t in tracks) {
                              if (library.isDownloaded(t.id)) {
                                await downloads.remove(t);
                              }
                            }
                            if (context.mounted)
                              showToast(
                                context,
                                'Descargas de la lista eliminadas',
                              );
                          case 'delete':
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text(
                                  collection.isAlbum
                                      ? '¿Eliminar álbum?'
                                      : '¿Eliminar playlist?',
                                ),
                                content: const Text(
                                  'Se quita de tu biblioteca. Las canciones descargadas se quedan en Descargas.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(false),
                                    child: const Text('Cancelar'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(true),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: XC.danger,
                                    ),
                                    child: const Text('Eliminar'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true && context.mounted) {
                              library.deleteCollection(collection.id);
                              Navigator.of(context).maybePop();
                            }
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'share',
                          child: Row(
                            children: [
                              Icon(Icons.share_rounded, size: 18),
                              SizedBox(width: 10),
                              Text('Compartir con QR'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'cover_gallery',
                          child: Row(
                            children: [
                              Icon(Icons.image_rounded, size: 18),
                              SizedBox(width: 10),
                              Text('Cambiar portada'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'cover_remove',
                          child: Row(
                            children: [
                              Icon(Icons.hide_image_outlined, size: 18),
                              SizedBox(width: 10),
                              Text('Quitar portada'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'rename',
                          child: Text('Renombrar'),
                        ),
                        if (downloaded > 0)
                          const PopupMenuItem(
                            value: 'clear_downloads',
                            child: Text('Eliminar descargas'),
                          ),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Eliminar de la biblioteca'),
                        ),
                      ],
                    ),
                    const SizedBox(width: 6),
                  ],
                ),
                SliverToBoxAdapter(
                  child: _Header(
                    collection: collection,
                    wide: wide,
                    onPlay: () =>
                        player.playQueue(tracks, contextLabel: collection.name),
                    onShuffle: () {
                      player.playQueue(tracks, contextLabel: collection.name);
                      if (!player.shuffle) player.toggleShuffle();
                    },
                    downloadLabel: allDownloaded
                        ? 'Descargado'
                        : downloaded > 0
                        ? 'Descargar todo · $downloaded/${tracks.length}'
                        : 'Descargar todo',
                    downloaded: allDownloaded,
                    busy: tracks.any((t) => library.downloadOf(t.id).isBusy),
                    onDownload: () {
                      if (tracks.isEmpty) return;
                      final added = downloads.enqueueAll(tracks);
                      if (allDownloaded) {
                        showToast(
                          context,
                          'Ya está todo descargado en este dispositivo',
                        );
                      } else if (added == 0) {
                        showToast(
                          context,
                          'Ya se están descargando esas canciones',
                        );
                      }
                    },
                  ),
                ),
                if (tracks.isEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(top: 40),
                      child: EmptyState(
                        icon: Icons.playlist_add_rounded,
                        title: 'Aquí todavía no hay canciones',
                        subtitle:
                            'Busca música y usa "Añadir a playlist" o "Guardar en álbum" '
                            'desde el menú de cada canción.',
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
                            horizontal: wide ? 26 : 14,
                          ),
                          child: TrackTile(
                            track: track,
                            animatedCovers: true,
                            showIndex: true,
                            index: i,
                            queueContext: tracks,
                            contextLabel: collection.name,
                            onMore: () => showTrackMenu(
                              context,
                              track,
                              queue: tracks,
                              contextLabel: collection.name,
                              collectionId: collection.id,
                            ),
                            onLongPress: () => showReorderSheet(
                              context,
                              collectionId: collection.id,
                              trackId: track.id,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 30)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.collection,
    required this.wide,
    required this.onPlay,
    required this.onShuffle,
    required this.onDownload,
    required this.downloadLabel,
    required this.downloaded,
    required this.busy,
  });

  final MusicCollection collection;
  final bool wide;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final VoidCallback onDownload;
  final String downloadLabel;
  final bool downloaded;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Container(
      // Sin degradado local: el blur ambiental global ya uniformiza el fondo.
      padding: EdgeInsets.fromLTRB(wide ? 32 : 20, 6, wide ? 32 : 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _Cover(collection: collection, size: wide ? 148 : 108),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      collection.isAlbum ? 'ÁLBUM' : 'PLAYLIST',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.6,
                        color: XC.textSoft,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      collection.name,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: wide ? 40 : 26,
                        height: 1.05,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      collection.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: XC.textDim,
                      ),
                    ),
                    if (collection.source == 'spotify') ...[
                      const SizedBox(height: 8),
                      const PillBadge(
                        text: 'IMPORTADA DE SPOTIFY',
                        icon: Icons.link_rounded,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              CirclePlayButton(
                size: 52,
                onPressed: collection.tracks.isEmpty ? null : onPlay,
              ),
              IconAction(
                icon: Icons.shuffle_rounded,
                tooltip: 'Aleatorio',
                size: 24,
                padding: 10,
                onPressed: collection.tracks.isEmpty ? null : onShuffle,
              ),
              FilledButton.icon(
                onPressed: collection.tracks.isEmpty ? null : onDownload,
                icon: busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : Icon(
                        downloaded
                            ? Icons.offline_pin_rounded
                            : Icons.download_rounded,
                        size: 17,
                      ),
                label: Text(downloadLabel),
                style: FilledButton.styleFrom(
                  backgroundColor: downloaded ? XC.surfaceHi : Colors.white,
                  foregroundColor: downloaded ? XC.accent : Colors.black,
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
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

class _Cover extends StatelessWidget {
  const _Cover({required this.collection, required this.size});

  final MusicCollection collection;
  final double size;

  @override
  Widget build(BuildContext context) {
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
        size: size * 0.42,
        color: Colors.white.withValues(alpha: 0.9),
      ),
    );

    // La carátula original guardada en el teléfono manda: así la playlist o
    // el álbum se ve igual sin conexión. Si no existe, se usa la URL y, como
    // último recurso, la portada de la primera canción.
    final content = collection.coverUrl.isEmpty && collection.tracks.isEmpty
        ? fallback()
        : AlbumArtwork(
            albumId: collection.id,
            url: collection.coverUrl,
            track: collection.tracks.isNotEmpty
                ? collection.tracks.first
                : null,
            size: size,
            radius: 0,
          );

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 26,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(borderRadius: radius, child: content),
    );
  }
}
