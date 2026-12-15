import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

import '../core/artists.dart';
import '../models/collection.dart';
import '../models/track.dart';

/// Resumen de escuchas de un artista, calculado en el teléfono.
class ArtistStat {
  const ArtistStat({
    required this.key,
    required this.name,
    required this.seconds,
    required this.track,
    required this.songCount,
  });

  final String key;
  final String name;
  final int seconds;
  final Track track;
  final int songCount;

  String get timeLabel {
    if (seconds >= 3600) {
      final h = seconds ~/ 3600;
      final m = (seconds % 3600) ~/ 60;
      return m > 0 ? '$h h $m min' : '$h h';
    }
    final m = seconds ~/ 60;
    if (m >= 1) return '$m min';
    return 'menos de 1 min';
  }
}

/// Punto de escucha guardado de una canción. Sirve para la memoria de
/// escucha: al volver a una canción, sigue donde la dejaste.
class ResumePoint {
  const ResumePoint({
    required this.track,
    required this.seconds,
    required this.updatedAt,
  });

  final Track track;
  final int seconds;
  final int updatedAt;
}

/// Guarda en disco: me gusta, descargas, historial y ajustes.
/// Todo en JSON para que sea simple, rapido y funcione en Android y Linux.
class LibraryStore extends ChangeNotifier {
  LibraryStore();

  Directory? _root;
  File? _stateFile;
  File? _collectionsFile;
  Timer? _saveTimer;

  final List<Track> _liked = [];
  final List<Track> _recents = [];
  final List<String> _searches = [];
  final List<MusicCollection> _collections = [];
  final Map<String, DownloadInfo> _downloads = {};
  final Map<String, String> _localPaths = {};
  final Map<String, double> _lyricOffsets = {};
  final Map<String, int> _artistSeconds = {};
  final Map<String, String> _artistNames = {};
  final Map<String, Track> _artistTracks = {};
  final Map<String, int> _coverVersions = {};
  final Set<String> _customCovers = {};
  final Set<String> _followedArtists = {};
  int _listenTicks = 0;
  int _coins = 0;
  int _christmasGiftYear = 0;
  bool _resumeEnabled = true;
  final Map<String, ResumePoint> _resume = {};

  bool _ready = false;
  bool _autoDownloadOnLike = true;
  bool _dataSaver = false;
  bool _offlineMode = false;
  bool _offlineAuto = false;
  bool _crossfade = false;
  bool _spatialAudio = false;
  bool _eqEnabled = false;
  bool _autoplayRadio = true;
  int _crossfadeSeconds = 4;
  double _volume = 0.9;
  String _iconVariant = 'classic';
  bool _matteMode = false;
  String _audioRoute = 'auto';
  int _lastNotifiedBuild = 0;
  int _lastSeenBuild = 0;
  bool _travelModeEnabled = false;
  List<String> _travelArtists = const [];
  List<double> _eqGains = const [0, 0, 0, 0, 0];

  static const travelPlaylistId = 'xsound-travel-mode';

  bool get ready => _ready;
  bool get autoDownloadOnLike => _autoDownloadOnLike;
  bool get dataSaver => _dataSaver;
  bool get offlineMode => _offlineMode;

  /// El modo sin conexión lo activó la propia app al arrancar sin red (no el
  /// usuario). Se puede quitar solo cuando vuelve la conexión.
  bool get offlineAuto => _offlineAuto;
  bool get crossfade => _crossfade;
  bool get spatialAudio => _spatialAudio;
  bool get eqEnabled => _eqEnabled;
  bool get autoplayRadio => _autoplayRadio;
  int get crossfadeSeconds => _crossfadeSeconds;
  double get volume => _volume;
  String get iconVariant => _iconVariant;
  bool get matteMode => _matteMode;
  String get audioRoute => _audioRoute;

  /// Último build por el que ya se avisó, para no repetir la notificación.
  int get lastNotifiedBuild => _lastNotifiedBuild;

  /// Último build cuya pantalla de bienvenida ya se mostró.
  int get lastSeenBuild => _lastSeenBuild;

  bool get travelModeEnabled => _travelModeEnabled;
  List<String> get travelArtists => List.unmodifiable(_travelArtists);
  bool get travelModeReady => _travelArtists.length >= 4;
  MusicCollection? get travelPlaylist => collectionById(travelPlaylistId);

  /// Monedas locales de XSOUND. Empiezan en 0 y todavía no se gastan: el
  /// regalo de Navidad y las futuras recompensas se guardan aquí.
  int get coins => _coins;

  /// Año en el que ya se reclamó el regalo navideño.
  int get christmasGiftYear => _christmasGiftYear;

  bool christmasGiftClaimed(int year) => _christmasGiftYear >= year;

  /// Suma monedas y guarda el cambio. Devuelve el saldo nuevo.
  int addCoins(int amount) {
    if (amount == 0) return _coins;
    _coins = (_coins + amount).clamp(0, 1 << 30);
    _scheduleSave();
    notifyListeners();
    return _coins;
  }

  /// Entrega el regalo de Navidad una sola vez por año. Devuelve false si ya
  /// estaba reclamado, para no duplicar monedas al reabrir la app.
  bool claimChristmasGift(int year, {int amount = 365}) {
    if (_christmasGiftYear >= year) return false;
    _christmasGiftYear = year;
    _coins = (_coins + amount).clamp(0, 1 << 30);
    _scheduleSave();
    notifyListeners();
    return true;
  }

  // ------------------------------------------------------ memoria de escucha
  /// Recuerda el punto exacto de cada canción para retomarla luego. Se puede
  /// desactivar: al apagarla se olvidan los puntos guardados.
  bool get resumeEnabled => _resumeEnabled;

  void setResumeEnabled(bool value) {
    if (_resumeEnabled == value) return;
    _resumeEnabled = value;
    if (!value) _resume.clear();
    _scheduleSave();
    notifyListeners();
  }

  /// Solo la última canción escuchada tiene punto de reanudación.
  int? resumeSecondsFor(String id) {
    final last = _latestResume();
    if (last == null || last.track.id != id) return null;
    return last.seconds;
  }

