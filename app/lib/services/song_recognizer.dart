import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:record/record.dart';

/// Canción devuelta por el reconocimiento de audio (endpoint público de
/// Shazam). No usa claves ni servidor propio: el teléfono manda la huella.
class RecognizedSong {
  const RecognizedSong({
    required this.title,
    required this.artist,
    required this.coverUrl,
    required this.shazamUrl,
    required this.isrc,
    required this.matches,
  });

  final String title;
  final String artist;
  final String coverUrl;
  final String shazamUrl;
  final String isrc;
  final int matches;

  String get query => artist.isEmpty ? title : '$title $artist';
}

class SongRecognizerException implements Exception {
  const SongRecognizerException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// El usuario pulsó «Cancelar» mientras se grababa o se consultaba a Shazam.
/// No es un error: la interfaz solo debe cerrar el diálogo sin avisos.
class SongRecognizerCancelled implements Exception {
  const SongRecognizerCancelled();
}

/// Graba unos segundos con el micrófono, genera la firma SigX en un isolate y
/// la envía al endpoint de descubrimiento de Shazam.
class SongRecognizer {
  SongRecognizer({Dio? dio}) : _dio = dio ?? Dio();

  static const _sampleRate = 16000;
  static const _windowSeconds = 12;
  final Dio _dio;
  final AudioRecorder _recorder = AudioRecorder();
  CancelToken? _cancelToken;
  bool _cancelled = false;

  /// Corta la grabación y la petición en curso. La interfaz llama a esto desde
  /// el botón «Cancelar» del diálogo de escucha.
  void cancel() {
    _cancelled = true;
    _cancelToken?.cancel('Cancelado por el usuario');
    unawaited(_recorder.stop());
  }

  static const _tagHeaders = <String, String>{
    'X-Shazam-Platform': 'IPHONE',
    'X-Shazam-AppVersion': '14.1.0',
    'Accept': '*/*',
    'Accept-Language': 'en',
    'User-Agent': 'Shazam/3685 CFNetwork/1197 Darwin/20.0.0',
    'Content-Type': 'application/json',
  };

  /// Escucha hasta tener una ventana de 12 s y devuelve la canción.
  Future<RecognizedSong> recognizeMicrophone({
    void Function(double progress)? onProgress,
  }) async {
    _cancelled = false;
    _cancelToken = CancelToken();
    final hasPermission = await _recorder.hasPermission(request: true);
    if (_cancelled) throw const SongRecognizerCancelled();
    if (!hasPermission) {
      throw const SongRecognizerException(
        'Necesitas permitir el uso del micrófono para reconocer canciones.',
      );
    }

    final targetBytes = _sampleRate * 2 * _windowSeconds;
    final chunks = <Uint8List>[];
    var bytes = 0;
    try {
      final stream = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: _sampleRate,
          numChannels: 1,
        ),
      );
      await for (final chunk in stream) {
        chunks.add(chunk);
        bytes += chunk.length;
        onProgress?.call((bytes / targetBytes).clamp(0.0, 1.0));
        if (bytes >= targetBytes) break;
      }
    } on Object catch (e) {
      throw SongRecognizerException('No se pudo grabar: $e');
    } finally {
      try {
        await _recorder.stop();
      } on Object {
        // Si la grabación ya terminó, no hay nada que cerrar.
      }
    }

    if (_cancelled) throw const SongRecognizerCancelled();

    if (bytes < _sampleRate * 2 * 3) {
      throw const SongRecognizerException(
        'Ups, escuchamos muy poco audio. Deja sonar la canción cerca del teléfono.',
      );
    }

