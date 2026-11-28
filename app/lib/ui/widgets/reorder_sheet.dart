import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/library_store.dart';

/// Cambia el orden de una canción sin arrastrar: subir, bajar o bromear con
/// los extremos. Se abre con una pulsación larga en la fila de la playlist.
Future<void> showReorderSheet(
  BuildContext context, {
  required String collectionId,
  required String trackId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: XC.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (_) => _ReorderSheet(collectionId: collectionId, trackId: trackId),
  );
}

class _ReorderSheet extends StatefulWidget {
  const _ReorderSheet({required this.collectionId, required this.trackId});

  final String collectionId;
  final String trackId;

  @override
  State<_ReorderSheet> createState() => _ReorderSheetState();
}

class _ReorderSheetState extends State<_ReorderSheet> {
  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    final collection = library.collectionById(widget.collectionId);
    if (collection == null) {
      return const SizedBox(
        height: 120,
        child: Center(child: Text('Lista no disponible')),
      );
    }
    final index = collection.tracks.indexWhere((t) => t.id == widget.trackId);
    if (index < 0) {
      return const SizedBox(
        height: 120,
        child: Center(child: Text('Canción no disponible')),
      );
    }
    final track = collection.tracks[index];
    final total = collection.tracks.length;

    void move(int to) {
      if (library.moveTrackInCollection(
        widget.collectionId,
        widget.trackId,
        to,
      )) {
        setState(() {});
      }
    }

    Widget action(IconData icon, String label, int to, bool enabled) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: FilledButton.tonalIcon(
          onPressed: enabled ? () => move(to) : null,
          icon: Icon(icon, size: 18),
          label: Text(label),
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white.withValues(alpha: 0.09),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
        ),
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Cambiar orden',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              track.title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: XC.textSoft),
            ),
            const SizedBox(height: 4),
            Text(
              'Puesto ${index + 1} de $total',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: XC.textDim),
            ),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                action(
                  Icons.vertical_align_top_rounded,
                  'Al inicio',
                  0,
                  index > 0,
                ),
                action(
                  Icons.arrow_upward_rounded,
                  'Subir',
                  index - 1,
                  index > 0,
                ),
                action(
                  Icons.arrow_downward_rounded,
                  'Bajar',
                  index + 1,
                  index < total - 1,
                ),
                action(
                  Icons.vertical_align_bottom_rounded,
                  'Al final',
                  total - 1,
                  index < total - 1,
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(foregroundColor: XC.textSoft),
              child: const Text('Listo'),
            ),
          ],
        ),
      ),
    );
  }
}
