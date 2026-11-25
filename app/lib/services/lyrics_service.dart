import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../models/track.dart';

/// Una línea con su instante exacto (letras sincronizadas).
class LyricLine {
  const LyricLine(this.time, this.text);

  final Duration time;
  final String text;
}

/// Letra de una canción: texto plano y, si existe, versión sincronizada.
class Lyrics {
  const Lyrics({required this.plain, required this.synced, this.source = ''});

  final String plain;
  final List<LyricLine> synced;
  final String source;

  bool get hasTimed => synced.length > 1;
  bool get isEmpty => plain.trim().isEmpty && synced.isEmpty;

  /// Índice de la línea que suena en `position` (-1 antes de la primera).
  ///
  /// [offset] permite ajustar letras que vienen desplazadas en la versión de
  /// LRCLIB: un valor positivo retrasa la letra (la línea aparece más tarde),
  /// útil cuando las letras van más rápido que el audio.
  int indexAt(Duration position, {Duration offset = Duration.zero}) {
    if (synced.isEmpty) return -1;
    final at = position - offset;
    var index = -1;
    for (var i = 0; i < synced.length; i++) {
      if (synced[i].time <= at) {
        index = i;
      } else {
        break;
      }
    }
    return index;
  }

  Map<String, dynamic> toJson() => {
    'plain': plain,
    'source': source,
    'synced': [
      for (final line in synced) [line.time.inMilliseconds, line.text],
    ],
  };

  factory Lyrics.fromJson(Map<String, dynamic> json) => Lyrics(
    plain: '${json['plain'] ?? ''}',
    source: '${json['source'] ?? ''}',
    synced: [
      for (final item in (json['synced'] as List? ?? const []))
        if (item is List && item.length >= 2)
          LyricLine(
            Duration(milliseconds: (item[0] as num).toInt()),
            '${item[1]}',
          ),
    ],
  );
}

