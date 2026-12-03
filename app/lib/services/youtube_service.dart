import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../core/artists.dart';
import '../models/album.dart';
import '../models/track.dart';
import 'track_ranking.dart';
import 'vision_client.dart';

class YouTubeException implements Exception {
  final String message;
  YouTubeException(this.message);
  @override
  String toString() => message;
}

/// Acceso directo a YouTube desde el telefono: busca canciones, resuelve el
/// audio (m4a) y descarga portadas. No necesita ningun servidor en el PC.
class YouTubeService {
  final YoutubeExplode _yt = YoutubeExplode();
  final VisionClient _vision = VisionClient();
  final Connectivity _connectivity = Connectivity();

  /// Lo pone el arranque de la app con la preferencia de LibraryStore.
  bool Function()? dataSaverEnabled;
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 45),
    ),
  );

  final Map<String, List<Track>> _searchCache = {};
  final Map<String, int> _searchTime = {};
  final Map<String, Uri> _streamCache = {};
  final Map<String, int> _streamTime = {};

  static const _searchTtl = Duration(minutes: 10);
  static const _streamTtl = Duration(minutes: 40);

  bool _online = true;
  int _latencyMs = 0;
  bool _closed = false;

  bool get online => _online;
  int get latencyMs => _latencyMs;

  /// Las URLs de YouTube caducan. Si AVFoundation las rechaza, descartamos la
  /// guardada y resolvemos una nueva antes de mostrar un error al usuario.
  void invalidateStream(String videoId) {
    for (final key in [_streamKey(videoId, false), _streamKey(videoId, true)]) {
      _streamCache.remove(key);
      _streamTime.remove(key);
    }
  }

  /// Comprueba que haya internet (y que YouTube responda).
  ///
  /// Reintenta un par de veces: al abrir la app la red del telefono puede
  /// tardar un instante en estar lista y no queremos avisar de "sin conexion"
  /// por un fallo puntual.
  Future<bool> ping() async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final sw = Stopwatch()..start();
      try {
        final res = await _dio.head<void>(
          'https://www.youtube.com/',
          options: Options(
            receiveTimeout: const Duration(seconds: 6),
            validateStatus: (code) => code != null && code < 500,
          ),
        );
        _latencyMs = sw.elapsedMilliseconds;
        _online = (res.statusCode ?? 0) < 500;
        if (_online) return true;
      } catch (_) {
        _latencyMs = sw.elapsedMilliseconds;
      }
      if (attempt < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
    }
    _online = false;
    return false;
  }

  /// Comprobacion rapida de red (DNS). Sirve para no dejar al reproductor
  /// esperando 30 segundos cuando el telefono esta sin internet.
  Future<bool> quickReachable() async {
    try {
      final result = await InternetAddress.lookup('www.youtube.com')
          .timeout(const Duration(milliseconds: 2500));
      return result.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<List<Track>> search(
    String query, {
    int limit = 20,
    bool fresh = false,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final key = '${q.toLowerCase()}|$limit';
    final cachedAt = _searchTime[key];
    final cached = _searchCache[key];
    if (!fresh &&
        cached != null &&
        cachedAt != null &&
        DateTime.now().millisecondsSinceEpoch - cachedAt <
            _searchTtl.inMilliseconds) {
      return cached;
    }

    final sw = Stopwatch()..start();
    final raw = <Track>[];
    final seenIds = <String>{};
    void addAll(Iterable<Track> tracks) {
      for (final t in tracks) {
        if (t.id.isEmpty || !seenIds.add(t.id)) continue;
        raw.add(t);
      }
    }

    Object? error;
    try {
      final items = await _vision.search(q, limit: limit);
      addAll(items.map(_fromSearch));
    } catch (e) {
      error = e;
    }

    // Si la búsqueda principal devolvió poco o nada, probamos respaldo
    // y una variante simple para no perder canciones por redacción.
    if (raw.length < 5) {
      try {
        final results = await _yt.search.search(q);
        addAll(results.take(limit).where((v) => !v.isLive).map(_toTrack));
      } catch (e) {
        error ??= e;
      }
    }

    if (raw.isNotEmpty && !_hasStrongMatch(q, raw)) {
      try {
        final alt = await _vision.search('$q audio', limit: 12);
        addAll(alt.map(_fromSearch));
      } catch (_) {}
    }

    var merged = await _withOriginalChannel(q, raw, limit);
    var tracks = _rankResults(q, merged);

    // Último intento: consulta clásica si seguimos sin nada útil.
    if (tracks.isEmpty) {
      try {
        final results = await _yt.search.search(q);
        final fallback = results
            .take(limit)
            .where((v) => !v.isLive)
            .map(_toTrack)
            .toList();
        merged = await _withOriginalChannel(
          q,
          fallback,
          limit,
          classicFallback: true,
        );
        tracks = _rankResults(q, merged);
      } catch (e) {
        error ??= e;
      }
    }

    if (tracks.isEmpty) {
      _online = false;
      throw YouTubeException(
        _friendly(
          error,
          fallback: 'No encontramos canciones para esa búsqueda.',
        ),
      );
    }

    _latencyMs = sw.elapsedMilliseconds;
    _online = true;
    _searchCache[key] = tracks;
    _searchTime[key] = DateTime.now().millisecondsSinceEpoch;
    return tracks;
  }

  bool _hasStrongMatch(String query, List<Track> tracks) {
    final q = TrackRanking.normalize(query);
    if (q.isEmpty) return false;
    final tokens = q.split(' ').where((t) => t.length > 1).toList();
    for (final t in tracks.take(8)) {
      final title = TrackRanking.normalize(t.title);
      final artist = TrackRanking.normalize(t.cleanArtist);
      final haystack = '$title $artist';
      if (haystack.contains(q)) return true;
      if (tokens.isNotEmpty && tokens.every((tok) => haystack.contains(tok))) {
        return true;
      }
    }
    return false;
  }

  /// Si la primera tanda no trae nada del canal original, repite la búsqueda
  /// pidiendo explícitamente "topic". Solo entonces se muestran subidas de
  /// otros canales: primero el artista, después cualquiera.
  Future<List<Track>> _withOriginalChannel(
    String query,
    List<Track> found,
    int limit, {
    bool classicFallback = false,
  }) async {
    if (found.any(TrackRanking.isOfficialTrack)) return found;
    final lower = query.toLowerCase();
    if (lower.contains('topic') || lower.contains('vevo')) return found;
    try {
      final extra = classicFallback
          ? await _yt.search
                .search('$query topic')
                .then(
                  (results) => results
                      .take(limit)
                      .where((v) => !v.isLive)
                      .map(_toTrack)
                      .toList(),
                )
          : (await _vision.search(
              '$query topic',
              limit: limit,
            )).map(_fromSearch).toList();
      final seen = <String>{};
      return [...found, ...extra].where((t) => seen.add(t.id)).toList();
    } catch (_) {
      return found;
    }
  }

  /// Ordena con [TrackRanking]: prioriza coincidencias y canales oficiales,
  /// pero no oculta resultados válidos. Filtrar en duro hacía que canciones
  /// reales desaparecieran de la búsqueda.
  List<Track> _rankResults(String query, List<Track> tracks) {
    return TrackRanking.rankSearch(query, tracks);
  }

  final Map<String, ({int at, List<MusicAlbum> albums})> _albumSearchCache = {};
  final Map<String, MusicAlbum> _albumCache = {};

  /// Álbumes de YouTube Music (portada, artista y año).
  Future<List<MusicAlbum>> searchAlbums(
    String query, {
    int limit = 20,
    bool fresh = false,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final key = '${q.toLowerCase()}|$limit';
    final cached = _albumSearchCache[key];
    if (!fresh &&
        cached != null &&
        DateTime.now().millisecondsSinceEpoch - cached.at <
            _searchTtl.inMilliseconds) {
      return cached.albums;
    }
    try {
      final albums = await _vision.searchAlbums(q, limit: limit);
      _albumSearchCache[key] = (
        at: DateTime.now().millisecondsSinceEpoch,
        albums: albums,
      );
      _online = true;
      return albums;
    } catch (e) {
      throw YouTubeException(
        _friendly(e, fallback: 'No se pudieron buscar álbumes.'),
      );
    }
  }

  /// Álbum completo con sus canciones.
  Future<MusicAlbum> albumDetail(MusicAlbum album, {bool fresh = false}) async {
    final cached = _albumCache[album.browseId];
    if (!fresh && cached != null && cached.tracks.isNotEmpty) return cached;
    try {
      final detail = await _vision.albumDetail(
        album.browseId,
        artist: album.artist,
        year: album.year,
      );
      if (detail == null) {
        throw YouTubeException('Ese álbum no está disponible.');
      }
      final full = MusicAlbum(
        browseId: album.browseId,
        name: album.name.isNotEmpty ? album.name : detail.name,
        artist: album.artist.isNotEmpty ? album.artist : detail.artist,
        year: album.year > 0 ? album.year : detail.year,
        coverUrl: album.coverUrl.isNotEmpty ? album.coverUrl : detail.coverUrl,
        description: detail.description,
        tracks: detail.tracks,
      );
      _albumCache[album.browseId] = full;
      _online = true;
      return full;
    } catch (e) {
      _online = false;
      if (e is YouTubeException) rethrow;
      throw YouTubeException(
        _friendly(e, fallback: 'No se pudo abrir el álbum.'),
      );
    }
  }

  final Map<String, ({int at, List<Track> tracks})> _radioCache = {};

  /// Canciones parecidas para la radio: usa los "relacionados" de YouTube
  /// (mismo artista y estilo) y, si falla, una búsqueda por artista.
  Future<List<Track>> radioFor(
    Track track, {
    Set<String> exclude = const {},
    int limit = 15,
  }) async {
    final cached = _radioCache[track.id];
    List<Track> pool;
    if (cached != null &&
        DateTime.now().millisecondsSinceEpoch - cached.at <
            const Duration(minutes: 30).inMilliseconds) {
      pool = cached.tracks;
    } else {
      try {
        final items = await _vision.related(track.id, limit: 30);
        pool = items.map(_fromSearch).toList();
        _online = true;
      } catch (_) {
        pool = const [];
      }
      if (pool.length < 5) {
        try {
          final byArtist = await search('${track.cleanArtist} mix', limit: 20);
          pool = [...pool, ...byArtist];
        } catch (_) {}
      }
      if (pool.isEmpty) return const [];
      // Los relacionados de YouTube no vienen ordenados por parecido: los
      // clasificamos con las mismas reglas que la búsqueda para que la radio
      // no empiece por un karaoke o por un vídeo de 40 segundos.
      pool.sort(
        (a, b) => TrackRanking.affinity(
          track,
          b,
        ).compareTo(TrackRanking.affinity(track, a)),
      );
      _radioCache[track.id] = (
        at: DateTime.now().millisecondsSinceEpoch,
        tracks: pool,
      );
    }

    // Solo canciones normales (ni clips de 30 s ni "mixes" de una hora).
    final out = <Track>[];
    final seen = <String>{...exclude, track.id};
    for (final t in pool) {
      if (t.duration < 90 || t.duration > 900) continue;
      if (!seen.add(t.id)) continue;
      out.add(t);
      if (out.length >= limit) break;
    }
    return out;
  }

  /// Radio de gustos: mezcla los "relacionados" de varias semillas (lo último
  /// que escuchaste, tus me gusta y tus descargas) y rellena con mezclas por
  /// artista. Es lo que hace que suene a ti y no solo a una canción.
  Future<List<Track>> tasteRadio({
    required List<Track> seeds,
    Set<String> exclude = const {},
    int limit = 20,
  }) async {
    if (seeds.isEmpty) return const [];
    // Tres gustos distintos: recientes, me gusta y descargas suelen repetir
    // artista, y eso mataba la variedad de la mezcla.
    final picked = TrackRanking.pickSeeds(seeds, 3);
    if (picked.isEmpty) return const [];
    final seedIds = picked.map((t) => t.id).toSet();

    final seen = <String>{...exclude, ...seedIds};
    final pools = await Future.wait(
      picked.map(
        (seed) => radioFor(
          seed,
          exclude: seen,
          limit: 10,
        ).catchError((_) => <Track>[]),
      ),
    );

    final out = <Track>[];
    final byArtist = <String, int>{};
    bool accept(Track track) {
      if (TrackRanking.piracyPenalty(track.title, track.artist) >= 12) {
        return false;
      }
      final artist = TrackRanking.normalize(track.cleanArtist);
      if (artist.isNotEmpty && (byArtist[artist] ?? 0) >= 2) return false;
      if (!seen.add(track.id)) return false;
      if (artist.isNotEmpty) byArtist[artist] = (byArtist[artist] ?? 0) + 1;
      out.add(track);
      return true;
    }

    // Mezcla en ronda: una de cada semilla, para no encadenar diez canciones
    // del mismo artista antes de pasar a la siguiente.
    var added = true;
    var round = 0;
    while (added && out.length < limit) {
      added = false;
      for (var s = 0; s < pools.length; s++) {
        final pool = pools[s];
        if (round >= pool.length) continue;
        if (accept(pool[round])) {
          added = true;
          if (out.length >= limit) break;
        }
      }
      round++;
      if (round > 30) break;
    }

    // Si las semillas eran muy nicho, probamos mezclas por artista.
    if (out.length < limit) {
      for (final seed in picked) {
        if (out.length >= limit) break;
        final artist = seed.cleanArtist;
        if (artist.isEmpty || artist.toLowerCase() == 'youtube') continue;
        try {
          final more = await search('$artist mix', limit: 14);
          for (final track in more) {
            if (track.duration < 90 || track.duration > 900) continue;
            if (accept(track) && out.length >= limit) break;
          }
        } catch (_) {}
      }
    }

    return out;
  }

  Future<Track?> trackInfo(String id) async {
    try {
      final info = await _vision.videoInfo(id);
      if (info != null) {
        _online = true;
        return Track(
          id: id,
          title: info.title,
          artist: info.author,
          thumbnail: _thumbUrl(id),
          duration: info.durationSeconds,
          views: info.views,
        );
      }
    } catch (_) {
      // probamos con la libreria clasica
    }
    try {
      final video = await _yt.videos.get(id);
      _online = true;
      return _toTrack(video);
    } catch (e) {
      _online = false;
      throw YouTubeException(
        _friendly(e, fallback: 'No se pudo obtener la canción.'),
      );
    }
  }

  /// Ahorro de datos: solo baja la calidad con datos móviles y si el usuario
  /// lo activó. Las descargas llaman con [forDownload] para no tocar su audio.
  Future<bool> _lowBitrate({required bool forDownload}) async {
    if (forDownload || dataSaverEnabled?.call() != true) return false;
    try {
      final results = await _connectivity.checkConnectivity();
      return results.contains(ConnectivityResult.mobile);
    } catch (_) {
      return false;
    }
  }

  String _streamKey(String videoId, bool low) =>
      '$videoId|${low ? 'low' : 'hi'}';

  /// URL de audio lista para reproducir (preferimos m4a/AAC).
  Future<Uri> streamUri(String videoId, {bool forDownload = false}) async {
    final low = await _lowBitrate(forDownload: forDownload);
    final key = _streamKey(videoId, low);
    final cachedAt = _streamTime[key];
    final cached = _streamCache[key];
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().millisecondsSinceEpoch - cachedAt <
            _streamTtl.inMilliseconds) {
      return cached;
    }

    final sw = Stopwatch()..start();
    Object? visionError;

    // Camino principal: cliente VISIONOS (URLs completas, sin límite de 1 MB).
    try {
      final uri = await _vision.audioUri(videoId, lowBitrate: low);
      _streamCache[key] = uri;
      _streamTime[key] = DateTime.now().millisecondsSinceEpoch;
      _latencyMs = sw.elapsedMilliseconds;
      _online = true;
      return uri;
    } catch (e) {
      visionError = e;
    }

    // Respaldo: la librería clásica (sirve para videos sin restricción).
    try {
      final manifest = await _yt.videos.streamsClient.getManifest(videoId);
      final audios = manifest.audioOnly.toList();
      if (audios.isEmpty) {
        throw YouTubeException('Esta canción no tiene audio disponible.');
      }
      audios.sort(
        (a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
      );
      final mp4 = audios
          .where((s) => s.container == StreamContainer.mp4)
          .toList();
      final pool = mp4.isNotEmpty ? mp4 : audios;
      final modest = pool
          .where((s) => s.bitrate.bitsPerSecond <= 96000)
          .toList();
      final best = low
          ? (modest.isNotEmpty ? modest.first : pool.last)
          : pool.first;
      _streamCache[key] = best.url;
      _streamTime[key] = DateTime.now().millisecondsSinceEpoch;
      _latencyMs = sw.elapsedMilliseconds;
      _online = true;
      return best.url;
    } catch (_) {
      _online = false;
      if (visionError is YouTubeAudioException) {
        throw YouTubeException(visionError.message);
      }
      throw YouTubeException(
        _friendly(visionError, fallback: 'No se pudo preparar el audio.'),
      );
    }
  }

  /// Las descargas siempre usan la mejor calidad, aunque esté el ahorro activo.
  Future<Uri> audioUri(String videoId) => streamUri(videoId, forDownload: true);

  Future<void> downloadCover(
    String videoId,
    String url,
    String targetPath,
  ) async {
    await _dio.download(
      url,
      targetPath,
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
  }

  Track _fromSearch(YouTubeSearchResult item) => Track(
    id: item.id,
    title: item.title,
    artist: item.author,
    thumbnail: _thumbUrl(item.id),
    animatedThumbnail: item.animated,
    channelId: item.channelId,
    isVerified: item.isVerified || KnownArtists.isVerified(item.author),
    duration: item.durationSeconds,
    views: item.views,
  );

  Track _toTrack(Video video) {
    final id = video.id.value;
    return Track(
      id: id,
      title: video.title,
      artist: video.author,
      thumbnail: _thumbUrl(id),
      duration: video.duration?.inSeconds ?? 0,
      views: video.engagement.viewCount,
    );
  }

  /// hq720 no tiene barras negras; si no existe, la UI cae a mqdefault.
  static String _thumbUrl(String id) => 'https://i.ytimg.com/vi/$id/hq720.jpg';

  /// Portada de respaldo (siempre existe, 16:9 sin barras).
  static String fallbackThumbUrl(String id) =>
      'https://i.ytimg.com/vi/$id/mqdefault.jpg';

  String _friendly(Object? e, {required String fallback}) {
    final text = e.toString().toLowerCase();
    if (text.contains('socket') ||
        text.contains('connection') ||
        text.contains('timeout')) {
      return 'Sin conexión a internet.';
    }
    if (text.contains('private') ||
        text.contains('unavailable') ||
        text.contains('removed')) {
      return 'Esa canción no está disponible en YouTube.';
    }
    return fallback;
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _vision.close();
    try {
      _yt.close();
    } catch (_) {}
  }
}