    final pcm = Uint8List(bytes);
    var offset = 0;
    for (final chunk in chunks) {
      pcm.setRange(offset, offset + chunk.length, chunk);
      offset += chunk.length;
    }
    return recognizePcm(pcm, cancelToken: _cancelToken);
  }

  /// Reconoce PCM crudo: int16, 16 kHz, mono, little-endian.
  Future<RecognizedSong> recognizePcm(
    Uint8List pcm, {
    CancelToken? cancelToken,
  }) async {
    if (_cancelled) throw const SongRecognizerCancelled();
    // El fingerprint tiene miles de FFT: va en un isolate para que la app no
    // pierda fluidez mientras se calcula.
    final signature = await Isolate.run(() => _buildSignature(pcm));
    if (_cancelled) throw const SongRecognizerCancelled();
    if (signature == null) {
      throw const SongRecognizerException(
        'Ups, no te entendí bien. Acércate un poco más al altavoz.',
      );
    }

    final now = DateTime.now();
    final a = _uuid();
    final b = _uuid();
    final url = Uri.https(
      'amp.shazam.com',
      '/discovery/v5/en/US/iphone/-/tag/$a/$b',
      <String, String>{
        'sync': 'true',
        'webv3': 'true',
        'sampling': 'true',
        'connected': '',
        'shazamapiversion': 'v3',
        'sharehub': 'true',
        'video': 'v0',
      },
    );

    try {
      final response = await _dio.post<dynamic>(
        url.toString(),
        data: <String, dynamic>{
          'timezone': now.timeZoneName,
          'signature': <String, dynamic>{
            'uri': signature.uri,
            'samplems': signature.sampleMs,
          },
          'timestamp': now.millisecondsSinceEpoch,
          'context': <String, dynamic>{},
          'geolocation': <String, dynamic>{},
        },
        options: Options(
          headers: _tagHeaders,
          receiveTimeout: const Duration(seconds: 25),
          sendTimeout: const Duration(seconds: 20),
        ),
        cancelToken: cancelToken,
      );
      if (_cancelled) throw const SongRecognizerCancelled();
      return _parse(response.data);
    } on DioException catch (e) {
      if (_cancelled || cancelToken?.isCancelled == true) {
        throw const SongRecognizerCancelled();
      }
      final code = e.response?.statusCode;
      if (code == 404 || code == 412) {
        throw const SongRecognizerException(
          'Ups, no te entendí muy bien. Prueba con otro pedazo.',
        );
      }
      throw SongRecognizerException(
        'Shazam no respondió. Revisa tu conexión e inténtalo otra vez.',
      );
    }
  }

  RecognizedSong _parse(dynamic data) {
    if (data is String) {
      try {
        data = jsonDecode(data);
      } on Object {
        data = null;
      }
    }
    if (data is! Map) {
      throw const SongRecognizerException(
        'Ups, no te entendí muy bien. Prueba con otro pedazo.',
      );
    }
    final matches = data['matches'];
    final track = data['track'];
    if (matches is! List || matches.isEmpty || track is! Map) {
      throw const SongRecognizerException(
        'Ups, no te entendí muy bien. Prueba con otro pedazo.',
      );
    }
    final images = track['images'];
    return RecognizedSong(
      title: '${track['title'] ?? ''}'.trim(),
      artist: '${track['subtitle'] ?? ''}'.trim(),
      coverUrl: images is Map ? '${images['coverart'] ?? ''}' : '',
      shazamUrl: '${track['url'] ?? ''}',
      isrc: '${track['isrc'] ?? ''}',
      matches: matches.length,
    );
  }

  static String _uuid() {
    final random = Random();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0F) | 0x40;
    bytes[8] = (bytes[8] & 0x3F) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }
}

// ---------------------------------------------------------------------------
// SigX: huella compatible con Shazam, portada de shazam/sigx.py (MIT).
// Todo lo de abajo corre dentro de un isolate.
// ---------------------------------------------------------------------------

class _Signature {
  _Signature(this.uri, this.sampleMs);
  final String uri;
  final int sampleMs;
}

class _Peak {
  const _Peak(this.pass, this.magnitude, this.bin);
  final int pass;
  final int magnitude;
  final int bin;
}

