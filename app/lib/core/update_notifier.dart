import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Aviso nativo en la bandeja de Android cuando sale una versión nueva.
///
/// El proyecto ya pide POST_NOTIFICATIONS para los controles del reproductor;
/// este canal reutiliza ese permiso, así que no hace falta otro diálogo.
class UpdateNotifier {
  UpdateNotifier._();

  static const MethodChannel _channel = MethodChannel('xsound/update');

  /// Tamaño del APK instalado, para detectar versiones nuevas aunque la web
  /// todavía no publique `version.json`.
  static Future<int?> apkSize() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final size = await _channel.invokeMethod<int>('apkSize');
      return (size == null || size <= 0) ? null : size;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> show({
    required String title,
    required String body,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('showUpdate', {
            'title': title,
            'body': body,
          }) ??
          false;
    } catch (e) {
      debugPrint('No se pudo mostrar el aviso de actualización: $e');
      return false;
    }
  }

  /// Android exige que el usuario permita instalar APKs desde XSOUND.
  static Future<bool> canInstallPackages() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('canInstall') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Abre Ajustes → Instalar apps desconocidas → XSOUND.
  static Future<bool> openInstallSettings() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('installSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Lanza el instalador del sistema con el APK descargado.
  /// Devuelve `started`, `permission`, `missing` o `error`.
  static Future<String> installApk(String path) async {
    if (kIsWeb || !Platform.isAndroid) return 'error';
    try {
      return await _channel.invokeMethod<String>('installApk', {
            'path': path,
          }) ??
          'error';
    } catch (e) {
      debugPrint('No se pudo abrir el instalador: $e');
      return 'error';
    }
  }
}
