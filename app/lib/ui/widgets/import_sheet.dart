import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/collection.dart';
import '../../services/library_store.dart';
import '../../services/spotify_import.dart';
import 'common.dart';

/// Importa una playlist o un álbum de Spotify pegando el enlace.
class SpotifyImportSheet extends StatefulWidget {
  const SpotifyImportSheet({super.key});

  static Future<MusicCollection?> show(BuildContext context) {
    return showModalBottomSheet<MusicCollection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: XC.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => const SpotifyImportSheet(),
    );
  }

  @override
  State<SpotifyImportSheet> createState() => _SpotifyImportSheetState();
}

class _SpotifyImportSheetState extends State<SpotifyImportSheet> {
  final TextEditingController _controller = TextEditingController();
  bool _running = false;
  String? _error;
  int _done = 0;
  int _total = 0;
  String _label = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (!mounted) return;
    if (text == null || text.isEmpty) {
      showToast(context, 'El portapapeles está vacío', error: true);
      return;
    }
    setState(() => _controller.text = text);
  }

  Future<void> _import() async {
    final link = _controller.text.trim();
    if (link.isEmpty) {
      setState(
        () => _error = 'Pega el enlace de una playlist o un álbum de Spotify.',
      );
      return;
    }
    setState(() {
      _running = true;
      _error = null;
      _done = 0;
      _total = 0;
      _label = 'Leyendo Spotify…';
    });

    final job = context.read<SpotifyImportJob>();
    final library = context.read<LibraryStore>();

    try {
      final collection = await job.run(
        link,
        onProgress: (done, total, label) {
          if (!mounted) return;
          setState(() {
            _done = done;
            _total = total;
            _label = label;
          });
        },
      );

      if (!mounted) return;
      // Si ya existe esa lista, la guardamos como copia nueva.
      final saved = library.collectionById(collection.id) == null
          ? library.saveCollection(collection)
          : library.createCollection(
              name: '${collection.name} (copia)',
              isAlbum: collection.isAlbum,
              artist: collection.artist,
              coverUrl: collection.coverUrl,
              source: 'spotify',
              tracks: collection.tracks,
            );
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on SpotifyImportException catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _error = 'Algo salió mal al importar. Revisa tu conexión e intenta de nuevo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final progress = _total == 0 ? null : (_done / _total).clamp(0.0, 1.0);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(22, 14, 22, 18 + bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1DB954).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.queue_music_rounded,
                    color: Color(0xFF1DB954),
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Importar de Spotify',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Tus playlists y álbumes, traídos a XSOUND',
                        style: TextStyle(fontSize: 12, color: XC.textDim),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (!_running) ...[
              TextField(
                controller: _controller,
                enabled: !_running,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: 'https://open.spotify.com/playlist/…',
                  prefixIcon: const Icon(Icons.link_rounded, size: 19),
                  suffixIcon: IconButton(
                    tooltip: 'Pegar',
                    onPressed: _paste,
                    icon: const Icon(Icons.content_paste_rounded, size: 18),
                  ),
                ),
                onSubmitted: (_) => _import(),
              ),
              const SizedBox(height: 12),
              const Text(
                'En Spotify: toca ⋯ → Compartir → Copiar enlace. '
                'Funciona con enlaces públicos; las listas privadas no se pueden leer.',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: XC.textDim,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: XC.danger.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: XC.danger.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 17,
                        color: XC.danger,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: XC.textSoft,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _import,
                  icon: const Icon(Icons.cloud_download_rounded, size: 19),
                  label: const Text('Importar ahora'),
                  style: FilledButton.styleFrom(
                    backgroundColor: XC.accent,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    textStyle: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ] else ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 7,
                  backgroundColor: XC.surfaceHi,
                  valueColor: AlwaysStoppedAnimation(XC.accent),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                _total == 0 ? _label : 'Buscando en YouTube $_done de $_total',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: XC.textDim),
              ),
              const SizedBox(height: 16),
              const Text(
                'Esto puede tardar un poco: buscamos cada canción una por una.',
                style: TextStyle(fontSize: 11.5, color: XC.textDim),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
