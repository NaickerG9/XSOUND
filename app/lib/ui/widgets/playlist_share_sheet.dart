import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme.dart';
import '../../models/collection.dart';
import '../../models/track.dart';
import '../../services/library_store.dart';
import '../../services/playlist_share.dart';
import '../transitions.dart';
import 'common.dart';

/// Muestra el QR y el enlace de una playlist para pasarla a otro móvil.
Future<void> showPlaylistShareSheet(
  BuildContext context,
  MusicCollection collection,
) {
  final link = PlaylistShare.encode(collection);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: XC.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (_) => _ShareSheet(collection: collection, link: link),
  );
}

class _ShareSheet extends StatelessWidget {
  const _ShareSheet({required this.collection, required this.link});

  final MusicCollection collection;
  final String link;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(22, 14, 22, 22 + bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Compartir ${collection.isAlbum ? 'álbum' : 'playlist'}',
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${collection.name} · ${plural(collection.count, 'canción', 'canciones')}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: XC.textSoft),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: QrImageView(
                data: link,
                size: 220,
                backgroundColor: Colors.white,
                errorCorrectionLevel: QrErrorCorrectLevel.L,
                eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: Colors.black,
                ),
                dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: Colors.black,
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Que la otra persona abra XSOUND → Biblioteca → + → Escanear QR.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: XC.textDim, height: 1.45),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: link));
                      if (context.mounted) {
                        showToast(context, 'Enlace copiado');
                      }
                    },
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text('Copiar enlace'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.2),
                      ),
                      minimumSize: const Size(0, 44),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => SharePlus.instance.share(
                      ShareParams(
                        text:
                            'Mira esta ${collection.isAlbum ? 'álbum' : 'playlist'} en XSOUND: $link',
                        subject: collection.name,
                      ),
                    ),
                    icon: const Icon(Icons.share_rounded, size: 17),
                    label: const Text('Compartir'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      minimumSize: const Size(0, 44),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Escanea un QR de XSOUND y devuelve la playlist que contiene.
Future<MusicCollection?> scanPlaylistQr(BuildContext context) {
  return Navigator.of(context)
      .push<MusicCollection>(XPage.route(page: const _ScanScreen()));
}

class _ScanScreen extends StatefulWidget {
  const _ScanScreen();

  @override
  State<_ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<_ScanScreen> {
  final MobileScannerController _controller = MobileScannerController();
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue ?? barcode.displayValue;
      if (value == null || value.isEmpty) continue;
      final collection = PlaylistShare.decode(value);
      if (collection == null) continue;
      _handled = true;
      _controller.stop();
      Navigator.of(context).pop(collection);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Escanear QR de XSOUND'),
      ),
      body: Stack(
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 2),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 30,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(
                children: [
                  const Text(
                    'Apunta al QR de una playlist o álbum de XSOUND',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final data = await Clipboard.getData(
                        Clipboard.kTextPlain,
                      );
                      final text = data?.text?.trim();
                      if (!mounted || text == null || text.isEmpty) return;
                      final collection = PlaylistShare.decode(text);
                      if (collection == null) {
                        showToast(
                          context,
                          'Ese enlace no es de XSOUND',
                          error: true,
                        );
                        return;
                      }
                      _handled = true;
                      _controller.stop();
                      if (context.mounted)
                        Navigator.of(context).pop(collection);
                    },
                    icon: const Icon(Icons.content_paste_rounded, size: 17),
                    label: const Text('Pegar enlace'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pregunta antes de guardar y fusiona la playlist recibida en la biblioteca.
Future<MusicCollection?> importSharedCollection(
  BuildContext context,
  MusicCollection shared,
) async {
  final library = context.read<LibraryStore>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Añadir a tu biblioteca'),
      content: Text(
        '${shared.name}\n${plural(shared.count, 'canción', 'canciones')}. '
        'Las canciones se buscarán en YouTube al reproducirlas.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: Colors.black,
          ),
          child: const Text('Añadir'),
        ),
      ],
    ),
  );
  if (ok != true) return null;
  final existing = library.collectionById(shared.id);
  if (existing == null) {
    return library.saveCollection(shared);
  }
  final merged = <String, dynamic>{};
  for (final t in [...existing.tracks, ...shared.tracks]) {
    merged[t.id] = t;
  }
  library.setCollectionTracks(existing.id, List<Track>.from(merged.values));
  return existing;
}
