import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/collection.dart';
import '../models/track.dart';
import 'youtube_service.dart';

/// Una canción tal como aparece en Spotify (todavía sin buscar en YouTube).
class SpotifyTrackRef {
  const SpotifyTrackRef({
    required this.title,
    this.artists = '',
    this.durationMs = 0,
  });

  final String title;
  final String artists;
  final int durationMs;

  String get query => [artists, title]
      .where((s) => s.trim().isNotEmpty)
      .join(' ')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
}

/// Playlist o álbum leído de un enlace de Spotify.
class SpotifyCollection {
  const SpotifyCollection({
    required this.id,
    required this.name,
    required this.type,
    this.owner = '',
    this.coverUrl = '',
    this.tracks = const [],
  });

  final String id;
  final String name;

  /// 'playlist' | 'album' | 'track'
  final String type;
  final String owner;
  final String coverUrl;
  final List<SpotifyTrackRef> tracks;

  bool get isAlbum => type == 'album';
}

class SpotifyImportException implements Exception {
  SpotifyImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Lee enlaces públicos de Spotify usando la página de incrustación
/// (`open.spotify.com/embed/...`), que no requiere cuenta ni token.
class SpotifyImporter {
  SpotifyImporter({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  static const _ua =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';

  static final _uriPattern = RegExp(
    r'(?:spotify:(playlist|album|track):([A-Za-z0-9]+))'
    r'|(?:open\.spotify\.com/(?:intl-[a-z\-]+/)?(playlist|album|track)/([A-Za-z0-9]+))',
    caseSensitive: false,
  );

  /// Acepta el enlace completo, el enlace `spotify:` o solo el identificador.
  static ({String type, String id})? parse(String input) {
    final text = input.trim();
    if (text.isEmpty) return null;
    final match = _uriPattern.firstMatch(text);
    if (match != null) {
      final type = (match.group(1) ?? match.group(3) ?? 'playlist')
          .toLowerCase();
      final id = match.group(2) ?? match.group(4) ?? '';
      if (id.isNotEmpty) return (type: type, id: id);
    }
    if (RegExp(r'^[A-Za-z0-9]{16,30}$').hasMatch(text)) {
      return (type: 'playlist', id: text);
    }
    return null;
  }

  Future<SpotifyCollection> fetch(String input) async {
    final parsed = parse(input);
    if (parsed == null) {
      throw SpotifyImportException(
        'Ese enlace no parece de Spotify. Copia uno como '
        'https://open.spotify.com/playlist/...',
      );
    }
    final url = 'https://open.spotify.com/embed/${parsed.type}/${parsed.id}';

    final Response<String> res;
    try {
      res = await _dio.get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
          headers: {
            'User-Agent': _ua,
            'Accept-Language': 'es-MX,es;q=0.9,en;q=0.8',
          },
          receiveTimeout: const Duration(seconds: 20),
        ),
      );
    } catch (_) {
      throw SpotifyImportException('Sin conexión: no pudimos abrir Spotify.');
    }

    final html = res.data ?? '';
    if (res.statusCode != 200 || html.isEmpty) {
      throw SpotifyImportException(
        'Spotify no devolvió datos (${res.statusCode ?? 'sin respuesta'}).',
      );
    }

    final match = RegExp(
      r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);
    if (match == null) {
      throw SpotifyImportException(
        'Spotify cambió su página o el enlace es privado. '
        'Prueba con un enlace público.',
      );
    }

    Map<String, dynamic> entity;
    try {
      final data = jsonDecode(match.group(1)!) as Map<String, dynamic>;
      final page = data['props']?['pageProps']?['state']?['data'] as Map?;
      final entityRaw = page?['entity'];
      if (entityRaw is! Map) throw const FormatException('sin entidad');
      entity = Map<String, dynamic>.from(entityRaw);
    } catch (_) {
      throw SpotifyImportException('No pudimos leer ese enlace de Spotify.');
    }

    final type = '${entity['type'] ?? parsed.type}';
    final name = '${entity['title'] ?? entity['name'] ?? 'Sin título'}';
    final owner = _ownerOf(entity);
    final cover = _coverOf(entity);

    final refs = <SpotifyTrackRef>[];
    if (type == 'track') {
      refs.add(
        SpotifyTrackRef(
          title: name,
          artists: owner,
          durationMs: _int(entity['duration']),
        ),
      );
    } else {
      for (final item in (entity['trackList'] as List? ?? const [])) {
        if (item is! Map) continue;
        final title = '${item['title'] ?? ''}'.trim();
        if (title.isEmpty) continue;
        refs.add(
          SpotifyTrackRef(
            title: title,
            artists: '${item['subtitle'] ?? ''}'.trim(),
            durationMs: _int(item['duration']),
          ),
        );
      }
    }

    if (refs.isEmpty) {
      throw SpotifyImportException(
        'Esa lista de Spotify está vacía o es privada.',
      );
    }

    return SpotifyCollection(
      id: parsed.id,
      name: name,
      type: type,
      owner: owner,
      coverUrl: cover,
      tracks: refs,
    );
  }

