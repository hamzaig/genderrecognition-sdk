import 'dart:io';
import 'dart:typed_data';

/// Reads an environment variable.
String? readEnv(String name) => Platform.environment[name];

/// Reads a local file.
Future<Uint8List> readFile(String path) => File(path).readAsBytes();
