import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const MethodChannel _channel = MethodChannel('xsound/permissions');

/// Pide el permiso de notificaciones en Android 13+.
///
/// Sin este permiso el sistema no muestra el aviso del reproductor (play,
/// pausa, siguiente) ni en la notificación ni en la pantalla de bloqueo.
Future<void> requestNotificationPermission() async {
  if (kIsWeb || !Platform.isAndroid) return;
  try {
    final granted =
        await _channel.invokeMethod<bool>('notificationsGranted') ?? true;
    if (!granted) {
      await _channel.invokeMethod<bool>('requestNotifications');
    }
  } catch (e) {
    // Si el canal no existe (por ejemplo en una version vieja del APK)
    // la app debe seguir funcionando sin controles en la notificacion.
    debugPrint('No se pudo pedir el permiso de notificaciones: $e');
  }
}
