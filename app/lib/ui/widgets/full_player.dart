import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/track.dart';
import '../../services/download_manager.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import '../screens/lyrics_page.dart';
import 'ambient.dart';
import 'audio_output.dart';
import 'common.dart';
import 'cover_picker.dart';
import 'queue_sheet.dart';
import 'sleep_timer.dart';
import 'track_menu.dart';

/// Pantalla completa de "reproduciendo" (swipe up desde el mini player).
///
/// Arrastrar hacia abajo la minimiza y deja ver la pestaña que estabas usando,
/// igual que en Spotify. El gesto tiene resistencia al subir.
class FullPlayerPage extends StatefulWidget {
  const FullPlayerPage({super.key, required this.drag});

  /// El arrastre vive en la ruta, no en la página: así mover el reproductor no
  /// reconstruye el contenido (ni el fondo difuminado) en cada frame.
  final ValueNotifier<double> drag;

  static Future<void> open(BuildContext context) {
    final drag = ValueNotifier<double>(0);
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 260),
        // El cierre ya lo anima [_FullPlayerTransition]; la ruta solo espera.
        reverseTransitionDuration: const Duration(milliseconds: 70),
        pageBuilder: (_, _, _) => FullPlayerPage(drag: drag),
        transitionsBuilder: (context, animation, secondary, child) {
          return _FullPlayerTransition(
            animation: animation,
            drag: drag,
            child: child,
          );
        },
      ),
    );
  }

  @override
  State<FullPlayerPage> createState() => _FullPlayerPageState();
}

/// Sheet del reproductor: abre con la animación de la ruta y se arrastra con
/// un [ValueNotifier]. Solo se repintan transform/opacidad; el `child` es la
/// página real y Flutter no la vuelve a construir mientras deslizas.
class _FullPlayerTransition extends StatefulWidget {
  const _FullPlayerTransition({
    required this.animation,
    required this.drag,
    required this.child,
  });

  final Animation<double> animation;
  final ValueNotifier<double> drag;
  final Widget child;

  @override
  State<_FullPlayerTransition> createState() => _FullPlayerTransitionState();
}

