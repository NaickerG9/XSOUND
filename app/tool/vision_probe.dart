import 'dart:io';

import 'package:xsound/services/vision_client.dart';

/// Prueba el cliente VISIONOS: búsqueda, info y audio con rangos HTTP.
Future<void> main(List<String> args) async {
  final query = args.isNotEmpty ? args[0] : 'lucky';
  final vision = VisionClient();
  try {
    final sw = Stopwatch()..start();
    final results = await vision.search(query, limit: 6);
    print('BÚSQUEDA "${query}" en ${sw.elapsedMilliseconds} ms: ${results.length}');
    for (final r in results) {
      print(' - ${r.id} | ${r.title} | ${r.author} | ${r.durationSeconds}s | ${r.views} vistas');
    }

    final first = results.first;
    final info = await vision.videoInfo(first.id);
    print('INFO: ${info?.title} / ${info?.author} / ${info?.durationSeconds}s');

    final uri = await vision.audioUri(first.id);
    print('AUDIO: ${uri.host}');

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    for (final range in ['bytes=0-1023', 'bytes=1500000-1501023', 'bytes=0-']) {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.rangeHeader, range);
      final res = await req.close();
      final bytes = await res.fold<int>(0, (sum, chunk) => sum + chunk.length);
      print('$range -> ${res.statusCode} $bytes bytes');
    }
    client.close(force: true);

    final mpv = await Process.start(
      'mpv',
      ['--no-video', '--ao=null', '--msg-level=all=error', '--end=6', uri.toString()],
    );
    final err = <String>[];
    mpv.stderr.transform(const SystemEncoding().decoder).listen(err.add);
    final code = await mpv.exitCode.timeout(const Duration(seconds: 30), onTimeout: () {
      mpv.kill(ProcessSignal.sigkill);
      return -99;
    });
    print('mpv exit=$code');
    for (final line in err.where((l) => l.trim().isNotEmpty).take(6)) {
      print('  $line');
    }
  } finally {
    vision.close();
    exit(0);
  }
}