  bool hasResume(String id) {
    final last = _latestResume();
    return last != null && last.track.id == id;
  }

  ResumePoint? _latestResume() {
    if (_resume.isEmpty) return null;
    return _resume.values.reduce((a, b) => a.updatedAt >= b.updatedAt ? a : b);
  }

  /// Punto más reciente: solo la última canción escuchada. Antes se guardaban
  /// varias y al reproducir cualquiera se retomaba donde quedó, lo cual era
  /// molesto; ahora "Continúa donde lo dejaste" es solo la última.
  List<ResumePoint> get resumePoints {
    if (_resume.isEmpty) return const [];
    final last = _resume.values.reduce(
      (a, b) => a.updatedAt >= b.updatedAt ? a : b,
    );
    return List.unmodifiable([last]);
  }

  /// Guarda el punto de escucha de la ÚLTIMA canción. No avisa a la interfaz
  /// por defecto: esto se llama cada pocos segundos mientras suena la música y
  /// reconstruir toda la app en cada tick haría daño en equipos viejos.
  void saveResumePoint(Track track, int seconds, {bool notify = false}) {
    if (!_resumeEnabled || track.id.isEmpty || seconds < 10) return;
    final previous = _resume[track.id];
    if (previous != null &&
        previous.seconds == seconds &&
        previous.track.title == track.title &&
        _resume.length == 1) {
      return;
    }
    final isNew = previous == null || _resume.length != 1;
    // Solo conservamos la última canción escuchada.
    _resume
      ..clear()
      ..[track.id] = ResumePoint(
        track: track,
        seconds: seconds,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
    _metaCache[track.id] = track;
    _scheduleSave();
    // La primera vez (o cuando cambia la canción) avisamos para que Inicio se
    // actualice; las actualizaciones periódicas se guardan en silencio.
    if (notify || isNew) notifyListeners();
  }

  void clearResumePoint(String id, {bool notify = false}) {
    final removed = _resume.remove(id) != null;
    if (!removed) return;
    _scheduleSave();
    if (notify) notifyListeners();
  }

  List<double> get eqGains => List.unmodifiable(_eqGains);

  /// Playlists y álbumes guardados.
  List<MusicCollection> get collections => List.unmodifiable(_collections);
  List<MusicCollection> get playlists =>
      _collections.where((c) => !c.isAlbum).toList();
  List<MusicCollection> get albums =>
      _collections.where((c) => c.isAlbum).toList();

  MusicCollection? collectionById(String id) {
    for (final c in _collections) {
      if (c.id == id) return c;
    }
    return null;
  }

  List<Track> get liked => List.unmodifiable(_liked);
  List<Track> get recents => List.unmodifiable(_recents);

  List<Track> get downloadedTracks {
    final tracks = _downloads.entries
        .where((e) => e.value.isDone)
        .map((e) => trackById(e.key))
        .whereType<Track>()
        .toList();
    tracks.sort((a, b) {
      final da = _downloads[a.id]?.sizeBytes ?? 0;
      final db = _downloads[b.id]?.sizeBytes ?? 0;
      return db.compareTo(da);
    });
    return tracks;
  }

  int get downloadsCount => downloadedTracks.length;

  int get downloadsSize => _downloads.values
      .where((d) => d.isDone)
      .fold(0, (sum, d) => sum + (d.sizeBytes ?? 0));

  List<Track> get allKnown {
    final map = <String, Track>{};
    for (final t in _recents) {
      map[t.id] = t;
    }
    for (final t in _liked) {
      map[t.id] = t;
    }
    for (final id in _downloads.keys) {
      final t = trackById(id);
      if (t != null) map[id] = t;
    }
    return map.values.toList();
  }

  /// Clave estable del artista: "Bad Bunny - Topic" y "Bad Bunny" son el mismo.
  static String artistKey(String value) {
    var name = value.toLowerCase().trim();
    name = name.replaceAll(
      RegExp(
        r'\s*(?:feat\.?|featuring|ft\.?|with)\s+.*$',
        caseSensitive: false,
      ),
      '',
    );
    return KnownArtists.normalize(name);
  }

  /// Cuenta el tiempo de escucha de [track] para su artista. Lo llama el
  /// reproductor con un contador periódico, así que es barato y no depende de
  /// eventos de posición que llegan muchas veces por segundo.
  void addListeningTime(Track track, int seconds) {
    if (seconds <= 0) return;
    final key = artistKey(track.cleanArtist);
    if (key.isEmpty) return;
    _artistSeconds[key] = (_artistSeconds[key] ?? 0) + seconds;
    _artistNames[key] = track.cleanArtist;
    _artistTracks[key] = track;
    // Guardamos como mucho una vez por minuto: no queremos escribir el JSON
    // cada vez que el contador hace ruido.
    final saveTick = ++_listenTicks % 6 == 0;
    if (saveTick) {
      _scheduleSave();
      // Solo notificamos una vez por minuto: Inicio no necesita el tiempo al
      // segundo y esto evita repintar estantes enteros cada diez segundos.
      notifyListeners();
    }
  }

  int secondsForArtist(String name) => _artistSeconds[artistKey(name)] ?? 0;

  bool isFollowing(String name) => _followedArtists.contains(artistKey(name));

  bool toggleFollow(String name) {
    final key = artistKey(name);
    if (key.isEmpty) return false;
    final following = _followedArtists.add(key);
    if (!following) _followedArtists.remove(key);
    _scheduleSave();
    notifyListeners();
    return following;
  }

  /// Artistas ordenados por tiempo real de escucha, con una canción que sirve
  /// de imagen y enlace a su perfil.
  List<ArtistStat> get topArtists {
    final known = allKnown;
    final byKey = <String, Track>{};
    final counts = <String, int>{};
    for (final track in known) {
      final key = artistKey(track.cleanArtist);
      if (key.isEmpty) continue;
      byKey.putIfAbsent(key, () => track);
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final stats = <ArtistStat>[];
    _artistSeconds.forEach((key, seconds) {
      final track = byKey[key] ?? _artistTracks[key];
      if (seconds <= 0) return;
      final name = _artistNames[key] ?? track?.cleanArtist ?? '';
      if (name.isEmpty && track == null) return;
      stats.add(
        ArtistStat(
          key: key,
          name: name.isNotEmpty ? name : track!.cleanArtist,
          seconds: seconds,
          track:
              track ??
              Track(
                id: '',
                title: name,
                artist: name,
                thumbnail: '',
                duration: 0,
              ),
          songCount: counts[key] ?? 0,
        ),
      );
    });
    stats.sort((a, b) => b.seconds.compareTo(a.seconds));
    return stats;
  }

  ArtistStat? get topArtist {
    final list = topArtists;
    return list.isEmpty ? null : list.first;
  }

  Track? trackById(String id) {
    for (final t in _liked) {
      if (t.id == id) return t;
    }
    for (final t in _recents) {
      if (t.id == id) return t;
    }
    final cached = _metaCache[id];
    return cached;
  }

  final Map<String, Track> _metaCache = {};

  // ------------------------------------------------------------- arranque
  Future<void> init() async {
    _root = Directory(
      '${(await getApplicationSupportDirectory()).path}/xsound',
    );
    await _root!.create(recursive: true);
    await Directory('${_root!.path}/media').create(recursive: true);
    await Directory('${_root!.path}/covers').create(recursive: true);
    await Directory('${_root!.path}/lyrics').create(recursive: true);
    _stateFile = File('${_root!.path}/state.json');
    _collectionsFile = File('${_root!.path}/collections.json');

    final rawState = await _readJsonWithBackup(_stateFile!);
    if (rawState is Map) {
      try {
        final data = Map<String, dynamic>.from(rawState);
        _autoDownloadOnLike = data['autoDownloadOnLike'] as bool? ?? true;
        _dataSaver = data['dataSaver'] as bool? ?? false;
        _offlineMode = data['offlineMode'] as bool? ?? false;
        _offlineAuto = data['offlineAuto'] as bool? ?? false;
        _crossfade = data['crossfade'] as bool? ?? false;
        _spatialAudio = data['spatialAudio'] as bool? ?? false;
        _crossfadeSeconds = (data['crossfadeSeconds'] as num?)?.toInt() ?? 4;
        final offsets = data['lyricOffsets'];
        if (offsets is Map) {
          for (final entry in offsets.entries) {
            if (entry.value is num) {
              _lyricOffsets['${entry.key}'] = (entry.value as num).toDouble();
            }
          }
        }
        _volume = (data['volume'] as num?)?.toDouble() ?? 0.9;
        _eqEnabled = data['eqEnabled'] as bool? ?? false;
        _autoplayRadio = data['autoplayRadio'] as bool? ?? true;
        _iconVariant = data['iconVariant'] as String? ?? 'classic';
        _matteMode = data['matteMode'] as bool? ?? false;
        _audioRoute = data['audioRoute'] as String? ?? 'auto';
        _lastNotifiedBuild = (data['lastNotifiedBuild'] as num?)?.toInt() ?? 0;
        _lastSeenBuild = (data['lastSeenBuild'] as num?)?.toInt() ?? 0;
        _travelModeEnabled = data['travelModeEnabled'] as bool? ?? false;
        final travelArtists = data['travelArtists'];
        if (travelArtists is List) {
          _travelArtists = travelArtists
              .whereType<String>()
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
        }
        _coins = (data['coins'] as num?)?.toInt() ?? 0;
        _christmasGiftYear = (data['christmasGiftYear'] as num?)?.toInt() ?? 0;
        _resumeEnabled = data['resumeEnabled'] as bool? ?? true;
        final resume = data['resume'];
        if (resume is Map) {
          resume.forEach((key, value) {
            if (key is! String || value is! Map) return;
            final meta = value['track'];
            final seconds = (value['seconds'] as num?)?.toInt() ?? 0;
            if (meta is! Map || seconds < 10) return;
            try {
              final track = Track.fromJson(Map<String, dynamic>.from(meta));
              _resume[key] = ResumePoint(
                track: track,
                seconds: seconds,
                updatedAt: (value['at'] as num?)?.toInt() ?? 0,
              );
              _metaCache[key] = track;
            } catch (_) {}
          });
        }
        // Migra estados viejos: antes se guardaban varias canciones; ahora solo
        // vale la última escuchada.
        if (_resume.length > 1) {
          final last = _resume.values.reduce(
            (a, b) => a.updatedAt >= b.updatedAt ? a : b,
          );
          _resume
            ..clear()
            ..[last.track.id] = last;
        }
        final gains = data['eqGains'];
        if (gains is List && gains.isNotEmpty) {
          _eqGains = gains.map((g) => (g as num).toDouble()).toList();
        }
        for (final item in (data['searches'] as List? ?? const [])) {
          if (item is String && item.trim().isNotEmpty) _searches.add(item);
        }
        for (final item in (data['liked'] as List? ?? const [])) {
          if (item is Map) {
            _liked.add(Track.fromJson(Map<String, dynamic>.from(item)));
          }
        }
        for (final item in (data['recents'] as List? ?? const [])) {
          if (item is Map) {
            _recents.add(Track.fromJson(Map<String, dynamic>.from(item)));
          }
        }
        final dl = data['downloads'] as Map? ?? const {};
        dl.forEach((key, value) {
          if (value is! Map) return;
          final path = value['path'] as String?;
          if (path == null) return;
          final file = File(path);
          if (!file.existsSync()) return;
          _localPaths[key.toString()] = path;
          _downloads[key.toString()] = DownloadInfo(
            status: DownloadStatus.done,
            progress: 1,
            path: path,
            sizeBytes: (value['size'] as num?)?.toInt() ?? file.lengthSync(),
          );
          final meta = value['track'];
          if (meta is Map) {
            _metaCache[key.toString()] = Track.fromJson(
              Map<String, dynamic>.from(meta),
            );
          }
        });
        final seconds = data['artistSeconds'];
        if (seconds is Map) {
          seconds.forEach((key, value) {
            if (key is String && value is num) {
              _artistSeconds[key] = value.toInt();
            }
          });
        }
        final names = data['artistNames'];
        if (names is Map) {
          names.forEach((key, value) {
            if (key is String && value is String) _artistNames[key] = value;
          });
        }
        final artistTracks = data['artistTracks'];
        if (artistTracks is Map) {
          artistTracks.forEach((key, value) {
            if (key is String && value is Map) {
              try {
                _artistTracks[key] = Track.fromJson(
                  Map<String, dynamic>.from(value),
                );
              } catch (_) {}
            }
          });
        }
        final covers = data['customCovers'];
        if (covers is List) {
          for (final value in covers) {
            if (value is String && value.isNotEmpty) _customCovers.add(value);
          }
        }
        final followed = data['followedArtists'];
        if (followed is List) {
          for (final value in followed) {
            if (value is String && value.isNotEmpty) {
              _followedArtists.add(value);
            }
          }
        }
      } catch (e, st) {
        debugPrint('No se pudo restaurar el estado local: $e\n$st');
      }
    }

    await _loadCollections();

    _ready = true;
    notifyListeners();
  }

  Directory? get rootDir => _root;

  Future<void> _loadCollections() async {
    final file = _collectionsFile;
    if (file == null) return;
    final raw = await _readJsonWithBackup(file);
    if (raw is! Map) return;
    try {
      for (final item in (raw['collections'] as List? ?? const [])) {
        if (item is! Map) continue;
        final collection = MusicCollection.fromJson(
          Map<String, dynamic>.from(item),
        );
        _collections.add(collection);
        for (final t in collection.tracks) {
          _metaCache[t.id] = t;
        }
      }
      final travelIndex = _collections.indexWhere((c) => c.id == travelPlaylistId);
      if (travelIndex > 0) {
        final travel = _collections.removeAt(travelIndex);
        _collections.insert(0, travel);
      }
    } catch (e, st) {
      debugPrint('No se pudieron cargar las colecciones: $e\n$st');
    }
  }

  // ------------------------------------------------------------- ajustes
  void setAutoDownload(bool value) {
    _autoDownloadOnLike = value;
    _scheduleSave();
    notifyListeners();
  }

  /// Ahorro de datos: solo afecta al audio que se reproduce en streaming.
  /// Las canciones ya descargadas se siguen escuchando a su calidad completa.
  void setDataSaver(bool value) {
    _dataSaver = value;
    _scheduleSave();
    notifyListeners();
  }

  void setOfflineMode(bool value, {bool auto = false}) {
    _offlineMode = value;
    _offlineAuto = value && auto;
    _scheduleSave();
    notifyListeners();
  }

  void setAutoplayRadio(bool value) {
    _autoplayRadio = value;
    _scheduleSave();
    notifyListeners();
  }

  void setVolume(double value) {
    _volume = value.clamp(0.0, 1.0);
    _scheduleSave();
  }

  void setCrossfade(bool value) {
    _crossfade = value;
    _scheduleSave();
    notifyListeners();
  }

  void setSpatialAudio(bool value) {
    _spatialAudio = value;
    _scheduleSave();
    notifyListeners();
  }

  /// Desplazamiento de la letra de una canción, en segundos.
  /// Positivo = la letra se retrasa (va detrás del audio).
  double lyricOffset(String trackId) => _lyricOffsets[trackId] ?? 0;

  void setLyricOffset(String trackId, double seconds) {
    final value = seconds.clamp(-5.0, 5.0);
    if (_lyricOffsets[trackId] == value) return;
    _lyricOffsets[trackId] = value;
    _scheduleSave();
    notifyListeners();
  }

  void setCrossfadeSeconds(int seconds) {
    _crossfadeSeconds = seconds.clamp(1, 12);
    _scheduleSave();
    notifyListeners();
  }

  // ------------------------------------------------------------- busquedas
  List<String> get recentSearches => List.unmodifiable(_searches);

  void addSearch(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    _searches.removeWhere((s) => s.toLowerCase() == q.toLowerCase());
    _searches.insert(0, q);
    if (_searches.length > 12) _searches.removeRange(12, _searches.length);
    _scheduleSave();
    notifyListeners();
  }

  void removeSearch(String query) {
    _searches.removeWhere((s) => s == query);
    _scheduleSave();
    notifyListeners();
  }

  void clearSearches() {
    _searches.clear();
    _scheduleSave();
    notifyListeners();
  }

  // ------------------------------------------------------------- aspecto
  void setIconVariant(String value) {
    _iconVariant = value;
    _scheduleSave();
    notifyListeners();
  }

  /// Fondo negro sólido, sin blur ambiental; el acento sigue al icono activo.
  void setMatteMode(bool value) {
    _matteMode = value;
    _scheduleSave();
    notifyListeners();
  }

  void setAudioRoute(String value) {
    _audioRoute = value;
    _scheduleSave();
    notifyListeners();
  }

  void setLastNotifiedBuild(int build) {
    if (_lastNotifiedBuild == build) return;
    _lastNotifiedBuild = build;
    _scheduleSave();
  }

  void markWelcomeSeen(int build) {
    if (build <= 0 || _lastSeenBuild >= build) return;
    _lastSeenBuild = build;
    _scheduleSave();
  }

  void setTravelModeEnabled(bool value) {
    _travelModeEnabled = value;
    if (value) {
      _ensureTravelPlaylist(notify: false);
    }
    _scheduleSave();
    notifyListeners();
  }

  void setTravelArtists(List<String> artists) {
    final clean = <String>[];
    final seen = <String>{};
    for (final name in artists) {
      final trimmed = name.trim();
      final key = artistKey(trimmed);
      if (trimmed.isEmpty || key.isEmpty || !seen.add(key)) continue;
      clean.add(trimmed);
    }
    _travelArtists = List.unmodifiable(clean);
    _scheduleSave();
    notifyListeners();
  }

  /// Crea o actualiza la playlist anclada de Modo Viaje con canciones
  /// descargadas/favoritas/escuchadas que encajan con los artistas elegidos.
  MusicCollection ensureTravelPlaylist({bool regenerate = false}) {
    final playlist = _ensureTravelPlaylist(notify: false);
    if (regenerate || playlist.tracks.isEmpty) {
      final picks = buildTravelPicks(limit: 40);
      playlist.tracks
        ..clear()
        ..addAll(picks);
      if (playlist.description.isEmpty) {
        playlist.description =
            'Tu mezcla para viajar, lista sin conexión.';
      }
    }
    _scheduleSave();
    notifyListeners();
    return playlist;
  }

  MusicCollection _ensureTravelPlaylist({bool notify = true}) {
    final existing = collectionById(travelPlaylistId);
    if (existing != null) {
      existing.name = 'Modo Viaje';
      if (existing.description.isEmpty) {
        existing.description = 'Tu mezcla para viajar, lista sin conexión.';
      }
      return existing;
    }
    final playlist = MusicCollection(
      id: travelPlaylistId,
      name: 'Modo Viaje',
      description: 'Tu mezcla para viajar, lista sin conexión.',
      source: 'local',
      tracks: const [],
    );
    _collections.insert(0, playlist);
    if (notify) {
      _scheduleSave();
      notifyListeners();
    }
    return playlist;
  }

  /// Lista de artistas sugeridos para configurar Modo Viaje (los más oídos).
  List<ArtistStat> travelArtistSuggestions({int limit = 24}) {
    return topArtists.take(limit).toList();
  }

  /// Genera sugerencias locales para Modo Viaje: mezcla tus más escuchadas con
  /// canciones de tus artistas favoritos y afinidad local, sin red.
  List<Track> buildTravelPicks({int limit = 40}) {
    final favKeys = _travelArtists.map(artistKey).toSet();
    final known = allKnown;
    final likedIds = _liked.map((t) => t.id).toSet();
    final downloadedIds = _downloads.keys.where(isDownloaded).toSet();
    final recentIds = _recents.map((t) => t.id).toSet();

    final scored = <String, (Track, double)>{};
    for (final track in known) {
      if (track.id.isEmpty) continue;
      final key = artistKey(track.cleanArtist);
      var score = 0.0;
      if (favKeys.contains(key)) score += 120;
      if (downloadedIds.contains(track.id)) score += 45;
      if (likedIds.contains(track.id)) score += 35;
      if (recentIds.contains(track.id)) score += 20;
      score += (_artistSeconds[key] ?? 0) / 90.0;
      // También entran canciones muy escuchadas aunque no sean del artista
      // favorito, para que la lista se sienta personal y no quede vacía.
      if (score <= 0) continue;
      final prev = scored[track.id];
      if (prev == null || score > prev.$2) {
        scored[track.id] = (track, score);
      }
    }

    final ranked = scored.values.toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));

    // Mezcla con variedad: primero artistas favoritos, luego el resto, en
    // round-robin para no llenar la lista con un solo artista.
    final byArtist = <String, List<Track>>{};
    for (final entry in ranked) {
      final track = entry.$1;
      final key = artistKey(track.cleanArtist);
      (byArtist[key] ??= <Track>[]).add(track);
    }
    final favFirst = <String>[
      ...favKeys.where(byArtist.containsKey),
      ...byArtist.keys.where((k) => !favKeys.contains(k)),
    ];
    final out = <Track>[];
    final seen = <String>{};
    while (out.length < limit) {
      var added = false;
      for (final key in favFirst) {
        final bucket = byArtist[key];
        if (bucket == null || bucket.isEmpty) continue;
        final track = bucket.removeAt(0);
        if (!seen.add(track.id)) continue;
        out.add(track);
        added = true;
        if (out.length >= limit) break;
      }
      if (!added) break;
    }
    return out;
  }

