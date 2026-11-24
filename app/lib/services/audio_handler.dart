import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// Servicio de audio en segundo plano de XSOUND.
///
/// A diferencia de `just_audio_background` (que solo mostraba play/pausa
/// porque cada canción se cargaba como una fuente suelta), este handler
/// publica siempre los controles anterior / pausa / siguiente, y avisa a
/// [PlayerService] cuando se pulsan desde la notificación, los auriculares
/// o la pantalla de bloqueo.
class XSoundAudioHandler extends BaseAudioHandler {
  XSoundAudioHandler() {
    player.playbackEventStream.listen(
      (event) => _broadcast(event),
      onError: (Object e, StackTrace st) {
        if (kDebugMode) debugPrint('Error de reproducción: $e\n$st');
      },
    );
    player.processingStateStream.listen((_) => _broadcast());
    player.playingStream.listen((_) => _broadcast());
  }

  /// Reproductor real (también lo usa la interfaz).
  final AudioPlayer player = AudioPlayer(
    audioPipeline: AudioPipeline(
      androidAudioEffects: [equalizer, loudnessEnhancer],
    ),
  );

  /// Efectos nativos de Android. En otras plataformas no se activan.
  static final AndroidEqualizer equalizer = AndroidEqualizer();
  static final AndroidLoudnessEnhancer loudnessEnhancer =
      AndroidLoudnessEnhancer();

  VoidCallback? onNext;
  VoidCallback? onPrevious;
  VoidCallback? onStop;

  void setItem(MediaItem item) {
    mediaItem.add(item);
    queue.add(<MediaItem>[item]);
    _broadcast();
  }

  void _broadcast([PlaybackEvent? event]) {
    final state = player.processingState;
    final playing = player.playing;
    final controls = <MediaControl>[
      MediaControl.skipToPrevious,
      if (playing) MediaControl.pause else MediaControl.play,
      MediaControl.skipToNext,
    ];
    playbackState.add(
      playbackState.value.copyWith(
        controls: controls,
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (state) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: playing && state != ProcessingState.completed,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
        queueIndex: 0,
      ),
    );
  }

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> skipToNext() async => onNext?.call();

  @override
  Future<void> skipToPrevious() async => onPrevious?.call();

  @override
  Future<void> stop() async {
    onStop?.call();
    await player.pause();
    await player.seek(Duration.zero);
    _broadcast();
  }

  Future<void> disposeHandler() async {
    await player.dispose();
  }
}
