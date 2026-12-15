import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/download_manager.dart';
import '../../services/library_store.dart';
import '../screens/collection_screen.dart';
import 'common.dart';

Future<void> showTravelModeSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _TravelModeSheet(),
  );
}

class _TravelModeSheet extends StatefulWidget {
  const _TravelModeSheet();

  @override
  State<_TravelModeSheet> createState() => _TravelModeSheetState();
}

class _TravelModeSheetState extends State<_TravelModeSheet> {
  final Set<String> _selected = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final library = context.read<LibraryStore>();
    _selected.addAll(library.travelArtists);
  }

  void _toggle(String name) {
    setState(() {
      if (_selected.contains(name)) {
        _selected.remove(name);
      } else {
        _selected.add(name);
      }
    });
  }

  Future<void> _activate() async {
    if (_selected.length < 4) {
      showToast(context, 'Elige al menos 4 artistas favoritos');
      return;
    }
    setState(() => _saving = true);
    final library = context.read<LibraryStore>();
    library.setTravelArtists(_selected.toList());
    library.setTravelModeEnabled(true);
    final playlist = library.ensureTravelPlaylist(regenerate: true);
    // Descarga las canciones de la lista para que quede lista sin conexión.
    final dm = context.read<DownloadManager>();
    dm.enqueueAll(playlist.tracks);
    if (!mounted) return;
    setState(() => _saving = false);
    showToast(context, 'Modo Viaje listo (${playlist.count} canciones)');
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    final suggestions = library.travelArtistSuggestions(limit: 30);
    final playlist = library.travelPlaylist;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final ready = _selected.length >= 4;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: EdgeInsets.fromLTRB(20, 18, 20, 16 + bottom),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.84,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF151518),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFF7DD3FC).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.luggage_rounded,
                    color: Color(0xFF7DD3FC), size: 26),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Modo Viaje',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Tu música lista para ir sin conexión.',
                      style: TextStyle(fontSize: 12.5, color: XC.textDim),
                    ),
                  ],
                ),
              ),
              Switch(
                value: library.travelModeEnabled,
                onChanged: (v) {
                  if (v && !library.travelModeReady && _selected.length < 4) {
                    showToast(context, 'Primero elige al menos 4 artistas');
                    return;
                  }
                  library.setTravelModeEnabled(v);
                  if (v && library.travelPlaylist == null) {
                    library.ensureTravelPlaylist(regenerate: true);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Elige al menos 4 artistas favoritos. XSOUND creará una playlist anclada "Modo Viaje" con tus más escuchadas y canciones afines de tu biblioteca, y las guardará para oírlas sin conexión.',
            style: TextStyle(fontSize: 12.5, height: 1.5, color: XC.textSoft),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                'Tus artistas (${_selected.length}/4 mínimo)',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: XC.textSoft,
                ),
              ),
              const Spacer(),
              if (playlist != null)
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    CollectionScreen.open(context, playlist.id);
                  },
                  child: const Text('Ver playlist'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Flexible(
            child: suggestions.isEmpty
                ? Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Text(
                      'Aún no hay suficientes artistas en tu historial. Escucha algunas canciones y vuelve aquí para configurar Modo Viaje.',
                      style: TextStyle(fontSize: 12.5, color: XC.textDim, height: 1.45),
                    ),
                  )
                : SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final artist in suggestions)
                          FilterChip(
                            selected: _selected.contains(artist.name),
                            label: Text(artist.name),
                            onSelected: (_) => _toggle(artist.name),
                            selectedColor: const Color(0xFF7DD3FC).withValues(alpha: 0.22),
                            checkmarkColor: const Color(0xFF7DD3FC),
                            side: BorderSide(
                              color: _selected.contains(artist.name)
                                  ? const Color(0xFF7DD3FC).withValues(alpha: 0.5)
                                  : Colors.white.withValues(alpha: 0.10),
                            ),
                            backgroundColor: Colors.white.withValues(alpha: 0.04),
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _selected.contains(artist.name)
                                  ? Colors.white
                                  : XC.textSoft,
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 14),
          if (playlist != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(Icons.playlist_add_check_rounded,
                      color: Color(0xFF7DD3FC), size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Playlist anclada: ${playlist.count} canciones',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      final dm = context.read<DownloadManager>();
                      dm.enqueueAll(playlist.tracks);
                      showToast(context, 'Descargando Modo Viaje para offline');
                    },
                    child: const Text('Descargar'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _saving ? null : _activate,
              style: FilledButton.styleFrom(
                backgroundColor: ready ? const Color(0xFF7DD3FC) : XC.surfaceHi,
                foregroundColor: ready ? Colors.black : XC.textDim,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.luggage_rounded),
              label: Text(
                playlist == null ? 'Crear Modo Viaje' : 'Actualizar Modo Viaje',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tip: puedes añadir más canciones a la playlist desde cualquier menú de canción.',
            style: TextStyle(fontSize: 11, color: XC.textDim, height: 1.35),
          ),
        ],
      ),
    );
  }
}
