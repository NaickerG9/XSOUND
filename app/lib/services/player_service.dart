import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../core/device_tweaks.dart';
import '../models/track.dart';
import 'audio_handler.dart';
import 'library_store.dart';
import 'youtube_service.dart';

/// Reproductor de XSOUND.
///
/// Resuelve el audio en YouTube o usa el archivo local si la canción ya está
/// descargada. La cola, el historial y los fundidos viven aquí; la
/// notificación habla con este servicio a través de [XSoundAudioHandler].
class PlayerService extends ChangeNotifier {
  /// AVFoundation (iOS) es más estricto que OkHttp con las URLs de audio de
  /// YouTube: necesita el referer y un User-Agent de navegador móvil.
  static Map<String, String> get _streamHeaders => Platform.isIOS
      ? const {
          'User-Agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
          'Referer': 'https://www.youtube.com/',
          'Origin': 'https://www.youtube.com',
        }
      : const {'Referer': 'https://www.youtube.com/'};

  PlayerService({required this.youtube, required this.library, this.handler})
    : player =
          handler?.player ??
          AudioPlayer(
            audioPipeline: AudioPipeline(
              androidAudioEffects: [
                XSoundAudioHandler.equalizer,
                XSoundAudioHandler.loudnessEnhancer,
              ],
            ),
          ) {
    _userVolume = library.volume;
    handler?.onNext = () => unawaited(next());
    handler?.onPrevious = () => unawaited(previous());
    handler?.onStop = () => unawaited(pause());

    // Tiempo de escucha real por artista. Diez segundos por tick: suficiente
    // para las horas del Inicio sin reconstruir la interfaz a cada instante.
    _listenTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      final track = current;
      if (track != null && player.playing) {
        library.addListeningTime(track, 10);
        // La memoria de escucha se guarda cada 30 s: suficiente para no
        // perder el punto si el teléfono cierra la app y barato en disco.
        _resumeTicks++;
        if (_resumeTicks % 3 == 0) _saveResumePoint();
      }
    });

    _subs.add(
      player.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed) {
          _onCompleted();
        }
        // Los eventos de buffering llegan muchas veces por segundo y hacen
        // reconstruir media app sin que nada visible cambie: solo avisamos
        // cuando de verdad cambia algo.
        final playing = state.playing;
        final processing = state.processingState;
        if (playing != _lastNotifiedPlaying ||
            processing != _lastNotifiedProcessing) {
          _lastNotifiedPlaying = playing;
          _lastNotifiedProcessing = processing;
          notifyListeners();
        }
      }),
    );
    _subs.add(
      player.positionStream.listen((p) {
        if (p > Duration.zero) _watchdog?.cancel();
        _updateCrossfade(p);
        // El progreso se publica hasta 8 veces por segundo: la barra se mueve
        // sin tirones en pantallas de 60 Hz sin reconstruir toda la interfaz.
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - _lastProgressAt < 120) return;
        _lastProgressAt = now;
        if (progress.value != p) progress.value = p;
      }),
    );
    _subs.add(
      player.playbackEventStream.listen(
        (_) {},
        onError: (Object e, StackTrace st) {
          // En iOS un fallo de AVPlayer suele significar que la URL de
          // YouTube caducó. Se reintenta una vez con una URL nueva antes de
          // enseñar el error.
          _handlePlaybackError(e);
        },
      ),
    );
  }

  final YouTubeService youtube;
  final LibraryStore library;
  final XSoundAudioHandler? handler;

  final AudioPlayer player;
  final List<StreamSubscription> _subs = [];

  final List<Track> _queue = [];
  int _index = -1;
  bool _shuffle = false;
  LoopMode _loop = LoopMode.off;
  String _contextLabel = 'XSOUND';
  final List<int> _history = [];
  String? errorMessage;
  bool _loading = false;
  Timer? _watchdog;
  Timer? _listenTimer;
  int _resumeTicks = 0;
  String? _retriedTrackId;

  List<Track> get queue => List.unmodifiable(_queue);
  bool get isPlaying => player.playing;

  /// Agrega una canción al final de la cola (usado por Jukebox/sesiones).
  Future<void> addToQueue(Track track) async {
    if (track.id.isEmpty) return;
    final wasEmpty = _queue.isEmpty || current == null;
    _queue.add(track);
    notifyListeners();
    if (wasEmpty) {
      await playQueue(List<Track>.from(_queue), startIndex: _queue.length - 1, contextLabel: 'Jukebox');
      return;
    }
    unawaited(_fillRadio());
  }
  int get index => _index;
  bool get shuffle => _shuffle;
  LoopMode get loopMode => _loop;
  bool get loading => _loading;
  String get contextLabel => _contextLabel;
  bool get hasTrack => current != null;

  Track? get current {
    if (_index < 0 || _index >= _queue.length) return null;
    return _queue[_index];
  }

  /// Progreso de la canción actual, actualizado ~4 veces por segundo.
  final ValueNotifier<Duration> progress = ValueNotifier(Duration.zero);
  int _lastProgressAt = 0;
  bool? _lastNotifiedPlaying;
  ProcessingState? _lastNotifiedProcessing;

  bool isCurrent(Track track) => current?.id == track.id;

  /// Guarda (o borra, si está al principio o al final) el punto de escucha de
  /// la canción actual. Es la base de la memoria de escucha.
  void _saveResumePoint({bool notify = false}) {
    final track = current;
    if (track == null || track.id.isEmpty) return;
    final position = player.position.inSeconds;
    final total = player.duration?.inSeconds ?? track.duration;
    final nearEnd = total > 0 && position >= total - 20;
    if (position < 15 || nearEnd) {
      library.clearResumePoint(track.id, notify: notify);
      return;
    }
    library.saveResumePoint(track, position, notify: notify);
  }

  // -------------------------------------------------------------- reproducción
  Future<void> playTrack(
    Track track, {
    List<Track>? context,
    String? contextLabel,
  }) async {
    if (current?.id == track.id) {
      await togglePlayPause();
      return;
    }
    final list = (context == null || context.isEmpty) ? [track] : context;
    var start = list.indexWhere((t) => t.id == track.id);
    if (start < 0) start = 0;
    await playQueue(list, startIndex: start, contextLabel: contextLabel);
  }

  Future<void> playQueue(
    List<Track> tracks, {
    int startIndex = 0,
    String? contextLabel,
  }) async {
    if (tracks.isEmpty) return;
    // Guardamos dónde iba la canción anterior antes de cambiar de cola.
    _saveResumePoint();
    final prevQueue = List<Track>.of(_queue);
    final prevIndex = _index;
    final prevHistory = List<int>.of(_history);
    final prevLabel = _contextLabel;
    final wasPlaying = player.playing;

    _switching = true;
    // Cambiar de cola a mitad de un fundido dejaría el reproductor de salida
    // sonando con la canción anterior: lo cerramos primero.
    await _abortCrossfade();
    _queue
      ..clear()
      ..addAll(tracks);
    _index = startIndex.clamp(0, _queue.length - 1);
    _history.clear();
    _radioExhausted = false;
    if (contextLabel != null) _contextLabel = contextLabel;
    notifyListeners();

    final ok = await _loadCurrent(autoplay: true);
    _switching = false;
    if (!ok && prevIndex >= 0 && prevIndex < prevQueue.length) {
      _queue
        ..clear()
        ..addAll(prevQueue);
      _index = prevIndex;
      _history
        ..clear()
        ..addAll(prevHistory);
      _contextLabel = prevLabel;
      notifyListeners();
      // La canción anterior sigue cargada: si estaba sonando, que siga.
      if (wasPlaying && player.audioSource != null) {
        unawaited(player.play());
      }
    }
  }

  /// Carga la canción actual. Devuelve false si no se pudo.
  Future<bool> _loadCurrent({
    bool autoplay = true,
    bool allowResume = true,
  }) async {
    final track = current;
    if (track == null) return false;
    if (_crossfading) await _abortCrossfade();
    final token = ++_loadToken;
    _retriedTrackId = null;

    // Sin conexión solo se pueden reproducir las descargas. Si el vigilante
    // cree que no hay red, comprobamos una vez antes de rendirnos: así un
    // falso positivo no bloquea una canción que sí se puede escuchar.
    final local = library.localFileOf(track.id);
    if (local == null && library.offlineMode) {
      _offlineError(track);
      return false;
    }
    if (local == null && !youtube.online) {
      final reachable = await youtube.quickReachable();
      if (!reachable) {
        _offlineError(track);
        return false;
      }
    }

    _loading = true;
    errorMessage = null;
    notifyListeners();
    try {
      final item = _mediaItemFor(track);
      final source = local != null
          ? AudioSource.file(local.path, tag: item)
          : AudioSource.uri(
              await youtube.streamUri(track.id),
              headers: _streamHeaders,
              tag: item,
            );
      if (token != _loadToken) return false;
      await player.setAudioSource(source);
      if (token != _loadToken) return false;
      handler?.setItem(item);
      // Memoria de escucha: si esta canción se quedó a medias, seguimos desde
      // ese punto. Al avanzar de canción automáticamente no se reanuda.
      if (allowResume && library.resumeEnabled) {
        final saved = library.resumeSecondsFor(track.id);
        if (saved != null && saved >= 15) {
          final total = player.duration?.inSeconds ?? track.duration;
          if (total <= 0 || saved < total - 15) {
            await player.seek(Duration(seconds: saved));
          } else {
            library.clearResumePoint(track.id);
          }
        }
      }
      _startFadeIn();
      library.addRecent(track);
      if (autoplay) {
        unawaited(player.play().catchError(_handlePlaybackError));
      }
    } catch (e) {
      if (token != _loadToken) return false;
      errorMessage = _friendlyError(e);
      _loading = false;
      notifyListeners();
      return false;
    }
    _loading = false;
    notifyListeners();
    _startWatchdog(track);
    // Una sola canción (por ejemplo desde Buscar): encolamos parecidas para
    // que la música no se corte al terminar.
    if (_queue.length == 1) unawaited(_fillRadio());
    if (library.eqEnabled || library.spatialAudio) {
      unawaited(applySpatialAudio());
    }
    return true;
  }

  MediaItem _mediaItemFor(Track track) {
    final cover = library.coverFileOf(track.id);
    return MediaItem(
      id: track.id,
      title: track.title,
      artist: track.cleanArtist,
      album: 'XSOUND',
      artUri: cover != null
          ? Uri.file(cover.path)
          : (track.thumbnail.isNotEmpty ? Uri.tryParse(track.thumbnail) : null),
      duration: track.duration > 0 ? Duration(seconds: track.duration) : null,
    );
  }

  /// Si en unos segundos el audio no arrancó, avisamos al usuario.
  void _startWatchdog(Track track) {
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 9), () {
      if (current?.id != track.id) return;
      if (player.position > Duration.zero) return;
      if ((player.duration ?? Duration.zero) > Duration.zero) return;
      if (player.processingState == ProcessingState.ready ||
          player.processingState == ProcessingState.buffering) {
        return;
      }
      errorMessage =
          'No se pudo reproducir "${track.title}". '
          'Revisa tu conexión a internet.';
      notifyListeners();
    });
  }

  void _offlineError(Track track) {
    errorMessage = library.offlineMode
        ? 'Sin conexión: "${track.title}" no está descargada. '
              'Desactiva el modo sin conexión para escucharla.'
        : 'Sin conexión a internet: "${track.title}" no está descargada.';
    _loading = false;
    notifyListeners();
  }

  Future<void> togglePlayPause() async {
    if (current == null) return;
    if (player.playing) {
      // Si se pausa en mitad de un fundido, lo cerramos: dejar el temporizador
      // corriendo en segundo plano cambiaba el volumen y la canción "actual"
      // mientras estaba en pausa.
      _saveResumePoint(notify: true);
      await _abortCrossfade();
      await player.pause();
      await _outgoing?.pause();
    } else {
      if (player.processingState == ProcessingState.completed) {
        await player.seek(Duration.zero);
      }
      if (player.audioSource == null) {
        await _loadCurrent();
      }
      // Si el volumen quedó bajo por un fundido, lo devolvemos antes de sonar.
      if (_fade < 1 && _crossfadeTimer == null && _fadeTimer == null) {
        _fade = 1;
        await _applyVolume();
      }
      unawaited(player.play().catchError(_handlePlaybackError));
    }
    notifyListeners();
  }

  Future<void> play() async {
    if (current == null) return;
    if (player.processingState == ProcessingState.completed) {
      await player.seek(Duration.zero);
    }
    unawaited(player.play());
    notifyListeners();
  }

  Future<void> pause() async {
    _saveResumePoint(notify: true);
    await player.pause();
    notifyListeners();
  }

  Future<void> stop() async {
    _saveResumePoint(notify: true);
    await _abortCrossfade();
    await player.stop();
    await _outgoing?.pause();
    await _outgoing?.clearAudioSources();
    notifyListeners();
  }

  bool _switching = false;
  bool _advancing = false;
  int _loadToken = 0;
  bool _extendingRadio = false;
  bool _radioExhausted = false;

  /// Rellena la cola con canciones parecidas cuando estás escuchando una sola
  /// canción (por ejemplo al tocarla en Buscar), como la radio de Spotify.
  Future<bool> _fillRadio({bool force = false}) async {
    if (_extendingRadio) return false;
    if (!library.autoplayRadio) return false;
    if (library.offlineMode || !youtube.online) return false;
    if (_radioExhausted && !force) return false;
    final seed = current;
    if (seed == null) return false;
    if (!force && _queue.length > 2) return false;

    _extendingRadio = true;
    try {
      final seeds = <Track>[
        seed,
        ...library.recents,
        ...library.liked,
        ...library.downloadedTracks,
      ];
      final more = await youtube.tasteRadio(
        seeds: seeds,
        exclude: _queue.map((t) => t.id).toSet(),
        limit: force ? 18 : 22,
      );
      if (more.isEmpty) {
        _radioExhausted = true;
        return false;
      }
      _queue.addAll(more);
      _radioExhausted = false;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    } finally {
      _extendingRadio = false;
    }
  }

  /// Pasa a la siguiente canción. Si una no se puede cargar, prueba con la
  /// que viene en vez de quedarse muda o volver a la anterior.
  Future<void> next({bool userInitiated = true}) async {
    if (_queue.isEmpty || _switching) return;
    _saveResumePoint();
    _switching = true;
    try {
      if (_loop == LoopMode.one && !userInitiated) {
        await player.seek(Duration.zero);
        _startFadeIn();
        unawaited(player.play());
        return;
      }
      final from = _index;
      final tried = <int>{};
      var triedRadio = false;
      while (true) {
        final candidate = _pickNext(tried);
        if (candidate == null) {
          // Se acabó la cola: pedimos más canciones parecidas y seguimos.
          if (!triedRadio) {
            triedRadio = true;
            if (await _fillRadio(force: true)) continue;
          }
          break;
        }
        tried.add(candidate);
        if (await _playIndex(candidate)) return;
      }

      if (tried.isEmpty) {
        if (_loop == LoopMode.all && _queue.isNotEmpty) {
          if (await _playIndex(0)) return;
        }
        await player.pause();
        return;
      }

      // Ninguna de las siguientes se pudo cargar: recuperamos la actual.
      if (from >= 0 && from < _queue.length) {
        _index = from;
        notifyListeners();
        if (!await _loadCurrent(autoplay: true)) {
          await player.pause();
        }
      }
    } finally {
      _switching = false;
    }
  }

  Future<bool> _loadIndex(int index) async {
    if (index < 0 || index >= _queue.length) return false;
    if (_crossfading) await _abortCrossfade();
    if (index == _index && player.audioSource != null) {
      await player.seek(Duration.zero);
      _startFadeIn();
      unawaited(player.play());
      return true;
    }
    final prev = _index;
    _index = index;
    notifyListeners();
    final ok = await _loadCurrent(allowResume: false);
    if (!ok) {
      _index = prev;
      notifyListeners();
    }
    return ok;
  }

  int? _pickNext([Set<int>? exclude]) {
    final n = _queue.length;
    if (n == 0) return null;
    if (_shuffle && n > 1) {
      final options = <int>[
        for (var i = 0; i < n; i++)
          if (i != _index && !(exclude?.contains(i) ?? false)) i,
      ];
      if (options.isEmpty) return null;
      return options[Random().nextInt(options.length)];
    }
    for (var step = 1; step <= n; step++) {
      var i = _index + step;
      if (i < n) {
        if (!(exclude?.contains(i) ?? false)) return i;
      } else if (_loop == LoopMode.all) {
        i = i % n;
        if (!(exclude?.contains(i) ?? false)) return i;
      } else {
        break;
      }
    }
    return null;
  }

  Future<void> previous() async {
    if (_queue.isEmpty || _switching) return;
    _saveResumePoint();
    if (player.position.inSeconds > 3) {
      await player.seek(Duration.zero);
      return;
    }
    _switching = true;
    try {
      final candidates = <int>[];
      if (_history.isNotEmpty) candidates.add(_history.last);
      if (_index - 1 >= 0) {
        candidates.add(_index - 1);
      } else if (_loop == LoopMode.all) {
        candidates.add(_queue.length - 1);
      }
      for (final candidate in candidates.toSet()) {
        if (candidate == _index) continue;
        final cameFromHistory =
            _history.isNotEmpty && _history.last == candidate;
        if (await _playIndex(candidate)) {
          // _playIndex acaba de añadir la canción de la que venimos: quitamos
          // esa entrada nueva y conservamos el historial anterior.
          if (cameFromHistory && _history.length >= 2) {
            _history.removeAt(_history.length - 2);
          }
          return;
        }
      }
    } finally {
      _switching = false;
    }
  }

  Future<void> seek(Duration position) async {
    // Buscar dentro de la canción cancela el fundido: si no, el temporizador
    // seguía subiendo el volumen de la pista nueva y la anterior se quedaba
    // sonando por detrás.
    await _abortCrossfade();
    _crossfadeArmed = false;
    await player.seek(position);
    final duration = player.duration;
    final fadeMs = library.crossfadeSeconds * 1000;
    if (duration != null &&
        duration.inMilliseconds - position.inMilliseconds > fadeMs + 1500) {
      // Al alejarnos del final volvemos a permitir la precarga de la siguiente.
      _prefetchedNext = false;
    }
  }

  double _userVolume = 0.9;
  double _fade = 1.0;
  Timer? _fadeTimer;
  Timer? _fadeSafety;

  // Crossfade real: el reproductor principal entra con la canción nueva
  // mientras este segundo reproductor termina la anterior.
  AudioPlayer? _outgoing;
  Timer? _crossfadeTimer;
  int _crossfadeToken = 0;
  bool _crossfading = false;
  bool _crossfadeArmed = false;
  bool _prefetchedNext = false;
  final Map<String, AudioSource> _prefetchedSources = {};

  Future<void> setVolume(double value) async {
    _userVolume = value.clamp(0.0, 1.0);
    await _applyVolume();
  }

  Future<void> _applyVolume() async {
    try {
      await player.setVolume((_userVolume * _fade).clamp(0.0, 1.0));
    } catch (_) {}
  }

  // ----------------------------------------------------- temporizador de sueño
  Timer? _sleepTimer;
  DateTime? _sleepEndsAt;
  bool _sleepAtTrackEnd = false;

  bool get sleepActive => _sleepTimer != null || _sleepAtTrackEnd;
  DateTime? get sleepEndsAt => _sleepEndsAt;
  bool get sleepAtTrackEnd => _sleepAtTrackEnd;

  /// Minutos que faltan (redondeados hacia arriba), o null si no está activo.
  int? get sleepRemainingMinutes {
    final end = _sleepEndsAt;
    if (end == null) return _sleepAtTrackEnd ? 0 : null;
    final left = end.difference(DateTime.now()).inSeconds;
    return left <= 0 ? 0 : (left / 60).ceil();
  }

  /// Apaga la música dentro de [duration] con un fundido suave.
  void startSleepTimer(Duration duration) {
    cancelSleepTimer(notify: false);
    _sleepEndsAt = DateTime.now().add(duration);
    _sleepTimer = Timer(duration, () => unawaited(_sleepNow()));
    notifyListeners();
  }

  /// Apaga la música cuando termine la canción que está sonando.
  void sleepAfterTrack() {
    cancelSleepTimer(notify: false);
    _sleepAtTrackEnd = true;
    notifyListeners();
  }

  void cancelSleepTimer({bool notify = true}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEndsAt = null;
    _sleepAtTrackEnd = false;
    if (notify) notifyListeners();
  }

  Future<void> _sleepNow() async {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEndsAt = null;
    _sleepAtTrackEnd = false;
    notifyListeners();
    try {
      // Fundido de salida de un segundo y medio para no cortar en seco.
      final base = _userVolume;
      for (var i = 24; i >= 0; i--) {
        await player.setVolume((base * i / 24).clamp(0.0, 1.0));
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
      await pause();
      await _applyVolume();
    } catch (_) {}
  }

  /// Crossfade real: la canción nueva entra antes de que termine la anterior.
  /// Dos reproductores suenan a la vez con rampas de volumen opuestas.
  void _updateCrossfade(Duration position) {
    // Durante un fundido manda el temporizador de _crossfadeTo: si aquí
    // pusiéramos _fade a 1, la canción nueva podría sonar a tope antes de
    // tiempo y se oiría un salto de volumen.
    if (_crossfading) return;
    if (!library.crossfade || !player.playing) {
      if (_fade != 1) {
        _fade = 1;
        unawaited(_applyVolume());
      }
      _crossfadeArmed = false;
      return;
    }
    final duration = player.duration;
    if (duration == null || duration.inMilliseconds <= 0) return;
    final fadeMs = library.crossfadeSeconds * 1000;
    if (fadeMs <= 0) return;
    final remaining = (duration - position).inMilliseconds;
    // Las canciones muy cortas no dan tiempo a un fundido limpio: en esas
    // pasamos de canción al terminar, sin solapar dos audios.
    final tooShort = duration.inMilliseconds < fadeMs + 8000;
    if (tooShort) {
      _crossfadeArmed = false;
      return;
    }

    if (!_prefetchedNext && remaining <= fadeMs + 6000) {
      _prefetchedNext = true;
      unawaited(_prefetchNext());
    }

    // No arrancamos el fundido en los primeros segundos (por ejemplo al
    // reanudar una canción que ya estaba casi al final).
    if (remaining > fadeMs + 1500 || position.inMilliseconds < 4000) {
      _crossfadeArmed = false;
    } else if (remaining > 0 && remaining <= fadeMs && !_crossfadeArmed) {
      _crossfadeArmed = true;
      unawaited(_startAutoCrossfade());
    }
  }

  /// Resuelve la fuente de audio de una canción y la recuerda unos segundos.
  /// La resolución de YouTube es lo que más tarda en un cambio de canción.
  Future<AudioSource> _sourceFor(Track track) async {
    final local = library.localFileOf(track.id);
    if (local != null) {
      return AudioSource.file(local.path, tag: _mediaItemFor(track));
    }
    final cached = _prefetchedSources[track.id];
    if (cached != null) return cached;
    final uri = await youtube.streamUri(track.id);
    final source = AudioSource.uri(
      uri,
      headers: _streamHeaders,
      tag: _mediaItemFor(track),
    );
    _prefetchedSources[track.id] = source;
    if (_prefetchedSources.length > 8) {
      _prefetchedSources.remove(_prefetchedSources.keys.first);
    }
    return source;
  }

  /// Deja preparada la fuente de la siguiente canción para que el cambio sea
  /// inmediato (lo lento de YouTube es resolver el audio).
  Future<void> _prefetchNext() async {
    final index = _index + 1;
    if (index < 0 || index >= _queue.length) return;
    try {
      await _sourceFor(_queue[index]);
    } catch (_) {}
  }

  /// Cuando quedan tan solo unos segundos, adelantamos la canción siguiente.
  Future<void> _startAutoCrossfade() async {
    if (_crossfading) return;
    // Se arma antes de resolver la URL: si la canción termina mientras tanto,
    // _onCompleted no debe adelantar también.
    _crossfading = true;
    final token = _crossfadeToken;
    var index = _pickNext();
    if (index == null && await _fillRadio(force: true)) {
      index = _pickNext();
    }
    if (index == null || index >= _queue.length) {
      _crossfading = false;
      return;
    }
    final playingId = current?.id;
    try {
      final source = await _sourceFor(_queue[index]);
      // Si el usuario pulsó "siguiente" mientras se resolvía la URL, su
      // fundido manda: no abrimos otro encima.
      if (token != _crossfadeToken) return;
      if (current?.id != playingId || !library.crossfade) {
        _crossfading = false;
        return;
      }
      await _crossfadeTo(index, source);
    } catch (e) {
      _crossfading = false;
      errorMessage = _friendlyError(e);
      notifyListeners();
    }
  }

  /// Navegación manual con fundido: misma rampa que la automática.
  Future<bool> _playIndex(int index) async {
    if (index < 0 || index >= _queue.length) return false;
    final from = _index;
    late final bool ok;
    if (library.crossfade && player.playing && player.audioSource != null) {
      try {
        final source = await _sourceFor(_queue[index]);
        ok = await _crossfadeTo(index, source);
      } catch (e) {
        errorMessage = _friendlyError(e);
        notifyListeners();
        ok = false;
      }
    } else {
      ok = await _loadIndex(index);
    }
    if (ok && from >= 0 && from != index) {
      _history.add(from);
      if (_history.length > 80) _history.removeAt(0);
    }
    return ok;
  }

  /// Fundido solapado: [source] empieza desde silencio en el reproductor
  /// principal mientras el reproductor de salida baja al mismo ritmo.
  Future<bool> _crossfadeTo(int index, AudioSource source) async {
    if (index < 0 || index >= _queue.length) return false;
    if (!library.crossfade || !player.playing || player.audioSource == null) {
      return _loadIndex(index);
    }

    final token = ++_crossfadeToken;
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _fadeSafety?.cancel();
    _crossfading = true;
    _crossfadeArmed = true;

    final fromIndex = _index;
    final fromSource = player.audioSource!;
    final track = _queue[index];
    final item = _mediaItemFor(track);
    final outgoing = _outgoing ??= AudioPlayer();

    try {
      // Preparamos la pista saliente sin tocar el reproductor principal: así
      // la canción actual sigue sonando hasta el momento exacto del relevo.
      await outgoing.pause();
      await outgoing.clearAudioSources();
      await outgoing.setAudioSource(fromSource);
      final handoffPosition = player.position;
      await outgoing.seek(handoffPosition);
      await outgoing.setVolume((_userVolume * _fade).clamp(0.0, 1.0));
    } catch (_) {
      await _cancelCrossfade(token);
      return _loadIndex(index);
    }
    if (token != _crossfadeToken) return false;

    _index = index;
    // La pista nueva vuelve a necesitar su propia precarga.
    _prefetchedNext = false;
    notifyListeners();
    _fade = 0;
    try {
      // Relevo sin corte: silenciamos la principal, arrancamos la saliente en
      // el mismo punto y solo entonces cargamos la nueva canción en la principal.
      await player.setVolume(0);
      await outgoing.play();
      await player.setAudioSource(source);
    } catch (e) {
      errorMessage = _friendlyError(e);
      try {
        await outgoing.pause();
      } catch (_) {}
      await _cancelCrossfade(token);
      if (fromIndex >= 0) _index = fromIndex;
      notifyListeners();
      if (player.audioSource == null && fromIndex >= 0) {
        unawaited(_loadCurrent());
      }
      return false;
    }
    if (token != _crossfadeToken) return false;

    handler?.setItem(item);
    library.addRecent(track);
    _loading = false;
    unawaited(player.play().catchError(_handlePlaybackError));

    final ms = library.crossfadeSeconds * 1000.0;
    final watch = Stopwatch()..start();
    _crossfadeTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (token != _crossfadeToken) {
        timer.cancel();
        return;
      }
      final t = (watch.elapsedMilliseconds / ms).clamp(0.0, 1.0);
      _fade = Curves.easeInOutCubic.transform(t);
      unawaited(_applyVolume());
      unawaited(
        outgoing.setVolume((_userVolume * (1 - _fade)).clamp(0.0, 1.0)),
      );
      if (t >= 1) {
        timer.cancel();
        _crossfadeTimer = null;
        unawaited(_finishCrossfade(token));
      }
    });
    if (_queue.length == 1) unawaited(_fillRadio());
    if (library.eqEnabled || library.spatialAudio) {
      unawaited(applySpatialAudio());
    }
    return true;
  }

  Future<void> _finishCrossfade(int token) async {
    if (token != _crossfadeToken) return;
    _crossfading = false;
    _crossfadeArmed = false;
    // Sin esto, tras el primer fundido _prefetchedNext se quedaba en true y
    // las canciones siguientes nunca se precargaban.
    _prefetchedNext = false;
    _fade = 1;
    await _applyVolume();
    try {
      await _outgoing?.pause();
      await _outgoing?.clearAudioSources();
    } catch (_) {}
    notifyListeners();
  }

  /// Corta un fundido en curso y deja el reproductor principal a volumen
  /// normal. Se usa al pausar, buscar, cambiar de cola o parar.
  Future<void> _abortCrossfade() async {
    if (!_crossfading && _crossfadeTimer == null) return;
    _crossfadeToken++;
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    _crossfading = false;
    _crossfadeArmed = false;
    _fade = 1;
    await _applyVolume();
    try {
      await _outgoing?.pause();
      await _outgoing?.clearAudioSources();
    } catch (_) {}
  }

  Future<void> _cancelCrossfade(int token) async {
    if (token != _crossfadeToken) return;
    _crossfadeToken++;
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    _crossfading = false;
    _crossfadeArmed = false;
    _fade = 1;
    await _applyVolume();
    try {
      await _outgoing?.pause();
      await _outgoing?.clearAudioSources();
    } catch (_) {}
  }

  /// Fundido de entrada cuando no hay solapamiento (crossfade apagado).
  /// Nunca dejamos el volumen a cero esperando un evento que puede no llegar.
  void _startFadeIn() {
    _fadeTimer?.cancel();
    _fadeSafety?.cancel();
    _prefetchedNext = false;
    if (!library.crossfade || library.crossfadeSeconds <= 0) {
      _fade = 1;
      unawaited(_applyVolume());
      return;
    }
    _fade = 0.25;
    unawaited(_applyVolume());
    final ms = min(library.crossfadeSeconds * 1000, 900);
    final watch = Stopwatch()..start();
    _fadeTimer = Timer.periodic(const Duration(milliseconds: 60), (timer) {
      final t = (watch.elapsedMilliseconds / ms).clamp(0.0, 1.0);
      _fade = 0.25 + 0.75 * Curves.easeOut.transform(t);
      unawaited(_applyVolume());
      if (t >= 1) {
        timer.cancel();
        _fadeTimer = null;
        _fade = 1;
        unawaited(_applyVolume());
      }
    });
    _fadeSafety = Timer(Duration(milliseconds: ms + 800), () {
      if (_fade >= 1) return;
      _fadeTimer?.cancel();
      _fadeTimer = null;
      _fade = 1;
      unawaited(_applyVolume());
    });
  }

  // -------------------------------------------------------------- ecualizador
  AndroidEqualizer get equalizer => XSoundAudioHandler.equalizer;

  Future<AndroidEqualizerParameters?> equalizerParameters() async {
    try {
      return await equalizer.parameters.timeout(const Duration(seconds: 4));
    } catch (_) {
      return null;
    }
  }

  /// Curva suave de "espacial": realza graves y presencia sin distorsionar.
  /// Se usa cuando el ecualizador del usuario está apagado.
  static const List<double> _spatialGains = [3.0, 1.5, 0.0, -0.5, 2.0];

  Future<void> applyEqualizer() async {
    try {
      final useEq = library.eqEnabled || library.spatialAudio;
      await equalizer.setEnabled(useEq);
      if (!useEq) return;
      final params = await equalizerParameters();
      if (params == null) return;
      final gains = library.eqEnabled ? library.eqGains : _spatialGains;
      for (var i = 0; i < params.bands.length && i < gains.length; i++) {
        try {
          await params.bands[i].setGain(gains[i]);
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Audio espacial/potente usando los efectos nativos de Android:
  /// realce de sonoridad + curva de graves y presencia. Viene dentro de la
  /// APK, no hay que descargar ni instalar nada.
  Future<void> applySpatialAudio() async {
    try {
      final enhancer = XSoundAudioHandler.loudnessEnhancer;
      await enhancer.setEnabled(library.spatialAudio);
      if (library.spatialAudio) {
        await enhancer.setTargetGain(2.2);
      }
      await applyEqualizer();
    } catch (_) {}
  }

  Future<void> setSpatialAudio(bool value) async {
    library.setSpatialAudio(value);
    await applySpatialAudio();
    notifyListeners();
  }

  Future<void> setEqEnabled(bool value) async {
    library.setEqEnabled(value);
    await applyEqualizer();
  }

  Future<void> setEqGain(int index, double gain) async {
    library.setEqGain(index, gain);
    try {
      final params = await equalizerParameters();
      if (params != null && index < params.bands.length) {
        await params.bands[index].setGain(gain);
      }
    } catch (_) {}
  }

  Future<void> setEqPreset(List<double> gains) async {
    library.setEqGains(gains);
    await applyEqualizer();
  }

  // -------------------------------------------------------------- salida audio
  Future<void> applyAudioRoute() async {
    try {
      final speaker = library.audioRoute == 'speaker';
      await DeviceTweaks.setSpeaker(speaker);
    } catch (_) {}
  }

  Future<void> setAudioRoute(String route) async {
    library.setAudioRoute(route);
    await DeviceTweaks.setSpeaker(route == 'speaker');
  }

  // -------------------------------------------------------------- cola
  void toggleShuffle() {
    _shuffle = !_shuffle;
    _history.clear();
    notifyListeners();
  }

  void cycleLoop() {
    _loop = switch (_loop) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };
    notifyListeners();
  }

  void jumpTo(int queueIndex) {
    if (queueIndex < 0 || queueIndex >= _queue.length) return;
    if (_switching) return;
    _switching = true;
    unawaited(
      _playIndex(queueIndex).whenComplete(() {
        _switching = false;
      }),
    );
  }

  void removeFromQueue(Track track) {
    final i = _queue.indexWhere((t) => t.id == track.id);
    if (i == -1) return;
    _queue.removeAt(i);
    if (i < _index) {
      _index--;
    } else if (i == _index) {
      if (_queue.isEmpty) {
        _index = -1;
        unawaited(player.stop());
      } else {
        _index = i.clamp(0, _queue.length - 1);
        unawaited(_loadCurrent());
      }
    }
    notifyListeners();
  }

  void setContextLabel(String label) {
    _contextLabel = label;
    notifyListeners();
  }

  void _onCompleted() {
    if (_queue.isEmpty || _advancing || _switching || _crossfading) return;
    // Temporizador "al terminar la canción": paramos aquí y no avanzamos.
    if (_sleepAtTrackEnd) {
      _sleepAtTrackEnd = false;
      notifyListeners();
      unawaited(_sleepNow());
      return;
    }
    _advancing = true;
    // La canción terminó: ya no hay nada que retomar de ella.
    final finished = current;
    if (finished != null) {
      library.clearResumePoint(finished.id, notify: true);
    }
    // Cortamos cualquier fundido pendiente: la siguiente debe sonar ya.
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _fadeSafety?.cancel();
    _fade = 1;
    _prefetchedNext = false;
    unawaited(_applyVolume());
    unawaited(
      next(userInitiated: false).whenComplete(() {
        _advancing = false;
      }),
    );
  }

  /// AVFoundation en iOS suele fallar porque la URL de YouTube ya caducó.
  /// Probamos una vez con una URL nueva antes de mostrar el aviso de error.
  void _handlePlaybackError(Object e) {
    final track = current;
    if (!kIsWeb &&
        Platform.isIOS &&
        track != null &&
        _retriedTrackId != track.id &&
        player.audioSource != null) {
      _retriedTrackId = track.id;
      unawaited(_retryCurrent(track));
      return;
    }
    if (kDebugMode) debugPrint('Error de reproducción: $e');
    // No pisamos un aviso de "sin conexión" ya mostrado por una carga.
    errorMessage ??= _friendlyError(e);
    notifyListeners();
  }

  Future<void> _retryCurrent(Track track) async {
    final token = _loadToken;
    try {
      youtube.invalidateStream(track.id);
      final item = _mediaItemFor(track);
      final local = library.localFileOf(track.id);
      final source = local != null
          ? AudioSource.file(local.path, tag: item)
          : AudioSource.uri(
              await youtube.streamUri(track.id),
              headers: _streamHeaders,
              tag: item,
            );
      if (token != _loadToken || current?.id != track.id) return;
      await player.setAudioSource(source);
      await player.seek(Duration.zero);
      errorMessage = null;
      notifyListeners();
      await player.play();
    } on Object catch (e) {
      if (token != _loadToken) return;
      errorMessage = _friendlyError(e);
      notifyListeners();
    }
  }

  void clearError() {
    errorMessage = null;
  }

  String _friendlyError(Object e) {
    final text = e.toString();
    if (text.contains('SocketException') || text.contains('Connection')) {
      return 'Sin conexión a internet';
    }
    if (text.contains('403')) {
      return 'YouTube rechazó la reproducción, intenta otra canción';
    }
    if (text.contains('404')) return 'Audio no disponible';
    // En iPhone el error de AVFoundation no trae texto útil en la build
    // release; al menos dejamos una pista y la opción de volver a pulsar.
    if (text.contains('AVFoundation') ||
        text.contains('OSStatus') ||
        text.contains('AVPlayerItem')) {
      return 'El iPhone no pudo abrir el audio. Vuelve a pulsar para reintentar.';
    }
    if (text.contains('YouTubeException') ||
        text.contains('YouTubeAudioException')) {
      final message = text.split(':').skip(1).join(':').trim();
      if (message.isNotEmpty && message.length < 120) return message;
    }
    if (kDebugMode) return text;
    return 'No se pudo reproducir esta canción. Vuelve a pulsar para reintentar.';
  }

  @override
  void dispose() {
    _saveResumePoint();
    _watchdog?.cancel();
    _listenTimer?.cancel();
    _fadeTimer?.cancel();
    _fadeSafety?.cancel();
    _crossfadeTimer?.cancel();
    _sleepTimer?.cancel();
    unawaited(_outgoing?.dispose());
    progress.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    if (handler == null) player.dispose();
    super.dispose();
  }
}
