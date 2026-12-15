import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/track.dart';
import 'youtube_service.dart';
import 'library_store.dart';

/// Cola de descargas. Cuando das "me gusta" una canción se encola sola y
/// queda disponible sin conexión.
class DownloadManager extends ChangeNotifier {
  DownloadManager({required this.youtube, required this.library});

  final YouTubeService youtube;
  final LibraryStore library;

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(minutes: 10),
    ),
  );

  final Map<String, CancelToken> _tokens = {};
  final List<Track> _queue = [];
  int _active = 0;
  static const int _maxConcurrent = 2;

  void Function(String message, {bool error})? onStatus;

  int get pending => _queue.length + _active;

  Future<void> enqueue(Track track, {bool force = false}) async {
    if (!force) {
      if (library.isDownloaded(track.id)) return;
      final current = library.downloadOf(track.id);
      if (current.isBusy) return;
    }
    library.setDownload(
      track,
      const DownloadInfo(status: DownloadStatus.queued),
    );
    _queue.add(track);
    notifyListeners();
    _pump();
  }

  /// Descarga una lista completa (álbum, playlist, radio). Devuelve cuántas
  /// se encolaron de verdad.
  int enqueueAll(Iterable<Track> tracks) {
    var added = 0;
    for (final track in tracks) {
      if (library.isDownloaded(track.id)) continue;
      if (library.downloadOf(track.id).isBusy) continue;
      enqueue(track);
      added++;
    }
    return added;
  }

  void _pump() {
    while (_active < _maxConcurrent && _queue.isNotEmpty) {
      final track = _queue.removeAt(0);
      _active++;
      unawaited(
        _download(track).whenComplete(() {
          _active--;
          notifyListeners();
          _pump();
        }),
      );
    }
  }

  Future<void> _download(Track track) async {
    final token = CancelToken();
    _tokens[track.id] = token;
    final tmpPath = '${library.mediaPath(track.id)}.part';

    try {
      library.setDownload(
        track,
        const DownloadInfo(status: DownloadStatus.downloading, progress: 0),
      );
      notifyListeners();

      // Portada para poder ver la biblioteca sin internet. Se escribe en un
      // archivo temporal y se renombra: así nadie lee una imagen a medias.
      await _saveArtwork(track);

      final audio = await youtube.audioUri(track.id);
      // YouTube limita muchisimo las descargas sin cabecera Range (unos
      // 40 KB/s). Pidiendo "bytes=0-" responde 206 y va a velocidad normal.
      await _dio.download(
        audio.toString(),
        tmpPath,
        cancelToken: token,
        deleteOnError: true,
        options: Options(
          headers: {
            'Range': 'bytes=0-',
            'Accept-Encoding': 'identity',
            HttpHeaders.userAgentHeader:
                'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) '
                'AppleWebKit/605.1.15 (KHTML, like Gecko) '
                'Version/26.0 Safari/605.1.15',
          },
        ),
        onReceiveProgress: (received, total) {
          final progress = total > 0 ? received / total : 0.0;
          library.setDownload(
            track,
            DownloadInfo(
              status: DownloadStatus.downloading,
              progress: progress.clamp(0.0, 1.0),
            ),
          );
        },
      );

      final tmp = File(tmpPath);
      if (!await tmp.exists() || await tmp.length() < 10 * 1024) {
        throw Exception('El archivo descargado esta vacio');
      }
      final finalPath = library.mediaPath(track.id);
      final target = File(finalPath);
      if (await target.exists()) await target.delete();
      await tmp.rename(finalPath);
      final size = await target.length();

      library.registerDownloaded(track, finalPath, size);
      // Sin aviso por cada canción: la biblioteca ya muestra el icono de
      // descargado. Solo se avisa si algo falla.
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        // Descarga cancelada (por ejemplo al quitar el "me gusta"):
        // no dejamos archivos a medias ocupando espacio.
        final file = File(tmpPath);
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {}
        }
        return;
      }
      final file = File(tmpPath);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      library.setDownload(
        track,
        DownloadInfo(status: DownloadStatus.error, error: _friendly(e)),
      );
      onStatus?.call('No se pudo descargar "${track.title}"', error: true);
    } catch (e) {
      final file = File(tmpPath);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      final msg = e is YouTubeException ? e.message : e.toString();
      library.setDownload(
        track,
        DownloadInfo(status: DownloadStatus.error, error: msg),
      );
      onStatus?.call('No se pudo descargar "${track.title}": $msg', error: true);
    } finally {
      _tokens.remove(track.id);
      notifyListeners();
    }
  }

  void cancel(Track track) {
    _queue.removeWhere((t) => t.id == track.id);
    _tokens[track.id]?.cancel();
    _tokens.remove(track.id);
    library.setDownload(track, const DownloadInfo());
    notifyListeners();
  }

  // -------------------------------------------------------------- carátulas
  bool _backfilling = false;

  /// Rellena las carátulas que falten (canciones viejas, descargas de antes o
  /// me gusta recién recuperados). Se llama al arrancar y al recuperar la
  /// conexión, para que ninguna canción se quede sin portada.
  Future<void> backfillCovers({int limit = 30}) async {
    if (_backfilling) return;
    _backfilling = true;
    var changed = false;
    var work = 0;
    try {
      final tracks = <Track>[
        ...library.liked,
        ...library.recents,
        ...library.downloadedTracks,
      ];
      final seen = <String>{};
      for (final track in tracks) {
        if (!seen.add(track.id) || track.id.isEmpty) continue;
        final needCover = library.coverFileOf(track.id) == null;
        final needAnimated =
            track.animatedThumbnail.isNotEmpty &&
            library.animatedCoverFileOf(track.id) == null;
        if (!needCover && !needAnimated) continue;
        if (work >= limit) break;
        work++;
        if (await _saveArtwork(track, staticOnly: !needCover)) {
          changed = true;
        }
      }

      // La carátula del álbum se guarda aparte: es la que se ve en la cabecera
      // del álbum y debe seguir ahí cuando no hay internet.
      for (final collection in library.collections) {
        if (collection.coverUrl.isEmpty) continue;
        if (library.albumCoverFileOf(collection.id) != null) continue;
        if (work >= limit) break;
        work++;
        if (await cacheAlbumCover(collection.id, collection.coverUrl)) {
          changed = true;
        }
      }
    } finally {
      _backfilling = false;
      if (changed) library.notifyCoversChanged();
    }
  }

  /// Guarda la portada original de un álbum/playlist. Se usa al abrir el
  /// álbum y al rellenar portadas al arrancar. No vuelve a descargarla si ya
  /// existe en el teléfono.
  final Set<String> _albumCoversInFlight = {};

  Future<bool> cacheAlbumCover(String id, String url) async {
    if (id.isEmpty || url.isEmpty) return false;
    if (library.albumCoverFileOf(id) != null) return true;
    if (!_albumCoversInFlight.add(id)) return false;
    final target = library.albumCoverPath(id);
    final tmp = '$target.part';
    try {
      await youtube.downloadCover(id, url, tmp);
      final file = File(tmp);
      if (!await file.exists() || await file.length() < 512) {
        if (await file.exists()) await file.delete();
        return false;
      }
      final out = File(target);
      if (await out.exists()) await out.delete();
      await file.rename(target);
      library.notifyAlbumCoverChanged(id);
      return true;
    } catch (_) {
      final file = File(tmp);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      return false;
    } finally {
      _albumCoversInFlight.remove(id);
    }
  }

  /// Guarda la portada estática y, si YouTube la ofrece, el preview animado.
  Future<bool> _saveArtwork(Track track, {bool staticOnly = false}) async {
    var saved = false;

    if (library.coverFileOf(track.id) == null) {
      final urls = <String>{
        if (track.thumbnail.isNotEmpty) track.thumbnail,
        YouTubeService.fallbackThumbUrl(track.id),
      };
      final target = library.coverPath(track.id);
      for (final url in urls) {
        final tmp = '$target.part';
        try {
          await youtube.downloadCover(track.id, url, tmp);
          final file = File(tmp);
          if (!await file.exists() || await file.length() < 512) {
            if (await file.exists()) await file.delete();
            continue;
          }
          final out = File(target);
          if (await out.exists()) await out.delete();
          await file.rename(target);
          saved = true;
          break;
        } catch (_) {
          final file = File(tmp);
          if (await file.exists()) {
            try {
              await file.delete();
            } catch (_) {}
          }
        }
      }
    }

    if (!staticOnly &&
        track.animatedThumbnail.isNotEmpty &&
        library.animatedCoverFileOf(track.id) == null) {
      final target = library.animatedCoverPath(track.id);
      final tmp = '$target.part';
      try {
        await youtube.downloadCover(track.id, track.animatedThumbnail, tmp);
        final file = File(tmp);
        if (await file.exists() && await file.length() > 1024) {
          final out = File(target);
          if (await out.exists()) await out.delete();
          await file.rename(target);
          saved = true;
        } else if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {
        final file = File(tmp);
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {}
        }
      }
    }

    if (saved) library.notifyCoversChanged();
    return saved;
  }

  Future<void> remove(Track track) async {
    _tokens[track.id]?.cancel();
    _tokens.remove(track.id);
    await library.removeDownload(track);
    notifyListeners();
  }

  String _friendly(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
        return 'La descarga tardó demasiado';
      case DioExceptionType.connectionError:
        return 'Sin conexión a internet';
      default:
        return 'Error ${e.response?.statusCode ?? e.type.name}';
    }
  }
}
