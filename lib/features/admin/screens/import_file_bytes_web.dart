import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

class PickedImportFile {
  const PickedImportFile({required this.name, required this.bytes});

  final String name;
  final List<int> bytes;
}

Future<PickedImportFile?> pickImportFile() async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.xlsx,.csv,.json';
  final done = Completer<PickedImportFile?>();
  input.onchange = ((web.Event _) {
    final file = input.files?.item(0);
    if (file == null) {
      if (!done.isCompleted) done.complete(null);
      return;
    }
    final reader = web.FileReader();
    reader.onloadend = ((web.Event _) {
      final result = reader.result;
      if (result == null || !result.isA<JSArrayBuffer>()) {
        if (!done.isCompleted) done.complete(null);
        return;
      }
      final bytes = (result as JSArrayBuffer).toDart.asUint8List();
      if (!done.isCompleted) {
        done.complete(PickedImportFile(name: file.name, bytes: bytes));
      }
    }).toJS;
    reader.readAsArrayBuffer(file);
  }).toJS;
  input.click();
  return done.future.timeout(const Duration(minutes: 2), onTimeout: () => null);
}

void downloadBytes(String filename, List<int> bytes) {
  final blob = web.Blob([Uint8List.fromList(bytes).toJS].toJS);
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
  anchor.href = url;
  anchor.download = filename;
  anchor.click();
  web.URL.revokeObjectURL(url);
}
