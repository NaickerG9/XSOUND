import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/update_config.dart';
import '../core/update_notifier.dart';

/// Versión nueva publicada en la web.
class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.build,
    required this.notes,
    required this.url,
  });

  final String version;
  final int build;
  final String notes;
  final String url;
}

/// Comprueba si hay una versión nueva en Netlify.
///
/// No hay servidor ni notificaciones push: la app lee un `version.json`
/// pequeñito al arrancar y al volver del segundo plano. Si el `build` remoto
/// es mayor que el instalado, avisa y abre la página de descarga.
class UpdateService extends ChangeNotifier {
  UpdateService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
            ),
          );

  final Dio _dio;

  AppUpdate? _available;
  bool _checking = false;
  DateTime? _lastCheck;
  String? _error;
  String _currentVersion = '';
  int _currentBuild = 0;

  AppUpdate? get available => _available;
  bool get checking => _checking;
  String? get error => _error;
  String get currentVersion => _currentVersion;
  int get currentBuild => _currentBuild;

  /// Evita golpear la web en cada vuelta a la app.
  static const _minInterval = Duration(minutes: 30);

  Future<AppUpdate?> check({bool force = false}) async {
    if (_checking) return _available;

    // La versión instalada se lee siempre, aunque no toque consultar la web:
    // así Ajustes puede mostrarla sin esperar a la red.
    if (_currentVersion.isEmpty) {
      try {
        final info = await PackageInfo.fromPlatform();
        _currentVersion = info.version;
        _currentBuild = int.tryParse(info.buildNumber) ?? 0;
        notifyListeners();
      } catch (_) {}
    }

    final now = DateTime.now();
    final last = _lastCheck;
    if (!force && last != null && now.difference(last) < _minInterval) {
      return _available;
    }

    _checking = true;
    notifyListeners();
    try {
      final info = await PackageInfo.fromPlatform();
      _currentVersion = info.version;
      _currentBuild = int.tryParse(info.buildNumber) ?? 0;

      // 1) Manifiesto version.json en Netlify. El parámetro `t` evita copias
      // viejas en la caché después de publicar una actualización.
      try {
        final res = await _dio.get<String>(
          kUpdateManifestUrl,
          queryParameters: {'t': now.millisecondsSinceEpoch.toString()},
          options: Options(
            responseType: ResponseType.plain,
            headers: {'Cache-Control': 'no-cache'},
            validateStatus: (code) => code != null && code < 500,
          ),
        );

        final raw = res.data ?? '';
        final decoded = raw.isEmpty ? null : jsonDecode(raw);
        if (decoded is Map) {
          final remoteBuild = (decoded['build'] as num?)?.toInt() ?? 0;
          final remoteVersion = '${decoded['version'] ?? ''}'.trim();
          final notes = '${decoded['notes'] ?? ''}'.trim();
          final url = '${decoded['url'] ?? ''}'.trim();
          _available = remoteBuild > _currentBuild
              ? AppUpdate(
                  version: remoteVersion.isEmpty
                      ? '$remoteBuild'
                      : remoteVersion,
                  build: remoteBuild,
                  notes: notes,
                  url: url.isEmpty ? kDownloadPageUrl : url,
                )
              : null;
          _error = null;
          return _available;
        }
      } catch (_) {
        // El manifiesto todavía no está publicado (o no hay red). Probamos
        // el respaldo antes de rendirnos.
      }

      // 2) Respaldo sin manifiesto: si el APK de la web es más grande que el
      // instalado, hay una versión nueva aunque la web no tenga version.json.
      await _checkByApkSize(now);
    } catch (e) {
      // Sin internet o con Netlify caído la app sigue funcionando igual.
      _error = e.toString();
      _available = null;
    } finally {
      _checking = false;
      _lastCheck = now;
      notifyListeners();
    }
    return _available;
  }

  /// Segunda vía de detección: compara el tamaño del APK publicado con el
  /// instalado. Solo avisa si el remoto es MAYOR, para no proponer una
  /// versión más antigua cuando la web esté desactualizada.
  Future<void> _checkByApkSize(DateTime now) async {
    try {
      final res = await _dio.head<void>(
        kUpdateApkUrl,
        queryParameters: {'t': now.millisecondsSinceEpoch.toString()},
        options: Options(
          followRedirects: true,
          headers: {'Cache-Control': 'no-cache'},
          validateStatus: (code) => code != null && code < 500,
        ),
      );
      final remoteSize = int.tryParse(
        res.headers.value('content-length') ?? '',
      );
      final localSize = await UpdateNotifier.apkSize();
      if (remoteSize != null && localSize != null && remoteSize > localSize) {
        _available = AppUpdate(
          version: 'nueva',
          build: remoteSize,
          notes: 'Hay una versión nueva de XSOUND en la web. Pulsa para descargarla.',
          url: kDownloadPageUrl,
        );
        _error = null;
      } else {
        _available = null;
      }
    } catch (e) {
      _error = e.toString();
      _available = null;
    }
  }

  /// Abre la web de descarga en el navegador del teléfono.
  Future<bool> openDownloadPage(AppUpdate update) async {
    final uri = Uri.tryParse(update.url);
    if (uri == null) return false;
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// Lanza la comprobación sin bloquear a quien la llama.
  void checkInBackground({bool force = false}) {
    unawaited(check(force: force));
  }
}