  static String _ownerOf(Map<String, dynamic> entity) {
    final authors = entity['authors'];
    if (authors is List && authors.isNotEmpty) {
      final first = authors.first;
      if (first is Map && '${first['name'] ?? ''}'.isNotEmpty)
        return '${first['name']}';
    }
    final artists = entity['artists'];
    if (artists is List && artists.isNotEmpty) {
      final first = artists.first;
      if (first is Map) return '${first['name'] ?? ''}';
    }
    final subtitle = '${entity['subtitle'] ?? ''}';
    return subtitle == 'null' ? '' : subtitle;
  }

  static String _coverOf(Map<String, dynamic> entity) {
    final coverArt = entity['coverArt'];
    if (coverArt is Map) {
      final sources = coverArt['sources'];
      if (sources is List && sources.isNotEmpty) {
        final url = (sources.first as Map?)?['url'];
        if (url is String && url.isNotEmpty) return url;
      }
    }
    final visual = entity['visualIdentity'];
    if (visual is Map) {
      final images = visual['image'];
      if (images is List && images.isNotEmpty) {
        final url = (images.first as Map?)?['url'];
        if (url is String && url.isNotEmpty) return url;
      }
    }
    return '';
  }

  static int _int(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }
}

/// Busca cada canción de Spotify en YouTube y arma la colección lista para
/// guardar en la biblioteca.
class SpotifyImportJob {
  SpotifyImportJob({required this.spotify, required this.youtube});

  final SpotifyImporter spotify;
  final YouTubeService youtube;

  /// `onProgress` recibe (hechas, total, texto).
  Future<MusicCollection> run(
    String link, {
    void Function(int done, int total, String label)? onProgress,
    int maxTracks = 100,
  }) async {
    final data = await spotify.fetch(link);
    final refs = data.tracks.take(maxTracks).toList();
    final total = refs.length;

    final found = <Track>[];
    final ids = <String>{};
    var done = 0;

    // De 3 en 3 para que sea rápido sin saturar YouTube.
    const chunk = 3;
    for (var i = 0; i < refs.length; i += chunk) {
      final slice = refs.sublist(i, (i + chunk).clamp(0, refs.length));
      final results = await Future.wait(slice.map(_matchOne));
      for (final track in results) {
        if (track == null) continue;
        if (!ids.add(track.id)) continue;
        found.add(track);
        if (found.length >= maxTracks) break;
      }
      done += slice.length;
      onProgress?.call(done, total, slice.last.title);
    }

    if (found.isEmpty) {
      throw SpotifyImportException(
        'No encontramos esas canciones en YouTube. Prueba con otra lista.',
      );
    }

    return MusicCollection(
      id: 'sp_${data.id}',
      name: data.name,
      isAlbum: data.isAlbum,
      artist: data.owner,
      coverUrl: data.coverUrl,
      source: 'spotify',
      tracks: found,
    );
  }

  Future<Track?> _matchOne(SpotifyTrackRef ref) async {
    if (ref.query.isEmpty) return null;
    try {
      final results = await youtube.search(ref.query, limit: 4);
      if (results.isEmpty) return null;
      // Preferimos el que más se parezca al título y a la duración real.
      Track? best;
      var bestScore = -1.0;
      for (final track in results) {
        var score = 0.0;
        final wanted = ref.title.toLowerCase();
        final got = track.title.toLowerCase();
        if (got.contains(wanted)) score += 3;
        if (wanted.contains(got)) score += 1.5;
        if (ref.artists.isNotEmpty &&
            got.contains(ref.artists.toLowerCase().split(',').first.trim())) {
          score += 1.5;
        }
        if (ref.durationMs > 0 && track.duration > 0) {
          final diff = (ref.durationMs / 1000 - track.duration).abs();
          if (diff < 4) {
            score += 2.5;
          } else if (diff < 12) {
            score += 1;
          } else if (diff > 60) {
            score -= 2;
          }
        }
        if (score > bestScore) {
          bestScore = score;
          best = track;
        }
      }
      return best;
    } catch (_) {
      return null;
    }
  }
}