class _FullPlayerTransitionState extends State<_FullPlayerTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  double _from = 0;
  double _target = 0;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _motion.addStatusListener((status) {
      if (status != AnimationStatus.completed || !_closing) return;
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
    });
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    // Descarta cualquier asentamiento anterior para que el dedo mande ya.
    _motion.reset();
    _closing = false;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final dy = details.delta.dy;
    final travel = MediaQuery.sizeOf(context).height;
    final delta = dy / travel;
    // Al subir apenas se mueve: la resistencia evita cerrar sin querer.
    final next = dy < 0
        ? max(0.0, widget.drag.value + delta * 0.28)
        : widget.drag.value + delta;
    widget.drag.value = next.clamp(0.0, 1.0);
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    _from = widget.drag.value;
    if (_from > 0.16 || velocity > 700) {
      _target = 1;
      _closing = true;
    } else {
      _target = 0;
      _closing = false;
    }
    _motion.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final travel = MediaQuery.sizeOf(context).height;
    return AnimatedBuilder(
      // Escuchamos la ruta (apertura), el gesto y el asentamiento/cierre sin
      // reconstruir la página: el builder solo ajusta transform y opacidad.
      animation: Listenable.merge([widget.animation, widget.drag, _motion]),
      child: widget.child,
      builder: (context, child) {
        final opening = 1 - widget.animation.value;
        var t = opening > widget.drag.value ? opening : widget.drag.value;
        if (_motion.isAnimating || _motion.isCompleted) {
          final curve = _target == 0 ? Curves.easeOut : Curves.easeIn;
          t = _from + (_target - _from) * curve.transform(_motion.value);
        }
        t = t.clamp(0.0, 1.0);
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onVerticalDragStart: _onDragStart,
          onVerticalDragUpdate: _onDragUpdate,
          onVerticalDragEnd: _onDragEnd,
          child: Transform.translate(
            offset: Offset(0, t * travel),
            child: Transform.scale(
              scale: 1 - t * 0.045,
              alignment: Alignment.topCenter,
              child: Opacity(
                opacity: 1 - t,
                child: ClipRRect(
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(30 * t),
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FullPlayerPageState extends State<FullPlayerPage> {
  Timer? _sleepTick;

  @override
  void initState() {
    super.initState();
    // Los minutos restantes del sueño se refrescan solos mientras la pantalla
    // está abierta; si no, se quedarían congelados en el valor inicial.
    _sleepTick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      if (context.read<PlayerService>().sleepActive) setState(() {});
    });
  }

  @override
  void dispose() {
    _sleepTick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Solo se rehace la página cuando cambia la canción o algo del sueño;
    // el progreso va aparte, en su propia barra.
    final state = context
        .select<
          PlayerService,
          ({
            Track? track,
            String label,
            bool sleep,
            bool sleepEnd,
            int? sleepMin,
          })
        >(
          (p) => (
            track: p.current,
            label: p.contextLabel,
            sleep: p.sleepActive,
            sleepEnd: p.sleepAtTrackEnd,
            sleepMin: p.sleepRemainingMinutes,
          ),
        );
    final track = state.track;
    if (track == null) {
      return const Scaffold(backgroundColor: XC.bg, body: SizedBox.shrink());
    }
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 1000;

    Widget page = Scaffold(
      backgroundColor: XC.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          AmbientBackground(
            track: track,
            imageUrl: track.thumbnail,
            intensity: 1,
            fadeBottom: false,
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                  child: SizedBox(
                    height: 52,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          child: IconButton(
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 30,
                            ),
                            color: Colors.white,
                            tooltip: 'Cerrar',
                          ),
                        ),
                        Positioned(
                          right: 0,
                          top: 0,
                          bottom: 0,
                          child: IconButton(
                            onPressed: () => QueueSheet.show(context),
                            icon: const Icon(Icons.queue_music_rounded),
                            color: Colors.white,
                            tooltip: 'Cola',
                          ),
                        ),
                        // La cabecera queda centrada de verdad: los botones
                        // de los lados no la empujan.
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 58),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'REPRODUCIENDO DESDE',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  letterSpacing: 1.4,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white.withValues(alpha: 0.55),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                state.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (state.sleep) ...[
                                const SizedBox(height: 2),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.bedtime_rounded,
                                      size: 10,
                                      color: XC.accent,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      state.sleepEnd
                                          ? 'Al terminar la canción'
                                          : '${state.sleepMin ?? 0} min',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: XC.accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: wide
                      ? _WideLayout(track: track)
                      : _NarrowLayout(track: track),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return page;
  }
}

Future<void> _pickCover(BuildContext context, Track track) async {
  final result = await CoverPickerSheet.show(context, track);
  if (!context.mounted || result == null) return;
  final message = switch (result) {
    CoverPickResult.assigned => 'Portada actualizada',
    CoverPickResult.restored => 'Carátula original restaurada',
    CoverPickResult.failed => 'No se pudo cambiar la portada',
  };
  showToast(context, message, error: result == CoverPickResult.failed);
}

class _NarrowLayout extends StatelessWidget {
  const _NarrowLayout({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final artSize = min(min(size.width * 0.72, size.height * 0.38), 400.0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPress: () => _pickCover(context, track),
            child: Artwork(
              track: track,
              size: artSize,
              radius: 10,
              animated: true,
            ),
          ),
          const SizedBox(height: 28),
          _TrackInfo(track: track, centered: true),
          const SizedBox(height: 14),
          _SeekBar(track: track),
          const SizedBox(height: 6),
          const _Controls(),
          const SizedBox(height: 14),
          _ExtraActions(track: track),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class _WideLayout extends StatelessWidget {
  const _WideLayout({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final artSize = min(size.height * 0.52, 420.0);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1020),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPress: () => _pickCover(context, track),
                child: Artwork(
                  track: track,
                  size: artSize,
                  radius: 12,
                  animated: true,
                ),
              ),
              const SizedBox(width: 56),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _TrackInfo(track: track, centered: false, large: true),
                    const SizedBox(height: 26),
                    _SeekBar(track: track),
                    const SizedBox(height: 10),
                    const _Controls(alignStart: true),
                    const SizedBox(height: 24),
                    _ExtraActions(track: track),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrackInfo extends StatelessWidget {
  const _TrackInfo({
    required this.track,
    required this.centered,
    this.large = false,
  });

  final Track track;
  final bool centered;
  final bool large;

  @override
  Widget build(BuildContext context) {
    // El corazón y la salida de audio viven en las acciones y en los controles;
    // aquí el título queda limpio y centrado.
    return Column(
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        // El título va solo en su línea: el corazón y la salida de audio ya no
        // lo aprietan ni lo descentran.
        Text(
          track.title,
          maxLines: 2,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: large ? 34 : 23,
            height: 1.15,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.7,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: centered
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          children: [
            Flexible(
              child: Text(
                track.cleanArtist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: large ? 15 : 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withValues(alpha: 0.7),
                ),
              ),
            ),
            if (track.duration > 0) ...[
              const SizedBox(width: 8),
              Text(
                '· ${track.durationLabel}',
                style: TextStyle(
                  fontSize: large ? 14 : 13,
                  fontWeight: FontWeight.w500,
                  color: Colors.white.withValues(alpha: 0.45),
                ),
              ),
            ],
          ],
        ),
        SizedBox(height: centered ? 12 : 10),
      ],
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.track});

  final Track track;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerService>();
    return RepaintBoundary(
      child: ValueListenableBuilder<Duration>(
        valueListenable: player.progress,
        builder: (context, rawPosition, _) {
          final duration =
              player.player.duration ??
              (widget.track.duration > 0
                  ? Duration(seconds: widget.track.duration)
                  : Duration.zero);
          final position = _drag != null
              ? Duration(
                  milliseconds: (duration.inMilliseconds * _drag!).round(),
                )
              : rawPosition;
          final value =
              _drag ??
              (duration.inMilliseconds <= 0
                  ? 0.0
                  : (position.inMilliseconds / duration.inMilliseconds).clamp(
                      0.0,
                      1.0,
                    ));

          return Column(
            children: [
              SliderTheme(
                data: SliderTheme.of(context).copyWith(trackHeight: 4),
                child: Slider(
                  value: value,
                  onChanged: (v) => setState(() => _drag = v),
                  onChangeEnd: (v) {
                    final target = Duration(
                      milliseconds: (duration.inMilliseconds * v).round(),
                    );
                    setState(() => _drag = null);
                    player.seek(target);
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      formatDuration(position),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.55),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      formatDuration(duration),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.55),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({this.alignStart = false});

  final bool alignStart;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerService>();
    final state = context
        .select<
          PlayerService,
          ({bool playing, bool loading, bool shuffle, LoopMode loop})
        >(
          (p) => (
            playing: p.player.playing,
            loading: p.loading,
            shuffle: p.shuffle,
            loop: p.loopMode,
          ),
        );
    final row = Row(
      mainAxisAlignment: alignStart
          ? MainAxisAlignment.start
          : MainAxisAlignment.center,
      children: [
        IconAction(
          icon: Icons.shuffle_rounded,
          tooltip: 'Aleatorio',
          active: state.shuffle,
          size: 20,
          onPressed: player.toggleShuffle,
        ),
        const SizedBox(width: 10),
        IconAction(
          icon: Icons.skip_previous_rounded,
          tooltip: 'Anterior',
          size: 32,
          color: Colors.white,
          onPressed: player.previous,
        ),
        const SizedBox(width: 8),
        CirclePlayButton(
          size: 66,
          playing: state.playing,
          loading: state.loading,
          onPressed: player.togglePlayPause,
          background: Colors.white,
          foreground: Colors.black,
        ),
        const SizedBox(width: 8),
        IconAction(
          icon: Icons.skip_next_rounded,
          tooltip: 'Siguiente',
          size: 32,
          color: Colors.white,
          onPressed: player.next,
        ),
        const SizedBox(width: 10),
        IconAction(
          icon: state.loop == LoopMode.one
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          tooltip: 'Repetir',
          active: state.loop != LoopMode.off,
          size: 20,
          onPressed: player.cycleLoop,
        ),
      ],
    );
    return alignStart ? row : Center(child: row);
  }
}

class _ExtraActions extends StatelessWidget {
  const _ExtraActions({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    final downloads = context.read<DownloadManager>();
    final info = library.downloadOf(track.id);
    // El temporizador de sueño vive aquí abajo, con el resto de acciones.
    final sleep = context.select<PlayerService, bool>((p) => p.sleepActive);
    final sleepEnd = context.select<PlayerService, bool>(
      (p) => p.sleepAtTrackEnd,
    );
    final sleepMin = context.select<PlayerService, int?>(
      (p) => p.sleepRemainingMinutes,
    );

    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 10,
      children: [
        _ActionChip(
          icon: Icons.lyrics_rounded,
          label: 'Letras',
          active: true,
          onTap: () => LyricsPage.open(context, track),
        ),
        _ActionChip(
          icon: switch (info.status) {
            DownloadStatus.done => Icons.offline_pin_rounded,
            DownloadStatus.downloading => Icons.downloading_rounded,
            DownloadStatus.queued => Icons.schedule_rounded,
            DownloadStatus.error => Icons.error_outline_rounded,
            DownloadStatus.none => Icons.download_rounded,
          },
          label: switch (info.status) {
            DownloadStatus.done => 'Sin conexión',
            DownloadStatus.downloading => '${(info.progress * 100).round()}%',
            DownloadStatus.queued => 'En cola',
            DownloadStatus.error => 'Reintentar',
            DownloadStatus.none => 'Descargar',
          },
          active: info.isDone,
          color: info.status == DownloadStatus.error ? XC.danger : XC.accent,
          onTap: () {
            if (info.isDone) {
              final confirm = library.isLiked(track.id);
              showToast(
                context,
                confirm
                    ? 'Ya esta guardada sin conexión'
                    : 'Disponible sin conexión',
              );
              return;
            }
            if (info.isBusy) {
              downloads.cancel(track);
              return;
            }
            downloads.enqueue(track, force: true);
          },
        ),
        _ActionChip(
          icon: library.isLiked(track.id)
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          label: library.isLiked(track.id) ? 'Te gusta' : 'Me gusta',
          active: library.isLiked(track.id),
          onTap: () {
            final liked = library.toggleLike(track);
            if (liked && library.autoDownloadOnLike) downloads.enqueue(track);
          },
        ),
        _ActionChip(
          icon: Icons.playlist_add_rounded,
          label: 'Añadir',
          onTap: () => showTrackMenu(context, track),
        ),
        _ActionChip(
          icon: library.audioRoute == 'speaker'
              ? Icons.volume_up_rounded
              : Icons.headphones_rounded,
          label: 'Audio',
          onTap: () => showAudioOutputSheet(context),
        ),
        _ActionChip(
          icon: sleep ? Icons.bedtime_rounded : Icons.bedtime_outlined,
          label: !sleep
              ? 'Sueño'
              : sleepEnd
              ? 'Fin de canción'
              : '${sleepMin ?? 0} min',
          active: sleep,
          onTap: () => SleepTimerSheet.show(context),
        ),
      ],
    );
  }
}

class _ActionChip extends StatefulWidget {
  const _ActionChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final Color? color;

  @override
  State<_ActionChip> createState() => _ActionChipState();
}

class _ActionChipState extends State<_ActionChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? XC.accent;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: _hover ? 0.16 : 0.09),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: widget.active
                  ? color.withValues(alpha: 0.55)
                  : Colors.white.withValues(alpha: 0.1),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: 16,
                color: widget.active ? color : Colors.white70,
              ),
              const SizedBox(width: 7),
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: widget.active ? color : Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
