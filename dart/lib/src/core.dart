import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'errors.dart';
import 'version.dart';

/// Per-request settings.
class RequestOptions {
  /// Creates per-request settings. Anything left out uses the client's value.
  const RequestOptions({this.timeout, this.maxRetries, this.abortTrigger});

  /// How long to wait for each attempt. Overrides the client's `timeout`.
  final Duration? timeout;

  /// Retries after a connection error or HTTP 408, 429, 500, 502, 503 or 504.
  /// Overrides the client's `maxRetries`.
  final int? maxRetries;

  /// Cancels the request when it completes. The call then throws
  /// [http.RequestAbortedException].
  final Future<void>? abortTrigger;
}

/// What every request of one client shares.
class Core {
  /// Creates the shared settings.
  Core({
    required this.apiKey,
    required this.baseUrl,
    required this.timeout,
    required this.maxRetries,
    required this.client,
    required this.headers,
  });

  /// The API key.
  final String apiKey;

  /// The API address, without a trailing slash.
  final String baseUrl;

  /// Time allowed for each attempt.
  final Duration timeout;

  /// Retries after a failed attempt.
  final int maxRetries;

  /// The HTTP client.
  final http.Client client;

  /// Extra headers for every request.
  final Map<String, String> headers;
}

/// Checks a timeout.
Duration checkTimeout(Duration value) {
  if (value <= Duration.zero) {
    throw ArgumentError.value(value, 'timeout', 'must be longer than zero');
  }
  return value;
}

/// Checks a retry count.
int checkRetries(int value) {
  if (value < 0) {
    throw ArgumentError.value(value, 'maxRetries', 'must be 0 or more');
  }
  return value;
}

// Statuses that can pass by themselves. The API refunds the credits of a
// failed request, so a retry normally costs nothing extra; it is charged twice
// only when the first attempt finished on the server after the connection
// broke.
const _retryStatuses = {408, 429, 500, 502, 503, 504};

final _random = Random();

/// A response that arrived, whatever its status.
class _Reply {
  _Reply(this.status, this.headers, this.text);
  final int status;
  final Map<String, String> headers;
  final String text;
}

/// Sends one API request, retrying where that can help, and returns the text
/// and status of a successful response. It is a POST of [body], or a GET when
/// there is no [body].
Future<({int status, String text})> send(
  Core core,
  String path, {
  Uint8List? body,
  String? contentType,
  RequestOptions? options,
  bool text = false,
}) async {
  final timeout =
      options?.timeout == null ? core.timeout : checkTimeout(options!.timeout!);
  final maxRetries = options?.maxRetries == null
      ? core.maxRetries
      : checkRetries(options!.maxRetries!);
  final userAbort = options?.abortTrigger;
  var aborted = false;
  unawaited(userAbort?.then((_) => aborted = true, onError: (Object _) {}));
  final uri = Uri.parse(core.baseUrl + path);

  // Extra headers may replace Accept and User-Agent, but never the key or the
  // content type.
  final headers = <String, String>{
    'Accept': text ? 'text/csv, application/json' : 'application/json',
    'User-Agent': 'genderrecognition-dart/$version',
  };

  for (var attempt = 0;; attempt += 1) {
    _Reply reply;
    try {
      reply = await _attempt(
        core,
        uri,
        headers,
        body,
        contentType,
        timeout,
        userAbort,
      );
    } on ApiTimeoutException {
      rethrow;
    } on Exception catch (error) {
      if (aborted || error is http.RequestAbortedException) {
        throw http.RequestAbortedException(uri);
      }
      if (attempt < maxRetries) {
        await _wait(backoff(attempt), userAbort, uri);
        continue;
      }
      throw ApiConnectionException(
        'Could not reach ${core.baseUrl}: ${_describe(error)}',
        cause: error,
      );
    }

    final status = reply.status;
    if (status >= 200 && status < 300) {
      return (status: status, text: reply.text);
    }
    if (status >= 300 && status < 400) {
      final location = reply.headers['location'] ?? 'another address';
      throw ApiException(
        status,
        'The API redirected to $location. Check baseUrl.',
        body: reply.text,
        headers: reply.headers,
      );
    }
    if (attempt < maxRetries && _retryStatuses.contains(status)) {
      await _wait(retryDelay(reply.headers, attempt), userAbort, uri);
      continue;
    }
    throw errorFromResponse(status, _parseLoose(reply.text), reply.headers);
  }
}

/// Decodes the JSON object of a successful response.
Map<String, dynamic> parseJson(int status, String text) {
  if (text.trim().isEmpty) return <String, dynamic>{};
  Object? value;
  try {
    value = jsonDecode(text);
  } on FormatException {
    throw ApiException(
      status,
      'The API returned a response that is not JSON.',
      body: text,
    );
  }
  if (value is Map<String, dynamic>) return value;
  throw ApiException(
    status,
    'The API returned a response that is not a JSON object.',
    body: value,
  );
}

Object? _parseLoose(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    return text;
  }
}

String _describe(Object error) =>
    error is http.ClientException ? error.message : error.toString();