class _Fingerprinter {
  static const sampleRate = 16000;
  static const fftSize = 2048;
  static const hop = 128;
  static const bins = 1025;
  static const maxSeconds = 12;
  static const maxPeaks = 255;
  static const magnitudeFloor = 1 / 64;
  static const logScale = 1477.3;
  static const logOffset = 6144;

  static const bands = <(double, double, int)>[
    (250, 520, 0),
    (520, 1450, 1),
    (1450, 3500, 2),
  ];
  static const neighbourOffsets = <int>[-10, -7, -4, -3, 1, 2, 5, 8];
  static const otherFftOffsets = <int>[
    -53,
    -45,
    165,
    172,
    179,
    186,
    193,
    200,
    214,
    221,
    228,
    235,
    242,
    249,
  ];

  final _FFT2048 _fft = _FFT2048();
  final Float64List _ring = Float64List(fftSize);
  final Float64List _excerpt = Float64List(fftSize);
  final Float64List _re = Float64List(fftSize);
  final Float64List _im = Float64List(fftSize);
  final Float64List _power = Float64List(fftSize);
  final Float64List _hanning = Float64List(fftSize);
  final List<Float64List> _ffts = List.generate(
    256,
    (_) => Float64List(bins),
    growable: false,
  );
  final List<Float64List> _spread = List.generate(
    256,
    (_) => Float64List(bins),
    growable: false,
  );
  final Map<int, List<_Peak>> _peaks = {0: [], 1: [], 2: []};

  int _ringPos = 0;
  int _fftPos = 0;
  int _spreadPos = 0;
  int _written = 0;
  int _numberSamples = 0;

  _Fingerprinter() {
    // np.hanning(2050)[1:-1]: sin ceros en los extremos.
    for (var i = 0; i < fftSize; i++) {
      _hanning[i] = 0.5 - 0.5 * cos(2 * pi * (i + 1) / 2049);
    }
  }

  int get peakCount => _peaks.values.fold(0, (sum, p) => sum + p.length);

  void feed(Int16List samples) {
    var used = 0;
    final total = samples.length - samples.length % hop;
    while (used < total &&
        (_numberSamples / sampleRate < maxSeconds || peakCount < maxPeaks)) {
      for (var i = 0; i < hop; i++) {
        _ring[_ringPos + i] = samples[used + i].toDouble();
      }
      _ringPos = (_ringPos + hop) % fftSize;
      _step();
      used += hop;
    }
    _numberSamples = used;
  }

  void _step() {
    for (var i = 0; i < fftSize; i++) {
      final src = (_ringPos + i) % fftSize;
      _excerpt[i] = _hanning[i] * _ring[src];
    }
    for (var i = 0; i < fftSize; i++) {
      _re[i] = _excerpt[i];
      _im[i] = 0;
    }
    _fft.transform(_re, _im);
    for (var i = 0; i < bins; i++) {
      final p = (_re[i] * _re[i] + _im[i] * _im[i]) / 131072.0;
      _power[i] = p > 1e-10 ? p : 1e-10;
    }
    final target = _ffts[_fftPos];
    for (var i = 0; i < bins; i++) {
      target[i] = _power[i];
    }
    _fftPos = (_fftPos + 1) % 256;
    _spreadPeaks();
    if (_written >= 46) _pickPeaks();
  }

