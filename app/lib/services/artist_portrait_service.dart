import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import 'library_store.dart';

/// Retrato del artista para el perfil (foto de cara, no carátula de disco).
///
/// No hay cuentas ni claves de API: se busca el perfil público del artista y se
/// guarda la imagen en el teléfono la primera vez. Si Spotify no responde se
/// usa otra fuente pública de retratos y, si tampoco, la carátula del álbum.
class ArtistPortraitService {
  ArtistPortraitService({required this.library});

  final LibraryStore library;

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 14),
      headers: const {'User-Agent': 'XSOUND/1.6.6 (naickerpr23@gmail.com)'},
    ),
  );

  Directory? _dir;
  final Map<String, Future<({File? file, String? url})?>> _pending = {};

  Future<void> init() async {
    final root = library.rootDir;
    if (root == null) return;
    _dir = Directory('${root.path}/artists');
    try {
      await _dir!.create(recursive: true);
    } catch (_) {}
  }

  String _key(String name) => LibraryStore.artistKey(name).replaceAll(' ', '_');

  File? cachedFile(String name) {
    final dir = _dir;
    if (dir == null) return null;
    final file = File('${dir.path}/${_key(name)}.jpg');
    return file.existsSync() ? file : null;
  }

  /// Retrato ya descargado o URL para mostrarlo. El futuro se guarda para que
  /// varias pantallas no repitan la misma búsqueda a la vez.
  Future<({File? file, String? url})?> portraitFor(String name) {
    if (name.trim().isEmpty) return Future.value(null);
    final local = cachedFile(name);
    if (local != null) return Future.value((file: local, url: null));
    final key = _key(name);
    final pending = _pending[key];
    if (pending != null) return pending;
    final future = _load(name, key).whenComplete(() => _pending.remove(key));
    _pending[key] = future;
    return future;
  }

  Future<({File? file, String? url})?> _load(String name, String key) async {
    final url = await _spotifyUrl(name) ?? await _deezerUrl(name);
    if (url == null) return null;
    final dir = _dir;
    if (dir != null) {
      try {
        final bytes = await _dio.get<List<int>>(
          url,
          options: Options(responseType: ResponseType.bytes),
        );
        if (bytes.data != null && bytes.data!.isNotEmpty) {
          final file = File('${dir.path}/$key.jpg');
          await file.writeAsBytes(bytes.data!, flush: true);
          return (file: file, url: url);
        }
      } catch (_) {}
    }
    return (file: null, url: url);
  }

  /// Busca el id del artista en MusicBrainz (datos públicos, sin clave) y lee
  /// la imagen del perfil público de Spotify de su página.
  Future<String?> _spotifyUrl(String name) async {
    try {
      final search = await _dio.get<String>(
        'https://musicbrainz.org/ws/2/artist/',
        queryParameters: {'query': 'artist:"$name"', 'fmt': 'json', 'limit': 4},
      );
      final found = jsonDecode(search.data ?? '') as Map<String, dynamic>;
      final artists = (found['artists'] as List?) ?? const [];
      String? mbid;
      for (final item in artists) {
        if (item is! Map) continue;
        final candidate = '${item['name'] ?? ''}';
        if (_closeName(candidate, name)) {
          mbid = item['id'] as String?;
          break;
        }
      }
      if (mbid == null) return null;
      final detail = await _dio.get<String>(
        'https://musicbrainz.org/ws/2/artist/$mbid',
        queryParameters: {'inc': 'url-rels', 'fmt': 'json'},
      );
      final data = jsonDecode(detail.data ?? '') as Map<String, dynamic>;
      final relations = (data['relations'] as List?) ?? const [];
      String? spotifyId;
      for (final item in relations) {
        if (item is! Map) continue;
        final url = '${(item['url'] as Map?)?['resource'] ?? ''}';
        final match = RegExp(r'open\.spotify\.com/artist/([A-Za-z0-9]+)')
            .firstMatch(url);
        if (match != null) {
          spotifyId = match.group(1);
          break;
        }
      }
      if (spotifyId == null) return null;
      final page = await _dio.get<String>(
        'https://open.spotify.com/artist/$spotifyId',
        options: Options(
          headers: const {'User-Agent': 'Mozilla/5.0 (Linux; Android)'},
        ),
      );
      final og = RegExp(
        r'<meta property="og:image" content="(https://i\.scdn\.co/image/[^"]+)"',
      ).firstMatch(page.data ?? '');
      return og?.group(1);
    } catch (_) {
      return null;
    }
  }

  /// Respaldo cuando Spotify no tiene ficha del artista.
  Future<String?> _deezerUrl(String name) async {
    try {
      final response = await _dio.get<String>(
        'https://api.deezer.com/search/artist',
        queryParameters: {'q': name, 'limit': 6, 'index': 0},
      );
      final data = jsonDecode(response.data ?? '') as Map<String, dynamic>;
      final items = (data['data'] as List?) ?? const [];
      for (final item in items) {
        if (item is! Map) continue;
        final candidate = '${item['name'] ?? ''}';
        if (!_closeName(candidate, name)) continue;
        final url = item['picture_xl'] ?? item['picture_big'];
        if (url is String && url.isNotEmpty) return url;
      }
    } catch (_) {}
    return null;
  }

  static bool _closeName(String a, String b) {
    final keyA = LibraryStore.artistKey(a);
    final keyB = LibraryStore.artistKey(b);
    return keyA.isNotEmpty &&
        (keyA == keyB || keyA.contains(keyB) || keyB.contains(keyA));
  }
}
