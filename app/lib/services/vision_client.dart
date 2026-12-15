import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/album.dart';
import '../models/track.dart';

/// Resultado de búsqueda tal como lo devuelve YouTube.
class YouTubeSearchResult {
  const YouTubeSearchResult({
    required this.id,
    required this.title,
    required this.author,
    required this.thumbnail,
    this.animated = '',
    this.channelId = '',
    this.isVerified = false,
    required this.durationSeconds,
    required this.views,
  });

  final String id;
  final String title;
  final String author;
  final String thumbnail;
  final String animated;
  final String channelId;
  final bool isVerified;
  final int durationSeconds;
  final int views;
}

/// Datos básicos de un video.
class YouTubeVideoInfo {
  const YouTubeVideoInfo({
    required this.id,
    required this.title,
    required this.author,
    required this.durationSeconds,
    required this.views,
  });

  final String id;
  final String title;
  final String author;
  final int durationSeconds;
  final int views;
}

/// Cliente propio de YouTube (cliente "VISIONOS" de Apple Vision Pro).
///
/// YouTube limita las URLs de los clientes ANDROID/IOS a los primeros ~1 MB
/// (responden 403 al pedir más), y las de WEB/TV exigen resolver un reto
/// JavaScript (`n`). El cliente VISIONOS entrega URLs completas, sin `n` y sin
/// token PO, siempre que la petición lleve un `visitorData` reciente.
///
/// Todo ocurre en el teléfono: no hace falta ningún servidor externo.
class VisionClient {
  VisionClient({Dio? dio}) : _dio = dio ?? _defaultDio();

  final Dio _dio;

  static const _visionUa =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';

  static const _clientVersion = '1.02';
  static const _clientId = '101';

  static const _playerUrl =
      'https://www.youtube.com/youtubei/v1/player?prettyPrint=false';
  static const _searchUrl =
      'https://www.youtube.com/youtubei/v1/search?prettyPrint=false';
  static const _nextUrl =
      'https://www.youtube.com/youtubei/v1/next?prettyPrint=false';
  static const _visitorUrl = 'https://www.youtube.com/sw.js_data';

  /// YouTube Music (WEB_REMIX) permite buscar álbumes completos.
  static const _musicClientVersion = '1.20241127.01.00';
  static const _musicUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36';

  /// Filtro de YouTube Music para que la búsqueda devuelva solo álbumes.
  static const _albumsOnly = 'EgWKAQIYAWoKEAkQChAFEAMQBA%3D%3D';
  static const _browseUrl =
      'https://www.youtube.com/youtubei/v1/browse?prettyPrint=false';

  /// Filtro de YouTube para que la búsqueda devuelva solo videos.
  static const _videosOnly = 'EgIQAQ%3D%3D';