  void _spreadPeaks() {
    final last = _ffts[(_fftPos - 1) % 256];
    final spread = Float64List(bins);
    for (var i = 0; i < bins; i++) {
      if (i + 2 < bins) {
        var best = last[i];
        if (last[i + 1] > best) best = last[i + 1];
        if (last[i + 2] > best) best = last[i + 2];
        spread[i] = best;
      } else {
        spread[i] = last[i];
      }
    }

    final i1 = (_spreadPos - 1) % 256;
    final i2 = (_spreadPos - 3) % 256;
    final i3 = (_spreadPos - 6) % 256;
    final a = _spread[i1];
    final b = _spread[i2];
    final c = _spread[i3];
    // Copias: en el algoritmo original las cuatro filas se comparan contra
    // los valores anteriores, no contra los que se van actualizando.
    final oldA = Float64List.fromList(a);
    final oldB = Float64List.fromList(b);
    final oldC = Float64List.fromList(c);
    for (var i = 0; i < bins; i++) {
      final m01 = spread[i] > oldA[i] ? spread[i] : oldA[i];
      a[i] = m01;
      final m012 = m01 > oldB[i] ? m01 : oldB[i];
      b[i] = m012;
      final m0123 = m012 > oldC[i] ? m012 : oldC[i];
      c[i] = m0123;
    }
    final current = _spread[_spreadPos];
    for (var i = 0; i < bins; i++) {
      current[i] = spread[i];
    }
    _spreadPos = (_spreadPos + 1) % 256;
    _written++;
  }

  void _pickPeaks() {
    final fft46 = _ffts[(_fftPos - 46) % 256];
    final s49 = _spread[(_spreadPos - 49) % 256];
    final pass = _written - 46;

    for (var b = 10; b <= 1014; b++) {
      final value = fft46[b];
      if (value < magnitudeFloor || value < s49[b - 1]) continue;

      var neighbour = 0.0;
      for (final offset in neighbourOffsets) {
        final v = s49[b + offset];
        if (v > neighbour) neighbour = v;
      }
      if (value <= neighbour) continue;

      var others = neighbour;
      for (final offset in otherFftOffsets) {
        final row = _spread[(_spreadPos + offset) % 256];
        final v = row[b - 1];
        if (v > others) others = v;
      }
      if (value <= others) continue;

      final mag = log(max(magnitudeFloor, value)) * logScale + logOffset;
      final before =
          log(max(magnitudeFloor, fft46[b - 1])) * logScale + logOffset;
      final after =
          log(max(magnitudeFloor, fft46[b + 1])) * logScale + logOffset;
      final variation = mag * 2 - before - after;
      if (variation <= 0) continue;
      final corrected = b * 64 + (after - before) * 32 / variation;
      final frequency = corrected * (sampleRate / 2 / 1024 / 64);
      for (final band in bands) {
        if (frequency > band.$1 && frequency < band.$2) {
          _peaks[band.$3]!.add(_Peak(pass, mag.toInt(), corrected.toInt()));
          break;
        }
      }
    }
  }

  Uint8List encode() {
    final contents = BytesBuilder(copy: false);
    for (final band in [0, 1, 2]) {
      final peaks = _peaks[band]!;
      if (peaks.isEmpty) continue;
      final raw = BytesBuilder(copy: false);
      var lastPass = 0;
      for (final peak in peaks) {
        if (peak.pass - lastPass >= 255) {
          raw.addByte(0xFF);
          raw.add(_le32(peak.pass));
          lastPass = peak.pass;
        }
        raw.addByte(peak.pass - lastPass);
        raw.add(_le16(peak.magnitude));
        raw.add(_le16(peak.bin));
        lastPass = peak.pass;
      }
      final body = raw.takeBytes();
      contents.add(_le32(0x60030040 + band));
      contents.add(_le32(body.length));
      contents.add(body);
      final padding = (-body.length) % 4;
      if (padding > 0) contents.add(Uint8List(padding));
    }

    final message = contents.takeBytes();
    final sizeMinusHeader = message.length + 8;
    final tail = BytesBuilder(copy: false)
      ..add(_le32(0x40000000))
      ..add(_le32(sizeMinusHeader))
      ..add(message);

    final headerBytes = Uint8List.fromList(<int>[
      ..._le32(sizeMinusHeader),
      ..._le32(0x94119C00),
      ..._le32(0),
      ..._le32(0),
      ..._le32(0),
      ..._le32(3 << 27),
      ..._le32(0),
      ..._le32(0),
      ..._le32(_numberSamples + (sampleRate * 0.24).toInt()),
      ..._le32((15 << 19) + 0x40000),
    ]);
    final tailBytes = tail.takeBytes();

    final out = BytesBuilder(copy: false)
      ..add(_le32(0xCAFE2580))
      ..add(_le32(_crc32(<int>[...headerBytes, ...tailBytes])))
      ..add(headerBytes)
      ..add(tailBytes);
    return out.takeBytes();
  }

