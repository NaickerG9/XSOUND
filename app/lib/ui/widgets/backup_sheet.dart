import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/backup_service.dart';
import '../../services/library_store.dart';
import 'common.dart';

/// Hoja de respaldo: guardar la biblioteca en un JSON o traerla de otro móvil.
class BackupSheet extends StatefulWidget {
  const BackupSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: XC.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const BackupSheet(),
    );
  }

  @override
  State<BackupSheet> createState() => _BackupSheetState();
}

class _BackupSheetState extends State<BackupSheet> {
  static const BackupService _backup = BackupService();
  bool _busy = false;

  Future<void> _export() async {
    final library = context.read<LibraryStore>();
    setState(() => _busy = true);
    try {
      final file = await _backup.shareBackup(library);
      if (!mounted) return;
      final name = file.path.split(RegExp(r'[\\/]')).last;
      showToast(context, 'Respaldo creado: $name');
      Navigator.of(context).maybePop();
    } on Object catch (e) {
      if (!mounted) return;
      showToast(context, 'No se pudo crear el respaldo: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final library = context.read<LibraryStore>();
    setState(() => _busy = true);
    try {
      final result = await _backup.pickAndImport(library);
      if (!mounted || result.cancelled) return;
      showToast(
        context,
        'Respaldo de ${result.device} importado: '
        '${result.collections} listas y ${result.added} canciones nuevas.',
      );
      Navigator.of(context).maybePop();
    } on BackupException catch (e) {
      if (!mounted) return;
      showToast(context, e.message, error: true);
    } on Object catch (e) {
      if (!mounted) return;
      showToast(context, 'No se pudo importar: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: XC.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.backup_rounded, color: XC.accent, size: 23),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Traspasar mi música',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded),
                  color: XC.textDim,
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Guarda tus Me gusta, playlists y álbumes en un archivo JSON y '
              'ábrelo en otro teléfono. Sin cuentas, sin nube y sin internet.',
              style: TextStyle(fontSize: 12.5, height: 1.5, color: XC.textSoft),
            ),
            const SizedBox(height: 5),
            const Text(
              'El audio descargado no viaja en el respaldo: al importar, XSOUND '
              'vuelve a bajar las canciones que tengas guardadas.',
              style: TextStyle(fontSize: 11, height: 1.45, color: XC.textDim),
            ),
            const SizedBox(height: 20),
            _BackupOption(
              icon: Icons.ios_share_rounded,
              title: 'Exportar respaldo',
              subtitle: 'Crea el JSON y lo abre para guardarlo o enviarlo.',
              onTap: _busy ? null : _export,
            ),
            const SizedBox(height: 10),
            _BackupOption(
              icon: Icons.file_open_rounded,
              title: 'Importar respaldo',
              subtitle:
                  'Elige un JSON de XSOUND y une sus listas sin duplicar.',
              onTap: _busy ? null : _import,
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BackupOption extends StatelessWidget {
  const _BackupOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.04),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 21, color: XC.accent),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11,
                        height: 1.35,
                        color: XC.textDim,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: XC.textDim,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
