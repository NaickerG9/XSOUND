import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'core/device_tweaks.dart';
import 'core/notifications.dart';
import 'core/theme.dart';
import 'services/artist_portrait_service.dart';
import 'services/audio_handler.dart';
import 'services/download_manager.dart';
import 'services/library_store.dart';
import 'services/jukebox_service.dart';
import 'services/lyrics_service.dart';
import 'services/player_service.dart';
import 'services/spotify_import.dart';
import 'services/update_service.dart';
import 'services/youtube_service.dart';
import 'ui/shell.dart';

final GlobalKey<ScaffoldMessengerState> rootMessenger =
    GlobalKey<ScaffoldMessengerState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (!kIsWeb && Platform.isIOS) {
    // En iPhone el categoría por defecto es SoloAmbient: el audio se silencia
    // con el interruptor de timbre y AVPlayer puede rechazar la reproducción.
    // audio_session es la forma soportada de poner la sesión en Playback y
    // activarla justo antes de dar play (lo hace just_audio por nosotros).
    try {
      final session = await AudioSession.instance;
      await session.configure(
        AudioSessionConfiguration.music().copyWith(
          avAudioSessionCategoryOptions:
              AVAudioSessionCategoryOptions.mixWithOthers |
              AVAudioSessionCategoryOptions.allowBluetooth |
              AVAudioSessionCategoryOptions.allowBluetoothA2dp |
              AVAudioSessionCategoryOptions.allowAirPlay,
        ),
      );
    } catch (e, st) {
      debugPrint('No se pudo configurar AVAudioSession: $e\n$st');
    }
  }

  XSoundAudioHandler? audioHandler;
  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
    // En Android da la notificación y en iOS activa la sesión de audio y los
    // controles de la pantalla de bloqueo. Si falla, la app abre igual: solo
    // se pierde el control externo, no la reproducción dentro de la app.
    try {
      audioHandler = await AudioService.init<XSoundAudioHandler>(
        builder: () => XSoundAudioHandler(),
        config: AudioServiceConfig(
          androidNotificationChannelId: 'com.xsound.audio',
          androidNotificationChannelName: 'Reproduciendo en XSOUND',
          androidNotificationChannelDescription:
              'Controles de reproducción de XSOUND',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
          androidShowNotificationBadge: false,
          androidNotificationIcon: 'drawable/xsound_notification',
          notificationColor: XC.accent,
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
        ),
      );
    } catch (e, st) {
      debugPrint('No se pudo iniciar el servicio de audio: $e\n$st');
    }
  }

  final youtube = YouTubeService();
  final library = LibraryStore();
  try {
    await library.init();
  } catch (e, st) {
    debugPrint('No se pudo abrir la biblioteca local: $e\n$st');
  }
  // El ahorro de datos se aplica solo al streaming; DownloadManager fuerza la
  // mejor calidad para que las canciones guardadas no pierdan audio.
  youtube.dataSaverEnabled = () => library.dataSaver;

  final portraits = ArtistPortraitService(library: library);
  await portraits.init();

  final lyrics = LyricsService();
  if (library.rootDir != null) {
    await lyrics.init(library.rootDir!.path);
  }
  final spotify = SpotifyImporter();
  final spotifyJob = SpotifyImportJob(spotify: spotify, youtube: youtube);

  final downloads = DownloadManager(youtube: youtube, library: library);
  final player = PlayerService(
    youtube: youtube,
    library: library,
    handler: audioHandler,
  );
  final jukebox = JukeboxService(youtube: youtube, player: player);
  try {
    await player.setVolume(library.volume);
  } catch (e) {
    debugPrint('No se pudo aplicar el volumen inicial: $e');
  }

  downloads.onStatus = (message, {bool error = false}) {
    rootMessenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          content: Row(
            children: [
              Icon(
                error
                    ? Icons.error_outline_rounded
                    : Icons.download_done_rounded,
                size: 18,
                color: error ? XC.danger : XC.accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  };

  runApp(
    MultiProvider(
      providers: [
        Provider<YouTubeService>.value(value: youtube),
        Provider<ArtistPortraitService>.value(value: portraits),
        Provider<LyricsService>.value(value: lyrics),
        Provider<SpotifyImportJob>.value(value: spotifyJob),
        ChangeNotifierProvider<LibraryStore>.value(value: library),
        ChangeNotifierProvider<DownloadManager>.value(value: downloads),
        ChangeNotifierProvider<PlayerService>.value(value: player),
        ChangeNotifierProvider<JukeboxService>.value(value: jukebox),
        ChangeNotifierProvider<UpdateService>(create: (_) => UpdateService()),
        ChangeNotifierProvider<OnlineWatcher>(
          create: (_) => OnlineWatcher(youtube)..start(),
        ),
      ],
      child: const XSoundApp(),
    ),
  );

  // Android 13+: sin este permiso no salen los controles del reproductor en
  // la notificacion. Se pide despues de dibujar la primera pantalla.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    requestNotificationPermission();
    if (!kIsWeb && Platform.isAndroid) {
      // Barra de estado visible y translúcida: se desliza desde arriba para
      // abrir el panel rápido de Android con un solo gesto. El velo neutro que
      // tapa el blur ambiental se dibuja en AmbientBackground, así aquí la
      // barra puede ser transparente sin que se vea verde.
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setSystemUIOverlayStyle(
        const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
          // Sin el velo automático de Android encima de la barra flotante.
          systemNavigationBarContrastEnforced: false,
          systemStatusBarContrastEnforced: false,
        ),
      );
      unawaited(DeviceTweaks.setAppIcon(library.iconVariant));
      unawaited(player.applyAudioRoute());
      unawaited(player.applyEqualizer());
    }
  });
}

class XSoundApp extends StatelessWidget {
  const XSoundApp({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    XC.applyPalette(
      iconVariant: library.iconVariant,
      matteMode: library.matteMode,
    );
    return MaterialApp(
      title: 'XSOUND',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      scaffoldMessengerKey: rootMessenger,
      home: const Shell(),
    );
  }
}