/// Letras desde LRCLIB (gratis y sin cuenta), con copia en disco para
/// escucharlas sin internet en las canciones descargadas.
class LyricsService {
  LyricsService({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;
  Directory? _cacheDir;
  final Map<String, Lyrics?> _memory = {};
  final Map<String, Future<Lyrics?>> _inflight = {};

  static const _base = 'https://lrclib.net/api';

  Future<void> init(String rootPath) async {
    _cacheDir = Directory('$rootPath/lyrics');
    try {
      await _cacheDir!.create(recursive: true);
    } catch (_) {
      _cacheDir = null;
    }
  }

  // Sube esta versión cuando cambie el parser. Así las letras guardadas con
  // un formato viejo (o elegidas mal en una búsqueda anterior) no se reutilizan.
  static const _cacheVersion = 3;

  File? _cacheFile(String id) => _cacheDir == null
      ? null
      : File('${_cacheDir!.path}/$id.v$_cacheVersion.json');

  /// Devuelve la letra o null si no se encontró.
  ///
  /// Si ya hay una búsqueda en curso para la misma canción se comparte su
  /// Future: antes se devolvía null y la pantalla mostraba "Todavía no hay
  /// letra" aunque la petición estuviera a punto de terminar.
  Future<Lyrics?> forTrack(Track track, {bool refresh = false}) {
    if (!refresh) {
      if (_memory.containsKey(track.id)) {
        return Future.value(_memory[track.id]);
      }
      final cached = _readCache(track.id);
      if (cached != null) {
        _memory[track.id] = cached;
        return Future.value(cached);
      }
    }
    final pending = _inflight[track.id];
    if (pending != null) return pending;

    final future = _loadAndCache(track);
    _inflight[track.id] = future;
    return future;
  }

  Future<Lyrics?> _loadAndCache(Track track) async {
    try {
      final found = await _fetch(track);
      _memory[track.id] = found;
      if (found != null) _writeCache(track.id, found);
      return found;
    } catch (_) {
      _memory[track.id] = null;
      return null;
    } finally {
      _inflight.remove(track.id);
    }
  }

  /// Descarga la letra para tenerla offline (se llama al descargar la canción).
  Future<void> prefetch(Track track) async {
    try {
      await forTrack(track);
    } catch (_) {}
  }

  Future<Lyrics?> _fetch(Track track) async {
    final parts = track.lyricParts;
    final artist = parts.$1;
    final song = parts.$2;
    if (song.trim().isEmpty) return null;

    // 1) Coincidencia exacta (con duración ayuda a acertar la versión).
    for (final withDuration in [true, false]) {
      final data = await _get('/get', {
        'artist_name': artist,
        'track_name': song,
        if (withDuration && track.duration > 0) 'duration': '${track.duration}',
      });
      final lyrics = _fromJson(data);
      // Si LRCLIB devuelve una versión con otra duración, probablemente sea
      // un directo, un remix o el vídeo equivocado. La descartamos y seguimos
      // buscando en vez de mostrar una letra que irá desfasada.
      if (lyrics != null && _durationFits(data, track.duration)) return lyrics;
    }

    // 2) Búsqueda libre: nos quedamos con la mejor coincidencia con letra.
    for (final query in ['$artist $song', song]) {
      final list = await _getList('/search', {'q': query});
      final lyrics = _best(list, artist, song, duration: track.duration);
      if (lyrics != null) return lyrics;
    }
    return null;
  }

  Future<Map<String, dynamic>?> _get(
    String path,
    Map<String, String> query,
  ) async {
    final res = await _dio.get<String>(
      '$_base$path',
      queryParameters: query,
      options: Options(
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
        headers: {
          'User-Agent': 'XSOUND/1.1 (https://github.com/xsound)',
          'Accept': 'application/json',
        },
        receiveTimeout: const Duration(seconds: 12),
      ),
    );
    if (res.statusCode != 200 || res.data == null) return null;
    try {
      final json = jsonDecode(res.data!);
      return json is Map<String, dynamic> ? json : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> _getList(
    String path,
    Map<String, String> query,
  ) async {
    final res = await _dio.get<String>(
      '$_base$path',
      queryParameters: query,
      options: Options(
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
        headers: {'User-Agent': 'XSOUND/1.1 (https://github.com/xsound)'},
        receiveTimeout: const Duration(seconds: 12),
      ),
    );
    if (res.statusCode != 200 || res.data == null) return const [];
    try {
      final json = jsonDecode(res.data!);
      if (json is! List) return const [];
      return json.whereType<Map<String, dynamic>>().toList();
    } catch (_) {
      return const [];
    }
  }

  /// LRCLIB también devuelve `duration`; si la diferencia es enorme, la letra
  /// pertenece a otra versión (directo, extended, vídeo con intro larga...).
  bool _durationFits(Map<String, dynamic>? item, int duration) {
    if (item == null || duration <= 0) return true;
    final remote = (item['duration'] as num?)?.toInt() ?? 0;
    if (remote <= 0) return true;
    // Mismo margen que en la búsqueda libre: un intro o un outro largo del
    // vídeo de YouTube no debe hacernos perder una letra válida.
    return (remote - duration).abs() <= 45;
  }

  Lyrics? _best(
    List<Map<String, dynamic>> items,
    String artist,
    String song, {
    int duration = 0,
  }) {
    Lyrics? best;
    var bestScore = 0;
    for (final item in items) {
      final lyrics = _fromJson(item);
      if (lyrics == null) continue;
      final itemArtist = '${item['artistName'] ?? ''}'.toLowerCase();
      final itemTrack = '${item['trackName'] ?? ''}'.toLowerCase();
      // El título es obligatorio. Antes bastaba con que coincidiera el artista,
      // así que una canción distinta del mismo grupo podía ganar y mostrar una
      // letra que no era. _titleScore también entiende acentos y otros idiomas.
      final titleScore = _titleScore(itemTrack, song);
      if (titleScore == 0) continue;
      final artistMatch = _similar(itemArtist, artist);
      var score = titleScore + (lyrics.hasTimed ? 3 : 0);
      if (artistMatch) score += 3;
      if (artist.isNotEmpty && !artistMatch) score -= 1;
      // Otra versión de la misma canción puede tener la letra desplazada o
      // acortada. Si LRCLIB dice la duración, la usamos para elegir la que
      // corresponde al audio que suena.
      final itemDuration = (item['duration'] as num?)?.toInt() ?? 0;
      if (duration > 0 && itemDuration > 0) {
        final diff = (itemDuration - duration).abs();
        // Más de 45 s de diferencia ya no es la misma versión.
        if (diff > 45) continue;
        if (diff <= 3) {
          score += 5;
        } else if (diff <= 10) {
          score += 2;
        } else {
          score -= 1;
        }
      }
      if (score <= bestScore) continue;
      bestScore = score;
      best = lyrics;
    }
    return best;
  }

  Lyrics? _fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final plain = '${json['plainLyrics'] ?? ''}';
    final syncedRaw = '${json['syncedLyrics'] ?? ''}';
    final synced = parseLrc(syncedRaw == 'null' ? '' : syncedRaw);
    if (plain.trim().isEmpty && synced.isEmpty) return null;
    return Lyrics(
      plain: plain,
      synced: synced,
      source: '${json['artistName'] ?? ''} · ${json['trackName'] ?? ''}',
    );
  }

  bool _similar(String a, String b) => _titleScore(a, b) > 0;

  /// Puntúa cuánto se parece el título que devuelve LRCLIB al de la canción.
  ///
  /// 6 = idéntico, 4 = uno contiene al otro, 3/2 = comparten casi todas las
  /// palabras, 0 = no es la misma canción. Normalizar acentos y conservar
  /// letras de cualquier idioma evita falsos "no hay letra" en temas en
  /// español, japonés, coreano, ruso...
  static int _titleScore(String a, String b) {
    final x = _normalize(a);
    final y = _normalize(b);
    if (x.isEmpty || y.isEmpty) return 0;
    if (x == y) return 6;
    // Evitamos que un título de una o dos letras ("I", "Up", "OS") coincida
    // con cualquier canción solo por estar contenido en el texto.
    if (x.length >= 3 && y.length >= 3 && (x.contains(y) || y.contains(x))) {
      return 4;
    }
    final xWords = x.split(' ').where((w) => w.length > 1).toSet();
    final yWords = y.split(' ').where((w) => w.length > 1).toSet();
    if (xWords.isEmpty || yWords.isEmpty) return 0;
    final common = xWords.intersection(yWords).length;
    final shortest = xWords.length < yWords.length
        ? xWords.length
        : yWords.length;
    final ratio = common / shortest;
    if (ratio >= 0.75) return 3;
    if (ratio >= 0.5) return 2;
    return 0;
  }

  /// Minúsculas, sin acentos, sin puntuación y con los espacios normalizados.
  /// `\p{L}` conserva letras de cualquier alfabeto (no solo a-z).
  static String _normalize(String value) {
    final lower = value.toLowerCase().replaceAll(
      RegExp(r'[\(\[].*?[\)\]]'),
      ' ',
    );
    final buffer = StringBuffer();
    for (final rune in lower.runes) {
      final char = String.fromCharCode(rune);
      buffer.write(_fold[char] ?? char);
    }
    return buffer
        .toString()
        .replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static const _fold = <String, String>{
    'á': 'a',
    'à': 'a',
    'ä': 'a',
    'â': 'a',
    'ã': 'a',
    'å': 'a',
    'é': 'e',
    'è': 'e',
    'ë': 'e',
    'ê': 'e',
    'í': 'i',
    'ì': 'i',
    'ï': 'i',
    'î': 'i',
    'ó': 'o',
    'ò': 'o',
    'ö': 'o',
    'ô': 'o',
    'õ': 'o',
    'ú': 'u',
    'ù': 'u',
    'ü': 'u',
    'û': 'u',
    'ñ': 'n',
    'ç': 'c',
    'ý': 'y',
    'ÿ': 'y',
    'ø': 'o',
    'æ': 'ae',
    'œ': 'oe',
    'ß': 'ss',
  };

  static final RegExp _lrcTime = RegExp(
    r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]',
  );
  // LRCLIB devuelve en algunas canciones LRC "mejorado", con marcas de palabra
  // tipo <00:12.34> dentro del texto. Si no se quitan, la letra sale llena de
  // números raros en mitad de la frase.
  static final RegExp _lrcWord = RegExp(r'<\d{1,3}:\d{2}(?:[.:]\d{1,3})?>');
  static final RegExp _lrcMeta = RegExp(r'\[[A-Za-z]+:[^\]]*\]');
  static final RegExp _lrcInvisible = RegExp(r'[\u200B-\u200D\uFEFF]');

  /// Convierte texto LRC (`[01:23.45] hola`) en líneas con tiempo.
  static List<LyricLine> parseLrc(String text) {
    if (text.trim().isEmpty) return const [];
    final lines = <LyricLine>[];
    final seenTimes = <int>{};
    for (final raw in text.replaceAll('\r', '').split('\n')) {
      final matches = _lrcTime.allMatches(raw).toList();
      if (matches.isEmpty) continue;
      final content = raw
          .replaceAll(_lrcTime, '')
          .replaceAll(_lrcWord, '')
          .replaceAll(_lrcMeta, '')
          .replaceAll(_lrcInvisible, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (content.isEmpty) continue;
      for (final m in matches) {
        final minutes = int.parse(m.group(1)!);
        final seconds = int.parse(m.group(2)!);
        final frac = m.group(3);
        final ms = frac == null
            ? 0
            : int.parse(frac.padRight(3, '0').substring(0, 3));
        final line = LyricLine(
          Duration(minutes: minutes, seconds: seconds, milliseconds: ms),
          content,
        );
        // Algunas letras traen la traducción en el mismo instante que la
        // frase original. Si guardábamos las dos, el resaltado saltaba a la
        // traducción y parecía que la letra iba desfasada. Nos quedamos con
        // la primera línea de cada instante.
        if (seenTimes.add(line.time.inMilliseconds)) lines.add(line);
      }
    }
    lines.sort((a, b) => a.time.compareTo(b.time));
    return lines;
  }

  Lyrics? _readCache(String id) {
    final file = _cacheFile(id);
    if (file == null || !file.existsSync()) return null;
    try {
      final json = jsonDecode(file.readAsStringSync());
      if (json is! Map) return null;
      return Lyrics.fromJson(Map<String, dynamic>.from(json));
    } catch (_) {
      return null;
    }
  }

  void _writeCache(String id, Lyrics lyrics) {
    final file = _cacheFile(id);
    if (file == null) return;
    try {
      file.writeAsStringSync(jsonEncode(lyrics.toJson()));
    } catch (_) {}
  }
}
