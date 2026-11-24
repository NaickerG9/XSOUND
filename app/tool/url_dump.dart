import 'dart:io';
import 'package:xsound/services/vision_client.dart';

Future<void> main(List<String> args) async {
  final v = VisionClient();
  final uri = await v.audioUri(args.isEmpty ? 'Paw-4f9BmlA' : args.first);
  File('/tmp/url.txt').writeAsStringSync(uri.toString());
  stdout.writeln('ok ${uri.host}');
  v.close();
  exit(0);
}
