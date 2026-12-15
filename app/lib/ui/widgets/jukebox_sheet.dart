import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme.dart';
import '../../services/jukebox_service.dart';
import 'common.dart';

Future<void> showJukeboxSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _JukeboxSheet(),
  );
}

class _JukeboxSheet extends StatefulWidget {
  const _JukeboxSheet();
  @override
  State<_JukeboxSheet> createState() => _JukeboxSheetState();
}

class _JukeboxSheetState extends State<_JukeboxSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _start() async {
    setState(() { _busy = true; _error = null; });
    try {
      await context.read<JukeboxService>().start();
    } catch (e) {
      _error = 'No se pudo iniciar la sesión. Conéctate a Wi-Fi o activa hotspot.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _stop() async {
    await context.read<JukeboxService>().stop();
  }

  @override
  Widget build(BuildContext context) {
    final jb = context.watch<JukeboxService>();
    final bottom = MediaQuery.paddingOf(context).bottom;
    final url = jb.url;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: EdgeInsets.fromLTRB(20, 18, 20, 16 + bottom),
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
      decoration: BoxDecoration(
        color: const Color(0xFF151518),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(99))),
          const SizedBox(height: 18),
          Container(width: 56, height: 56, decoration: BoxDecoration(color: const Color(0xFF7C6CFF).withValues(alpha: 0.16), borderRadius: BorderRadius.circular(18)), child: const Icon(Icons.qr_code_2_rounded, color: Color(0xFFB8AEFF), size: 30)),
          const SizedBox(height: 14),
          const Text('Jukebox por QR', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: -0.6)),
          const SizedBox(height: 8),
          const Text(
            'Crea una sesión en vivo. Tus amigos escanean el QR y agregan canciones a tu cola desde su navegador (misma Wi-Fi o hotspot). Sin cuenta.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.55, color: XC.textSoft),
          ),
          const SizedBox(height: 18),
          if (!jb.running) ...[
            if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_error!, style: const TextStyle(color: XC.danger, fontSize: 12))),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: _busy ? null : _start,
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF7C6CFF), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.wifi_tethering_rounded),
              label: const Text('Iniciar sesión Jukebox', style: TextStyle(fontWeight: FontWeight.w800)),
            )),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
              child: QrImageView(data: url!, size: 210, backgroundColor: Colors.white),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Expanded(child: Text(url!, style: const TextStyle(fontSize: 12, color: XC.textSoft))),
                IconButton(onPressed: () async { await Clipboard.setData(ClipboardData(text: url!)); if (context.mounted) showToast(context, 'Enlace copiado'); }, icon: const Icon(Icons.copy_rounded, size: 18)),
              ]),
            ),
            const SizedBox(height: 10),
            Text('Canciones agregadas por invitados: ${jb.totalAdded}', style: const TextStyle(fontSize: 12.5, color: XC.textSoft, fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            if (jb.requests.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(14)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Últimas agregadas', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: XC.textSoft)),
                  const SizedBox(height: 8),
                  for (final r in jb.requests.take(6))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text('• ${r['title']} — ${r['by']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: XC.textDim)),
                    ),
                ]),
              ),
            const SizedBox(height: 14),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: _stop,
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: BorderSide(color: Colors.white.withValues(alpha: 0.18)), padding: const EdgeInsets.symmetric(vertical: 13), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              icon: const Icon(Icons.stop_circle_outlined),
              label: const Text('Detener sesión'),
            )),
          ],
          const SizedBox(height: 8),
          const Text('Funciona mientras XSOUND esté abierto y los dispositivos estén en la misma red.', style: TextStyle(fontSize: 11, color: XC.textDim, height: 1.35), textAlign: TextAlign.center),
        ]),
      ),
    );
  }
}
