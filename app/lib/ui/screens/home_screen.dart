import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/collection.dart';
import '../../models/track.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import '../widgets/ambient.dart';
import '../widgets/artist_portrait.dart';
import '../widgets/common.dart';
import '../widgets/cover_picker.dart';
import '../widgets/media_card.dart';
import '../widgets/recommendation_shelf.dart';
import 'artist_page.dart';
import 'collection_screen.dart';

/// Inicio de XSOUND: el protagonista es el artista más escuchado y el tiempo
/// que llevas escuchándolo. No hay reproductor ni buscador aquí: para eso ya
/// están el mini reproductor y la pestaña Buscar.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.onOpenLibrary,
    required this.onOpenDownloads,
  });

  final ValueChanged<int> onOpenLibrary;
  final VoidCallback onOpenDownloads;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Color _tint = CoverColor.soft(Artwork.colorFor('xsound-home'));
  String? _tintTrackId;

  /// El color lo manda la canción que suena; si no hay nada en reproducción,
  /// se usa el artista más escuchado como referencia.
  void _syncTint(Track? track) {
    final id = track?.id ?? 'xsound-home';
    if (_tintTrackId == id) return;
    _tintTrackId = id;
    _homeTint(context, track).then((color) {
      if (!mounted || _tintTrackId != id) return;
      setState(() => _tint = color);
    });
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 6) return 'Buenas noches';
    if (hour < 12) return 'Buenos días';
    if (hour < 19) return 'Buenas tardes';
    return 'Buenas noches';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final top = context.select<LibraryStore, ArtistStat?>((l) => l.topArtist);
    final offlineMode = context.select<LibraryStore, bool>((l) => l.offlineMode);
    final downloadsCount =
        context.select<LibraryStore, int>((l) => l.downloadsCount);
    final hasResume = context
        .select<LibraryStore, bool>((l) => l.resumePoints.isNotEmpty);
    final downloadedTracks = context
        .select<LibraryStore, List<Track>>((l) => l.downloadedTracks);
    final collections = context
        .select<LibraryStore, List<MusicCollection>>((l) => l.collections);
    final currentTrack = context.select<PlayerService, Track?>((p) => p.current);
    final wide = MediaQuery.sizeOf(context).width > 780;
    // El blur del Inicio sigue a lo que está sonando ahora, no a un artista
    // fijo: cambia con el color de su carátula.
    _syncTint(currentTrack ?? top?.track);

    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 420,
          child: RepaintBoundary(child: _HomeGlow(tint: _tint)),
        ),
        Column(
          children: [
            _Header(
              greeting: _greeting,
              wide: wide,
              onOpenDownloads: widget.onOpenDownloads,
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {},
                color: Colors.black,
                backgroundColor: Colors.white.withValues(alpha: 0.85),
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    if (offlineMode)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            wide ? 32 : 18,
                            4,
                            wide ? 32 : 18,
                            8,
                          ),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                            decoration: BoxDecoration(
                              color: _tint.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: _tint.withValues(alpha: 0.20),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.cloud_off_rounded,
                                  size: 18,
                                  color: _tint,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Modo sin conexión · ${plural(downloadsCount, 'canción disponible', 'canciones disponibles')}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => context
                                      .read<LibraryStore>()
                                      .setOfflineMode(false),
                                  style: TextButton.styleFrom(
                                    foregroundColor: _tint,
                                  ),
                                  child: const Text('Conectar'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          wide ? 32 : 18,
                          8,
                          wide ? 32 : 18,
                          0,
                        ),
                        child: _TopArtistCard(
                          stat: top,
                          wide: wide,
                          tint: _tint,
                        ),
                      ),
                    ),
                    if (hasResume)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 26),
                          child: _ResumeShelf(wide: wide),
                        ),
                      ),
                    SliverToBoxAdapter(child: RecommendationShelf(wide: wide)),
                    if (offlineMode && downloadedTracks.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 26),
                          child: _Shelf(
                            title: 'Disponible sin conexión',
                            onSeeAll: widget.onOpenDownloads,
                            horizontalPadding: wide ? 32 : 18,
                            child: _TrackShelf(
                              tracks: downloadedTracks,
                              label: 'Descargas',
                              width: wide ? 172 : 152,
                              padding: wide ? 32 : 18,
                            ),
                          ),
                        ),
                      ),
                    if (!offlineMode && collections.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 26),
                          child: _Shelf(
                            title: 'Tu música guardada',
                            onSeeAll: () => widget.onOpenLibrary(0),
                            horizontalPadding: wide ? 32 : 18,
                            child: SizedBox(
                              height: 206,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                padding: EdgeInsets.symmetric(
                                  horizontal: wide ? 32 : 18,
                                ),
                                itemCount: collections.take(12).length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(width: 12),
                                itemBuilder: (context, i) {
                                  final collection = collections[i];
                                  return _CollectionCard(
                                    collection: collection,
                                    onTap: () => CollectionScreen.open(
                                      context,
                                      collection.id,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 168)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// El Inicio no impone verde: toma el color de la portada del artista y lo
/// suaviza para que combine con el fondo oscuro, sea rojo, azul o morado.
Color _softTint(Color color) => CoverColor.soft(color);

Future<Color> _homeTint(BuildContext context, Track? track) async {
  if (track == null) return _softTint(Artwork.colorFor('xsound-home'));
  final cached = CoverColor.cached(track.id);
  if (cached != null) return _softTint(cached);
  final library = context.read<LibraryStore>();
  final local = library.coverFileOf(track.id);
  final resolved = await CoverColor.resolve(
    track.id,
    url: track.thumbnail,
    filePath: local?.path,
  );
  return _softTint(resolved ?? Artwork.colorFor(track.id));
}

/// Halo del color de la carátula del artista. Lo calcula el Inicio una sola
/// vez y lo comparte con la tarjeta y el aviso sin conexión.
class _HomeGlow extends StatelessWidget {
  const _HomeGlow({required this.tint});

  final Color tint;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              tint.withValues(alpha: 0.30),
              tint.withValues(alpha: 0.10),
              Colors.transparent,
            ],
            stops: const [0, 0.44, 1],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.greeting,
    required this.wide,
    required this.onOpenDownloads,
  });

  final String greeting;
  final bool wide;
  final VoidCallback onOpenDownloads;

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final edge = wide ? 32.0 : 20.0;
    // Sin fondo propio: la cabecera es una capa transparente sobre el mismo
    // blur ambiental. Así no aparece la banda de otro color al hacer scroll.
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, topInset + 9, edge, wide ? 14 : 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const BrandMark(size: 28, showText: true, gap: 1),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: XC.accent,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Text(
                      'BETA',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              IconAction(
                icon: Icons.download_for_offline_outlined,
                tooltip: 'Descargas',
                size: 21,
                onPressed: onOpenDownloads,
              ),
            ],
          ),
          SizedBox(height: wide ? 18 : 14),
          Text(
            greeting,
            style: TextStyle(
              fontSize: wide ? 34 : 27,
              height: 1.02,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.2,
              shadows: const [
                Shadow(
                  color: Colors.black54,
                  blurRadius: 16,
                  offset: Offset(0, 2),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Tu música, sin límites.',
            style: TextStyle(
              fontSize: wide ? 15 : 13.5,
              fontWeight: FontWeight.w500,
              color: XC.textSoft,
            ),
          ),
        ],
      ),
    );
  }
}

