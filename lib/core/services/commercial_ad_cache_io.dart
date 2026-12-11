import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<Uint8List?> readCachedCommercialAdImage(String id, String url) async {
  if (id.isEmpty || url.isEmpty) return null;
  final root = await getApplicationSupportDirectory();
  final folder = Directory('${root.path}/commercial_ads');
  if (!await folder.exists()) await folder.create(recursive: true);
  final file = File('${folder.path}/$id.jpg');
  final marker = File('${folder.path}/$id.url');
  if (await file.exists() && await file.length() > 0 && await marker.exists()) {
    final saved = await marker.readAsString();
    if (saved == url) return file.readAsBytes();
  }
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) return null;
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
    }
    final bytes = builder.takeBytes();
    if (bytes.isEmpty) return null;
    await file.writeAsBytes(bytes, flush: true);
    await marker.writeAsString(url, flush: true);
    return bytes;
  } catch (_) {
    if (await file.exists() && await file.length() > 0) {
      return file.readAsBytes();
    }
    return null;
  } finally {
    client.close();
  }
}
