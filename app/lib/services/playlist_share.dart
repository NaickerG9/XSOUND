import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../models/collection.dart';
import '../models/track.dart';

/// Enlace que viaja dentro del QR: un payload autocontenido y comprimido,
/// firmado con un hash corto para detectar lecturas a medias. No hay cuentas
/// ni servidor: el mismo QR contiene la playlist (nombre y canciones).
class PlaylistShare {
  PlaylistShare._();

  static const prefix = 'https://xsound.app/p#';
  static const _version = 1;
  static const _compactVersion = 2;
  static const _sep = '\u001f';
  static const int qrMaxChars = 2800;

  // Si el nombre y los títulos caben, viajan completos. En listas grandes el
  // QR guarda los IDs de YouTube (lo único imprescindible para reproducir) y
  // los títulos se completan desde YouTube al importar.
  static const int _richMax = 1500;
  static const int _titledMax = 2000;
  static final GZipCodec _gzip = GZipCodec(level: 9);

  static String _link(Map<String, dynamic> body) {
    final bytes = _gzip.encode(utf8.encode(jsonEncode(body)));
    final hash = sha256.convert(bytes).toString().substring(0, 8);
    return '$prefix$hash.${base64Url.encode(bytes)}';
  }

  /// Genera un único enlace, con toda la información que quepa en un QR
  /// legible. Siempre incluye los IDs de todas las canciones.
  static String encode(MusicCollection collection) {
    final base = <String, dynamic>{
      'v': _compactVersion,
      'n': collection.name,
      'k': collection.isAlbum ? 1 : 0,
      'i': collection.tracks.map((t) => t.id).join(','),
    };
    if (collection.tracks.isEmpty) {
      return _link(<String, dynamic>{
        'v': _version,
        'n': collection.name,
        'c': collection.coverUrl,
        'r': collection.artist,
        'k': collection.isAlbum ? 1 : 0,
        't': const [],
      });
    }

    final rich = <String, dynamic>{
      ...base,
      'c': collection.coverUrl,
      'r': collection.artist,
      't': collection.tracks.map((t) => t.title).join(_sep),
      'a': collection.tracks.map((t) => t.artist).join(_sep),
      'd': collection.tracks.map((t) => t.duration).join(','),
    };
    final richLink = _link(rich);
    if (richLink.length <= _richMax) return richLink;

    final titled = <String, dynamic>{
      ...base,
      't': collection.tracks.map((t) => t.title).join(_sep),
    };
    final titledLink = _link(titled);
    if (titledLink.length <= _titledMax) return titledLink;
    return _link(base);
  }

  static String? _field(Map<String, dynamic> body, String key, int index) {
    final value = body[key] as String?;
    if (value == null || value.isEmpty) return null;
    final parts = value.split(_sep);
    if (index >= parts.length || parts[index].isEmpty) return null;
    return parts[index];
  }

  static Track _compactTrack(String id, int index, Map<String, dynamic> body) {
    // Las duraciones van separadas por comas, no por _sep (ese separador es
    // solo para títulos y artistas, que pueden contener comas).
    final durations = (body['d'] as String?)?.split(',');
    final rawDuration = durations != null && index < durations.length
        ? durations[index]
        : null;
    return Track(
      id: id,
      title: _field(body, 't', index) ?? 'Canción ${index + 1}',
      artist: _field(body, 'a', index) ?? '',
      thumbnail: 'https://i.ytimg.com/vi/$id/hq720.jpg',
      duration: int.tryParse(rawDuration ?? '') ?? 0,
    );
  }

  /// Devuelve null si el enlace no es de XSOUND, está incompleto o el hash
  /// no coincide (por ejemplo, si el QR se leyó a medias).
  static MusicCollection? decode(String input) {
    final raw = input.trim();
    final at = raw.indexOf(prefix);
    if (at < 0) return null;
    // El enlace puede ir dentro del texto compartido, pero no pegado a otra
    // URL: eso significaría que alguien lo ha modificado.
    if (at > 0 && !RegExp(r'[\s("\[]').hasMatch(raw[at - 1])) return null;
    String data = raw.substring(at + prefix.length);
    final end = data.indexOf(RegExp(r'\s'));
    if (end > 0) data = data.substring(0, end);
    final dot = data.indexOf('.');
    if (dot < 8) return null;
    final hash = data.substring(0, dot);

    final Map<String, dynamic> body;
    try {
      final bytes = base64Url.decode(data.substring(dot + 1));
      final digest = sha256.convert(bytes).toString();
      if (!digest.startsWith(hash)) return null;
      final json = utf8.decode(_gzip.decode(bytes));
      final decoded = jsonDecode(json);
      if (decoded is! Map) return null;
      body = Map<String, dynamic>.from(decoded);
    } on Object {
      return null;
    }
    final version = (body['v'] as num?)?.toInt();
    if (version != _version && version != _compactVersion) return null;
    final name = '${body['n'] ?? ''}'.trim();
    if (name.isEmpty) return null;

    final tracks = <Track>[];
    if (version == _compactVersion) {
      final ids = '${body['i'] ?? ''}'
          .split(',')
          .where((id) => id.isNotEmpty)
          .toList();
      for (var i = 0; i < ids.length; i++) {
        tracks.add(_compactTrack(ids[i], i, body));
      }
    } else {
      for (final item in (body['t'] as List? ?? const [])) {
        if (item is! Map) continue;
        final json = Map<String, dynamic>.from(item);
        final track = Track(
          id: '${json['i'] ?? ''}',
          title: '${json['t'] ?? 'Sin título'}',
          artist: '${json['a'] ?? ''}',
          thumbnail: '',
          duration: (json['d'] as num?)?.toInt() ?? 0,
        );
        if (track.id.isNotEmpty) tracks.add(track);
      }
    }
    if (tracks.isEmpty) return null;

    final cover = '${body['c'] ?? ''}';
    return MusicCollection(
      id: 'shared-$hash',
      name: name,
      isAlbum: body['k'] == 1,
      artist: '${body['r'] ?? ''}',
      coverUrl: cover.isNotEmpty
          ? cover
          : 'https://i.ytimg.com/vi/${tracks.first.id}/hq720.jpg',
      source: 'shared',
      tracks: tracks,
    );
  }
}
