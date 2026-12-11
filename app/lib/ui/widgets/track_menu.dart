import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/collection.dart';
import '../../models/track.dart';
import '../../services/download_manager.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import 'common.dart';

/// Menú de opciones de una canción (se abre desde cualquier lista).
Future<void> showTrackMenu(
  BuildContext context,
  Track track, {
  List<Track>? queue,
  String? contextLabel,
  String? collectionId,
}) async {
  final library = context.read<LibraryStore>();
  final downloads = context.read<DownloadManager>();
  final player = context.read<PlayerService>();

  final action = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: XC.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (sheetContext) {
      void close() => Navigator.of(sheetContext).maybePop();
      final download = library.downloadOf(track.id);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Handle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: Row(
                  children: [
                    Artwork(track: track, size: 48, radius: 6),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.cleanArtist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: XC.textDim,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (collectionId != null)
                _Item(
                  icon: Icons.playlist_remove_rounded,
                  label: 'Quitar de esta lista',
                  onTap: () {
                    library.removeFromCollection(collectionId, track.id);
                    close();
                    showToast(context, 'Quitada de la lista');
                  },
                ),
              _Item(
                icon: library.isLiked(track.id)
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                label: library.isLiked(track.id)
                    ? 'Quitar de Me gusta'
                    : 'Agregar a Me gusta',
                color: library.isLiked(track.id) ? XC.accent : null,
                onTap: () {
                  final liked = library.toggleLike(track);
                  if (liked && library.autoDownloadOnLike) {
                    downloads.enqueue(track);
                  }
                  close();
                },
              ),
              _Item(
                icon: switch (download.status) {
                  DownloadStatus.done => Icons.offline_pin_rounded,
                  DownloadStatus.downloading => Icons.downloading_rounded,
                  DownloadStatus.queued => Icons.schedule_rounded,
                  _ => Icons.download_rounded,
                },
                label: switch (download.status) {
                  DownloadStatus.done => 'Eliminar de descargas',
                  DownloadStatus.downloading =>
                    'Descargando… ${(download.progress * 100).round()}%',
                  DownloadStatus.queued => 'En cola de descarga',
                  _ => 'Descargar para escuchar sin internet',
                },
                onTap: () {
                  if (download.isDone) {
                    downloads.remove(track);
                    close();
                    showToast(context, 'Descarga eliminada');
                    return;
                  }
                  if (download.isBusy) {
                    close();
                    showToast(context, 'Ya se está descargando');
                    return;
                  }
                  downloads.enqueue(track, force: true);
                  close();
                },
              ),
              _Item(
                icon: Icons.playlist_add_rounded,
                label: 'Añadir a playlist',
                onTap: () => Navigator.of(sheetContext).pop('add_playlist'),
              ),
              _Item(
                icon: Icons.album_rounded,
                label: 'Guardar en álbum',
                onTap: () => Navigator.of(sheetContext).pop('add_album'),
              ),
              if (queue != null && queue.length > 1)
                _Item(
                  icon: Icons.playlist_play_rounded,
                  label: 'Reproducir desde aquí',
                  onTap: () {
                    close();
                    player.playQueue(
                      queue,
                      startIndex: queue.indexWhere((t) => t.id == track.id),
                      contextLabel: contextLabel,
                    );
                  },
                ),
              if (library.hasResume(track.id))
                _Item(
                  icon: Icons.replay_rounded,
                  label: 'Empezar esta canción de cero',
                  onTap: () {
                    library.clearResumePoint(track.id, notify: true);
                    if (player.current?.id == track.id) {
                      unawaited(player.seek(Duration.zero));
                    }
                    close();
                    showToast(
                      context,
                      'La canción empezará desde el principio',
                    );
                  },
                ),
            ],
          ),
        ),
      );
    },
  );

  if (!context.mounted || action == null) return;
  if (action == 'add_playlist') {
    await _addTo(context, track, isAlbum: false);
  } else if (action == 'add_album') {
    await _addTo(context, track, isAlbum: true);
  }
}

/// Pregunta el nombre de una playlist/álbum nuevo y lo crea.
Future<MusicCollection?> promptNewCollection(
  BuildContext context, {
  required bool isAlbum,
  List<Track>? seed,
  String? artist,
}) async {
  final library = context.read<LibraryStore>();
  final controller = TextEditingController();
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(isAlbum ? 'Nuevo álbum' : 'Nueva playlist'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isAlbum
                ? 'Agrupa canciones como un álbum y descárgalo entero.'
                : 'Crea una lista con tus canciones favoritas.',
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: XC.textDim,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: isAlbum ? 'Nombre del álbum' : 'Nombre de la playlist',
            ),
            onSubmitted: (v) => Navigator.of(ctx).pop(v),
          ),
        ],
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
          child: const Text('Crear'),
        ),
      ],
    ),
  );
  if (name == null || name.trim().isEmpty) return null;
  final created = library.createCollection(
    name: name,
    isAlbum: isAlbum,
    artist: artist ?? '',
    tracks: seed,
  );
  return created;
}

Future<void> _addTo(
  BuildContext context,
  Track track, {
  required bool isAlbum,
}) async {
  final library = context.read<LibraryStore>();
  final lists = isAlbum ? library.albums : library.playlists;

  final chosen = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(isAlbum ? 'Guardar en álbum' : 'Añadir a playlist'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.of(ctx).pop('__new__'),
          child: Row(
            children: [
              Icon(Icons.add_rounded, size: 20, color: XC.accent),
              const SizedBox(width: 10),
              Text(isAlbum ? 'Nuevo álbum…' : 'Nueva playlist…'),
            ],
          ),
        ),
        const Divider(height: 8),
        for (final list in lists)
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(list.id),
            child: Row(
              children: [
                const Icon(
                  Icons.queue_music_rounded,
                  size: 19,
                  color: XC.textDim,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    list.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5),
                  ),
                ),
                Text(
                  '${list.count}',
                  style: const TextStyle(fontSize: 12, color: XC.textDim),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  if (chosen == null || !context.mounted) return;

  if (chosen == '__new__') {
    final created = await promptNewCollection(
      context,
      isAlbum: isAlbum,
      seed: [track],
    );
    if (created != null && context.mounted) {
      showToast(context, 'Guardada en "${created.name}"');
    }
    return;
  }

  final added = library.addToCollection(chosen, track);
  if (context.mounted) {
    showToast(
      context,
      added
          ? 'Guardada en "${library.collectionById(chosen)?.name ?? ''}"'
          : 'Ya estaba en esa lista',
    );
  }
}

class _Handle extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 4,
      margin: const EdgeInsets.only(top: 8, bottom: 4),
      decoration: BoxDecoration(
        color: Colors.white24,
        borderRadius: BorderRadius.circular(999),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 21, color: color ?? XC.textSoft),
      title: Text(
        label,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: color ?? XC.text,
        ),
      ),
      onTap: onTap,
    );
  }
}