// One attempt: completes with the response, or fails with the timeout, the
// caller's abort, or whatever the HTTP client threw.
Future<_Reply> _attempt(
  Core core,
  Uri uri,
  Map<String, String> baseHeaders,
  Uint8List? body,
  String? contentType,
  Duration timeout,
  Future<void>? userAbort,
) {
  final done = Completer<_Reply>();
  final abort = Completer<void>();
  void stop(Object error) {
    if (done.isCompleted) return;
    done.completeError(error);
    // Tells the HTTP client to drop the connection.
    if (!abort.isCompleted) abort.complete();
  }

  final timer = Timer(timeout, () {
    stop(ApiTimeoutException(
      'No response within ${timeout.inMilliseconds} ms.',
    ));
  });
  unawaited(userAbort?.then(
    (_) => stop(http.RequestAbortedException(uri)),
    onError: (Object _) {},
  ));

  final request = http.AbortableRequest(
    body == null ? 'GET' : 'POST',
    uri,
    abortTrigger: abort.future,
  )
    // A redirected POST would be resent without its body.
    ..followRedirects = false
    ..headers.addAll(baseHeaders)
    ..headers.addAll(core.headers)
    ..headers['apiKey'] = core.apiKey;
  if (body == null) {
    request.headers.remove('Content-Type'); // no body to describe
  } else {
    request
      ..headers['Content-Type'] = contentType!
      ..bodyBytes = body;
  }

  () async {
    try {
      final response = await core.client.send(request);
      final bytes = await response.stream.toBytes();
      if (done.isCompleted) return;
      done.complete(_Reply(
        response.statusCode,
        response.headers,
        utf8.decode(bytes, allowMalformed: true),
      ));
    } catch (error, stack) {
      if (!done.isCompleted) done.completeError(error, stack);
    }
  }();

  return done.future.whenComplete(timer.cancel);
}

/// The wait before retry number `attempt + 1` when the API names none:
/// 0.5 s, 1 s, 2 s and so on up to 8 s, each varied by a quarter either way.
Duration backoff(int attempt) {
  final base = min(8000, 500 * pow(2, attempt));
  return Duration(
    microseconds: (base * (0.75 + _random.nextDouble() * 0.5) * 1000).round(),
  );
}

/// The wait before the next retry: the `Retry-After` header when it holds
/// seconds or an HTTP date (at most 60 seconds), otherwise [backoff].
Duration retryDelay(Map<String, String> headers, int attempt, {DateTime? now}) {
  final value = headers['retry-after']?.trim();
  if (value != null && value.isNotEmpty) {
    double? ms;
    final seconds = double.tryParse(value);
    if (seconds != null) {
      ms = seconds * 1000;
    } else {
      final date = _parseHttpDate(value);
      if (date != null) {
        ms = date.difference(now ?? DateTime.now()).inMilliseconds.toDouble();
      }
    }
    if (ms != null && ms.isFinite && ms >= 0) {
      return Duration(microseconds: (min(ms, 60000.0) * 1000).round());
    }
  }
  return backoff(attempt);
}

const _months = [
  'jan', 'feb', 'mar', 'apr', 'may', 'jun', //
  'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
];
final _httpDate = RegExp(
  r'^[A-Za-z]{3}, (\d{2}) ([A-Za-z]{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$',
);

// "Wed, 21 Oct 2015 07:28:00 GMT", the date form HTTP uses.
DateTime? _parseHttpDate(String value) {
  final match = _httpDate.firstMatch(value);
  if (match == null) return DateTime.tryParse(value);
  final month = _months.indexOf(match[2]!.toLowerCase());
  if (month < 0) return null;
  return DateTime.utc(
    int.parse(match[3]!),
    month + 1,
    int.parse(match[1]!),
    int.parse(match[4]!),
    int.parse(match[5]!),
    int.parse(match[6]!),
  );
}

Future<void> _wait(Duration delay, Future<void>? userAbort, Uri uri) {
  if (userAbort == null) return Future<void>.delayed(delay);
  final done = Completer<void>();
  final timer = Timer(delay, () {
    if (!done.isCompleted) done.complete();
  });
  unawaited(userAbort.then(
    (_) {
      if (done.isCompleted) return;
      timer.cancel();
      done.completeError(http.RequestAbortedException(uri));
    },
    onError: (Object _) {},
  ));
  return done.future;
}

/// A file ready to send.
class Part {
  /// Creates a part.
  Part(this.field, this.filename, this.contentType, this.bytes);

  /// The form field name.
  final String field;

  /// The file name sent.
  final String filename;

  /// The MIME type sent.
  final String contentType;

  /// The file's bytes.
  final Uint8List bytes;
}

/// A `multipart/form-data` body and its content type.
class Multipart {
  /// Builds the body from files and plain fields.
  factory Multipart(List<Part> files, [Map<String, String> fields = const {}]) {
    final boundary = StringBuffer('genderrecognition-');
    for (var i = 0; i < 24; i += 1) {
      boundary.write(_random.nextInt(16).toRadixString(16));
    }
    final out = BytesBuilder(copy: false);
    void text(String value) => out.add(utf8.encode(value));
    for (final file in files) {
      text('--$boundary\r\n'
          'content-disposition: form-data; name="${_quote(file.field)}"; '
          'filename="${_quote(file.filename)}"\r\n'
          'content-type: ${file.contentType}\r\n\r\n');
      out.add(file.bytes);
      text('\r\n');
    }
    fields.forEach((name, value) {
      text('--$boundary\r\n'
          'content-disposition: form-data; name="${_quote(name)}"\r\n\r\n'
          '$value\r\n');
    });
    text('--$boundary--\r\n');
    return Multipart._(
      out.takeBytes(),
      'multipart/form-data; boundary=$boundary',
    );
  }

  Multipart._(this.bytes, this.contentType);

  /// The encoded body.
  final Uint8List bytes;

  /// The `Content-Type` header value, with the boundary.
  final String contentType;
}

// The escaping browsers use for names inside a multipart header.
String _quote(String value) =>
    value.replaceAll(RegExp(r'\r\n|\r|\n'), '%0D%0A').replaceAll('"', '%22');
