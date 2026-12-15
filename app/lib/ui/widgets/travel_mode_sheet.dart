import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/track.dart';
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

  Future<void> _apply({required bool prepare}) async {
    if (_selected.length < 4) {
      showToast(context, 'Elige al menos 4 artistas favoritos');
      return;
    }
    setState(() => _saving = true);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    if (!mounted) return;
    final library = context.read<LibraryStore>();
    library.setTravelArtists(_selected.toList());
    library.setTravelModeEnabled(true);
    final playlist = library.ensureTravelPlaylist(regenerate: true);
    final dm = context.read<DownloadManager>();
    dm.enqueueAll(playlist.tracks);
    if (prepare) {
      library.setOfflineMode(true);
    }
    if (!mounted) return;
    setState(() => _saving = false);
    showToast(
      context,
      prepare
          ? 'Modo Viaje preparado: ${playlist.count} canciones, listo sin conexión'
          : 'Modo Viaje actualizado (${playlist.count} canciones)',
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    final suggestions = library.travelArtistSuggestions(limit: 30);
    final playlist = library.travelPlaylist;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final ready = _selected.length >= 4;
    final tracks = playlist?.tracks ?? const [];
    final downloaded = tracks.where((t) => library.isDownloaded(t.id)).length;
    final total = tracks.length;
    final size = tracks.fold<int>(0, (sum, t) {
      final info = library.downloadOf(t.id);
      return sum + (info.sizeBytes ?? 0);
    });

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: EdgeInsets.fromLTRB(20, 18, 20, 16 + bottom),
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
      decoration: BoxDecoration(
        color: const Color(0xFF151518),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(99)))),
          const SizedBox(height: 18),
          Row(
            children: [
              Container(width: 48, height: 48, decoration: BoxDecoration(color: const Color(0xFF7DD3FC).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(16)), child: const Icon(Icons.luggage_rounded, color: Color(0xFF7DD3FC), size: 26)),
              const SizedBox(width: 12),
              const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Modo Viaje', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
                SizedBox(height: 2),
                Text('Tu música lista para ir sin conexión.', style: TextStyle(fontSize: 12.5, color: XC.textDim)),
              ])),
              Switch(value: library.travelModeEnabled, onChanged: (v) {
                if (v && !library.travelModeReady && _selected.length < 4) {
                  showToast(context, 'Primero elige al menos 4 artistas');
                  return;
                }
                library.setTravelModeEnabled(v);
                if (v && library.travelPlaylist == null) library.ensureTravelPlaylist(regenerate: true);
              }),
            ],
          ),
          const SizedBox(height: 12),
          const Text('Elige al menos 4 artistas favoritos. XSOUND arma una playlist anclada "Modo Viaje" con tus más escuchadas y canciones afines, lista para offline.', style: TextStyle(fontSize: 12.5, height: 1.5, color: XC.textSoft)),
          const SizedBox(height: 12),
          const Text('Duración del viaje', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: XC.textSoft)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final m in const [30, 60, 120, 180, 480])
              ChoiceChip(
                label: Text(m < 60 ? '$m min' : '${m ~/ 60} h'),
                selected: library.travelDurationMinutes == m,
                onSelected: (_) => context.read<LibraryStore>().setTravelDurationMinutes(m),
                selectedColor: const Color(0xFF7DD3FC).withValues(alpha: 0.22),
                labelStyle: TextStyle(color: library.travelDurationMinutes == m ? Colors.white : XC.textSoft, fontWeight: FontWeight.w600),
                side: BorderSide(color: library.travelDurationMinutes == m ? const Color(0xFF7DD3FC).withValues(alpha: 0.5) : Colors.white.withValues(alpha: 0.10)),
                backgroundColor: Colors.white.withValues(alpha: 0.04),
              ),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _FilterChip(label: 'Solo descargadas', value: library.travelOnlyDownloaded, onChanged: (v) => context.read<LibraryStore>().setTravelOnlyDownloaded(v)),
            _FilterChip(label: 'Priorizar no escuchadas', value: library.travelPreferUnheard, onChanged: (v) => context.read<LibraryStore>().setTravelPreferUnheard(v)),
            _FilterChip(label: 'Evitar repetidas recientes', value: library.travelAvoidRecent, onChanged: (v) => context.read<LibraryStore>().setTravelAvoidRecent(v)),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Text('Tus artistas (${_selected.length}/4 mínimo)', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: XC.textSoft)),
            const Spacer(),
            if (playlist != null)
              TextButton(onPressed: () { Navigator.pop(context); CollectionScreen.open(context, playlist.id); }, child: const Text('Ver playlist')),
          ]),
          const SizedBox(height: 8),
          Flexible(
            child: suggestions.isEmpty
                ? Container(width: double.infinity, padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(14)), child: const Text('Aún no hay suficientes artistas en tu historial. Escucha algunas canciones y vuelve aquí para configurar Modo Viaje.', style: TextStyle(fontSize: 12.5, color: XC.textDim, height: 1.45)))
                : SingleChildScrollView(child: Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final artist in suggestions)
                      FilterChip(
                        selected: _selected.contains(artist.name),
                        label: Text(artist.name),
                        onSelected: (_) => _toggle(artist.name),
                        selectedColor: const Color(0xFF7DD3FC).withValues(alpha: 0.22),
                        checkmarkColor: const Color(0xFF7DD3FC),
                        side: BorderSide(color: _selected.contains(artist.name) ? const Color(0xFF7DD3FC).withValues(alpha: 0.5) : Colors.white.withValues(alpha: 0.10)),
                        backgroundColor: Colors.white.withValues(alpha: 0.04),
                        labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _selected.contains(artist.name) ? Colors.white : XC.textSoft),
                      ),
                  ])),
          ),
          const SizedBox(height: 12),
          if (playlist != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(Icons.playlist_add_check_rounded, color: Color(0xFF7DD3FC), size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Playlist anclada: $total canciones · $downloaded/$total descargadas', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                ]),
                const SizedBox(height: 8),
                ClipRRect(borderRadius: BorderRadius.circular(999), child: LinearProgressIndicator(value: total == 0 ? 0 : downloaded / total, minHeight: 5, backgroundColor: Colors.white.withValues(alpha: 0.08), valueColor: const AlwaysStoppedAnimation(Color(0xFF7DD3FC)))),
                const SizedBox(height: 6),
                Text(size > 0 ? 'Guardado offline: ${formatBytes(size)}' : 'Descarga la lista para guardarla sin conexión.', style: const TextStyle(fontSize: 11, color: XC.textDim)),
              ]),
            ),
            const SizedBox(height: 10),
          ],
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _saving ? null : () => _apply(prepare: false),
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: BorderSide(color: Colors.white.withValues(alpha: 0.18)), padding: const EdgeInsets.symmetric(vertical: 13), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Actualizar lista'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: _saving ? null : () => _apply(prepare: true),
                style: FilledButton.styleFrom(backgroundColor: ready ? const Color(0xFF7DD3FC) : XC.surfaceHi, foregroundColor: ready ? Colors.black : XC.textDim, padding: const EdgeInsets.symmetric(vertical: 13), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.luggage_rounded, size: 18),
                label: const Text('Preparar viaje', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          const Text('“Preparar viaje” regenera la lista, descarga lo faltante y activa modo sin conexión.', style: TextStyle(fontSize: 11, color: XC.textDim, height: 1.35)),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.value, required this.onChanged});
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(label),
      selected: value,
      onSelected: onChanged,
      selectedColor: const Color(0xFF7DD3FC).withValues(alpha: 0.18),
      checkmarkColor: const Color(0xFF7DD3FC),
      side: BorderSide(color: value ? const Color(0xFF7DD3FC).withValues(alpha: 0.45) : Colors.white.withValues(alpha: 0.10)),
      backgroundColor: Colors.white.withValues(alpha: 0.04),
      labelStyle: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: value ? Colors.white : XC.textSoft),
    );
  }
}
