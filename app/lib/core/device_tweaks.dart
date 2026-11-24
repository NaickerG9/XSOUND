import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Pequeñas funciones nativas de Android: cambiar el icono de la app y
/// elegir por dónde sale el audio (altavoz o la salida normal).
class DeviceTweaks {
  DeviceTweaks._();

  static const MethodChannel _audio = MethodChannel('xsound/audio');
  static const MethodChannel _icon = MethodChannel('xsound/icon');

  static bool get _android => !kIsWeb && Platform.isAndroid;

  /// `true` fuerza el altavoz; `false` deja la salida automática
  /// (auriculares, Bluetooth o el altavoz si no hay nada conectado).
  static Future<bool> setSpeaker(bool speaker) async {
    if (!_android) return speaker;
    try {
      final result = await _audio.invokeMethod<bool>('setSpeaker', {
        'on': speaker,
      });
      return result ?? speaker;
    } catch (e) {
      debugPrint('No se pudo cambiar la salida de audio: $e');
      return speaker;
    }
  }

  static Future<void> setAppIcon(String id) async {
    if (!_android) return;
    try {
      await _icon.invokeMethod<bool>('setIcon', {'id': id});
    } catch (e) {
      debugPrint('No se pudo cambiar el icono: $e');
    }
  }
}
