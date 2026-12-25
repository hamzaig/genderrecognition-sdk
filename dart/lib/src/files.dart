import 'dart:typed_data';

import 'core.dart' show Part;
import 'platform/platform_stub.dart'
    if (dart.library.io) 'platform/platform_io.dart' as platform;

/// A file to upload: bytes, a stream of bytes, or a local path.
///
/// The API checks each file's extension and type. They are taken from the
/// file name; when there is no usable name, common audio and image formats
/// are recognised from the first bytes and the extension is added.
///
/// Web URLs are not downloaded: use `genderByVoiceUrl()` for audio links, or
/// download the file yourself and pass its bytes.
class FileInput {
  /// A file held in memory. [filename] should end in the file's extension,
  /// for example `call.wav`.
  FileInput.bytes(List<int> bytes, {this.filename, this.contentType})
      : _bytes = bytes,
        _stream = null,
        _path = null,
        length = null;

  /// A file read from a stream, for example `File.openRead()` or the body of
  /// an HTTP response. The stream is read completely before the first
  /// attempt, so that a retry can send it again.
  ///
  /// When [length] is given, the stream must yield exactly that many bytes.
  FileInput.stream(
    Stream<List<int>> stream, {
    this.filename,
    this.length,
    this.contentType,
  })  : _bytes = null,
        _stream = stream,
        _path = null;

  /// A local file, by path or `file:` URI. Works where `dart:io` exists (the
  /// Dart VM and Flutter on mobile and desktop), not on the web.
  ///
  /// The file keeps its own name unless [filename] is given.
  FileInput.path(String path, {this.filename, this.contentType})
      : _bytes = null,
        _stream = null,
        _path = path,
        length = null;

  final List<int>? _bytes;
  final Stream<List<int>>? _stream;
  final String? _path;

  /// File name with extension to send, for example `call.wav`.
  final String? filename;

  /// MIME type, for example `audio/wav`. Worked out from the name or the
  /// bytes when left out.
  final String? contentType;

  /// The number of bytes a stream must yield, when known.
  final int? length;
}

/// What an endpoint accepts.
enum UploadKind {
  /// A voice recording.
  audio('audio'),

  /// A photo.
  image('image'),

  /// A CSV file of names.
  csv('names');

  const UploadKind(this.defaultName);

  /// The file name used when the input has none.
  final String defaultName;
}

const _typeByExtension = <String, String>{
  'wav': 'audio/wav', 'wave': 'audio/wav', 'mp3': 'audio/mpeg', //
  'm4a': 'audio/mp4', 'mp4': 'audio/mp4', 'aac': 'audio/aac',
  'flac': 'audio/flac', 'ogg': 'audio/ogg', 'oga': 'audio/ogg',
  'opus': 'audio/opus', 'webm': 'audio/webm', 'weba': 'audio/webm',
  'wma': 'audio/x-ms-wma', 'amr': 'audio/amr', '3gp': 'audio/3gpp',
  'aif': 'audio/aiff', 'aiff': 'audio/aiff', 'au': 'audio/basic',
  'mka': 'audio/x-matroska',
  'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png',
  'webp': 'image/webp', 'bmp': 'image/bmp', 'gif': 'image/gif',
  'csv': 'text/csv',
};

const _extensionByType = <String, String>{
  'audio/wav': 'wav', 'audio/wave': 'wav', 'audio/x-wav': 'wav', //
  'audio/mpeg': 'mp3', 'audio/mp3': 'mp3', 'audio/mp4': 'm4a',
  'audio/m4a': 'm4a', 'audio/x-m4a': 'm4a', 'audio/aac': 'aac',
  'audio/flac': 'flac', 'audio/x-flac': 'flac', 'audio/ogg': 'ogg',
  'audio/opus': 'opus', 'audio/webm': 'webm', 'audio/x-ms-wma': 'wma',
  'audio/amr': 'amr', 'audio/3gpp': '3gp', 'audio/aiff': 'aiff',
  'audio/x-aiff': 'aiff', 'audio/basic': 'au', 'audio/x-matroska': 'mka',
  'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp',
  'image/bmp': 'bmp', 'image/gif': 'gif',
  'text/csv': 'csv',
};

// Extensions the API accepts. Most voice endpoints check the extension itself,
// whatever the MIME type says, so the name sent must end in one of these.
const _allowedExtensions = <UploadKind, Set<String>>{
  UploadKind.audio: {
    'wav', 'mp3', 'm4a', 'flac', 'ogg', 'webm', 'aac', 'opus', 'wma', 'amr', //
    '3gp', 'aiff', 'aif', 'au', 'wv', 'ra', 'ram', 'ac3', 'mka', 'spx', 'mid',
    'midi', 'ape', 'tta', 'shn', 'tak', 'dsd', 'dsf', 'dff', 'mp4',
  },
  UploadKind.image: {'jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif'},
  UploadKind.csv: {'csv'},
};

final _extension = RegExp(r'\.([A-Za-z0-9]+)$');
final _webUrl = RegExp(r'^https?://', caseSensitive: false);
final _fileUrl = RegExp(r'^file:', caseSensitive: false);