  static Dio _defaultDio() => Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 25),
    ),
  );

  String? _visitor;
  DateTime? _visitorAt;
  bool _closed = false;

  /// El visitante dura mucho, pero conviene renovarlo cada tanto.
  static const _visitorTtl = Duration(hours: 6);

  /// Devuelve la URL del mejor audio (m4a/AAC si existe, si no el de más
  /// calidad) lista para reproducir o descargar tal cual.
  Future<Uri> audioUri(String videoId, {bool lowBitrate = false}) async {
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final visitor = await _visitorData(force: attempt > 0);
        final json = await _player(videoId, visitor);
        final format = _bestAudio(json, lowBitrate: lowBitrate);
        final url = Uri.tryParse(format['url'] as String? ?? '');
        if (url == null || !url.hasScheme) {
          throw _VisionError('YouTube no devolvió una URL de audio.');
        }
        return url;
      } on YouTubeAudioException {
        rethrow;
      } catch (e) {
        lastError = e;
      }
    }
    throw YouTubeAudioException(
      'YouTube no entregó el audio de esta canción.',
      cause: lastError,
    );
  }

  /// Busca videos en YouTube.
  Future<List<YouTubeSearchResult>> search(
    String query, {
    int limit = 20,
  }) async {
    final json = await _call(_searchUrl, {
      'query': query,
      'params': _videosOnly,
    });

    final renderers = <Map<String, dynamic>>[];
    _collect(json, 'compactVideoRenderer', renderers);
    if (renderers.isEmpty) _collect(json, 'videoRenderer', renderers);

    final results = <YouTubeSearchResult>[];
    for (final item in renderers) {
      final id = item['videoId'] as String?;
      if (id == null || id.isEmpty) continue;
      final title = _runsText(item['title']) ?? '';
      if (title.isEmpty) continue;
      final author =
          _runsText(item['longBylineText']) ??
          _runsText(item['shortBylineText']) ??
          'YouTube';
      final duration = _duration(item['lengthText']);
      final badges = (item['badges'] as List?) ?? const [];
      final isVerified = badges.any(
        (b) => '${b['metadataBadgeRenderer']?['label']}'.toLowerCase().contains(
          'verif',
        ),
      );
      final channelId = '${item['channelId'] ?? ''}';
      final isLive = badges.any(
        (b) =>
            '${(b as Map?)?['metadataBadgeRenderer']?['label']}'
                .toUpperCase() ==
            'LIVE',
      );
      if (isLive || duration <= 0) continue;

      results.add(
        YouTubeSearchResult(
          id: id,
          title: title,
          author: author,
          thumbnail: _thumbnail(item['thumbnail'], id),
          animated: _animatedThumb(item),
          channelId: channelId,
          isVerified: isVerified,
          durationSeconds: duration,
          views: _views(item['viewCountText']),
        ),
      );
      if (results.length >= limit) break;
    }
    if (results.isEmpty) {
      throw _VisionError('YouTube no devolvió resultados.');
    }
    return results;
  }

  /// Videos relacionados (la misma lista que el "a continuación" de YouTube).
  /// Es la base de la radio: mismo artista y música parecida.
  Future<List<YouTubeSearchResult>> related(
    String videoId, {
    int limit = 25,
  }) async {
    final json = await _call(_nextUrl, {'videoId': videoId});

    final renderers = <Map<String, dynamic>>[];
    _collect(json, 'compactVideoRenderer', renderers);
    if (renderers.isEmpty) _collect(json, 'videoRenderer', renderers);

    final results = <YouTubeSearchResult>[];
    final seen = <String>{};
    for (final item in renderers) {
      final id = item['videoId'] as String?;
      if (id == null || id.isEmpty || id == videoId || !seen.add(id)) continue;
      final title = _runsText(item['title']) ?? '';
      if (title.isEmpty) continue;
      final duration = _duration(item['lengthText']);
      if (duration <= 0) continue;
      results.add(
        YouTubeSearchResult(
          id: id,
          title: title,
          author:
              _runsText(item['longBylineText']) ??
              _runsText(item['shortBylineText']) ??
              'YouTube',
          thumbnail: _thumbnail(item['thumbnail'], id),
          animated: _animatedThumb(item),
          durationSeconds: duration,
          views: _views(item['viewCountText']),
        ),
      );
      if (results.length >= limit) break;
    }
    return results;
  }

  /// Título, autor, duración y visitas de un video.
  Future<YouTubeVideoInfo?> videoInfo(String videoId) async {
    final json = await _player(videoId, await _visitorData());
    final details = json['videoDetails'] as Map<String, dynamic>?;
    if (details == null) return null;
    final title = '${details['title'] ?? ''}';
    if (title.isEmpty) return null;
    return YouTubeVideoInfo(
      id: videoId,
      title: title,
      author: '${details['author'] ?? 'YouTube'}',
      durationSeconds: _int(details['lengthSeconds']),
      views: _int(details['viewCount']),
    );
  }

  // ---------------------------------------------------------------- álbumes
  /// Busca álbumes reales en YouTube Music (no videos sueltos).
  Future<List<MusicAlbum>> searchAlbums(String query, {int limit = 20}) async {
    final json = await _callMusic(_searchUrl, {
      'query': query,
      'params': _albumsOnly,
    });

    final shelves = <Map<String, dynamic>>[];
    _collect(json, 'musicShelfRenderer', shelves);

    final out = <MusicAlbum>[];
    for (final shelf in shelves) {
      final items = (shelf['contents'] as List?) ?? const [];
      for (final raw in items) {
        final item = (raw as Map?)?['musicResponsiveListItemRenderer'];
        if (item is! Map<String, dynamic>) continue;
        final album = _albumFromItem(item);
        if (album == null) continue;
        if (out.any((a) => a.browseId == album.browseId)) continue;
        out.add(album);
        if (out.length >= limit) break;
      }
      if (out.length >= limit) break;
    }
    if (out.isEmpty) {
      throw _VisionError('YouTube Music no devolvió álbumes.');
    }
    return out;
  }

  /// Álbum completo: portada, descripción y todas sus canciones.
  Future<MusicAlbum?> albumDetail(
    String browseId, {
    String artist = '',
    int year = 0,
  }) async {
    final json = await _callMusic(_browseUrl, {'browseId': browseId});

    final headers = <Map<String, dynamic>>[];
    _collect(json, 'musicResponsiveHeaderRenderer', headers);
    final header = headers.isEmpty ? null : headers.first;

    final title = header == null ? '' : (_runsText(header['title']) ?? '');
    if (title.isEmpty) return null;

    var cover = '';
    final thumbs = <Map<String, dynamic>>[];
    if (header != null)
      _collect(header['thumbnail'], 'musicThumbnailRenderer', thumbs);
    if (thumbs.isNotEmpty) cover = _bigThumb(thumbs.first);

    final descs = <Map<String, dynamic>>[];
    _collect(json, 'musicDescriptionShelfRenderer', descs);
    final description = descs.isEmpty
        ? ''
        : (_runsText(descs.first['description']) ?? '');

    var albumYear = year;
    if (header != null) {
      final subtitle = _runsText(header['subtitle']) ?? '';
      final match = RegExp(r'(19|20)\d{2}').firstMatch(subtitle);
      if (match != null) albumYear = int.parse(match.group(0)!);
    }

    final rows = <Map<String, dynamic>>[];
    _collect(json, 'musicResponsiveListItemRenderer', rows);
    final tracks = <Track>[];
    final seen = <String>{};
    for (final row in rows) {
      final videoId = _firstVideoId(row);
      if (videoId == null || !seen.add(videoId)) continue;
      final titleRuns = _flexText(row, 0);
      if (titleRuns.isEmpty) continue;
      final duration = _fixedDuration(row);
      if (duration <= 0) continue;
      tracks.add(
        Track(
          id: videoId,
          title: titleRuns,
          artist: artist.isNotEmpty ? artist : title,
          thumbnail: cover,
          duration: duration,
        ),
      );
    }
    if (tracks.isEmpty) return null;

    return MusicAlbum(
      browseId: browseId,
      name: title,
      artist: artist,
      year: albumYear,
      coverUrl: cover,
      description: description,
      tracks: tracks,
    );
  }

  MusicAlbum? _albumFromItem(Map<String, dynamic> item) {
    final browseId = _albumBrowseId(item);
    if (browseId == null) return null;
    final name = _flexText(item, 0);
    if (name.isEmpty) return null;

    final subtitle = _flexText(item, 1);
    var artist = '';
    var year = 0;
    if (subtitle.isNotEmpty) {
      final parts = subtitle
          .split('•')
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList();
      for (final part in parts) {
        final digits = RegExp(r'^(19|20)\d{2}$');
        if (digits.hasMatch(part)) {
          year = int.parse(part);
        } else if (part.toLowerCase() != 'álbum' &&
            part.toLowerCase() != 'album' &&
            part.toLowerCase() != 'sencillo' &&
            part.toLowerCase() != 'single' &&
            artist.isEmpty) {
          artist = part;
        }
      }
    }

    var cover = '';
    final thumbs = <Map<String, dynamic>>[];
    _collect(item['thumbnail'], 'musicThumbnailRenderer', thumbs);
    if (thumbs.isNotEmpty) cover = _bigThumb(thumbs.first);

    return MusicAlbum(
      browseId: browseId,
      name: name,
      artist: artist,
      year: year,
      coverUrl: cover,
    );
  }

  static String? _albumBrowseId(Object? node) {
    if (node is Map) {
      final endpoint = node['browseEndpoint'];
      if (endpoint is Map) {
        final page =
            endpoint['browseEndpointContextSupportedConfigs']?['browseEndpointContextMusicConfig']?['pageType'];
        final id = endpoint['browseId'];
        if (page == 'MUSIC_PAGE_TYPE_ALBUM' &&
            id is String &&
            id.startsWith('MPRE')) {
          return id;
        }
      }
      for (final value in node.values) {
        final found = _albumBrowseId(value);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final value in node) {
        final found = _albumBrowseId(value);
        if (found != null) return found;
      }
    }
    return null;
  }

  static String? _firstVideoId(Object? node) {
    if (node is Map) {
      final endpoint = node['watchEndpoint'];
      if (endpoint is Map) {
        final id = endpoint['videoId'];
        if (id is String && id.isNotEmpty) return id;
      }
      for (final value in node.values) {
        final found = _firstVideoId(value);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final value in node) {
        final found = _firstVideoId(value);
        if (found != null) return found;
      }
    }
    return null;
  }

  static String _flexText(Map<String, dynamic> row, int index) {
    final columns = (row['flexColumns'] as List?) ?? const [];
    if (index >= columns.length) return '';
    final column =
        (columns[index] as Map?)?['musicResponsiveListItemFlexColumnRenderer'];
    if (column is! Map) return '';
    return _runsText(column['text']) ?? '';
  }

  static int _fixedDuration(Map<String, dynamic> row) {
    final columns = (row['fixedColumns'] as List?) ?? const [];
    for (final raw in columns) {
      final column =
          (raw as Map?)?['musicResponsiveListItemFixedColumnRenderer'];
      if (column is! Map) continue;
      final text = _runsText(column['text']) ?? '';
      if (RegExp(r'^\d+:\d{2}(:\d{2})?$').hasMatch(text)) {
        var seconds = 0;
        for (final part in text.split(':')) {
          seconds = seconds * 60 + (int.tryParse(part) ?? 0);
        }
        return seconds;
      }
    }
    return 0;
  }

  static String _bigThumb(Map<String, dynamic> thumb) {
    final thumbs = (thumb['thumbnail'] as Map?)?['thumbnails'];
    if (thumbs is List && thumbs.isNotEmpty) {
      for (final t in thumbs.reversed) {
        if (t is Map) {
          final url = '${t['url'] ?? ''}';
          if (url.isNotEmpty) return url;
        }
      }
    }
    return '';
  }

  Future<Map<String, dynamic>> _callMusic(
    String url,
    Map<String, Object?> extra,
  ) async {
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final body = {
          'context': {
            'client': {
              'clientName': 'WEB_REMIX',
              'clientVersion': _musicClientVersion,
              'hl': 'es',
              'gl': 'US',
              'userAgent': _musicUa,
            },
          },
          ...extra,
        };
        final res = await _dio.post<String>(
          url,
          data: jsonEncode(body),
          options: Options(
            responseType: ResponseType.plain,
            contentType: Headers.jsonContentType,
            validateStatus: (_) => true,
            headers: {
              'User-Agent': _musicUa,
              'Accept-Language': 'es-ES,es;q=0.9,en;q=0.5',
              'Origin': 'https://music.youtube.com',
              'X-Youtube-Client-Name': '67',
              'X-Youtube-Client-Version': _musicClientVersion,
            },
          ),
        );
        final data = res.data;
        if (data == null || data.isEmpty) {
          throw _VisionError(
            'Respuesta vacía de YouTube Music (${res.statusCode}).',
          );
        }
        final json = jsonDecode(data);
        if (json is! Map<String, dynamic>) {
          throw _VisionError('Respuesta inesperada de YouTube Music.');
        }
        return json;
      } catch (e) {
        lastError = e;
      }
    }
    throw _VisionError('YouTube Music no respondió.', cause: lastError);
  }

  Future<Map<String, dynamic>> _player(String videoId, String visitor) async {
    final json = await _call(_playerUrl, {
      'videoId': videoId,
    }, visitor: visitor);

    final status = (json['playabilityStatus'] as Map?)?['status'];
    final reason = (json['playabilityStatus'] as Map?)?['reason'] ?? '';
    if (status != 'OK') {
      // Dejamos que el respaldo (youtube_explode) lo intente; algunos clientes
      // fallan por restricciones pero otro cliente sí entrega el audio.
      throw _VisionError(
        'YouTube bloqueó esta canción por ahora ($status $reason).',
      );
    }
    return json;
  }

  Map<String, dynamic> _bestAudio(
    Map<String, dynamic> json, {
    bool lowBitrate = false,
  }) {
    final streaming = json['streamingData'] as Map<String, dynamic>?;
    final formats = (streaming?['adaptiveFormats'] as List?) ?? const [];
    final audios = formats.whereType<Map<String, dynamic>>().where((f) {
      final mime = '${f['mimeType'] ?? ''}';
      return mime.startsWith('audio/') &&
          (f['url'] as String?)?.isNotEmpty == true;
    }).toList();
    if (audios.isEmpty) {
      // Sin URL directa (p. ej. solo signatureCipher): dejamos que el respaldo
      // (youtube_explode) lo intente en vez de bloquear con error definitivo.
      throw _VisionError('Esta canción no tiene audio disponible.');
    }
    // Preferimos m4a (AAC): lo reproduce cualquier Android, Linux o iOS.
    audios.sort((a, b) {
      final aMp4 = '${a['mimeType']}'.startsWith('audio/mp4') ? 1 : 0;
      final bMp4 = '${b['mimeType']}'.startsWith('audio/mp4') ? 1 : 0;
      if (aMp4 != bMp4) return bMp4 - aMp4;
      return _int(b['bitrate']).compareTo(_int(a['bitrate']));
    });
    if (!lowBitrate) return audios.first;

    // Ahorro de datos: el mejor audio que no pase de ~96 kbps. Si YouTube
    // solo ofrece calidades altas, nos quedamos con la más baja disponible.
    final m4a = audios.where((f) => '${f['mimeType']}'.startsWith('audio/mp4'));
    final pool = m4a.isNotEmpty ? m4a.toList() : audios;
    final modest = pool.where((f) => _int(f['bitrate']) <= 96000).toList();
    if (modest.isNotEmpty) return modest.first;
    return pool.last;
  }

  Future<Map<String, dynamic>> _call(
    String url,
    Map<String, Object?> extra, {
    String? visitor,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final id = visitor ?? await _visitorData(force: attempt > 0);
        final body = {
          'context': {
            'client': {
              'clientName': 'VISIONOS',
              'clientVersion': _clientVersion,
              'deviceMake': 'Apple',
              'deviceModel': 'RealityDevice17,1',
              'userAgent': _visionUa,
              'osName': 'visionOS',
              'osVersion': '26.5.23O471',
              'hl': 'en',
              'timeZone': 'UTC',
              'utcOffsetMinutes': 0,
            },
          },
          ...extra,
          'contentCheckOk': true,
          'racyCheckOk': true,
        };

        final res = await _dio.post<String>(
          url,
          data: jsonEncode(body),
          options: Options(
            responseType: ResponseType.plain,
            contentType: Headers.jsonContentType,
            validateStatus: (_) => true,
            headers: {
              'User-Agent': _visionUa,
              'Accept-Language': 'en-us,en;q=0.5',
              'Origin': 'https://www.youtube.com',
              'X-Youtube-Client-Name': _clientId,
              'X-Youtube-Client-Version': _clientVersion,
              'X-Goog-Visitor-Id': id,
            },
          ),
        );

        final data = res.data;
        if (data == null || data.isEmpty) {
          throw _VisionError('Respuesta vacía de YouTube (${res.statusCode}).');
        }
        final json = jsonDecode(data);
        if (json is! Map<String, dynamic>) {
          throw _VisionError('Respuesta inesperada de YouTube.');
        }
        return json;
      } catch (e) {
        if (e is YouTubeAudioException) rethrow;
        lastError = e;
        _visitor = null;
      }
    }
    throw _VisionError('YouTube no respondió.', cause: lastError);
  }

  Future<String> _visitorData({bool force = false}) async {
    final cached = _visitor;
    final at = _visitorAt;
    if (!force &&
        cached != null &&
        at != null &&
        DateTime.now().difference(at) < _visitorTtl) {
      return cached;
    }

    final res = await _dio.get<String>(
      _visitorUrl,
      options: Options(
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
        headers: {'User-Agent': _visionUa, 'Content-Type': 'application/json'},
      ),
    );

    var text = res.data ?? '';
    if (text.isEmpty) {
      throw _VisionError('YouTube no respondió (${res.statusCode}).');
    }
    if (text.startsWith(")]}'")) text = text.substring(4);

    try {
      final data = jsonDecode(text);
      final visitor = data[0][2][0][0][13];
      if (visitor is String && visitor.isNotEmpty) {
        _visitor = visitor;
        _visitorAt = DateTime.now();
        return visitor;
      }
    } catch (_) {
      // cae al error de abajo
    }
    throw _VisionError('No se pudo identificar la sesión con YouTube.');
  }

  /// Recorre el JSON y junta los nodos con la clave indicada.
  static void _collect(
    Object? node,
    String key,
    List<Map<String, dynamic>> out,
  ) {
    if (node is Map) {
      final found = node[key];
      if (found is Map<String, dynamic>) out.add(found);
      for (final value in node.values) {
        _collect(value, key, out);
      }
    } else if (node is List) {
      for (final value in node) {
        _collect(value, key, out);
      }
    }
  }

  static String? _runsText(Object? node) {
    if (node is! Map) return null;
    final simple = node['simpleText'];
    if (simple is String && simple.isNotEmpty) return simple;
    final runs = node['runs'];
    if (runs is List && runs.isNotEmpty) {
      final text = runs
          .whereType<Map>()
          .map((r) => '${r['text'] ?? ''}')
          .join()
          .trim();
      if (text.isNotEmpty) return text;
    }
    return null;
  }

  static String _thumbnail(Object? node, String id) {
    if (node is Map) {
      final thumbs = node['thumbnails'];
      if (thumbs is List) {
        for (final t in thumbs) {
          if (t is Map && '${t['url']}'.contains('hq720')) return '${t['url']}';
        }
        for (final t in thumbs.reversed) {
          if (t is Map && '${t['url']}'.isNotEmpty) return '${t['url']}';
        }
      }
    }
    return 'https://i.ytimg.com/vi/$id/hq720.jpg';
  }

  /// URL del preview animado (WebP) que YouTube muestra al pasar el ratón.
  /// Solo existe para algunos videos y viene firmada, así que hay que usar
  /// exactamente la URL que devuelve la búsqueda.
  static String _animatedThumb(Object? node) {
    if (node is Map) {
      final moving = node['movingThumbnailRenderer'];
      if (moving is Map) {
        final details = moving['movingThumbnailDetails'];
        if (details is Map) {
          final thumbs = details['thumbnails'];
          if (thumbs is List) {
            for (final t in thumbs) {
              if (t is Map) {
                final url = '${t['url'] ?? ''}';
                if (url.contains('/an_webp/')) return url;
              }
            }
          }
        }
      }
      for (final value in node.values) {
        final found = _animatedThumb(value);
        if (found.isNotEmpty) return found;
      }
    } else if (node is List) {
      for (final value in node) {
        final found = _animatedThumb(value);
        if (found.isNotEmpty) return found;
      }
    }
    return '';
  }

  static int _duration(Object? node) {
    final text = _runsText(node);
    if (text == null) return 0;
    var seconds = 0;
    for (final part in text.split(':')) {
      final value = int.tryParse(part.trim());
      if (value == null) return 0;
      seconds = seconds * 60 + value;
    }
    return seconds;
  }

  static int _views(Object? node) {
    final text = _runsText(node) ?? '';
    final digits = text.replaceAll(RegExp(r'[^0-9]'), '');
    return int.tryParse(digits) ?? 0;
  }

  static int _int(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _dio.close(force: true);
  }
}

class _VisionError implements Exception {
  _VisionError(this.message, {this.cause});
  final String message;
  final Object? cause;
  @override
  String toString() => '[$message] ${cause ?? ''}'.trim();
}

/// Error público para que la capa de servicio muestre un mensaje claro.
class YouTubeAudioException implements Exception {
  YouTubeAudioException(this.message, {this.cause});
  final String message;
  final Object? cause;
  @override
  String toString() => message;
}