/// Perfil del artista más escuchado, con las horas reales de escucha.
class _TopArtistCard extends StatefulWidget {
  const _TopArtistCard({
    required this.stat,
    required this.wide,
    required this.tint,
  });

  final ArtistStat? stat;
  final bool wide;
  final Color tint;

  @override
  State<_TopArtistCard> createState() => _TopArtistCardState();
}

class _TopArtistCardState extends State<_TopArtistCard> {
  Future<void> _pickCover(Track track) async {
    final result = await CoverPickerSheet.show(context, track);
    if (!mounted || result == null) return;
    showToast(context, switch (result) {
      CoverPickResult.assigned => 'Portada actualizada',
      CoverPickResult.restored => 'Carátula original restaurada',
      CoverPickResult.failed => 'No se pudo cambiar la portada',
    }, error: result == CoverPickResult.failed);
  }

  @override
  Widget build(BuildContext context) {
    final allKnown =
        context.select<LibraryStore, List<Track>>((l) => l.allKnown);
    final topArtists =
        context.select<LibraryStore, List<ArtistStat>>((l) => l.topArtists);
    final player = context.read<PlayerService>();
    final stat = widget.stat;

    if (stat == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 26, 20, 28),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.055),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
        ),
        child: Column(
          children: [
            Container(
              width: 66,
              height: 66,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.08),
              ),
              child: Icon(
                Icons.audiotrack_rounded,
                color: Colors.white.withValues(alpha: 0.85),
                size: 30,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Tu artista más escuchado aparecerá aquí',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Escucha canciones y XSOUND contará las horas que les dedicas.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: XC.textDim, height: 1.35),
            ),
          ],
        ),
      );
    }

    final songs = allKnown
        .where((t) => LibraryStore.artistKey(t.cleanArtist) == stat.key)
        .toList();
    final totalSeconds = topArtists.fold<int>(
      0,
      (sum, item) => sum + item.seconds,
    );
    final avatar = widget.wide ? 116.0 : 96.0;

    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: Container(
        padding: EdgeInsets.fromLTRB(
          widget.wide ? 26 : 20,
          22,
          widget.wide ? 26 : 20,
          22,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              widget.tint.withValues(alpha: 0.24),
              const Color(0xFF151519).withValues(alpha: 0.82),
            ],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.11)),
        ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.trending_up_rounded,
                    size: 14,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'TU ARTISTA MÁS ESCUCHADO',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                      color: Colors.white,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${stat.songCount} ${stat.songCount == 1 ? 'canción' : 'canciones'}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: XC.textSoft,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onLongPress: () => _pickCover(stat.track),
                    child: Container(
                      width: avatar,
                      height: avatar,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.22),
                          width: 1.4,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.40),
                            blurRadius: 22,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: ClipOval(
                        child: ArtistPortrait(
                          name: stat.name,
                          fallbackUrl: stat.track.thumbnail,
                          fallbackChild: Artwork(
                            track: stat.track,
                            size: avatar,
                            radius: 0,
                          ),
                          size: avatar,
                          radius: 0,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                stat.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: widget.wide ? 27 : 21,
                                  height: 1.08,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.7,
                                ),
                              ),
                            ),
                            if (stat.track.isVerified) ...[
                              const SizedBox(width: 5),
                              Icon(
                                Icons.verified_rounded,
                                size: 15,
                                color: Colors.white.withValues(alpha: 0.85),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Llevas ${stat.timeLabel} escuchando a ${stat.name}',
                          style: TextStyle(
                            fontSize: 12,
                            color: XC.textSoft,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          stat.seconds >= 3600
                              ? 'Tiempo total en XSOUND: ${_hoursLabel(totalSeconds)}'
                              : 'Sigue escuchando para sumar horas',
                          style: TextStyle(fontSize: 11, color: XC.textDim),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: totalSeconds <= 0
                      ? 0
                      : (stat.seconds / totalSeconds).clamp(0.0, 1.0),
                  minHeight: 5,
                  backgroundColor: Colors.white.withValues(alpha: 0.09),
                  valueColor: const AlwaysStoppedAnimation(Colors.white),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: songs.isEmpty
                        ? null
                        : () => player.playQueue(
                            songs,
                            contextLabel: 'Artista · ${stat.name}',
                          ),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      minimumSize: const Size(0, 42),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.play_arrow_rounded, size: 19),
                    label: const Text('Reproducir'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => ArtistPage.open(
                        context,
                        name: stat.name,
                        channelId: stat.track.channelId,
                        verified: stat.track.isVerified,
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.20),
                        ),
                        minimumSize: const Size(0, 42),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.person_rounded, size: 17),
                      label: const Text('Ver artista'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
  }

  static String _hoursLabel(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    return m > 0 ? '$h h $m min' : '$h h';
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({
    required this.title,
    required this.child,
    required this.horizontalPadding,
    this.onSeeAll,
  });

  final String title;
  final Widget child;
  final double horizontalPadding;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            0,
            horizontalPadding - 6,
            0,
          ),
          child: SectionHeader(title: title, onSeeAll: onSeeAll),
        ),
        child,
      ],
    );
  }
}

