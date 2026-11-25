import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../core/update_notifier.dart';
import '../models/track.dart';
import '../services/download_manager.dart';
import '../services/youtube_service.dart';
import '../services/library_store.dart';
import '../services/player_service.dart';
import '../services/update_service.dart';
import 'screens/home_screen.dart';
import 'screens/library_screen.dart';
import 'screens/search_screen.dart';
import 'widgets/ambient.dart';
import 'widgets/common.dart';
import 'widgets/mini_player.dart';
import 'widgets/update_sheet.dart';

/// Vigila si hay conexión con YouTube (internet).
class OnlineWatcher extends ChangeNotifier {
  OnlineWatcher(this.youtube);
  final YouTubeService youtube;
  Timer? _timer;
  bool _online = true;
  bool _checking = false;

  bool get online => _online;
  bool get checking => _checking;

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => check());
    unawaited(check());
  }

  int _failures = 0;

  Future<void> check() async {
    if (_checking) return;
    _checking = true;
    final ok = await youtube.ping();
    _checking = false;
    if (ok) {
      _failures = 0;
      if (!_online) {
        _online = true;
        notifyListeners();
      }
      return;
    }
    // Un fallo aislado no significa estar sin internet: esperamos dos.
    _failures++;
    if (_failures >= 2 && _online) {
      _online = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;
  late final PageController _pages;
  final ValueNotifier<String?> _searchRequest = ValueNotifier(null);
  final ValueNotifier<int> _libraryFilter = ValueNotifier(0);
  PlayerService? _player;
  OnlineWatcher? _watcher;
  String? _lastError;

  /// Si la app arrancó sin internet y activamos el modo sin conexión nosotros,
  /// al recuperar la red lo quitamos solo. Un modo activado a mano se respeta.
  late bool _autoOffline;

  /// El aviso de versión nueva se muestra una sola vez por sesión.
  bool _updateShown = false;

  /// Las tres pestañas se crean una sola vez por build: al cambiar de pestaña
  /// no hay que reconstruir Inicio, Buscar y Biblioteca enteros, y el PageView
  /// conserva su estado y su posición de scroll. `TickerMode` pausa las
  /// animaciones de las pestañas que no se ven (shimmers, spinners), así la
  /// que estás usando va más fluida y no gastamos batería.
  List<Widget> _buildScreens() => [
    _TabFade(
      controller: _pages,
      index: 0,
      child: TickerMode(
        enabled: _tab == 0,
        child: RepaintBoundary(
          child: HomeScreen(
            onGoSearch: _goSearch,
            onOpenLibrary: _openLibrary,
            onOpenDownloads: _openDownloads,
          ),
        ),
      ),
    ),
    _TabFade(
      controller: _pages,
      index: 1,
      child: TickerMode(
        enabled: _tab == 1,
        child: RepaintBoundary(child: SearchScreen(request: _searchRequest)),
      ),
    ),
    _TabFade(
      controller: _pages,
      index: 2,
      child: TickerMode(
        enabled: _tab == 2,
        child: RepaintBoundary(
          child: LibraryScreen(
            filter: _libraryFilter,
            onGoSearch: () => _goSearch(''),
          ),
        ),
      ),
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Si la sesión anterior quedó en modo sin conexión, abrimos directamente
    // la Biblioteca: es la música que sí se puede escuchar.
    final library = context.read<LibraryStore>();
    // Si el modo sin conexión lo pusimos nosotros en el arranque anterior,
    // comprobamos la red antes de decidir la pestaña inicial.
    _autoOffline = library.offlineAuto;
    _tab = library.offlineMode ? 2 : 0;
    _pages = PageController(initialPage: _tab);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _player = context.read<PlayerService>()..addListener(_onPlayerChanged);
      _watcher = context.read<OnlineWatcher>()..addListener(_onOnlineChanged);
      unawaited(_bootConnectivity());
    });
  }

  /// Al abrir la app comprobamos la red de inmediato (DNS). Sin conexión nos
  /// quedamos en Biblioteca mostrando solo lo descargado, no en Inicio.
  Future<void> _bootConnectivity() async {
    final youtube = context.read<YouTubeService>();
    final library = context.read<LibraryStore>();
    final reachable = await youtube.quickReachable();
    if (!mounted) return;
    if (!reachable) {
      if (!library.offlineMode) {
        _autoOffline = true;
        library.setOfflineMode(true, auto: true);
      }
      _libraryFilter.value = 0;
      _setTab(2);
      return;
    }
    final wasAuto = _autoOffline || library.offlineAuto;
    if (wasAuto && library.offlineMode) {
      _autoOffline = false;
      library.setOfflineMode(false);
      // Si el arranque anterior quedó en Biblioteca por falta de red, con
      // internet volvemos a Inicio.
      if (_tab == 2) _setTab(0);
    }
    // Con red, rellenamos las carátulas que falten sin bloquear la interfaz.
    unawaited(context.read<DownloadManager>().backfillCovers());
    unawaited(_checkUpdates());
  }

  /// Consulta `version.json` en Netlify y, si hay un build nuevo, avisa.
  Future<void> _checkUpdates({bool force = false}) async {
    // Solo móviles: el aviso se basa en el build publicado en la web. En iPhone
    // abre la página con las instrucciones para compilar y firmar el IPA.
    if (!Platform.isAndroid && !Platform.isIOS) return;
    if (_updateShown) return;
    final service = context.read<UpdateService>();
    final update = await service.check(force: force);
    if (!mounted || update == null || _updateShown) return;
    _updateShown = true;

    // Aviso en la bandeja de Android (en iOS solo el panel), además del panel
    // dentro de la app. Solo una vez por build: si ya lo vio, no se repite.
    final library = context.read<LibraryStore>();
    if (library.lastNotifiedBuild != update.build) {
      final notes = update.notes.isEmpty
          ? 'Pulsa para descargar la última versión.'
          : update.notes;
      unawaited(
        UpdateNotifier.show(
          title: 'XSOUND ${update.version} disponible',
          body: notes,
        ),
      );
      library.setLastNotifiedBuild(update.build);
    }

    // Dejamos que termine la transición de arranque antes de tapar la app.
    await Future<void>.delayed(const Duration(milliseconds: 550));
    if (!mounted) return;
    await showUpdateSheet(context, update, service);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Al volver del segundo plano comprobamos otra vez (con límite de 30 min).
    if (state == AppLifecycleState.resumed) {
      unawaited(_checkUpdates());
    }
  }

  void _onOnlineChanged() {
    final watcher = _watcher;
    if (watcher == null || !watcher.online) return;
    final library = context.read<LibraryStore>();
    if ((_autoOffline || library.offlineAuto) && library.offlineMode) {
      _autoOffline = false;
      library.setOfflineMode(false);
    }
    unawaited(context.read<DownloadManager>().backfillCovers(limit: 8));
    unawaited(_checkUpdates(force: true));
  }

  void _onPlayerChanged() {
    final player = _player;
    if (player == null) return;
    final error = player.errorMessage;
    if (error == null) {
      _lastError = null;
      return;
    }
    if (error == _lastError) return;
    _lastError = error;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showToast(context, error, error: true);
      player.clearError();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _player?.removeListener(_onPlayerChanged);
    _watcher?.removeListener(_onOnlineChanged);
    _pages.dispose();
    _searchRequest.dispose();
    _libraryFilter.dispose();
    super.dispose();
  }

  /// Tocar la pestaña Biblioteca siempre vuelve a la lista continua, aunque
  /// estuvieras dentro de Me gusta o Descargas.
  void _onTabTap(int index) {
    if (index == 2 && _libraryFilter.value != 0) {
      _libraryFilter.value = 0;
    }
    _setTab(index);
  }

  void _setTab(int index) {
    if (!_pages.hasClients) {
      setState(() => _tab = index);
      return;
    }
    _pages.animateToPage(
      index,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
    setState(() => _tab = index);
  }

  void _goSearch(String query) {
    _setTab(1);
    if (query.isNotEmpty) _searchRequest.value = query;
  }

  void _openLibrary(int filter) {
    _libraryFilter.value = filter;
    _setTab(2);
  }

  void _openDownloads() => _openLibrary(2);

  @override
  Widget build(BuildContext context) {
    // Selectores: la estructura no se reconstruye con cada progreso de
    // descarga ni con cada cambio de la biblioteca.
    final content = PageView(
      controller: _pages,
      physics: const ClampingScrollPhysics(),
      onPageChanged: (i) {
        if (_tab != i) setState(() => _tab = i);
      },
      children: _buildScreens(),
    );

    final body = Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              // Sin SafeArea arriba: así la cabecera de cada pantalla (y su
              // degradado) llega hasta la barra de estado y no aparece una
              // banda del color del fondo global.
              Positioned.fill(child: content),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const MiniPlayer(),
                    GlassBottomNav(index: _tab, onTap: _onTabTap),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );

    // Aviso al reconectar
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () {
          context.read<PlayerService>().togglePlayPause();
        },
        const SingleActivator(
          LogicalKeyboardKey.arrowRight,
          control: true,
        ): () {
          context.read<PlayerService>().next();
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true): () {
          context.read<PlayerService>().previous();
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: XC.bg,
          body: Stack(
            fit: StackFit.expand,
            children: [const _ShellAmbient(), body],
          ),
        ),
      ),
    );
  }
}

