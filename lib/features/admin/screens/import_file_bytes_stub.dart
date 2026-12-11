class PickedImportFile {
  const PickedImportFile({required this.name, required this.bytes});

  final String name;
  final List<int> bytes;
}

Future<PickedImportFile?> pickImportFile() async => null;

void downloadBytes(String filename, List<int> bytes) {}
