import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A request the stand-in API received.
class Recorded {
  Recorded(this.method, this.path, this.headers, this.body);
  final String method;
  final String path;
  final Map<String, String> headers;
  final Uint8List body;

  Object? get json => jsonDecode(utf8.decode(body));
  List<FormPart> get form => parseMultipart(headers['content-type']!, body);
}

/// What the stand-in API answers.
class Reply {
  const Reply({
    this.status = 200,
    this.json,
    this.text,
    this.headers = const {},
    this.delay,
  });
  final int status;
  final Object? json;
  final String? text;
  final Map<String, String> headers;
  final Duration? delay;
}

typedef Handler = FutureOr<Reply> Function(Recorded request, int count);

/// A local stand-in for the API.
class MockApi {
  MockApi._(this._server, this._handler) {
    _server.listen(_serve);
  }

  static Future<MockApi> start([Handler? handler]) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return MockApi._(
      server,
      handler ?? (_, __) => const Reply(json: {'success': true}),
    );
  }

  final HttpServer _server;
  final Handler _handler;
  final List<Recorded> requests = [];

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() => _server.close(force: true);

  Future<void> _serve(HttpRequest request) async {
    try {
      final body = BytesBuilder();
      await request.forEach(body.add);
      final headers = <String, String>{};
      request.headers.forEach((name, values) {
        headers[name] = values.join(', ');
      });
      final record = Recorded(
        request.method,
        request.uri.toString(),
        headers,
        body.takeBytes(),
      );
      requests.add(record);
      final reply = await _handler(record, requests.length);
      if (reply.delay != null) await Future<void>.delayed(reply.delay!);
      final response = request.response..statusCode = reply.status;
      response.headers.set(
        'content-type',
        reply.json != null ? 'application/json' : 'text/plain',
      );
      reply.headers.forEach(response.headers.set);
      response.write(
        reply.json != null ? jsonEncode(reply.json) : reply.text ?? '',
      );
      await response.close();
    } catch (_) {
      // The client went away, as the timeout tests make it do.
    }
  }
}

/// One part of a multipart/form-data body.
class FormPart {
  FormPart(this.name, this.filename, this.contentType, this.bytes);
  final String name;
  final String? filename;
  final String? contentType;
  final Uint8List bytes;

  String get text => utf8.decode(bytes);
}

/// Splits a multipart/form-data body into its parts.
List<FormPart> parseMultipart(String contentType, List<int> body) {
  final match =
      RegExp(r'^multipart/form-data; boundary=(.+)$').firstMatch(contentType);
  if (match == null) throw FormatException('Not multipart: $contentType');
  // Latin-1 keeps one character per byte, so offsets are byte offsets.
  final text = latin1.decode(body);
  final pieces = text.split('--${match[1]}');
  if (pieces.first.isNotEmpty || pieces.last != '--\r\n') {
    throw const FormatException('Bad multipart framing');
  }
  final parts = <FormPart>[];
  for (final piece in pieces.sublist(1, pieces.length - 1)) {
    if (!piece.startsWith('\r\n') || !piece.endsWith('\r\n')) {
      throw const FormatException('Bad multipart part');
    }
    final split = piece.indexOf('\r\n\r\n');
    final head = piece.substring(2, split);
    final content = piece.substring(split + 4, piece.length - 2);
    final headers = <String, String>{
      for (final line in head.split('\r\n'))
        line.substring(0, line.indexOf(':')).toLowerCase():
            line.substring(line.indexOf(':') + 1).trim(),
    };
    final disposition = headers['content-disposition']!;
    parts.add(FormPart(
      RegExp(r'[; ]name="([^"]*)"').firstMatch(disposition)![1]!,
      RegExp(r'filename="([^"]*)"').firstMatch(disposition)?[1],
      headers['content-type'],
      latin1.encode(content),
    ));
  }
  return parts;
}

/// A valid 16 kHz mono WAV file with a few silent samples.
Uint8List wavBytes() {
  final data = ByteData(52);
  void tag(int offset, String value) {
    for (var i = 0; i < value.length; i += 1) {
      data.setUint8(offset + i, value.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  data.setUint32(4, 44, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, 16000, Endian.little);
  data.setUint32(28, 32000, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  data.setUint32(40, 8, Endian.little);
  return data.buffer.asUint8List();
}

Uint8List _hex(String hex) => Uint8List.fromList([
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ]);

final Uint8List png = _hex('89504e470d0a1a0a0000000d49484452');
final Uint8List jpeg = _hex('ffd8ffe000104a46494600010100');