  void setEqEnabled(bool value) {
    _eqEnabled = value;
    _scheduleSave();
    notifyListeners();
  }

  void setEqGain(int index, double gain) {
    final gains = List<double>.of(_eqGains);
    while (gains.length <= index) {
      gains.add(0);
    }
    gains[index] = gain.clamp(-12.0, 12.0);
    _eqGains = gains;
    _scheduleSave();
    // No notificamos: el ecualizador se mueve decenas de veces por segundo y
    // no queremos reconstruir los ajustes enteros mientras arrastras.
  }

  void setEqGains(List<double> gains) {
    _eqGains = gains.map((g) => g.clamp(-12.0, 12.0)).toList();
    _scheduleSave();
    notifyListeners();
  }

  // ------------------------------------------------------------- me gusta
  bool isLiked(String id) => _liked.any((t) => t.id == id);

  bool toggleLike(Track track) {
    final index = _liked.indexWhere((t) => t.id == track.id);
    final likedNow = index == -1;
    if (likedNow) {
      _liked.insert(0, track);
      _metaCache[track.id] = track;
    } else {
      _liked.removeAt(index);
    }
    _scheduleSave();
    notifyListeners();
    return likedNow;
  }

  // ------------------------------------------------------------- historial
  void addRecent(Track track) {
    _recents.removeWhere((t) => t.id == track.id);
    _recents.insert(0, track);
    _metaCache[track.id] = track;
    if (_recents.length > 40) _recents.removeRange(40, _recents.length);
    _scheduleSave();
    notifyListeners();
  }

