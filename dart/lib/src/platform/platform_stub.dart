import 'dart:typed_data';

/// Environment variables do not exist on this platform.
String? readEnv(String name) => null;

/// Local files cannot be read on this platform.
Future<Uint8List> readFile(String path) => throw UnsupportedError(
      'File paths need dart:io. Use FileInput.bytes or FileInput.stream here.',
    );
