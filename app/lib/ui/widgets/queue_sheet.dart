import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/track.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import 'common.dart';

/// Hoja inferior con la cola de reproducción.
class QueueSheet extends StatelessWidget {
  const QueueSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const QueueSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerService>();
    final height = MediaQuery.sizeOf(context).height;
    return Container(
      height: height * 0.72,
      decoration: const BoxDecoration(
        color: XC.bgSoft,
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        border: Border(top: BorderSide(color: XC.border)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 10),
            child: Row(
              children: [
                const Text(
                  'Cola de reproducción',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                const Spacer(),
                Text(
                  plural(player.queue.length, 'canción', 'canciones'),
                  style: const TextStyle(
                    fontSize: 12,
                    color: XC.textDim,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded),
                  color: XC.textSoft,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: player.queue.isEmpty
                ? const EmptyState(
                    icon: Icons.queue_music_rounded,
                    title: 'La cola esta vacia',
                    subtitle: 'Reproduce algo para llenarla.',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 8,
                    ),
                    itemCount: player.queue.length,
                    itemBuilder: (context, i) {
                      final track = player.queue[i];
                      final isCurrent = player.index == i;
                      return _QueueRow(
                        track: track,
                        index: i,
                        isCurrent: isCurrent,
                        onTap: () => player.jumpTo(i),
                        onRemove: () => player.removeFromQueue(track),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _QueueRow extends StatefulWidget {
  const _QueueRow({
    required this.track,
    required this.index,
    required this.isCurrent,
    required this.onTap,
    required this.onRemove,
  });

  final Track track;
  final int index;
  final bool isCurrent;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  State<_QueueRow> createState() => _QueueRowState();
}

class _QueueRowState extends State<_QueueRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    final downloaded = library.isDownloaded(widget.track.id);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: _hover
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Artwork(track: widget.track, size: 42, radius: 5),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: widget.isCurrent ? XC.accent : XC.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            widget.track.cleanArtist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: XC.textDim,
                            ),
                          ),
                        ),
                        if (downloaded) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.offline_pin_rounded,
                            size: 12,
                            color: XC.accent,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (widget.isCurrent)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(
                    Icons.graphic_eq_rounded,
                    color: XC.accent,
                    size: 18,
                  ),
                ),
              AnimatedOpacity(
                opacity: _hover || widget.isCurrent ? 1 : 0,
                duration: const Duration(milliseconds: 140),
                child: IconAction(
                  icon: Icons.close_rounded,
                  tooltip: 'Quitar de la cola',
                  onPressed: widget.onRemove,
                  size: 16,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