/// Reads a [FileInput] into bytes with a name and content type the API
/// accepts.
Future<Part> toUpload(FileInput input, UploadKind kind, String field) async {
  var filename = input.filename;
  final Uint8List bytes;
  final path = input._path;
  final stream = input._stream;
  if (path != null) {
    final file = await _readLocalFile(path, field);
    bytes = file.bytes;
    filename ??= file.name;
  } else if (stream != null) {
    bytes = await _collect(stream, input.length, field);
  } else {
    final data = input._bytes!;
    bytes = data is Uint8List ? data : Uint8List.fromList(data);
  }

  final contentType = input.contentType ??
      _typeFromName(filename) ??
      (kind == UploadKind.csv ? 'text/csv' : sniff(bytes, kind)) ??
      'application/octet-stream';
  final trimmed = filename?.trim() ?? '';
  final name = _withExtension(
    trimmed.isEmpty ? kind.defaultName : trimmed,
    contentType,
    kind,
  );
  return Part(field, name, contentType, bytes);
}

Future<({Uint8List bytes, String name})> _readLocalFile(
  String source,
  String field,
) async {
  if (source.contains('\n') || source.contains('\r')) {
    throw ArgumentError(
      '$field looks like file contents, but FileInput.path takes a file '
      'path. Pass the contents with FileInput.bytes(utf8.encode(text)).',
    );
  }
  if (_webUrl.hasMatch(source)) {
    throw ArgumentError(
      '$field is a web URL ($source). Pass a local file path or bytes. For '
      'an audio link use genderByVoiceUrl(); for other files download them '
      'first and pass FileInput.bytes.',
    );
  }
  final path =
      _fileUrl.hasMatch(source) ? Uri.parse(source).toFilePath() : source;
  final bytes = await platform.readFile(path);
  return (bytes: bytes, name: path.split(RegExp(r'[\\/]')).last);
}

Future<Uint8List> _collect(
  Stream<List<int>> stream,
  int? length,
  String field,
) async {
  final out = BytesBuilder(copy: true);
  await for (final chunk in stream) {
    out.add(chunk);
  }
  if (length != null && out.length != length) {
    throw ArgumentError(
      '$field: the stream gave ${out.length} bytes, but length is $length.',
    );
  }
  return out.takeBytes();
}

String? _typeFromName(String? name) {
  final match = _extension.firstMatch(name ?? '');
  return match == null ? null : _typeByExtension[match[1]!.toLowerCase()];
}

// A name that does not end in an extension the API accepts gets the one for
// its type added: "voice" and "voice.wave" become "voice.wav" and
// "voice.wave.wav".
String _withExtension(String name, String type, UploadKind kind) {
  final allowed = _allowedExtensions[kind]!;
  final current = _extension.firstMatch(name)?[1]?.toLowerCase();
  if (current != null && allowed.contains(current)) return name;
  final extension =
      _extensionByType[type] ?? (kind == UploadKind.csv ? 'csv' : null);
  return extension != null && allowed.contains(extension)
      ? '$name.$extension'
      : name;
}

String _ascii(Uint8List bytes, int start, int end) => String.fromCharCodes(
      bytes.sublist(start.clamp(0, bytes.length), end.clamp(0, bytes.length)),
    );

/// Recognises common audio and image formats from their first bytes.
String? sniff(Uint8List bytes, UploadKind kind) {
  if (bytes.length < 4) return null;
  final b0 = bytes[0], b1 = bytes[1], b2 = bytes[2], b3 = bytes[3];
  final tag = _ascii(bytes, 0, 4);
  final audio = kind == UploadKind.audio;
  if (tag == 'RIFF') {
    final form = _ascii(bytes, 8, 12);
    if (form == 'WAVE') return 'audio/wav';
    if (form == 'WEBP') return 'image/webp';
    return null;
  }
  if (tag == 'fLaC') return 'audio/flac';
  if (tag == 'OggS') return 'audio/ogg';
  if (tag == 'FORM' && _ascii(bytes, 8, 11) == 'AIF') return 'audio/aiff';
  if (_ascii(bytes, 0, 5) == '#!AMR') return 'audio/amr';
  if (_ascii(bytes, 0, 3) == 'ID3') return 'audio/mpeg';
  if (b0 == 0x1a && b1 == 0x45 && b2 == 0xdf && b3 == 0xa3) {
    return 'audio/webm';
  }
  if (b0 == 0x30 && b1 == 0x26 && b2 == 0xb2 && b3 == 0x75) {
    return audio ? 'audio/x-ms-wma' : null;
  }
  if (_ascii(bytes, 4, 8) == 'ftyp') return audio ? 'audio/mp4' : null;
  if (b0 == 0xff && b1 == 0xd8 && b2 == 0xff) return 'image/jpeg';
  if (b0 == 0x89 && _ascii(bytes, 1, 4) == 'PNG') return 'image/png';
  if (tag == 'GIF8') return 'image/gif';
  if (b0 == 0xff && (b1 & 0xf6) == 0xf0) return 'audio/aac';
  if (b0 == 0xff && (b1 & 0xe0) == 0xe0 && (b1 & 0x06) != 0) {
    return 'audio/mpeg';
  }
  if (kind == UploadKind.image && b0 == 0x42 && b1 == 0x4d) return 'image/bmp';
  return null;
}
