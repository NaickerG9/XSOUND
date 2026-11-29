import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../models/collection.dart';
import '../models/track.dart';

/// Enlace que viaja dentro de un QR: un payload autocontenido y comprimido,
/// firmado con un hash corto para detectar lecturas a medias. No hay cuentas
/// ni servidor: el mismo QR contiene la playlist (nombre, portada y canciones).
class PlaylistShare {
  PlaylistShare._();

  static const prefix = 'https://xsound.app/p#';
  static const _version = 1;
  static final GZipCodec _gzip = GZipCodec(level: 9);

  /// Un QR con corrección L aguanta hasta ~2900 bytes, pero a 220 px sus
  /// módulos quedan demasiado finos para que una cámara lo lea. Partimos el
  /// enlace en piezas de este tamaño para que cada QR sea grande y legible.
  static const int qrMaxChars = 900;
  static const int _qrDataChars = 800;

  static Map<String, dynamic> _trackJson(Track t) => {
    'i': t.id,
    't': t.title,
    'a': t.artist,
    'd': t.duration,
  };

  static Track _trackFromJson(Map<String, dynamic> json) => Track(
    id: '${json['i'] ?? ''}',
    title: '${json['t'] ?? 'Sin título'}',
    artist: '${json['a'] ?? ''}',
    thumbnail: '',
    duration: (json['d'] as num?)?.toInt() ?? 0,
  );

  /// Genera el enlace que va dentro del QR y del texto compartido. Comprimir
  /// el JSON mantiene el QR pequeño incluso con álbumes de 20+ canciones.
  static String encode(MusicCollection collection) {
    final body = <String, dynamic>{
      'v': _version,
      'n': collection.name,
      'c': collection.coverUrl,
      'r': collection.artist,
      'k': collection.isAlbum ? 1 : 0,
      't': collection.tracks.map(_trackJson).toList(),
    };
    final bytes = _gzip.encode(utf8.encode(jsonEncode(body)));
    final hash = sha256.convert(bytes).toString().substring(0, 8);
    return '$prefix$hash.${base64Url.encode(bytes)}';
  }

  /// Enlaces que caben en un QR legible. Las listas pequeñas usan el enlace
  /// completo; las grandes se reparten en varias partes que el escáner une.
  static List<String> qrLinks(MusicCollection collection) {
    final link = encode(collection);
    if (link.length <= qrMaxChars) return [link];
    final dot = link.indexOf('.', prefix.length);
    final hash = link.substring(prefix.length, dot);
    final data = link.substring(dot + 1);
    final total = (data.length / _qrDataChars).ceil();
    final links = <String>[];
    for (var part = 1; part <= total; part++) {
      final from = (part - 1) * _qrDataChars;
      final to = from + _qrDataChars < data.length
          ? from + _qrDataChars
          : data.length;
      links.add('$prefix$hash.$part.$total.${data.substring(from, to)}');
    }
    return links;
  }

  /// Lee una parte de un QR partido. Devuelve null si no es un QR de XSOUND
  /// o si es un enlace completo (ese va directo a [decode]).
  static ({String key, int part, int total, String data})? parseChunk(
    String input,
  ) {
    final raw = input.trim();
    final at = raw.indexOf(prefix);
    if (at < 0) return null;
    var data = raw.substring(at + prefix.length);
    final end = data.indexOf(RegExp(r'\s'));
    if (end > 0) data = data.substring(0, end);
    final pieces = data.split('.');
    if (pieces.length != 4) return null;
    final hash = pieces[0];
    final part = int.tryParse(pieces[1]);
    final total = int.tryParse(pieces[2]);
    if (hash.length < 8 || part == null || total == null) return null;
    if (part < 1 || total < 2 || part > total || pieces[3].isEmpty) {
      return null;
    }
    return (key: '$hash.$total', part: part, total: total, data: pieces[3]);
  }

  /// Une todas las partes escaneadas. Devuelve null si falta alguna.
  static MusicCollection? decodeCollected(
    Map<String, List<String?>> collected,
    String key,
  ) {
    final parts = collected[key];
    if (parts == null || parts.any((p) => p == null)) return null;
    final hash = key.split('.').first;
    return decode('$prefix$hash.${parts.map((p) => p ?? '').join()}');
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
    // Acepta también el texto completo compartido con el enlace al final.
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
    if ((body['v'] as num?)?.toInt() != _version) return null;
    final name = '${body['n'] ?? ''}'.trim();
    if (name.isEmpty) return null;
    final tracks = <Track>[];
    for (final item in (body['t'] as List? ?? const [])) {
      if (item is! Map) continue;
      final track = _trackFromJson(Map<String, dynamic>.from(item));
      if (track.id.isNotEmpty) tracks.add(track);
    }
    if (tracks.isEmpty) return null;
    return MusicCollection(
      id: 'shared-$hash',
      name: name,
      isAlbum: body['k'] == 1,
      artist: '${body['r'] ?? ''}',
      coverUrl: '${body['c'] ?? ''}',
      source: 'shared',
      tracks: tracks,
    );
  }
}
