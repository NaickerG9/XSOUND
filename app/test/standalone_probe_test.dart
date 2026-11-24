import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xsound/services/youtube_service.dart';

/// Prueba de integración real (necesita internet): comprueba que la app
/// encuentra canciones, resuelve el audio completo y lo descarga sin servidor.
void main() {
  final yt = YouTubeService();

  tearDownAll(() => yt.dispose());

  test('buscar, resolver audio y descargar sin servidor', () async {
    final tracks = await yt.search('daft punk get lucky', limit: 5);
    expect(tracks, isNotEmpty);
    // ignore: avoid_print
    print('RESULTADOS: ${tracks.length}');
    for (final t in tracks) {
      // ignore: avoid_print
      print(' - ${t.id} | ${t.title} | ${t.duration}s | ${t.thumbnail}');
    }

    final track = tracks.first;
    final uri = await yt.streamUri(track.id);
    // ignore: avoid_print
    print('STREAM: ${uri.host}${uri.path}');

    final dio = Dio();
    final res = await dio.get<List<int>>(
      uri.toString(),
      options: Options(
        responseType: ResponseType.bytes,
        headers: {'Range': 'bytes=0-4095'},
        validateStatus: (_) => true,
      ),
    );
    // ignore: avoid_print
    print('HTTP: ${res.statusCode} bytes=${res.data?.length}');
    expect(res.statusCode, anyOf(200, 206));
    expect(res.data!.length, greaterThan(1000));

    // Un tramo lejano: antes YouTube respondía 403 aquí (límite de ~1 MB).
    final far = await dio.get<List<int>>(
      uri.toString(),
      options: Options(
        responseType: ResponseType.bytes,
        headers: {'Range': 'bytes=1500000-1500999'},
        validateStatus: (_) => true,
      ),
    );
    // ignore: avoid_print
    print('TRAMO LEJANO: ${far.statusCode} bytes=${far.data?.length}');
    expect(far.statusCode, anyOf(200, 206));
    expect(far.data!.length, greaterThan(500));

    final tmp = Directory.systemTemp.createTempSync('xsound_probe');
    final file = '${tmp.path}/${track.id}.m4a';
    await dio.download(
      uri.toString(),
      file,
      options: Options(receiveTimeout: const Duration(minutes: 3)),
    );
    final f = File(file);
    // ignore: avoid_print
    print('ARCHIVO COMPLETO: ${f.lengthSync()} bytes');
    expect(f.lengthSync(), greaterThan(1500000));

    final cover = '${tmp.path}/cover.jpg';
    await yt.downloadCover(track.id, track.thumbnail, cover);
    // ignore: avoid_print
    print('PORTADA: ${File(cover).lengthSync()} bytes');
    expect(File(cover).lengthSync(), greaterThan(2000));

    tmp.deleteSync(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 6)));
}
