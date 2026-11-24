import 'package:flutter_test/flutter_test.dart';
import 'package:xsound/services/lyrics_service.dart';

/// Algunas letras de LRCLIB llegan con marcas de palabra (<00:12.34>) y con
/// metadata ([ar:...]); no deben aparecer nunca en la letra que ve el usuario.
void main() {
  test('parseLrc limpia marcas, metadata y duplicados', () {
    const lrc =
        '[ar:Un artista]\r\n'
        '[00:01.00]Primera línea\r\n'
        '[00:02.50]<00:02.50>Hola <00:02.90>mundo\r\n'
        '[00:02.50]<00:02.50>Hola <00:02.90>mundo\r\n'
        '[03:04]Última [03:05.00] con dos tiempos\r\n';

    final lines = LyricsService.parseLrc(lrc);

    expect(lines, hasLength(4));
    expect(lines.first.time, const Duration(seconds: 1));
    expect(lines.first.text, 'Primera línea');
    expect(lines.last.time, const Duration(minutes: 3, seconds: 5));
    expect(lines.every((l) => !l.text.contains('<')), isTrue);
    expect(lines.every((l) => !l.text.contains('[')), isTrue);
    expect(
      lines.where((l) => l.text == 'Hola mundo'),
      hasLength(1),
      reason: 'el mismo instante repetido no debe duplicarse',
    );
  });

  test('parseLrc admite décimas y centésimas', () {
    final lines = LyricsService.parseLrc(
      '[00:12.1]uno\n[00:13.45]dos\n[00:14]tres',
    );
    expect(lines.map((l) => l.time.inMilliseconds), [12100, 13450, 14000]);
  });

  test('indexAt sigue la línea que suena', () {
    const lyrics = Lyrics(
      plain: '',
      synced: [
        LyricLine(Duration(seconds: 1), 'uno'),
        LyricLine(Duration(seconds: 3), 'dos'),
      ],
    );
    expect(lyrics.indexAt(Duration.zero), -1);
    expect(lyrics.indexAt(const Duration(seconds: 2)), 0);
    expect(lyrics.indexAt(const Duration(seconds: 4)), 1);
  });

  test('indexAt aplica el desplazamiento de cada canción', () {
    const lyrics = Lyrics(
      plain: '',
      synced: [
        LyricLine(Duration(seconds: 10), 'uno'),
        LyricLine(Duration(seconds: 20), 'dos'),
      ],
    );
    // La letra va 2 s por delante del audio: retrasamos las marcas 2 s.
    expect(
      lyrics.indexAt(
        const Duration(seconds: 20),
        offset: const Duration(seconds: 2),
      ),
      0,
    );
    expect(
      lyrics.indexAt(
        const Duration(seconds: 22),
        offset: const Duration(seconds: 2),
      ),
      1,
    );
  });
}
