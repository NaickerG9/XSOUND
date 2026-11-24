import 'dart:async';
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
  PlayerService({required this.youtube, required this.library, this.handler})
    : player =
          handler?.player ??
          AudioPlayer(
            audioPipeline: AudioPipeline(
              androidAudioEffects: [XSoundAudioHandler.equalizer],
            ),
          ) {
    _userVolume = library.volume;
    handler?.onNext = () => unawaited(next());
    handler?.onPrevious = () => unawaited(previous());
    handler?.onStop = () => unawaited(pause());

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
        // El progreso se publica como mucho 4 veces por segundo: suficiente
        // para que la barra se vea fluida y mucho más barato que reconstruir
        // en cada evento del reproductor.
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - _lastProgressAt < 240) return;
        _lastProgressAt = now;
        if (progress.value != p) progress.value = p;
      }),
    );
    _subs.add(
      player.playbackEventStream.listen(
        (_) {},
        onError: (Object e, StackTrace st) {
          // No pisamos un aviso de "sin conexión" ya mostrado por una carga.
          errorMessage ??= _friendlyError(e);
          notifyListeners();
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

  List<Track> get queue => List.unmodifiable(_queue);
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
    final prevQueue = List<Track>.of(_queue);
    final prevIndex = _index;
    final prevHistory = List<int>.of(_history);
    final prevLabel = _contextLabel;
    final wasPlaying = player.playing;

    _switching = true;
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
  Future<bool> _loadCurrent({bool autoplay = true}) async {
    final track = current;
    if (track == null) return false;
    final token = ++_loadToken;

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
          : AudioSource.uri(await youtube.streamUri(track.id), tag: item);
      if (token != _loadToken) return false;
      await player.setAudioSource(source);
      if (token != _loadToken) return false;
      handler?.setItem(item);
      _startFadeIn();
      library.addRecent(track);
      if (autoplay) {
        unawaited(
          player.play().catchError((Object e) {
            errorMessage = _friendlyError(e);
            notifyListeners();
          }),
        );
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
    if (library.eqEnabled) unawaited(applyEqualizer());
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
      await player.pause();
    } else {
      if (player.processingState == ProcessingState.completed) {
        await player.seek(Duration.zero);
      }
      if (player.audioSource == null) {
        await _loadCurrent();
      }
      // Si el volumen quedó bajo por un fundido, lo devolvemos antes de sonar.
      if (_fade < 1 && !library.crossfade) {
        _fade = 1;
        await _applyVolume();
      }
      unawaited(
        player.play().catchError((Object e) {
          errorMessage = _friendlyError(e);
          notifyListeners();
        }),
      );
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
    await player.pause();
    notifyListeners();
  }

  Future<void> stop() async {
    await player.stop();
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
        if (await _loadIndex(candidate)) {
          if (from >= 0) {
            _history.add(from);
            if (_history.length > 80) _history.removeAt(0);
          }
          return;
        }
      }

      if (tried.isEmpty) {
        if (_loop == LoopMode.all && _queue.isNotEmpty) {
          if (await _loadIndex(0)) return;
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
    if (index == _index && player.audioSource != null) {
      await player.seek(Duration.zero);
      _startFadeIn();
      unawaited(player.play());
      return true;
    }
    final prev = _index;
    _index = index;
    notifyListeners();
    final ok = await _loadCurrent();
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
        if (await _loadIndex(candidate)) {
          if (_history.isNotEmpty && _history.last == candidate) {
            _history.removeLast();
          }
          return;
        }
      }
    } finally {
      _switching = false;
    }
  }

  Future<void> seek(Duration position) => player.seek(position);

  double _userVolume = 0.9;
  double _fade = 1.0;
  Timer? _fadeTimer;
  Timer? _fadeSafety;
  bool _fadingOut = false;
  bool _prefetchedNext = false;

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

  /// Crossfade: baja el volumen al final y lo sube al empezar la siguiente.
  /// (just_audio usa un solo reproductor para que la notificación siga
  /// controlando la música, así que es un fundido encadenado, no dos pistas
  /// sonando a la vez.)
  void _updateCrossfade(Duration position) {
    if (!library.crossfade) {
      if (_fade != 1) {
        _fade = 1;
        unawaited(_applyVolume());
      }
      return;
    }
    // Mientras dura el fundido de entrada no tocamos el volumen.
    if (_fadeTimer != null && !_fadingOut) return;
    final duration = player.duration;
    if (duration == null || duration.inMilliseconds <= 0) return;
    final fadeMs = library.crossfadeSeconds * 1000;
    if (fadeMs <= 0) return;
    final remaining = (duration - position).inMilliseconds;

    if (!_prefetchedNext && remaining <= fadeMs + 4000) {
      _prefetchedNext = true;
      unawaited(_prefetchNext());
    }

    if (remaining > 0 && remaining <= fadeMs) {
      _fadingOut = true;
      _fade = (remaining / fadeMs).clamp(0.0, 1.0);
      unawaited(_applyVolume());
    } else if (remaining > fadeMs && _fadingOut) {
      _fadingOut = false;
      _fade = 1;
      unawaited(_applyVolume());
    }
  }

  /// Deja preparada la URL de la siguiente canción para que el cambio sea
  /// inmediato (lo lento de YouTube es resolver el audio).
  Future<void> _prefetchNext() async {
    if (_shuffle) return;
    final index = _index + 1;
    if (index < 0 || index >= _queue.length) return;
    final track = _queue[index];
    if (library.localFileOf(track.id) != null) return;
    try {
      await youtube.streamUri(track.id);
    } catch (_) {}
  }

  /// Nunca dejamos el volumen a cero esperando un evento que puede no llegar.
  /// El fundido arranca de inmediato y tiene una red de seguridad.
  void _startFadeIn() {
    _fadeTimer?.cancel();
    _fadeSafety?.cancel();
    _fadingOut = false;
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

  Future<void> applyEqualizer() async {
    try {
      await equalizer.setEnabled(library.eqEnabled);
      if (!library.eqEnabled) return;
      final params = await equalizerParameters();
      if (params == null) return;
      final gains = library.eqGains;
      for (var i = 0; i < params.bands.length && i < gains.length; i++) {
        try {
          await params.bands[i].setGain(gains[i]);
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> setEqEnabled(bool value) async {
    library.setEqEnabled(value);
    try {
      await equalizer.setEnabled(value);
      if (value) await applyEqualizer();
    } catch (_) {}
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
    final from = _index;
    unawaited(
      _loadIndex(queueIndex).then((ok) {
        _switching = false;
        if (ok && from >= 0) _history.add(from);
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
    if (_queue.isEmpty || _advancing || _switching) return;
    // Temporizador "al terminar la canción": paramos aquí y no avanzamos.
    if (_sleepAtTrackEnd) {
      _sleepAtTrackEnd = false;
      notifyListeners();
      unawaited(_sleepNow());
      return;
    }
    _advancing = true;
    // Cortamos cualquier fundido pendiente: la siguiente debe sonar ya.
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _fadeSafety?.cancel();
    _fade = 1;
    unawaited(_applyVolume());
    unawaited(
      next(userInitiated: false).whenComplete(() {
        _advancing = false;
      }),
    );
  }

  void clearError() {
    errorMessage = null;
  }

  String _friendlyError(Object e) {
    final text = e.toString();
    if (text.contains('SocketException') || text.contains('Connection')) {
      return 'Sin conexión a internet';
    }
    if (text.contains('403'))
      return 'YouTube rechazó la reproducción, intenta otra canción';
    if (text.contains('404')) return 'Audio no disponible';
    if (kDebugMode) return text;
    return 'No se pudo reproducir esta canción';
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    _fadeTimer?.cancel();
    _fadeSafety?.cancel();
    _sleepTimer?.cancel();
    progress.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    if (handler == null) player.dispose();
    super.dispose();
  }
}
