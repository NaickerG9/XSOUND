import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'library_store.dart';

/// Resultado de importar un respaldo elegido por el usuario.
class BackupImportResult {
  const BackupImportResult({
    required this.added,
    required this.collections,
    required this.device,
    this.cancelled = false,
  });

  const BackupImportResult.cancelled()
    : added = 0,
      collections = 0,
      device = '',
      cancelled = true;

  final int added;
  final int collections;
  final String device;
  final bool cancelled;
}

class BackupException implements Exception {
  const BackupException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Exporta e importa la biblioteca en un archivo JSON.
///
/// No hay cuentas, red ni servidor: el usuario guarda el archivo donde quiera
/// (Drive, Telegram, cable, AirDrop…) y lo abre en otro dispositivo.
class BackupService {
  const BackupService();

  static const currentFormat = 'xsound-backup';

  String _fileName() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'xsound-respaldo-${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}.json';
  }

  /// Escribe el JSON en la carpeta de documentos de la app y devuelve el archivo.
  Future<File> writeBackup(LibraryStore library) async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/${_fileName()}');
    final json = const JsonEncoder.withIndent('  ')
        .convert(library.exportBackup());
    await file.writeAsString(json, flush: true);
    return file;
  }

  /// Crea el respaldo y lo entrega al sistema para compartirlo/guardarlo.
  Future<File> shareBackup(LibraryStore library) async {
    final file = await writeBackup(library);
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile(
            file.path,
            mimeType: 'application/json',
            name: file.path.split(Platform.pathSeparator).last,
          ),
        ],
        subject: 'Respaldo de XSOUND',
        title: 'Compartir respaldo de XSOUND',
        text: 'Mis Playlists y Me gusta de XSOUND',
      ),
    );
    return file;
  }

  /// Abre el selector de archivos, valida el JSON y lo fusiona en la biblioteca.
  Future<BackupImportResult> pickAndImport(LibraryStore library) async {
    final file = await FilePicker.pickFile(
      dialogTitle: 'Elegir respaldo de XSOUND',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (file == null) return const BackupImportResult.cancelled();
    final path = file.path;
    if (path == null) {
      throw const BackupException('No se pudo leer el archivo elegido.');
    }

    final Map<String, dynamic> data;
    try {
      final text = await File(path).readAsString();
      final decoded = jsonDecode(text);
      if (decoded is! Map) {
        throw const BackupException(
          'El archivo no contiene un respaldo válido.',
        );
      }
      data = Map<String, dynamic>.from(decoded);
    } on BackupException {
      rethrow;
    } on Object {
      throw const BackupException('El archivo no es un JSON válido.');
    }

    final format = data['format'];
    // xsound-link es el formato de la versión anterior; se sigue aceptando
    // para que nadie pierda un respaldo ya guardado.
    if (format != currentFormat && format != 'xsound-link') {
      throw const BackupException('Ese archivo no es un respaldo de XSOUND.');
    }
    final version = data['version'];
    if (version is num && version > 1) {
      throw const BackupException(
        'Actualiza XSOUND para poder importar este respaldo.',
      );
    }

    final added = library.importBackup(data);
    final collections = (data['collections'] as List?)?.length ?? 0;
    return BackupImportResult(
      added: added,
      collections: collections,
      device: '${data['device'] ?? 'otro dispositivo'}',
    );
  }
}