  String uri() => 'data:audio/vnd.shazam.sig;base64,${base64.encode(encode())}';
  int sampleMs() => (_numberSamples / sampleRate * 1000).toInt();

  static Uint8List _le16(int value) =>
      Uint8List.fromList([value & 0xFF, (value >> 8) & 0xFF]);

  static Uint8List _le32(int value) => Uint8List.fromList([
    value & 0xFF,
    (value >> 8) & 0xFF,
    (value >> 16) & 0xFF,
    (value >> 24) & 0xFF,
  ]);
}

final Uint32List _crcTable = _makeCrcTable();

Uint32List _makeCrcTable() {
  final table = Uint32List(256);
  for (var i = 0; i < 256; i++) {
    var c = i;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
    }
    table[i] = c;
  }
  return table;
}

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc = (_crcTable[(crc ^ byte) & 0xFF] ^ (crc >>> 8)) & 0xFFFFFFFF;
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

class _FFT2048 {
  static const _n = 2048;
  final Float64List _cos = Float64List(_n ~/ 2);
  final Float64List _sin = Float64List(_n ~/ 2);
  final Uint16List _reverse = Uint16List(_n);

  _FFT2048() {
    for (var i = 0; i < _n; i++) {
      var x = i;
      var r = 0;
      for (var bit = 0; bit < 11; bit++) {
        r = (r << 1) | (x & 1);
        x >>= 1;
      }
      _reverse[i] = r;
    }
    for (var i = 0; i < _n ~/ 2; i++) {
      final angle = 2 * pi * i / _n;
      _cos[i] = cos(angle);
      _sin[i] = sin(angle);
    }
  }

  void transform(Float64List re, Float64List im) {
    for (var i = 0; i < _n; i++) {
      final j = _reverse[i];
      if (j > i) {
        final tr = re[i];
        re[i] = re[j];
        re[j] = tr;
        final ti = im[i];
        im[i] = im[j];
        im[j] = ti;
      }
    }
    for (var len = 2; len <= _n; len <<= 1) {
      final half = len >> 1;
      final step = _n ~/ len;
      for (var base = 0; base < _n; base += len) {
        for (var k = 0; k < half; k++) {
          final tw = k * step;
          final wr = _cos[tw];
          final wi = -_sin[tw];
          final a = base + k;
          final bb = a + half;
          final vr = re[bb] * wr - im[bb] * wi;
          final vi = re[bb] * wi + im[bb] * wr;
          final ur = re[a];
          final ui = im[a];
          re[a] = ur + vr;
          im[a] = ui + vi;
          re[bb] = ur - vr;
          im[bb] = ui - vi;
        }
      }
    }
  }
}

_Signature? _buildSignature(Uint8List pcm) {
  if (pcm.length < 2) return null;
  final view = ByteData.view(pcm.buffer, pcm.offsetInBytes, pcm.length);
  final count = pcm.length ~/ 2;
  final samples = Int16List(count);
  for (var i = 0; i < count; i++) {
    samples[i] = view.getInt16(i * 2, Endian.little);
  }
  final fingerprinter = _Fingerprinter();
  fingerprinter.feed(samples);
  if (fingerprinter.peakCount == 0 || fingerprinter.sampleMs() < 3000) {
    return null;
  }
  return _Signature(fingerprinter.uri(), fingerprinter.sampleMs());
}
