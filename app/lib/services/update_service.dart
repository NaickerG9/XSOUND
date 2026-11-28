import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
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
    this.apkUrl = kUpdateApkUrl,
    this.sha256 = '',
    this.size = 0,
  });

  final String version;
  final int build;
  final String notes;

  /// Página de descarga (respaldo para abrir en el navegador).
  final String url;

  /// APK que se descarga e instala sin salir de la app.
  final String apkUrl;
  final String sha256;
  final int size;
}

/// Resultado de lanzar el instalador de Android.
enum InstallResult { started, permission, missing, error }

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

  bool _downloading = false;
  double _downloadProgress = 0;
  File? _downloadedFile;
  String? _downloadError;

  AppUpdate? get available => _available;
  bool get checking => _checking;
  String? get error => _error;
  String get currentVersion => _currentVersion;
  int get currentBuild => _currentBuild;
  bool get downloading => _downloading;
  double get downloadProgress => _downloadProgress;
  String? get downloadError => _downloadError;
  File? get downloadedFile => _downloadedFile;
  bool get updateReady => _downloadedFile?.existsSync() ?? false;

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
          final apk = '${decoded['apk'] ?? ''}'.trim();
          final hash = '${decoded['sha256'] ?? ''}'.trim();
          final size = (decoded['size'] as num?)?.toInt() ?? 0;
          _available = remoteBuild > _currentBuild
              ? AppUpdate(
                  version: remoteVersion.isEmpty
                      ? '$remoteBuild'
                      : remoteVersion,
                  build: remoteBuild,
                  notes: notes,
                  url: _absolute(url, kDownloadPageUrl),
                  apkUrl: _absolute(apk, kUpdateApkUrl),
                  sha256: hash,
                  size: size,
                )
              : null;
          if (_available == null) _downloadedFile = null;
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

  /// Acepta tanto `app.apk` como una URL completa en `version.json`.
  String _absolute(String value, String fallback) {
    final raw = value.trim();
    if (raw.isEmpty) return fallback;
    final uri = Uri.tryParse(raw);
    if (uri == null) return fallback;
    if (uri.hasScheme) return raw;
    return Uri.parse(kSiteUrl).resolve(raw).toString();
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
          notes:
              'Actualización: corrección de bugs y mejoras, más fluidez. '
              'Actualización pequeña al bolsillo, grande a tus oídos.',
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

  /// Descarga el APK dentro de la app y lo deja listo para instalar.
  ///
  /// Se guarda en la carpeta privada de la app y se comprueba el tamaño y el
  /// SHA-256 del manifiesto antes de permitir la instalación.
  Future<File?> download(AppUpdate update, {bool force = false}) async {
    if (_downloading) return _downloadedFile;
    if (kIsWeb || !Platform.isAndroid) {
      _downloadError =
          'La instalación automática solo está disponible en Android.';
      notifyListeners();
      return null;
    }

    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/updates',
    );
    await dir.create(recursive: true);
    final file = File('${dir.path}/xsound-${update.build}.apk');

    if (!force && file.existsSync() && file.lengthSync() > 0) {
      if (update.size <= 0 || file.lengthSync() == update.size) {
        _downloadedFile = file;
        _downloadProgress = 1;
        _downloadError = null;
        notifyListeners();
        return file;
      }
      try {
        await file.delete();
      } catch (_) {}
    }

    _downloading = true;
    _downloadProgress = 0;
    _downloadError = null;
    _downloadedFile = null;
    notifyListeners();

    try {
      // No acumulamos APKs de versiones anteriores.
      for (final entry in dir.listSync()) {
        if (entry is File && entry.path != file.path) {
          try {
            await entry.delete();
          } catch (_) {}
        }
      }

      var lastNotify = 0;
      await _dio.download(
        update.apkUrl,
        file.path,
        // El build en la URL evita que una caché intermedia entregue el APK
        // anterior cuando se publica una versión nueva con el mismo nombre.
        queryParameters: {'v': '${update.build}'},
        deleteOnError: true,
        options: Options(
          followRedirects: true,
          receiveTimeout: const Duration(minutes: 5),
          headers: {'Cache-Control': 'no-cache'},
        ),
        onReceiveProgress: (received, total) {
          final realTotal = total > 0 ? total : update.size;
          if (realTotal <= 0) return;
          final value = (received / realTotal).clamp(0.0, 1.0);
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - lastNotify < 120 && value < 1) return;
          lastNotify = now;
          _downloadProgress = value;
          notifyListeners();
        },
      );

      final length = await file.length();
      if (update.size > 0 && length != update.size) {
        throw const FormatException('El APK descargado está incompleto');
      }
      if (update.sha256.isNotEmpty) {
        final digest = await sha256.bind(file.openRead()).first;
        if (digest.toString().toLowerCase() != update.sha256.toLowerCase()) {
          throw const FormatException('El APK descargado no coincide');
        }
      }

      _downloadedFile = file;
      _downloadProgress = 1;
      _error = null;
      return file;
    } catch (e) {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
      _downloadError = e is FormatException
          ? 'La descarga no coincide con la versión publicada. Inténtalo otra vez.'
          : 'No se pudo descargar la actualización. Revisa tu conexión.';
      _downloadedFile = null;
      _downloadProgress = 0;
      return null;
    } finally {
      _downloading = false;
      notifyListeners();
    }
  }

  /// Lanza el instalador de Android. Si falta el permiso de "instalar apps
  /// desconocidas", abre la pantalla del sistema para concederlo.
  Future<InstallResult> installDownloaded() async {
    final file = _downloadedFile;
    if (file == null || !file.existsSync()) return InstallResult.missing;
    if (kIsWeb || !Platform.isAndroid) return InstallResult.error;

    if (!await UpdateNotifier.canInstallPackages()) {
      await UpdateNotifier.openInstallSettings();
      return InstallResult.permission;
    }

    final result = await UpdateNotifier.installApk(file.path);
    return switch (result) {
      'started' => InstallResult.started,
      'permission' => InstallResult.permission,
      'missing' => InstallResult.missing,
      _ => InstallResult.error,
    };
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
