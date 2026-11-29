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

class _ShareSheet extends StatefulWidget {
  const _ShareSheet({required this.collection, required this.link});

  final MusicCollection collection;
  final String link;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final collection = widget.collection;
    final link = widget.link;
    final links = PlaylistShare.qrLinks(collection);
    if (_page >= links.length) _page = 0;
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
                data: links[_page],
                size: links.length > 1 ? 258 : 220,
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
            if (links.length > 1) ...[
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: () =>
                        setState(() => _page = (_page - 1) % links.length),
                    icon: const Icon(Icons.arrow_back_rounded),
                    color: Colors.white,
                    tooltip: 'Parte anterior',
                  ),
                  Text(
                    'Parte ${_page + 1} de ${links.length}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  IconButton(
                    onPressed: () =>
                        setState(() => _page = (_page + 1) % links.length),
                    icon: const Icon(Icons.arrow_forward_rounded),
                    color: Colors.white,
                    tooltip: 'Parte siguiente',
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Text(
              links.length > 1
                  ? 'Lista grande: escanea las ${links.length} partes en orden '
                        'con el mismo móvil. También puedes copiar el enlace '
                        'completo.'
                  : 'Que la otra persona abra XSOUND → Biblioteca → + → Escanear QR.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11.5,
                color: XC.textDim,
                height: 1.45,
              ),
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
  final Map<String, List<String?>> _chunks = {};
  bool _handled = false;
  String? _status;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finish(MusicCollection collection) {
    _handled = true;
    _controller.stop();
    Navigator.of(context).pop(collection);
  }

  /// Acepta un enlace completo o una de las partes de un QR partido. Devuelve
  /// true si el valor era de XSOUND, aunque falten más partes por escanear.
  bool _take(String value) {
    if (_handled) return true;
    final full = PlaylistShare.decode(value);
    if (full != null) {
      _finish(full);
      return true;
    }
    final chunk = PlaylistShare.parseChunk(value);
    if (chunk == null) return false;

    final parts = _chunks.putIfAbsent(
      chunk.key,
      () => List<String?>.filled(chunk.total, null),
    );
    if (parts.length != chunk.total) return false;
    if (parts[chunk.part - 1] == chunk.data) return true; // fotograma repetido
    parts[chunk.part - 1] = chunk.data;

    if (parts.any((p) => p == null)) {
      setState(
        () => _status =
            'Parte ${chunk.part} de ${chunk.total} capturada. Escanea la siguiente.',
      );
      return true;
    }
    final joined = PlaylistShare.decodeCollected(_chunks, chunk.key);
    if (joined != null) {
      _finish(joined);
      return true;
    }
    _chunks.remove(chunk.key);
    setState(
      () =>
          _status = 'No se pudo juntar el QR. Empieza de nuevo por la parte 1.',
    );
    return true;
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue ?? barcode.displayValue;
      if (value == null || value.isEmpty) continue;
      if (_take(value)) return;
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
                  if (_status != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _status!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final data = await Clipboard.getData(
                        Clipboard.kTextPlain,
                      );
                      final text = data?.text?.trim();
                      if (!mounted || text == null || text.isEmpty) return;
                      if (!_take(text) && context.mounted) {
                        showToast(
                          context,
                          'Ese enlace no es de XSOUND',
                          error: true,
                        );
                      }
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
