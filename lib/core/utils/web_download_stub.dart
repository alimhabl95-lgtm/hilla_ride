import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Saves a file on Android and iOS. Web uses [web_download_web.dart].
Future<String> downloadBinaryFile({
  required String filename,
  required List<int> bytes,
  String mimeType = 'image/jpeg',
}) async {
  Directory? dir;
  if (Platform.isAndroid) {
    try {
      dir = await getDownloadsDirectory();
    } catch (_) {}
  }
  dir ??= await getApplicationDocumentsDirectory();
  final file = File('${dir.path}/$filename');
  await file.writeAsBytes(Uint8List.fromList(bytes), flush: true);
  return file.path;
}

/// No-op on non-web platforms.
void downloadTextFile({
  required String filename,
  required String content,
  String mimeType = 'text/plain',
}) {
  throw UnsupportedError('File download is only supported on web.');
}

void openPrintableHtml({
  required String filename,
  required String htmlContent,
}) {
  throw UnsupportedError('HTML export is only supported on web.');
}
