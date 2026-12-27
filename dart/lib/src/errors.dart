/// Base class of the exceptions this package throws for a failed API call.
///
/// Wrong arguments (a blank name, a web URL passed as a file) throw an
/// [ArgumentError] before any request is sent. A file path that cannot be
/// read throws the platform's own exception.
class GenderRecognitionException implements Exception {
  /// Creates an exception with a [message] and, when there is one, the
  /// error that caused it.
  GenderRecognitionException(this.message, {this.cause});

  /// What went wrong.
  final String message;

  /// The underlying error, when there is one.
  final Object? cause;

  String get _label => 'GenderRecognitionException';

  @override
  String toString() => '$_label: $message';
}

/// The API answered with an HTTP error status.
class ApiException extends GenderRecognitionException {
  /// Creates an exception for an HTTP error response.
  ApiException(
    this.status,
    super.message, {
    this.code,
    this.detailedMessage,
    this.details,
    this.suggestedAction,
    this.body,
    this.headers,
  });

  /// HTTP status code.
  final int status;

  /// Machine-readable code when the API sends one, for example
  /// `RATE_LIMIT_EXCEEDED`.
  final String? code;

  /// Extra explanation when the API sends one, for example the required and
  /// available credits.
  final String? detailedMessage;

  /// Structured details when the API sends them, for example
  /// `{limit, used, reset_date}`.
  final Map<String, dynamic>? details;

  /// What the API suggests doing next, when it says.
  final String? suggestedAction;

  /// The response body: decoded JSON, or the raw text when it is not JSON.
  final Object? body;

  /// The response headers, with lower-case names.
  final Map<String, String>? headers;

  @override
  String get _label => 'ApiException';

  @override
  String toString() => '$_label (HTTP $status): $message';
}

/// HTTP 400 and other 4xx: the request was not valid (a missing name, an
/// unsupported file type).
class BadRequestException extends ApiException {
  /// Creates the exception.
  BadRequestException(
    super.status,
    super.message, {
    super.code,
    super.detailedMessage,
    super.details,
    super.suggestedAction,
    super.body,
    super.headers,
  });

  @override
  String get _label => 'BadRequestException';
}

/// HTTP 401: no API key or an invalid key. An older 404 "Invalid API key" answer is treated the same.
class AuthenticationException extends ApiException {
  /// Creates the exception.
  AuthenticationException(
    super.status,
    super.message, {
    super.code,
    super.detailedMessage,
    super.details,
    super.suggestedAction,
    super.body,
    super.headers,
  });

  @override
  String get _label => 'AuthenticationException';
}

/// Not enough credits left on the key (HTTP 402, or 400 with
/// `RATE_LIMIT_EXCEEDED`).
class QuotaExceededException extends ApiException {
  /// Creates the exception.
  QuotaExceededException(
    super.status,
    super.message, {
    super.code,
    super.detailedMessage,
    super.details,
    super.suggestedAction,
    super.body,
    super.headers,
  });

  @override
  String get _label => 'QuotaExceededException';
}

/// HTTP 404: usually a wrong base URL.
class NotFoundException extends ApiException {
  /// Creates the exception.
  NotFoundException(
    super.status,
    super.message, {
    super.code,
    super.detailedMessage,
    super.details,
    super.suggestedAction,
    super.body,
    super.headers,
  });

  @override
  String get _label => 'NotFoundException';
}

/// HTTP 429: too many requests in a short time.
class RateLimitException extends ApiException {
  /// Creates the exception.
  RateLimitException(
    super.status,
    super.message, {
    super.code,
    super.detailedMessage,
    super.details,
    super.suggestedAction,
    super.body,
    super.headers,
  });

  @override
  String get _label => 'RateLimitException';
}

/// HTTP 5xx: the API could not process the request.
class InternalServerException extends ApiException {
  /// Creates the exception.
  InternalServerException(
    super.status,
    super.message, {
    super.code,
    super.detailedMessage,
    super.details,
    super.suggestedAction,
    super.body,
    super.headers,
  });

  @override
  String get _label => 'InternalServerException';
}

/// The API could not be reached (DNS, refused or reset connection).
class ApiConnectionException extends GenderRecognitionException {
  /// Creates the exception.
  ApiConnectionException(super.message, {super.cause});

  @override
  String get _label => 'ApiConnectionException';
}

/// No complete answer within the timeout.
class ApiTimeoutException extends ApiConnectionException {
  /// Creates the exception.
  ApiTimeoutException(super.message, {super.cause});

  @override
  String get _label => 'ApiTimeoutException';
}

final _invalidKey = RegExp('invalid api key', caseSensitive: false);
final _insufficient =
    RegExp('insufficient remaining requests', caseSensitive: false);

/// Picks the exception class and message for an HTTP error response.
ApiException errorFromResponse(
  int status,
  Object? body, [
  Map<String, String>? headers,
]) {
  var message = 'Request failed with HTTP $status';
  String? code;
  String? detailedMessage;
  Map<String, dynamic>? details;
  String? suggestedAction;

  // The API sends either {"error": "text", "code": "…"} (the code is not
  // always there) or
  // {"error": {code, message, detailedMessage, details, suggested_action}}.
  if (body is Map) {
    final error = body['error'];
    final topMessage = body['message'];
    if (error is String && error.trim().isNotEmpty) {
      message = error;
    } else if (error is Map) {
      final errorMessage = error['message'];
      final errorCode = error['code'];
      if (errorMessage is String && errorMessage.isNotEmpty) {
        message = errorMessage;
      } else if (errorCode is String && errorCode.isNotEmpty) {
        message = errorCode;
      }
      if (errorCode is String) code = errorCode;
      final detailed = error['detailedMessage'];
      if (detailed is String) detailedMessage = detailed;
      final structured = error['details'];
      if (structured is Map) {
        details = structured.map((key, value) => MapEntry('$key', value));
      }
      final action = error['suggested_action'];
      if (action is String) suggestedAction = action;
    } else if (topMessage is String && topMessage.trim().isNotEmpty) {
      message = topMessage;
    }
    final topCode = body['code'];
    if (code == null && topCode is String) code = topCode;
  } else if (body is String) {
    final text = body.trim();
    if (text.isNotEmpty && text.length <= 300 && !text.startsWith('<')) {
      message = '$message: $text';
    }
  }

  ApiException build(
    ApiException Function(
      int,
      String, {
      String? code,
      String? detailedMessage,
      Map<String, dynamic>? details,
      String? suggestedAction,
      Object? body,
      Map<String, String>? headers,
    }) create,
  ) =>
      create(
        status,
        message,
        code: code,
        detailedMessage: detailedMessage,
        details: details,
        suggestedAction: suggestedAction,
        body: body,
        headers: headers,
      );

  if (status == 401 || (status == 404 && _invalidKey.hasMatch(message))) {
    return build(AuthenticationException.new);
  }
  if (status == 402 ||
      code == 'RATE_LIMIT_EXCEEDED' ||
      _insufficient.hasMatch(message)) {
    return build(QuotaExceededException.new);
  }
  if (status == 429) return build(RateLimitException.new);
  if (status == 404) return build(NotFoundException.new);
  if (status >= 500) return build(InternalServerException.new);
  if (status >= 400) return build(BadRequestException.new);
  return build(ApiException.new);
}
