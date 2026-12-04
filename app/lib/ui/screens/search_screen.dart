import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/artists.dart';
import '../../core/theme.dart';
import '../../models/album.dart';
import '../../models/track.dart';
import '../../services/youtube_service.dart';
import '../../services/song_recognizer.dart';
import '../../services/library_store.dart';
import '../../services/player_service.dart';
import '../widgets/common.dart';
import '../widgets/track_menu.dart';
import '../widgets/track_tile.dart';
import 'album_page.dart';
import 'artist_page.dart';

/// Artista agrupado a partir de los resultados de la búsqueda.
class _ArtistHit {
  _ArtistHit({
    required this.name,
    required this.cover,
    required this.verified,
    required this.tracks,
  });

  final String name;
  String cover;
  final bool verified;
  final List<Track> tracks;

  String get normalized => KnownArtists.normalize(name);
  String? get channelId => tracks
      .firstWhere((t) => t.channelId.isNotEmpty, orElse: () => tracks.first)
      .channelId;
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.request});

  final ValueNotifier<String?> request;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen>
    with AutomaticKeepAliveClientMixin {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  final ValueNotifier<double> _recordNotifier = ValueNotifier(0);
  Timer? _debounce;

  List<Track> _results = [];
  List<MusicAlbum> _albums = [];
  List<_ArtistHit> _artists = [];
  bool _loading = false;
  bool _albumsLoading = false;
  String? _error;
  String? _albumsError;
  String _query = '';
  int _mode = 0; // 0 canciones, 1 artistas, 2 álbumes
  int _searchGeneration = 0;
  bool _recognizing = false;
  double _recordProgress = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.request.addListener(_onExternalRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onExternalRequest());
  }

  @override
  void dispose() {
    widget.request.removeListener(_onExternalRequest);
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    _recordNotifier.dispose();
    super.dispose();
  }

  void _onExternalRequest() {
    final value = widget.request.value;
    if (value == null) return;
    widget.request.value = null;
    _controller.text = value;
    _runSearch(value, immediate: true);
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      _searchGeneration++;
      _debounce?.cancel();
      setState(() {
        _query = '';
        _results = [];
        _albums = [];
        _artists = [];
        _error = null;
        _albumsError = null;
        _loading = false;
        _albumsLoading = false;
      });
      return;
    }
    setState(() => _query = trimmed);
    _debounce = Timer(
      const Duration(milliseconds: 420),
      () => _runSearch(trimmed),
    );
  }

  Future<void> _runSearch(String query, {bool immediate = false}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    final library = context.read<LibraryStore>();
    // Si el usuario escribe rápido, ignoramos respuestas de búsquedas
    // anteriores: así la interfaz no salta y no se pierde fluidez.
    final generation = ++_searchGeneration;

    setState(() {
      _query = trimmed;
      _loading = true;
      _albumsLoading = true;
      _error = null;
      _albumsError = null;
    });
    _remember(trimmed);

    if (library.offlineMode) {
      final lowered = trimmed.toLowerCase();
      final filtered = library.downloadedTracks
          .where(
            (t) =>
                t.title.toLowerCase().contains(lowered) ||
                t.cleanArtist.toLowerCase().contains(lowered),
          )
          .toList();
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _results = filtered;
        _albums = [];
        _artists = [];
        _albumsLoading = false;
        _loading = false;
      });
      return;
    }

    await Future.wait([
      _fetchSongs(trimmed, generation),
      _fetchAlbums(trimmed, generation),
    ]);
  }

  Future<void> _fetchSongs(String query, int generation) async {
    final youtube = context.read<YouTubeService>();
    try {
      final tracks = await youtube.search(query, limit: 30);
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _results = tracks;
        _artists = _groupArtists(tracks);
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _loading = false;
        _results = [];
        _error = e.toString().replaceFirst('ApiException: ', '');
      });
    }
  }

  Future<void> _fetchAlbums(String query, int generation) async {
    final youtube = context.read<YouTubeService>();
    try {
      final albums = await youtube.searchAlbums(query, limit: 24);
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _albums = albums;
        _albumsLoading = false;
        _albumsError = null;
      });
    } catch (e) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _albumsLoading = false;
        _albums = [];
        _albumsError = e.toString().replaceFirst('ApiException: ', '');
      });
    }
  }

  /// Graba unos segundos y pregunta a Shazam qué canción suena.
  Future<void> _recognizeSong() async {
    if (_recognizing) return;
    _focus.unfocus();
    setState(() {
      _recognizing = true;
      _recordProgress = 0;
    });
    _recordNotifier.value = 0;

    final navigator = Navigator.of(context);
    final recognizer = SongRecognizer();
    var dialogOpen = true;
    Future<void>? dialogFuture;

    void closeDialog() {
      if (!dialogOpen) return;
      dialogOpen = false;
      if (navigator.canPop()) navigator.pop();
    }

    Future<void> finishWith(void Function() action) async {
      closeDialog();
      // Si empujamos la hoja antes de que el diálogo termine de salir, queda
      // el velo negro de su barrier. Esperamos a la ruta y un frame más.
      await dialogFuture;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (!mounted) return;
      action();
    }

    dialogFuture = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ValueListenableBuilder<double>(
        valueListenable: _recordNotifier,
        builder: (context, progress, _) => AlertDialog(
          backgroundColor: XC.bgSoft,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text(
            'Escuchando…',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Deja sonar la canción cerca del teléfono.',
                style: TextStyle(fontSize: 12.5, color: XC.textSoft),
              ),
              const SizedBox(height: 18),
              LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                backgroundColor: Colors.white12,
              ),
              const SizedBox(height: 8),
              Text(
                '${(progress * 12).round()} / 12 s',
                style: const TextStyle(
                  fontSize: 11,
                  color: XC.textDim,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                recognizer.cancel();
                closeDialog();
              },
              child: const Text('Cancelar'),
            ),
          ],
        ),
      ),
    );

    try {
      final song = await recognizer.recognizeMicrophone(
        onProgress: (p) {
          _recordNotifier.value = p;
          if (mounted) setState(() => _recordProgress = p);
        },
      );
      await finishWith(() => _showRecognizedSheet(song));
    } on SongRecognizerCancelled catch (_) {
      // El propio botón Cancelar ya cerró el diálogo: no mostramos avisos.
      closeDialog();
    } on SongRecognizerException catch (e) {
      await finishWith(() => _showRecognizeErrorSheet(e.message));
    } on Object catch (_) {
      await finishWith(
        () => _showRecognizeErrorSheet(
          'Ups, no te entendí muy bien. Inténtalo otra vez.',
        ),
      );
    } finally {
      if (mounted) setState(() => _recognizing = false);
    }
  }

  void _showRecognizedSheet(RecognizedSong song) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: XC.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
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
              Icon(Icons.graphic_eq_rounded, color: XC.accent, size: 28),
              const SizedBox(height: 8),
              const Text(
                'SUENA ESTA CANCIÓN',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                  color: XC.textDim,
                ),
              ),
              const SizedBox(height: 14),
              if (song.coverUrl.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    song.coverUrl,
                    width: 120,
                    height: 120,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              const SizedBox(height: 14),
              Text(
                song.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                song.artist,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: XC.textSoft,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _controller.text = song.query;
                    _runSearch(song.query, immediate: true);
                  },
                  icon: const Icon(Icons.search_rounded, size: 18),
                  label: const Text('Buscar en XSOUND'),
                  style: FilledButton.styleFrom(
                    backgroundColor: XC.accent,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final navigator = Navigator.of(ctx);
                    final youtube = context.read<YouTubeService>();
                    final player = context.read<PlayerService>();
                    showToast(context, 'Buscando la canción…');
                    try {
                      final results = await youtube.search(
                        song.query,
                        limit: 8,
                      );
                      navigator.pop();
                      if (!mounted || results.isEmpty) {
                        if (mounted) {
                          showToast(
                            context,
                            'No encontramos esa canción.',
                            error: true,
                          );
                        }
                        return;
                      }
                      await player.playTrack(
                        results.first,
                        context: results,
                        contextLabel: 'Reconocida',
                      );
                    } on Object {
                      navigator.pop();
                      if (mounted) {
                        showToast(
                          context,
                          'No se pudo reproducir.',
                          error: true,
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('Reproducir'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: XC.text,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.2),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Cuando Shazam no entiende el audio (o hay un problema), mostramos una
  /// hoja clara en vez de un aviso rápido que se pierde entre transiciones.
  void _showRecognizeErrorSheet(String message) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: XC.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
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
              Icon(Icons.graphic_eq_rounded, color: XC.textDim, size: 28),
              const SizedBox(height: 10),
              const Text(
                'Ups, no te entendí muy bien',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: XC.textSoft,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _recognizeSong();
                  },
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Intentar de nuevo'),
                  style: FilledButton.styleFrom(
                    backgroundColor: XC.accent,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cerrar'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Agrupa los resultados por artista y coloca delante los que coinciden
  /// con lo escrito: así el "artista top" sale primero, estilo Spotify.
  List<_ArtistHit> _groupArtists(List<Track> tracks) {
    final map = <String, _ArtistHit>{};
    for (final track in tracks) {
      final name = track.cleanArtist.trim();
      if (name.isEmpty) continue;
      final key = KnownArtists.normalize(name);
      final current = map[key];
      if (current == null) {
        map[key] = _ArtistHit(
          name: name,
          cover: track.thumbnail,
          verified: track.isVerified || KnownArtists.isVerified(name),
          tracks: [track],
        );
      } else {
        current.tracks.add(track);
        if (current.cover.isEmpty) current.cover = track.thumbnail;
      }
    }

    final q = KnownArtists.normalize(_query);
    final list = map.values.toList();
    list.sort((a, b) {
      final aHit = a.normalized == q;
      final bHit = b.normalized == q;
      if (aHit != bHit) return aHit ? -1 : 1;
      final aContains = q.isNotEmpty && a.normalized.contains(q);
      final bContains = q.isNotEmpty && b.normalized.contains(q);
      if (aContains != bContains) return aContains ? -1 : 1;
      if (a.verified != b.verified) return a.verified ? -1 : 1;
      return b.tracks.length.compareTo(a.tracks.length);
    });
    return list;
  }

  void _remember(String query) {
    // Se guarda en disco: las búsquedas recientes siguen ahí al cerrar la app.
    context.read<LibraryStore>().addSearch(query);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final library = context.watch<LibraryStore>();
    final wide = MediaQuery.sizeOf(context).width > 780;
    final topInset = MediaQuery.paddingOf(context).top;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            wide ? 32 : 18,
            (wide ? 26 : 16) + topInset,
            wide ? 32 : 18,
            8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 12),
                child: Row(
                  children: [
                    Text(
                      'Buscar',
                      style: TextStyle(
                        fontSize: wide ? 32 : 27,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                      ),
                    ),
                    const Spacer(),
                    if (library.offlineMode)
                      const PillBadge(
                        text: 'OFFLINE',
                        icon: Icons.cloud_off_rounded,
                      ),
                  ],
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: TextField(
                  controller: _controller,
                  focusNode: _focus,
                  onChanged: _onChanged,
                  onSubmitted: (v) => _runSearch(v, immediate: true),
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: library.offlineMode
                        ? 'Buscar en tus descargas'
                        : 'Canciones, álbumes, artistas…',
                    prefixIcon: const Icon(Icons.search_rounded, size: 21),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.07),
                    suffixIcon: _controller.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _controller.clear();
                              _onChanged('');
                            },
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(
                      alpha: _recognizing ? 0.11 : 0.06,
                    ),
                    border: Border.all(
                      color: XC.accent.withValues(
                        alpha: _recognizing ? 0.8 : 0.45,
                      ),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: XC.accent.withValues(alpha: 0.18),
                        blurRadius: 18,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (_recognizing)
                        SizedBox(
                          width: 46,
                          height: 46,
                          child: CircularProgressIndicator(
                            value: _recordProgress,
                            strokeWidth: 2.5,
                            color: XC.accent,
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.08,
                            ),
                          ),
                        ),
                      Positioned.fill(
                        child: IconButton(
                          tooltip: '¿Qué canción es?',
                          onPressed: library.offlineMode || _recognizing
                              ? null
                              : _recognizeSong,
                          icon: Icon(
                            Icons.graphic_eq_rounded,
                            size: 23,
                            color: library.offlineMode ? XC.textDim : XC.accent,
                          ),
                          disabledColor: XC.textDim,
                          splashRadius: 26,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: _body(context, library)),
      ],
    );
  }

  Widget _body(BuildContext context, LibraryStore library) {
    if (_query.isEmpty) {
      return _Explore(
        onPick: (genre) => _runSearch(genre),
        history: library.recentSearches,
        onHistory: (q) {
          _controller.text = q;
          _runSearch(q);
        },
        onRemove: library.removeSearch,
        onClear: library.clearSearches,
      );
    }

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
          child: Row(
            children: [
              _ModeTab(
                label: 'Todo',
                count: null,
                selected: _mode == 0,
                onTap: () => setState(() => _mode = 0),
              ),
              const SizedBox(width: 8),
              _ModeTab(
                label: 'Canciones',
                count: _loading ? null : _results.length,
                selected: _mode == 1,
                onTap: () => setState(() => _mode = 1),
              ),
              const SizedBox(width: 8),
              _ModeTab(
                label: 'Artistas',
                count: _loading ? null : _artists.length,
                selected: _mode == 2,
                onTap: () => setState(() => _mode = 2),
              ),
              const SizedBox(width: 8),
              _ModeTab(
                label: 'Álbumes',
                count: _albumsLoading ? null : _albums.length,
                selected: _mode == 3,
                onTap: () => setState(() => _mode = 3),
              ),
            ],
          ),
        ),
        Expanded(
          child: switch (_mode) {
            0 => _allResults(context),
            1 => _songs(context),
            2 => _artistList(context),
            _ => _albumGrid(context),
          },
        ),
      ],
    );
  }

  Widget _allResults(BuildContext context) {
    if (_loading && _results.isEmpty) return const _SongSkeleton();
    if (_error != null &&
        _results.isEmpty &&
        _artists.isEmpty &&
        _albums.isEmpty) {
      return EmptyState(
        icon: Icons.wifi_off_rounded,
        title: 'No se pudo buscar',
        subtitle: _error,
        action: FilledButton(
          onPressed: () => _runSearch(_query),
          style: FilledButton.styleFrom(
            backgroundColor: XC.accent,
            foregroundColor: Colors.black,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          child: const Text(
            'Reintentar',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      );
    }
    if (!_loading &&
        !_albumsLoading &&
        _results.isEmpty &&
        _artists.isEmpty &&
        _albums.isEmpty) {
      return EmptyState(
        icon: Icons.search_off_rounded,
        title: 'Sin resultados',
        subtitle:
            'No encontramos resultados para "$_query". Prueba con otro nombre o artista.',
      );
    }

    final player = context.read<PlayerService>();
    final top = _topArtist;
    final topTrack = _results.isNotEmpty ? _results.first : null;
    final showArtists = _artists
        .where((a) => !_looksLikeSongQuery(a))
        .where((a) => top == null || a.normalized != top.normalized)
        .take(8)
        .toList();
    final songPreview = _results.take(8).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 168),
      children: [
        if (top != null) ...[
          const _SectionTitle('Mejor resultado'),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 14),
            child: _TopArtistCard(artist: top, onTap: () => _openArtist(top)),
          ),
        ] else if (topTrack != null) ...[
          const _SectionTitle('Mejor resultado'),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 2, 2, 14),
            child: TrackTile(
              track: topTrack,
              queueContext: _results,
              contextLabel: 'Búsqueda: $_query',
              onTap: () => player.playTrack(
                topTrack,
                contextLabel: 'Radio · ${topTrack.cleanArtist}',
              ),
              onArtistTap: topTrack.cleanArtist.isEmpty
                  ? null
                  : () => ArtistPage.open(
                      context,
                      name: topTrack.cleanArtist,
                      channelId: topTrack.channelId,
                      verified: topTrack.isVerified,
                    ),
              onMore: () => showTrackMenu(
                context,
                topTrack,
                queue: _results,
                contextLabel: 'Búsqueda: $_query',
              ),
            ),
          ),
        ],
        if (_queryLooksLikeArtist && showArtists.isNotEmpty) ...[
          _SectionHeader(
            title: 'Artistas',
            action: _artists.length > showArtists.length ? 'Ver todos' : null,
            onAction: () => setState(() => _mode = 2),
          ),
          SizedBox(
            height: 132,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              itemCount: showArtists.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, i) => _ArtistMini(
                artist: showArtists[i],
                onTap: () => _openArtist(showArtists[i]),
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (songPreview.isNotEmpty) ...[
          _SectionHeader(
            title: 'Canciones',
            action: _results.length > songPreview.length ? 'Ver todas' : null,
            onAction: () => setState(() => _mode = 1),
          ),
          for (var i = 0; i < songPreview.length; i++)
            TrackTile(
              track: songPreview[i],
              queueContext: _results,
              contextLabel: 'Radio · ${songPreview[i].cleanArtist}',
              onTap: () => player.playTrack(
                songPreview[i],
                contextLabel: 'Radio · ${songPreview[i].cleanArtist}',
              ),
              onArtistTap: songPreview[i].cleanArtist.isEmpty
                  ? null
                  : () => ArtistPage.open(
                      context,
                      name: songPreview[i].cleanArtist,
                      channelId: songPreview[i].channelId,
                      verified: songPreview[i].isVerified,
                    ),
              onMore: () => showTrackMenu(
                context,
                songPreview[i],
                queue: _results,
                contextLabel: 'Búsqueda: $_query',
              ),
            ),
          const SizedBox(height: 14),
        ],
        if (_albumsLoading && _albums.isEmpty)
          const Padding(
            padding: EdgeInsets.all(18),
            child: ShimmerBox(height: 120, radius: 16),
          )
        else if (_albums.isNotEmpty) ...[
          _SectionHeader(
            title: 'Álbumes',
            action: _albums.length > 6 ? 'Ver todos' : null,
            onAction: () => setState(() => _mode = 3),
          ),
          SizedBox(
            height: 210,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              itemCount: _albums.take(10).length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, i) {
                final album = _albums[i];
                return SizedBox(
                  width: 140,
                  child: _AlbumCard(
                    album: album,
                    onTap: () => AlbumPage.open(context, album),
                  ),
                );
              },
            ),
          ),
        ],
        if (_error != null && _results.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'Algunas canciones no se pudieron cargar: $_error',
              style: const TextStyle(fontSize: 11.5, color: XC.textDim),
            ),
          ),
      ],
    );
  }

  Widget _songs(BuildContext context) {
    if (_loading) return const _SongSkeleton();

    if (_error != null) {
      return EmptyState(
        icon: Icons.wifi_off_rounded,
        title: 'No se pudo buscar',
        subtitle: _error,
        action: FilledButton(
          onPressed: () => _runSearch(_query),
          style: FilledButton.styleFrom(
            backgroundColor: XC.accent,
            foregroundColor: Colors.black,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          child: const Text(
            'Reintentar',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      );
    }

    if (_results.isEmpty) {
      return EmptyState(
        icon: Icons.search_off_rounded,
        title: 'Sin canciones',
        subtitle:
            'No encontramos canciones para "$_query". Prueba con otro nombre.',
      );
    }

    final player = context.read<PlayerService>();
    final top = _topArtist;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 168),
      children: [
        if (top != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 14),
            child: _TopArtistCard(artist: top, onTap: () => _openArtist(top)),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(6, 0, 6, 8),
            child: Text(
              'Canciones',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
        ],
        Row(
          children: [
            const SizedBox(width: 6),
            Text(
              '${plural(_results.length, 'canción', 'canciones')}',
              style: const TextStyle(
                color: XC.textDim,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () =>
                  player.playQueue(_results, contextLabel: 'Búsqueda: $_query'),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('Reproducir todo'),
              style: TextButton.styleFrom(foregroundColor: XC.accent),
            ),
          ],
        ),
        const SizedBox(height: 2),
        for (var i = 0; i < _results.length; i++)
          TrackTile(
            track: _results[i],
            queueContext: _results,
            contextLabel: 'Radio · ${_results[i].cleanArtist}',
            index: i,
            showIndex: MediaQuery.sizeOf(context).width > 620,
            // Tocar una canción concreta arranca su radio: además de sonar,
            // se encolan canciones parecidas (estilo Spotify).
            onTap: () => player.playTrack(
              _results[i],
              contextLabel: 'Radio · ${_results[i].cleanArtist}',
            ),
            // Tocar el artista abre su perfil con álbumes y últimos estrenos.
            onArtistTap: _results[i].cleanArtist.isEmpty
                ? null
                : () => ArtistPage.open(
                    context,
                    name: _results[i].cleanArtist,
                    channelId: _results[i].channelId,
                    verified: _results[i].isVerified,
                  ),
            onMore: () => showTrackMenu(
              context,
              _results[i],
              queue: _results,
              contextLabel: 'Búsqueda: $_query',
            ),
          ),
      ],
    );
  }

  Widget _artistList(BuildContext context) {
    if (_loading) return const _SongSkeleton();
    final visibleArtists = _artists
        .where((a) => !_looksLikeSongQuery(a))
        .toList();

    if (!_queryLooksLikeArtist || visibleArtists.isEmpty) {
      return EmptyState(
        icon: Icons.person_search_rounded,
        title: 'Sin artistas claros',
        subtitle: 'Si buscas una canción, verás los resultados en Canciones. Busca el nombre de un artista para ver su perfil.',
      );
    }

    final top = _topArtist;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 168),
      children: [
        if (top != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 14),
            child: _TopArtistCard(artist: top, onTap: () => _openArtist(top)),
          ),
        for (final artist in visibleArtists)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
            child: _ArtistRow(artist: artist, onTap: () => _openArtist(artist)),
          ),
      ],
    );
  }

  bool _looksLikeSongQuery(_ArtistHit artist) {
    final q = KnownArtists.normalize(_query);
    if (q.isEmpty) return false;
    final name = artist.normalized;
    final sameAsQuery =
        name == q || (q.length >= 3 && name.contains(q) && q.contains(name));
    if (!sameAsQuery || artist.verified) return false;
    final topTrack = _results.isNotEmpty ? _results.first : null;
    if (topTrack == null) return false;
    // Si el título del resultado contiene lo que escribiste, es más probable
    // que hayas buscado una canción y no el nombre de un artista desconocido.
    final title = KnownArtists.normalize(topTrack.title);
    return title == q || (q.length >= 3 && title.contains(q));
  }

  bool get _queryLooksLikeArtist {
    final q = KnownArtists.normalize(_query);
    if (q.isEmpty) return false;
    for (final a in _artists) {
      if (_looksLikeSongQuery(a)) continue;
      final name = a.normalized;
      final exact = name == q;
      final nameHasQuery = q.length >= 3 && name.contains(q);
      final queryHasName = name.length >= 4 && q.contains(name);
      final strong =
          exact ||
          (nameHasQuery && (a.verified || a.tracks.length >= 2)) ||
          (queryHasName && (a.verified || a.tracks.length >= 2));
      if (strong) return true;
    }
    return false;
  }

  _ArtistHit? get _topArtist {
    if (!_queryLooksLikeArtist) return null;
    final q = KnownArtists.normalize(_query);
    for (final a in _artists) {
      if (_looksLikeSongQuery(a)) continue;
      final name = a.normalized;
      final exact = name == q;
      final nameHasQuery = q.length >= 3 && name.contains(q);
      final queryHasName = name.length >= 4 && q.contains(name);
      final strong =
          exact ||
          (nameHasQuery && (a.verified || a.tracks.length >= 2)) ||
          (queryHasName && (a.verified || a.tracks.length >= 2));
      if (strong) return a;
    }
    return null;
  }

  void _openArtist(_ArtistHit artist) {
    ArtistPage.open(
      context,
      name: artist.name,
      channelId: artist.channelId ?? '',
      verified: artist.verified,
    );
  }

  Widget _albumGrid(BuildContext context) {
    if (_albumsLoading) {
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(18, 6, 18, 168),
        itemCount: 6,
        gridDelegate: _albumGridDelegate(context),
        itemBuilder: (_, __) => const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(aspectRatio: 1, child: ShimmerBox(radius: 12)),
            SizedBox(height: 10),
            ShimmerBox(width: 120, height: 11, radius: 4),
            SizedBox(height: 7),
            ShimmerBox(width: 74, height: 9, radius: 4),
          ],
        ),
      );
    }

    if (_albumsError != null) {
      return EmptyState(
        icon: Icons.album_outlined,
        title: 'No se pudieron buscar álbumes',
        subtitle: _albumsError,
        action: OutlinedButton.icon(
          onPressed: () {
            setState(() => _albumsLoading = true);
            _fetchAlbums(_query, _searchGeneration);
          },
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Reintentar'),
          style: OutlinedButton.styleFrom(foregroundColor: XC.text),
        ),
      );
    }

    if (_albums.isEmpty) {
      return EmptyState(
        icon: Icons.album_outlined,
        title: 'Sin álbumes',
        subtitle: 'No encontramos álbumes para "$_query".',
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 168),
      itemCount: _albums.length,
      gridDelegate: _albumGridDelegate(context),
      itemBuilder: (context, i) => _AlbumCard(
        album: _albums[i],
        onTap: () => AlbumPage.open(context, _albums[i]),
      ),
    );
  }

  SliverGridDelegate _albumGridDelegate(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width > 1200
        ? 5
        : width > 900
        ? 4
        : width > 620
        ? 3
        : 2;
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      mainAxisSpacing: 18,
      crossAxisSpacing: 14,
      childAspectRatio: 0.72,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);
  final String title;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 2, 2, 8),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          const Spacer(),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: XC.textDim,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(
                action!,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ArtistMini extends StatelessWidget {
  const _ArtistMini({required this.artist, required this.onTap});
  final _ArtistHit artist;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 92,
        child: Column(
          children: [
            ClipOval(
              child: artist.cover.isEmpty
                  ? Container(
                      width: 78,
                      height: 78,
                      color: XC.bgSoft,
                      child: const Icon(
                        Icons.person_rounded,
                        color: XC.textDim,
                      ),
                    )
                  : Image.network(
                      artist.cover,
                      width: 78,
                      height: 78,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        width: 78,
                        height: 78,
                        color: XC.bgSoft,
                        child: const Icon(
                          Icons.person_rounded,
                          color: XC.textDim,
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            Text(
              artist.name,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: selected ? Colors.black : XC.textSoft,
              ),
            ),
            if (count != null && count! > 0) ...[
              const SizedBox(width: 6),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.black54 : XC.textDim,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AlbumCard extends StatefulWidget {
  const _AlbumCard({required this.album, required this.onTap});

  final MusicAlbum album;
  final VoidCallback onTap;

  @override
  State<_AlbumCard> createState() => _AlbumCardState();
}

class _AlbumCardState extends State<_AlbumCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final album = widget.album;
    final library = context.watch<LibraryStore>();
    final saved = library.collections.any(
      (c) =>
          c.isAlbum &&
          c.name.toLowerCase().trim() == album.name.toLowerCase().trim() &&
          (album.artist.isEmpty ||
              c.artist.isEmpty ||
              c.artist.toLowerCase().trim() ==
                  album.artist.toLowerCase().trim()),
    );

    Widget fallback() => Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3D2B7A), XC.accent],
        ),
      ),
      child: const Icon(Icons.album_rounded, size: 44, color: Colors.white70),
    );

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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black54,
                          blurRadius: 18,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (album.coverUrl.isEmpty)
                            fallback()
                          else
                            Image.network(
                              album.coverUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => fallback(),
                              loadingBuilder: (context, child, progress) =>
                                  progress == null ? child : fallback(),
                            ),
                          if (saved)
                            const Positioned(
                              top: 8,
                              right: 8,
                              child: PillBadge(
                                text: 'GUARDADO',
                                icon: Icons.check_rounded,
                                color: Colors.white,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                album.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                [
                  if (album.artist.isNotEmpty) album.artist,
                  if (album.year > 0) '${album.year}',
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: XC.textDim),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SongSkeleton extends StatelessWidget {
  const _SongSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      itemCount: 8,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, __) => Row(
        children: const [
          ShimmerBox(width: 48, height: 48, radius: 5),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ShimmerBox(height: 12, radius: 4),
                SizedBox(height: 7),
                ShimmerBox(width: 120, height: 9, radius: 4),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Explore extends StatelessWidget {
  const _Explore({
    required this.onPick,
    required this.history,
    required this.onHistory,
    required this.onRemove,
    required this.onClear,
  });

  final ValueChanged<String> onPick;
  final List<String> history;
  final ValueChanged<String> onHistory;
  final ValueChanged<String> onRemove;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 1200
            ? 5
            : constraints.maxWidth > 900
            ? 4
            : constraints.maxWidth > 620
            ? 3
            : 2;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 168),
          children: [
            if (history.isNotEmpty) ...[
              Row(
                children: [
                  const Text(
                    'Búsquedas recientes',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: onClear,
                    style: TextButton.styleFrom(
                      foregroundColor: XC.textDim,
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('Borrar todo'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.035),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < history.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 0.6,
                          thickness: 0.6,
                          color: Colors.white.withValues(alpha: 0.055),
                        ),
                      _RecentRow(
                        query: history[i],
                        onTap: () => onHistory(history[i]),
                        onRemove: () => onRemove(history[i]),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 24),
            ],
            const Text(
              'Explorar todo',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: kGenres.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.62,
              ),
              itemBuilder: (context, i) {
                final genre = kGenres[i];
                return _GenreCard(
                  genre: genre,
                  onTap: () => onPick(genre.query),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _RecentRow extends StatefulWidget {
  const _RecentRow({
    required this.query,
    required this.onTap,
    required this.onRemove,
  });

  final String query;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  State<_RecentRow> createState() => _RecentRowState();
}

class _RecentRowState extends State<_RecentRow> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        color: _pressed
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.transparent,
        padding: const EdgeInsets.only(left: 14, right: 4),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.065),
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(
                Icons.history_rounded,
                size: 18,
                color: XC.textSoft,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                widget.query,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              onPressed: widget.onRemove,
              icon: const Icon(Icons.close_rounded, size: 17),
              color: XC.textDim,
              tooltip: 'Quitar',
              visualDensity: VisualDensity.compact,
              splashRadius: 18,
            ),
          ],
        ),
      ),
    );
  }
}

class _GenreCard extends StatefulWidget {
  const _GenreCard({required this.genre, required this.onTap});

  final GenreTile genre;
  final VoidCallback onTap;

  @override
  State<_GenreCard> createState() => _GenreCardState();
}

class _GenreCardState extends State<_GenreCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hover ? 1.015 : 1,
          duration: const Duration(milliseconds: 150),
          child: Container(
            decoration: BoxDecoration(
              color: widget.genre.color,
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            padding: const EdgeInsets.all(12),
            child: Stack(
              children: [
                Align(
                  alignment: Alignment.bottomRight,
                  child: Transform.rotate(
                    angle: 0.4,
                    child: Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(6),
                        boxShadow: const [
                          BoxShadow(color: Colors.black38, blurRadius: 14),
                        ],
                      ),
                      child: const Icon(
                        Icons.graphic_eq_rounded,
                        color: Colors.white24,
                        size: 28,
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    widget.genre.label,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tarjeta grande de "artista top" (como el resultado principal de Spotify).
class _TopArtistCard extends StatelessWidget {
  const _TopArtistCard({required this.artist, required this.onTap});

  final _ArtistHit artist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context).width > 620 ? 112.0 : 84.0;

    return Material(
      color: Colors.white.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              _ArtistAvatar(
                cover: artist.cover,
                size: size,
                verified: artist.verified,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      artist.verified ? 'ARTISTA VERIFICADO' : 'ARTISTA',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                        color: artist.verified ? XC.accent : XC.textSoft,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            artist.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: size > 90 ? 26 : 22,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.7,
                            ),
                          ),
                        ),
                        if (artist.verified) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.verified_rounded,
                            size: 18,
                            color: XC.accent,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${plural(artist.tracks.length, 'canción', 'canciones')} · Ver perfil y discografía',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: XC.textDim),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: XC.accent,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.arrow_forward_rounded,
                  color: Colors.black,
                  size: 22,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArtistRow extends StatelessWidget {
  const _ArtistRow({required this.artist, required this.onTap});

  final _ArtistHit artist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              _ArtistAvatar(
                cover: artist.cover,
                size: 54,
                verified: artist.verified,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            artist.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (artist.verified) ...[
                          const SizedBox(width: 5),
                          Icon(
                            Icons.verified_rounded,
                            size: 14,
                            color: XC.accent,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Artista · ${plural(artist.tracks.length, 'canción', 'canciones')}',
                      style: const TextStyle(fontSize: 12, color: XC.textDim),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: XC.textDim,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArtistAvatar extends StatelessWidget {
  const _ArtistAvatar({
    required this.cover,
    required this.size,
    required this.verified,
  });

  final String cover;
  final double size;
  final bool verified;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      color: XC.surfaceHi,
      child: Icon(
        Icons.person_rounded,
        size: size * 0.45,
        color: Colors.white54,
      ),
    );

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: XC.surfaceHi,
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipOval(
        child: cover.isEmpty
            ? fallback
            : Image.network(
                cover,
                width: size,
                height: size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => fallback,
              ),
      ),
    );
  }
}