  // ------------------------------------------------------------- descargas
  DownloadInfo downloadOf(String id) => _downloads[id] ?? const DownloadInfo();

  bool isDownloaded(String id) => _downloads[id]?.isDone ?? false;

  String? localPathOf(String id) => _localPaths[id];

  File? localFileOf(String id) {
    final p = _localPaths[id];
    if (p == null) return null;
    final f = File(p);
    return f.existsSync() ? f : null;
  }

  File? coverFileOf(String id) {
    final root = _root;
    if (root == null) return null;
    final f = File('${root.path}/covers/$id.jpg');
    return f.existsSync() ? f : null;
  }

  /// Carátula original del álbum, guardada aparte de las miniaturas de las
  /// canciones. Así el álbum se ve igual con y sin internet.
  File? albumCoverFileOf(String id) {
    final root = _root;
    if (root == null) return null;
    final f = File('${root.path}/covers/album_${_safeCoverId(id)}.jpg');
    return f.existsSync() ? f : null;
  }

  String albumCoverPath(String id) =>
      '${_root!.path}/covers/album_${_safeCoverId(id)}.jpg';

  int albumCoverVersion(String id) => _coverVersions['album:$id'] ?? 0;

  void notifyAlbumCoverChanged(String id) {
    if (id.isEmpty) return;
    _coverVersions['album:$id'] = albumCoverVersion(id) + 1;
    final file = albumCoverFileOf(id);
    if (file != null) imageCache.evict(FileImage(file));
    notifyListeners();
  }