/// Estantería de la memoria de escucha: las canciones que quedaron a medias,
/// con su progreso. Un toque vuelve exactamente al punto guardado.
class _ResumeShelf extends StatelessWidget {
  const _ResumeShelf({required this.wide});

  final bool wide;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryStore>();
    final points = library.resumePoints.take(8).toList();
    if (points.isEmpty) return const SizedBox.shrink();
    final width = wide ? 168.0 : 146.0;
    return _Shelf(
      title: 'Continúa donde lo dejaste',
      horizontalPadding: wide ? 32 : 18,
      child: SizedBox(
        height: width + 92,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: wide ? 32 : 18),
          itemCount: points.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (context, i) =>
              _ResumeCard(point: points[i], width: width),
        ),
      ),
    );
  }
}

class _ResumeCard extends StatelessWidget {
  const _ResumeCard({required this.point, required this.width});

  final ResumePoint point;
  final double width;

  @override
  Widget build(BuildContext context) {
    final track = point.track;
    final player = context.read<PlayerService>();
    final total = track.duration > 0 ? track.duration : 0;
    final progress = total <= 0 ? 0.0 : (point.seconds / total).clamp(0.0, 1.0);
    final left = formatDuration(Duration(seconds: point.seconds));

    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              GestureDetector(
                onTap: () => player.playTrack(
                  track,
                  contextLabel: 'Continúa donde lo dejaste',
                ),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Container(
                    width: width,
                    height: width,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black45,
                          blurRadius: 16,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Artwork(track: track, size: width, radius: 0),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: Container(
                              height: 4,
                              color: Colors.black.withValues(alpha: 0.5),
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: progress,
                                child: ColoredBox(color: XC.accent),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: GestureDetector(
                  onTap: () {
                    context.read<LibraryStore>().clearResumePoint(
                      track.id,
                      notify: true,
                    );
                    showToast(context, 'Quitada de Continúa');
                  },
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black.withValues(alpha: 0.55),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.2),
                      ),
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 15,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            track.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
          ),
          if (track.cleanArtist.isNotEmpty)
            Text(
              track.cleanArtist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: XC.textDim,
              ),
            ),
          const SizedBox(height: 2),
          Text(
            total > 0
                ? '$left de ${formatDuration(Duration(seconds: total))}'
                : left,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: XC.textSoft,
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackShelf extends StatelessWidget {
  const _TrackShelf({
    required this.tracks,
    required this.label,
    required this.width,
    required this.padding,
  });

  final List<Track> tracks;
  final String label;
  final double width;
  final double padding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: width + 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: padding),
        itemCount: tracks.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) => MediaCard(
          track: tracks[i],
          width: width,
          queueContext: tracks,
          contextLabel: label,
        ),
      ),
    );
  }
}

