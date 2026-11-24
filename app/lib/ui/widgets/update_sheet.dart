import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../core/update_config.dart';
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

class _UpdateSheet extends StatelessWidget {
  const _UpdateSheet({required this.update, required this.service});

  final AppUpdate update;
  final UpdateService service;

  @override
  Widget build(BuildContext context) {
    final current = service.currentVersion.isEmpty
        ? 'la versión instalada'
        : 'la ${service.currentVersion}';
    final bottomInset = MediaQuery.paddingOf(context).bottom;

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
                        colors: [XC.accent, Color(0xFF7C5CFF)],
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
                    'Nueva versión disponible',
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
                        : 'XSOUND ${update.version} ya está lista. Estás en $current.',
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
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.maybeOf(context);
                        final ok = await service.openDownloadPage(update);
                        if (context.mounted) Navigator.of(context).maybePop();
                        if (!ok && messenger != null) {
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text(
                                'No se pudo abrir el navegador. Entra a '
                                '$kSiteUrl y descarga la app.',
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.download_rounded, size: 20),
                      label: const Text('Actualizar ahora'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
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
                    onPressed: () => Navigator.of(context).maybePop(),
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
                    'Se abrirá tu página de descarga en el navegador.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: XC.textDim.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
