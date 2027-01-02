import 'dart:convert';
import 'dart:js_interop';

class PickedTextFile {
  const PickedTextFile({required this.name, required this.content, required this.sizeBytes});
  final String name;
  final String content;
  final int sizeBytes;
}

@JS('pacePickFile')
external JSPromise<JSString?> _jsPickFile(JSString accept);

@JS('paceDownloadFile')
external JSBoolean _jsDownloadFile(JSString filename, JSString content, JSString mimeType);

Future<PickedTextFile?> pickTextFile({String accept = '.json,.csv'}) async {
  try {
    final raw = await _jsPickFile(accept.toJS).toDart;
    if (raw == null) return null;
    final decoded = jsonDecode(raw.toDart) as Map<String, dynamic>;
    final name = (decoded['name'] ?? 'upload.json').toString();
    final content = (decoded['content'] ?? '').toString();
    final size = (decoded['size'] as num?)?.toInt() ?? content.length;
    if (content.isEmpty) return null;
    return PickedTextFile(name: name, content: content, sizeBytes: size);
  } catch (_) {
    return null;
  }
}

Future<bool> downloadTextFile({
  required String filename,
  required String content,
  String mimeType = 'application/json',
}) async {
  try {
    return _jsDownloadFile(filename.toJS, content.toJS, mimeType.toJS).toDart;
  } catch (_) {
    return false;
  }
}
