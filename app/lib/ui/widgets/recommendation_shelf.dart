import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/track.dart';
import '../../services/library_store.dart';
import '../../services/youtube_service.dart';
import 'common.dart';
import 'media_card.dart';

/// Canciones parecidas a lo que más escuchas. Se calcula en el teléfono con
/// YouTube; si no hay conexión, recomienda lo que ya está descargado.
class RecommendationShelf extends StatefulWidget {
  const RecommendationShelf({super.key, required this.wide});

  final bool wide;

  @override
  State<RecommendationShelf> createState() => _RecommendationShelfState();
}

class _RecommendationShelfState extends State<RecommendationShelf> {
  List<Track> _tracks = const [];
  bool _loading = true;
  int _request = 0;
  String? _seedTitle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant RecommendationShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.wide != widget.wide && _tracks.isEmpty) _load();
  }

  List<Track> _seeds(LibraryStore library) {
    final out = <Track>[];
    final seen = <String>{};
    for (final track in [
      ...library.recents,
      ...library.liked,
      ...library.downloadedTracks,
    ]) {
      if (seen.add(track.id)) out.add(track);
    }
    return out;
  }

  Future<void> _load() async {
    if (!mounted) return;
    final library = context.read<LibraryStore>();
    final youtube = context.read<YouTubeService>();
    final seeds = _seeds(library);
    if (seeds.isEmpty) {
      if (mounted) {
        setState(() {
          _tracks = const [];
          _loading = false;
          _seedTitle = null;
        });
      }
      return;
    }

    final token = ++_request;
    setState(() => _loading = true);

    var out = <Track>[];
    if (!library.offlineMode) {
      try {
        // Varias semillas (recientes, me gusta y descargas), no solo la
        // última canción: así las recomendaciones suenan a todos tus gustos.
        out = await youtube.tasteRadio(
          seeds: seeds,
          exclude: seeds.map((t) => t.id).toSet(),
          limit: 12,
        );
      } catch (_) {
        out = const [];
      }
    }
    if (out.isEmpty) {
      // Sin internet (o si YouTube no responde) recomendamos tu propia música,
      // empezando por lo último que escuchaste.
      out = seeds.skip(1).take(12).toList();
    }

    if (!mounted || token != _request) return;
    setState(() {
      _tracks = out;
      _loading = false;
      _seedTitle = seeds.first.cleanArtist.isEmpty
          ? seeds.first.title
          : seeds.first.cleanArtist;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_loading && _tracks.isEmpty) return const SizedBox.shrink();

    final width = widget.wide ? 156.0 : 136.0;
    final library = context.watch<LibraryStore>();

    return Padding(
      padding: EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              widget.wide ? 34 : 18,
              6,
              widget.wide ? 26 : 10,
              8,
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: XC.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    size: 17,
                    color: XC.accent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Hecho para ti',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                        ),
                      ),
                      Text(
                        _loading
                            ? 'Buscando música parecida a tus gustos…'
                            : library.offlineMode
                            ? 'Tu música descargada, lista para sonar'
                            : _seedTitle == null
                            ? 'Música parecida a lo que escuchas'
                            : 'Porque escuchas a $_seedTitle',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, color: XC.textDim),
                      ),
                    ],
                  ),
                ),
                IconAction(
                  icon: Icons.refresh_rounded,
                  tooltip: 'Otras recomendaciones',
                  size: 18,
                  onPressed: _loading ? () {} : _load,
                ),
              ],
            ),
          ),
          SizedBox(
            height: width + 50,
            child: _loading
                ? ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.symmetric(
                      horizontal: widget.wide ? 28 : 12,
                    ),
                    itemCount: 4,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (_, __) => Padding(
                      padding: const EdgeInsets.all(6),
                      child: SizedBox(
                        width: width,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AspectRatio(
                              aspectRatio: 1,
                              child: ShimmerBox(radius: 7),
                            ),
                            const SizedBox(height: 12),
                            const ShimmerBox(height: 10, radius: 4),
                            const SizedBox(height: 7),
                            const ShimmerBox(width: 72, height: 9, radius: 4),
                          ],
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(
                      horizontal: widget.wide ? 28 : 12,
                    ),
                    itemCount: _tracks.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (context, i) => MediaCard(
                      track: _tracks[i],
                      width: width,
                      queueContext: _tracks,
                      contextLabel: 'Hecho para ti',
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