/// Fundido leve entre pestañas. Se apoya en el [PageController], así que
/// funciona tanto al tocar la barra inferior como al deslizar con el dedo.
///
/// Solo se reconstruye la opacidad/transformación; el contenido de la página
/// se pasa como `child` y no se vuelve a construir en cada frame.
class _TabFade extends StatelessWidget {
  const _TabFade({
    required this.controller,
    required this.index,
    required this.child,
  });

  final PageController controller;
  final int index;
  final Widget child;

  double get _distance {
    if (!controller.hasClients || controller.positions.length != 1) return 0;
    final page = controller.page;
    if (page == null) return 0;
    return (page - index).abs().clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, child) {
        final distance = _distance;
        // La página que sale se atenúa un poco y la que entra se aclara. La
        // escala del 2 % quita la sensación de bloque rígido sin descolocar
        // nada; al terminar queda exactamente en 1.
        return Opacity(
          opacity: 1 - distance * 0.32,
          child: Transform.scale(scale: 1 - distance * 0.018, child: child),
        );
      },
    );
  }
}

class GlassBottomNav extends StatelessWidget {
  const GlassBottomNav({super.key, required this.index, required this.onTap});

  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final items = const [
      (Icons.home_rounded, Icons.home_outlined, 'Inicio'),
      (Icons.search_rounded, Icons.search_rounded, 'Buscar'),
      (Icons.library_music_rounded, Icons.library_music_outlined, 'Biblioteca'),
    ];
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return RepaintBoundary(
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 0, 14, 8 + bottomInset),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Container(
              height: 62,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xC8161620), Color(0xD908080C)],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.13),
                  width: 0.9,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 30,
                    offset: const Offset(0, 14),
                  ),
                  BoxShadow(
                    color: Colors.white.withValues(alpha: 0.035),
                    blurRadius: 1,
                    offset: const Offset(0, -1),
                  ),
                ],
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final slot = constraints.maxWidth / items.length;
                  const pillWidth = 70.0;
                  const pillHeight = 50.0;
                  const pillTop = 6.0;

                  return Stack(
                    children: [
                      // Píldora que se desliza entre pestañas, centrada sobre el
                      // icono activo. Más grande y opaca para que se vea bien
                      // sobre el fondo difuminado.
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        left: slot * index + (slot - pillWidth) / 2,
                        top: pillTop,
                        width: pillWidth,
                        height: pillHeight,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(25),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                            boxShadow: [
                              // Resplandor neutro: el blur debe tomar el color
                              // de la base, no el acento verde de la app.
                              BoxShadow(
                                color: Colors.white.withValues(alpha: 0.10),
                                blurRadius: 20,
                                offset: const Offset(0, 6),
                              ),
                              BoxShadow(
                                color: Colors.white.withValues(alpha: 0.06),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (var i = 0; i < items.length; i++)
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => onTap(i),
                                child: SizedBox(
                                  height: 62,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      AnimatedScale(
                                        scale: index == i ? 1.06 : 1,
                                        duration: const Duration(
                                          milliseconds: 200,
                                        ),
                                        curve: Curves.easeOut,
                                        child: Icon(
                                          index == i
                                              ? items[i].$1
                                              : items[i].$2,
                                          size: 21,
                                          color: index == i
                                              ? Colors.white
                                              : XC.textDim,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      AnimatedDefaultTextStyle(
                                        duration: const Duration(
                                          milliseconds: 200,
                                        ),
                                        style: TextStyle(
                                          fontFamily: 'Manrope',
                                          fontSize: 9.5,
                                          fontWeight: index == i
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: index == i
                                              ? Colors.white
                                              : XC.textDim,
                                        ),
                                        child: Text(items[i].$3),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fondo ambiental global: usa la portada de la canción actual (o la última
/// que escuchaste) para que toda la app cambie de color con la música.
class _ShellAmbient extends StatelessWidget {
  const _ShellAmbient();

  @override
  Widget build(BuildContext context) {
    final current = context.select<PlayerService, Track?>((p) => p.current);
    final recent = context.select<LibraryStore, Track?>(
      (l) => l.recents.isEmpty ? null : l.recents.first,
    );
    return AmbientBackground(track: current ?? recent, intensity: 1);
  }
}
