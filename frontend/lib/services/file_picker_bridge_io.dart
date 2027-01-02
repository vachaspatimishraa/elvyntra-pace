import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';

class PickedTextFile {
  const PickedTextFile({required this.name, required this.content, required this.sizeBytes});
  final String name;
  final String content;
  final int sizeBytes;
}

Future<PickedTextFile?> pickTextFile({String accept = '.json,.csv'}) async {
  if (!Platform.isAndroid && !Platform.isIOS && !Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) {
    return null;
  }
  try {
    // Use FileType.any on Android so DocumentsUI / file managers never grey out
    // .json files that lack a registered MIME type. Format validation happens in
    // PaceImportExport.parseImport().
    final isMobile = Platform.isAndroid || Platform.isIOS;
    final extensions = accept
        .split(',')
        .map((e) => e.trim().replaceFirst('.', '').toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList();

    final file = await FilePicker.pickFile(
      dialogTitle: 'Select JSON or CSV file',
      type: (!isMobile && extensions.isNotEmpty) ? FileType.custom : FileType.any,
      allowedExtensions: (!isMobile && extensions.isNotEmpty) ? extensions : null,
    );
    if (file == null) return null;

    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    final content = utf8.decode(bytes, allowMalformed: true);
    if (content.trim().isEmpty) return null;

    final size = file.lengthSync() ?? await file.length() ?? bytes.length;
    return PickedTextFile(
      name: file.name,
      content: content,
      sizeBytes: size,
    );
  } catch (e) {
    rethrow;
  }
}

Future<bool> downloadTextFile({
  required String filename,
  required String content,
  String mimeType = 'application/json',
}) async {
  if (!Platform.isAndroid && !Platform.isIOS && !Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) {
    return false;
  }
  try {
    final bytes = Uint8List.fromList(utf8.encode(content));
    final uri = await FilePicker.saveFile(
      fileName: filename,
      bytes: bytes,
      mimeType: mimeType,
      dialogTitle: 'Save $filename',
    );
    return uri != null;
  } catch (_) {
    return false;
  }
}
