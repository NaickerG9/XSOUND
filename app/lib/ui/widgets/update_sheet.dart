import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../services/update_service.dart';

/// Aviso de versión nueva. Se muestra al abrir la app (y al volver del
/// segundo plano) cuando Netlify ya tiene un `build` más alto.
Future<void> showUpdateSheet(
  BuildContext context,
  AppUpdate update,
  UpdateService service,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    builder: (_) => _UpdateSheet(update: update, service: service),
  );
}

class _UpdateSheet extends StatefulWidget {
  const _UpdateSheet({required this.update, required this.service});

  final AppUpdate update;
  final UpdateService service;

  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  bool _busy = false;
  String? _message;
  bool _needsPermission = false;

  Future<void> _install() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });

    final service = widget.service;
    var file = service.downloadedFile;
    if (file == null || !file.existsSync()) {
      file = await service.download(widget.update);
    }
    if (!mounted) return;
    if (file == null) {
      setState(() {
        _busy = false;
        _message =
            service.downloadError ??
            'No se pudo descargar la actualización. Revisa tu conexión.';
      });
      return;
    }

    final result = await service.installDownloaded();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _needsPermission = result == InstallResult.permission;
      _message = switch (result) {
        InstallResult.started => null,
        InstallResult.permission =>
          'Activa "Permitir instalar apps desconocidas" para XSOUND. '
              'Cuando vuelvas, pulsa Instalar ahora.',
        InstallResult.missing =>
          'El archivo descargado ya no está disponible. Descárgalo otra vez.',
        InstallResult.error =>
          'Android no pudo abrir el instalador. Inténtalo de nuevo.',
      };
    });

    if (result == InstallResult.started && context.mounted) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final update = widget.update;
    final service = widget.service;
    final current = service.currentVersion.isEmpty
        ? 'la versión instalada'
        : 'la ${service.currentVersion}';
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return AnimatedBuilder(
      animation: service,
      builder: (context, _) {
        final downloading = service.downloading;
        final ready = service.updateReady;
        final progress = service.downloadProgress;
        final label = downloading
            ? 'Descargando ${(progress * 100).round()} %'
            : ready
            ? 'Instalar ahora'
            : _needsPermission
            ? 'Ya lo permití, instalar'
            : 'Descargar e instalar';

        return Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + bottomInset),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 32, sigmaY: 32),
              child: Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xF214141C), Color(0xF207070A)],
                  ),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 0.9,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.55),
                      blurRadius: 40,
                      offset: const Offset(0, 18),
                    ),
                  ],
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 12, 22, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 20),
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [XC.accent, const Color(0xFF7C5CFF)],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: XC.accent.withValues(alpha: 0.35),
                              blurRadius: 30,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.system_update_alt_rounded,
                          color: Colors.black,
                          size: 34,
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'Actualización interna',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 21,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.7,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        update.version == 'nueva'
                            ? 'Ya hay una versión nueva lista. Estás en $current.'
                            : 'XSOUND ${update.version} ya está disponible. Estás en $current.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: XC.textDim,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (update.notes.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.045),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                          child: Text(
                            update.notes,
                            style: const TextStyle(
                              fontSize: 12,
                              height: 1.55,
                              color: XC.textSoft,
                            ),
                          ),
                        ),
                      ],
                      if (downloading) ...[
                        const SizedBox(height: 18),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: progress <= 0 ? null : progress,
                            minHeight: 6,
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.08,
                            ),
                            valueColor: AlwaysStoppedAnimation(XC.accent),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${(progress * 100).round()} % · la app se reinicia al terminar',
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: XC.textDim,
                          ),
                        ),
                      ],
                      if (_message != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                          decoration: BoxDecoration(
                            color: (_needsPermission ? XC.accent : XC.danger)
                                .withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            _message!,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.45,
                              color: _needsPermission ? XC.accent : XC.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: FilledButton.icon(
                          onPressed: (_busy || downloading) ? null : _install,
                          icon: downloading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.black,
                                  ),
                                )
                              : const Icon(Icons.download_rounded, size: 20),
                          label: Text(label),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black,
                            disabledBackgroundColor: Colors.white.withValues(
                              alpha: 0.7,
                            ),
                            disabledForegroundColor: Colors.black,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: downloading
                            ? null
                            : () => Navigator.of(context).maybePop(),
                        style: TextButton.styleFrom(
                          foregroundColor: XC.textDim,
                          minimumSize: const Size(double.infinity, 44),
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: const Text('Más tarde'),
                      ),
                      Text(
                        'La descarga se hace dentro de XSOUND y se comprueba '
                        'con SHA-256. Android mostrará su pantalla de '
                        'instalación; al terminar, XSOUND se abre sola.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10.5,
                          height: 1.45,
                          color: XC.textDim.withValues(alpha: 0.7),
                        ),
                      ),
                      const SizedBox(height: 4),
                      TextButton(
                        onPressed: () => service.openDownloadPage(update),
                        style: TextButton.styleFrom(
                          foregroundColor: XC.textDim,
                          textStyle: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: const Text(
                          'Abrir la web si falla la instalación',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
