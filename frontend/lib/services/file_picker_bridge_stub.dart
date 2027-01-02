class PickedTextFile {
  const PickedTextFile({required this.name, required this.content, required this.sizeBytes});
  final String name;
  final String content;
  final int sizeBytes;
}

Future<PickedTextFile?> pickTextFile({String accept = '.json,.csv'}) async => null;

Future<bool> downloadTextFile({
  required String filename,
  required String content,
  String mimeType = 'application/json',
}) async =>
    false;