/// Tarjeta de playlist/álbum en Inicio.
class _CollectionCard extends StatefulWidget {
  const _CollectionCard({required this.collection, required this.onTap});

  final MusicCollection collection;
  final VoidCallback onTap;

  @override
  State<_CollectionCard> createState() => _CollectionCardState();
}

class _CollectionCardState extends State<_CollectionCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final collection = widget.collection;
    final radius = BorderRadius.circular(collection.isAlbum ? 8 : 10);

    final fallbackTint = _softTint(
      Artwork.colorFor(
        collection.tracks.isEmpty ? collection.id : collection.tracks.first.id,
      ),
    );
    Widget fallback() => Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            fallbackTint.withValues(alpha: 0.32),
            const Color(0xFF101013),
          ],
        ),
        borderRadius: radius,
      ),
      child: Icon(
        collection.isAlbum ? Icons.album_rounded : Icons.queue_music_rounded,
        size: 44,
        color: Colors.white.withValues(alpha: 0.9),
      ),
    );

    Widget cover;
    if (collection.coverUrl.isNotEmpty) {
      cover = Image.network(
        collection.coverUrl,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => collection.tracks.isNotEmpty
            ? Artwork(track: collection.tracks.first, size: 148, radius: 0)
            : fallback(),
      );
    } else if (collection.tracks.isNotEmpty) {
      cover = Artwork(track: collection.tracks.first, size: 148, radius: 0);
    } else {
      cover = fallback();
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hover ? 1.02 : 1,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          child: SizedBox(
            width: 148,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 148,
                  height: 148,
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black45,
                        blurRadius: 15,
                        offset: Offset(0, 7),
                      ),
                    ],
                  ),
                  child: ClipRRect(borderRadius: radius, child: cover),
                ),
                const SizedBox(height: 10),
                Text(
                  collection.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  plural(collection.count, 'canción', 'canciones'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: XC.textDim),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