  static String _safeCoverId(String id) {
    final safe = id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    var hash = 17;
    for (final unit in id.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    final base = safe.length > 44 ? safe.substring(0, 44) : safe;
    return '${base}_$hash';
  }

  /// Preview animado guardado al descargar (si YouTube lo ofrecía).
  File? animatedCoverFileOf(String id) {
    final root = _root;
    if (root == null) return null;
    final f = File('${root.path}/covers/$id.webp');
    return f.existsSync() ? f : null;
  }

  String mediaPath(String id) => '${_root!.path}/media/$id.m4a';

  String coverPath(String id) => '${_root!.path}/covers/$id.jpg';

  String animatedCoverPath(String id) => '${_root!.path}/covers/$id.webp';

  /// Versión de la carátula local. Cambia cada vez que se reemplaza el archivo
  /// para que las imágenes se redibujen aunque la ruta sea la misma.
  int coverVersion(String id) => _coverVersions[id] ?? 0;

  /// true cuando la carátula local la eligió el usuario (no es la miniatura
  /// que se guardó automáticamente al descargar el vídeo).
  bool hasCustomCover(String id) => _customCovers.contains(id);

  /// La portada se escribe en segundo plano: avisamos a la UI para que la
  /// carátula aparezca sin reiniciar la app. [id] permite invalidar la caché
  /// de imagen cuando se sustituye una portada que ya existía.
  void notifyCoversChanged([String? id]) {
    if (id != null && id.isNotEmpty) {
      _coverVersions[id] = coverVersion(id) + 1;
      // FileImage se guarda en caché por ruta; sin esto, copiar otra imagen
      // sobre el mismo .jpg seguía mostrando la antigua.
      final root = _root;
      if (root != null) {
        imageCache.evict(FileImage(File('${root.path}/covers/$id.jpg')));
        imageCache.evict(FileImage(File('${root.path}/covers/$id.webp')));
      }
    }
    notifyListeners();
  }

  /// Descarga la miniatura original de YouTube en [dest]. Devuelve false si
  /// no hay red o la imagen no se pudo leer; nunca lanza.
  Future<bool> _writeThumbnail(Track source, File dest) async {
    final url = source.thumbnail.isNotEmpty
        ? source.thumbnail
        : (source.id.isEmpty
              ? ''
              : 'https://i.ytimg.com/vi/${source.id}/hq720.jpg');
    if (url.isEmpty) return false;
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(Uri.parse(url))).close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return false;
      }
      final bytes = await consolidateHttpClientResponseBytes(response);
      if (bytes.isEmpty) return false;
      await dest.writeAsBytes(bytes, flush: true);
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Usa la portada de [source] como portada de [target]. Sirve para corregir
  /// una carátula descuadrada: si la de origen ya está descargada se copia en
  /// disco; si solo existe en internet, se descarga una vez y queda guardada.
  Future<bool> assignCoverFrom(Track target, Track source) async {
    final root = _root;
    if (root == null || target.id.isEmpty) return false;
    final dir = Directory('${root.path}/covers');
    final dest = File('${dir.path}/${target.id}.jpg');
    final original = coverFileOf(source.id);
    try {
      await dir.create(recursive: true);
      if (original != null) {
        if (original.path != dest.path) await original.copy(dest.path);
      } else {
        if (!await _writeThumbnail(source, dest)) return false;
      }
      // El preview animado anterior ya no corresponde con la portada elegida.
      // Se elimina para que la nueva se vea también en el reproductor.
      final animated = File('${dir.path}/${target.id}.webp');
      if (await animated.exists()) {
        try {
          await animated.delete();
        } catch (_) {}
      }
      _customCovers.add(target.id);
      notifyCoversChanged(target.id);
      _scheduleSave();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Vuelve a la carátula de YouTube: borra la copia local (y el preview
  /// animado) y recupera la miniatura original para que la canción siga
  /// teniendo portada sin conexión.
  Future<void> restoreCover(Track track) async {
    final root = _root;
    if (root == null) return;
    final dir = Directory('${root.path}/covers');
    for (final ext in const ['jpg', 'webp']) {
      final file = File('${dir.path}/${track.id}.$ext');
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
    _customCovers.remove(track.id);
    notifyCoversChanged(track.id);
    if (track.id.isEmpty) return;
    try {
      await dir.create(recursive: true);
      final dest = File('${dir.path}/${track.id}.jpg');
      if (await _writeThumbnail(track, dest)) notifyCoversChanged(track.id);
    } catch (_) {}
    _scheduleSave();
  }

  int _lastDownloadTick = 0;

  void setDownload(Track track, DownloadInfo info) {
    final prev = _downloads[track.id];
    _downloads[track.id] = info;
    _metaCache[track.id] = track;
    if (info.isDone && info.path != null) {
      _localPaths[track.id] = info.path!;
    }

    // El progreso llega decenas de veces por segundo. Notificamos como mucho
    // cada 350 ms (y siempre al empezar, terminar o fallar) para que las
    // listas no se reconstruyan sin parar y la app vaya fluida.
    final important =
        info.isDone ||
        info.status == DownloadStatus.error ||
        prev == null ||
        prev.status != info.status;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (important || now - _lastDownloadTick >= 350) {
      _lastDownloadTick = now;
      notifyListeners();
    }

    if (info.isDone || info.status == DownloadStatus.error) _scheduleSave();
  }

  void registerDownloaded(Track track, String path, int size) {
    _downloads[track.id] = DownloadInfo(
      status: DownloadStatus.done,
      progress: 1,
      path: path,
      sizeBytes: size,
    );
    _localPaths[track.id] = path;
    _metaCache[track.id] = track;
    _saveNow();
    notifyListeners();
  }

  Future<void> removeDownload(Track track, {bool deleteFile = true}) async {
    _downloads.remove(track.id);
    final path = _localPaths.remove(track.id);
    if (deleteFile && path != null) {
      final f = File(path);
      if (await f.exists()) {
        try {
          await f.delete();
        } catch (_) {}
      }
    }
    notifyListeners();
    _scheduleSave();
  }

  Future<void> clearDownloads() async {
    for (final entry in _downloads.entries.toList()) {
      final path = entry.value.path;
      if (path != null) {
        final f = File(path);
        if (await f.exists()) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    }
    _downloads.removeWhere((_, d) => d.status != DownloadStatus.downloading);
    _localPaths.clear();
    notifyListeners();
    _scheduleSave();
  }

  // ------------------------------------------------------------- playlists
  MusicCollection createCollection({
    required String name,
    bool isAlbum = false,
    String artist = '',
    String coverUrl = '',
    String source = 'local',
    List<Track>? tracks,
  }) {
    final id = 'c_${DateTime.now().microsecondsSinceEpoch}';
    final collection = MusicCollection(
      id: id,
      name: name.trim().isEmpty
          ? (isAlbum ? 'Álbum sin nombre' : 'Playlist sin nombre')
          : name.trim(),
      isAlbum: isAlbum,
      artist: artist,
      coverUrl: coverUrl,
      source: source,
      tracks: tracks,
    );
    _collections.insert(0, collection);
    for (final t in collection.tracks) {
      _metaCache[t.id] = t;
    }
    _saveCollections();
    notifyListeners();
    return collection;
  }

  /// Guarda una colección ya armada (por ejemplo, una importada de Spotify).
  MusicCollection saveCollection(MusicCollection collection) {
    final index = _collections.indexWhere((c) => c.id == collection.id);
    if (index == -1) {
      _collections.insert(0, collection);
    } else {
      _collections[index] = collection;
    }
    for (final t in collection.tracks) {
      _metaCache[t.id] = t;
    }
    _saveCollections();
    notifyListeners();
    return collection;
  }

  void renameCollection(String id, String name) {
    final c = collectionById(id);
    if (c == null) return;
    c.name = name.trim().isEmpty ? c.name : name.trim();
    _saveCollections();
    notifyListeners();
  }

  void deleteCollection(String id) {
    _collections.removeWhere((c) => c.id == id);
    _saveCollections();
    notifyListeners();
  }

  bool addToCollection(String id, Track track) {
    final c = collectionById(id);
    if (c == null || c.contains(track.id)) return false;
    c.tracks.add(track);
    _metaCache[track.id] = track;
    _saveCollections();
    notifyListeners();
    return true;
  }

  void removeFromCollection(String id, String trackId) {
    final c = collectionById(id);
    if (c == null) return;
    c.tracks.removeWhere((t) => t.id == trackId);
    _saveCollections();
    notifyListeners();
  }

  void setCollectionTracks(String id, List<Track> tracks) {
    final c = collectionById(id);
    if (c == null) return;
    c.tracks
      ..clear()
      ..addAll(tracks);
    _saveCollections();
    notifyListeners();
  }

  /// Mueve una canción dentro de una playlist. Devuelve false si no se pudo
  /// (lista o canción inexistente, o ya estaba en el extremo).
  bool moveTrackInCollection(
    String collectionId,
    String trackId,
    int newIndex,
  ) {
    final c = collectionById(collectionId);
    if (c == null) return false;
    final from = c.tracks.indexWhere((t) => t.id == trackId);
    if (from < 0) return false;
    final to = newIndex.clamp(0, c.tracks.length - 1);
    if (to == from) return false;
    final track = c.tracks.removeAt(from);
    c.tracks.insert(to, track);
    _saveCollections();
    notifyListeners();
    return true;
  }

  // ------------------------------------------------------------- respaldo
  /// Paquete portable con la biblioteca del usuario: sin cuentas ni nube.
  Map<String, dynamic> exportBackup() => {
    'format': 'xsound-backup',
    'version': 1,
    'device': Platform.isAndroid ? 'Android' : 'iPhone',
    'exportedAt': DateTime.now().toIso8601String(),
    'liked': _liked.map((t) => t.toJson()).toList(),
    'collections': _collections.map((c) => c.toJson()).toList(),
    'searches': _searches.take(20).toList(),
  };

  /// Fusiona un respaldo sin duplicar canciones ni colecciones.
  /// Devuelve cuántas canciones nuevas se añadieron.
  int importBackup(Map<String, dynamic> data) {
    var added = 0;

    final liked = data['liked'];
    if (liked is List) {
      for (final item in liked) {
        if (item is! Map) continue;
        final Track track;
        try {
          track = Track.fromJson(Map<String, dynamic>.from(item));
        } on Object {
          continue;
        }
        if (track.id.isEmpty) continue;
        _metaCache[track.id] = track;
        if (_liked.any((t) => t.id == track.id)) continue;
        _liked.add(track);
        added++;
      }
    }

    final collections = data['collections'];
    if (collections is List) {
      for (final item in collections) {
        if (item is! Map) continue;
        final MusicCollection incoming;
        try {
          incoming = MusicCollection.fromJson(Map<String, dynamic>.from(item));
        } on Object {
          continue;
        }
        if (incoming.id.isEmpty) continue;
        for (final t in incoming.tracks) {
          _metaCache[t.id] = t;
        }
        final existing =
            collectionById(incoming.id) ?? _findSimilarCollection(incoming);
        if (existing == null) {
          _collections.insert(0, incoming);
          added += incoming.tracks.length;
          continue;
        }
        for (final t in incoming.tracks) {
          if (existing.contains(t.id)) continue;
          existing.tracks.add(t);
          added++;
        }
        if (existing.name.trim().isEmpty) existing.name = incoming.name;
        if (existing.coverUrl.isEmpty) existing.coverUrl = incoming.coverUrl;
        if (existing.artist.isEmpty) existing.artist = incoming.artist;
      }
    }

    final searches = data['searches'];
    if (searches is List) {
      for (final item in searches) {
        if (item is! String) continue;
        final q = item.trim();
        if (q.isEmpty || _searches.contains(q)) continue;
        _searches.add(q);
      }
      if (_searches.length > 20) {
        _searches.removeRange(20, _searches.length);
      }
    }

    _scheduleSave();
    _saveCollections();
    notifyListeners();
    return added;
  }

  MusicCollection? _findSimilarCollection(MusicCollection incoming) {
    final name = incoming.name.trim().toLowerCase();
    if (name.isEmpty) return null;
    for (final c in _collections) {
      if (c.isAlbum != incoming.isAlbum) continue;
      if (c.name.trim().toLowerCase() != name) continue;
      if (incoming.source.isNotEmpty && c.source != incoming.source) continue;
      return c;
    }
    return null;
  }

  // ------------------------------------------------------------- persistencia
  /// Lee JSON desde [file] y, si está corrupto o incompleto, intenta el backup
  /// `.bak`. Así una escritura interrumpida (actualización, cierre forzado,
  /// batería) no borra la biblioteca del usuario.
  Future<Object?> _readJsonWithBackup(File file) async {
    Future<Object?> tryRead(File f) async {
      if (!await f.exists()) return null;
      final text = await f.readAsString();
      if (text.trim().isEmpty) return null;
      return jsonDecode(text);
    }

    try {
      final data = await tryRead(file);
      if (data != null) return data;
    } catch (e, st) {
      debugPrint('Estado local corrupto en ${file.path}: $e\n$st');
      try {
        final corrupt = File('${file.path}.corrupt');
        if (await file.exists()) await file.copy(corrupt.path);
      } catch (_) {}
    }

    final backup = File('${file.path}.bak');
    try {
      final data = await tryRead(backup);
      if (data != null) {
        debugPrint('Restaurando estado desde backup: ${backup.path}');
        try {
          await backup.copy(file.path);
        } catch (_) {}
        return data;
      }
    } catch (e, st) {
      debugPrint('Backup corrupto en ${backup.path}: $e\n$st');
    }
    return null;
  }

  /// Escritura atómica: escribe en un temporal, hace backup del anterior y
  /// renombra. Evita que un corte a mitad de escritura deje un JSON vacío.
  Future<void> _atomicWrite(File file, String contents) async {
    final tmp = File('${file.path}.tmp');
    final backup = File('${file.path}.bak');
    try {
      await tmp.writeAsString(contents, flush: true);
      if (await file.exists()) {
        try {
          await file.rename(backup.path);
        } catch (_) {
          try {
            await file.copy(backup.path);
          } catch (_) {}
        }
      }
      await tmp.rename(file.path);
    } catch (e, st) {
      debugPrint('No se pudo guardar ${file.path}: $e\n$st');
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      // Si el archivo principal no quedó, intentamos restaurar el backup.
      try {
        if (!await file.exists() && await backup.exists()) {
          await backup.copy(file.path);
        }
      } catch (_) {}
    }
  }

  void _saveCollections() {
    final file = _collectionsFile;
    if (file == null) return;
    unawaited(
      _atomicWrite(
        file,
        jsonEncode({
          'collections': _collections.map((c) => c.toJson()).toList(),
        }),
      ),
    );
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), _saveNow);
  }

  void _saveNow() {
    final file = _stateFile;
    if (file == null) return;
    final data = {
      'autoDownloadOnLike': _autoDownloadOnLike,
      'dataSaver': _dataSaver,
      'offlineMode': _offlineMode,
      'offlineAuto': _offlineAuto,
      'crossfade': _crossfade,
      'spatialAudio': _spatialAudio,
      'crossfadeSeconds': _crossfadeSeconds,
      'lyricOffsets': _lyricOffsets,
      'volume': _volume,
      'eqEnabled': _eqEnabled,
      'autoplayRadio': _autoplayRadio,
      'eqGains': _eqGains,
      'iconVariant': _iconVariant,
      'matteMode': _matteMode,
      'audioRoute': _audioRoute,
      'lastNotifiedBuild': _lastNotifiedBuild,
      'lastSeenBuild': _lastSeenBuild,
      'travelModeEnabled': _travelModeEnabled,
      'travelArtists': _travelArtists,
      'coins': _coins,
      'christmasGiftYear': _christmasGiftYear,
      'resumeEnabled': _resumeEnabled,
      'resume': {
        for (final e in _resume.entries)
          e.key: {
            'seconds': e.value.seconds,
            'at': e.value.updatedAt,
            'track': e.value.track.toJson(),
          },
      },
      'artistSeconds': _artistSeconds,
      'artistNames': _artistNames,
      'artistTracks': {
        for (final e in _artistTracks.entries) e.key: e.value.toJson(),
      },
      'customCovers': _customCovers.toList(),
      'followedArtists': _followedArtists.toList(),
      'searches': _searches,
      'liked': _liked.map((t) => t.toJson()).toList(),
      'recents': _recents.map((t) => t.toJson()).toList(),
      'downloads': {
        for (final e in _downloads.entries)
          if (e.value.isDone)
            e.key: {
              'path': e.value.path,
              'size': e.value.sizeBytes,
              'track': _metaCache[e.key]?.toJson(),
            },
      },
    };
    unawaited(_atomicWrite(file, jsonEncode(data)));
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _saveNow();
    super.dispose();
  }
}
