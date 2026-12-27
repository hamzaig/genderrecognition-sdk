import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'core.dart';
import 'errors.dart';
import 'files.dart';
import 'platform/platform_stub.dart'
    if (dart.library.io) 'platform/platform_io.dart' as platform;
import 'types.dart';

/// The API address used when no `baseUrl` is given.
const String defaultBaseUrl = 'https://api.genderrecognition.com';

/// Environment variable read when no `apiKey` is given.
const String apiKeyEnv = 'GENDERRECOGNITION_API_KEY';

/// The model `genderByVoice()` uses.
enum VoiceModel {
  /// The default model. Uses 5 credits.
  v1,

  /// Whole-clip analysis. Uses 5 credits.
  v2,

  /// Speaker-aware analysis for calls and interviews. Uses 10 credits.
  v3,
}

final _httpUrl = RegExp(r'^https?://[^/\s]+', caseSensitive: false);
final _audioUrl = RegExp(r'^https?://\S+$', caseSensitive: false);
final _headerSafe = RegExp(r'^[\x21-\x7e]+$');

/// Client for the GenderRecognition.com API.
///
/// ```dart
/// final gvr = GenderRecognition(); // reads GENDERRECOGNITION_API_KEY
/// final result = await gvr.genderByName(firstName: 'Alex', lastName: 'Morgan');
/// gvr.close();
/// ```
///
/// Results are model estimates, not facts about a person. Every call uses
/// your key's credits: see each method.
///
/// Keep the key on your server. Do not ship it inside a mobile or web app.
class GenderRecognition {
  /// Creates a client.
  ///
  /// - [apiKey]: your API key. Defaults to the `GENDERRECOGNITION_API_KEY`
  ///   environment variable, where the platform has one.
  /// - [baseUrl]: defaults to `https://api.genderrecognition.com`.
  /// - [timeout]: how long to wait for each attempt. Default 5 minutes.
  /// - [maxRetries]: retries after a connection error or HTTP 408, 429, 500,
  ///   502, 503 or 504. Default 2. `processCsv` does not retry unless asked
  ///   per call.
  /// - [client]: an `http.Client` to use instead of a new one, for example
  ///   for a proxy or in tests. The caller closes it.
  /// - [headers]: extra headers sent with every request.
  ///
  /// Throws [GenderRecognitionException] when there is no API key.
  GenderRecognition({
    String? apiKey,
    String? baseUrl,
    Duration timeout = const Duration(minutes: 5),
    int maxRetries = 2,
    http.Client? client,
    Map<String, String>? headers,
  }) : _ownsClient = client == null {
    final key = (apiKey ?? platform.readEnv(apiKeyEnv) ?? '').trim();
    if (key.isEmpty) {
      throw GenderRecognitionException(
        'Missing API key. Pass apiKey or set the $apiKeyEnv environment '
        'variable. Get a free key at https://www.genderrecognition.com/key',
      );
    }
    if (!_headerSafe.hasMatch(key)) {
      throw ArgumentError(
        'apiKey has a space or another character an HTTP header cannot hold.',
      );
    }
    var address = (baseUrl ?? '').trim();
    if (address.isEmpty) address = defaultBaseUrl;
    address = address.replaceFirst(RegExp(r'/+$'), '');
    if (!_httpUrl.hasMatch(address)) {
      throw ArgumentError.value(
        baseUrl,
        'baseUrl',
        'must be an http or https URL',
      );
    }
    _core = Core(
      apiKey: key,
      baseUrl: address,
      timeout: checkTimeout(timeout),
      maxRetries: checkRetries(maxRetries),
      client: client ?? http.Client(),
      headers: {...?headers},
    );
  }

  late final Core _core;
  final bool _ownsClient;

  /// Closes the HTTP client this object created. A client passed to the
  /// constructor is left open.
  void close() {
    if (_ownsClient) _core.client.close();
  }

  // Names --------------------------------------------------------------------

  /// Gender most often associated with a name. [lastName] is optional here
  /// (the other name calls need it). A name cannot tell a person's gender
  /// identity. Uses 1 credit.
  Future<GenderByNameResult> genderByName({
    required String firstName,
    String? lastName,
    RequestOptions? options,
  }) async =>
      GenderByNameResult.fromJson(await _json(
        '/v1/voice-gender-recognition/api/name',
        _nameBody(firstName, lastName, needsLastName: false),
        options,
      ));

  /// Typical age associated with a first and last name: a rough statistical
  /// estimate, not a person's age. Uses 1 credit.
  Future<AgeByNameResult> ageByName({
    required String firstName,
    required String lastName,
    RequestOptions? options,
  }) async =>
      AgeByNameResult.fromJson(await _json(
        '/v1/voice-gender-recognition/api/age',
        _nameBody(firstName, lastName),
        options,
      ));

  /// Ethnic-origin association of a name. Statistical only: never use it to
  /// classify or treat a person. Uses 1 credit.
  Future<EthnicityByNameResult> ethnicityByName({
    required String firstName,
    required String lastName,
    RequestOptions? options,
  }) async =>
      EthnicityByNameResult.fromJson(await _json(
        '/v1/voice-gender-recognition/api/ethnicity',
        _nameBody(firstName, lastName),
        options,
      ));

  /// Language most associated with a first and last name. Uses 1 credit.
  Future<LanguageByNameResult> languageByName({
    required String firstName,
    required String lastName,
    RequestOptions? options,
  }) async =>
      LanguageByNameResult.fromJson(await _json(
        '/v1/voice-gender-recognition/api/language',
        _nameBody(firstName, lastName),
        options,
      ));

  // Voice --------------------------------------------------------------------

  /// Voice gender (female or male; v2 and v3 answer unknown when there is no
  /// clear speech) from a recording. [model]: [VoiceModel.v1] (default),
  /// [VoiceModel.v2] whole-clip analysis, or [VoiceModel.v3] speaker-aware
  /// analysis for calls. Uses 5 credits; v3 uses 10.
  Future<GenderByVoiceResult> genderByVoice(
    FileInput file, {
    VoiceModel model = VoiceModel.v1,
    RequestOptions? options,
  }) async {
    final path = model == VoiceModel.v1
        ? '/v1/voice-gender-recognition/api'
        : '/v1/voice-gender-recognition/api/${model.name}';
    return GenderByVoiceResult.fromJson(
      await _single(path, file, UploadKind.audio, options),
    );
  }

  /// Voice gender (v1 model) from a public http(s) audio URL. The API
  /// downloads the file itself: up to 10 MB, 3 redirects and 20 seconds. The
  /// result has `gender` but no `confidence`. Uses 5 credits.
  Future<GenderByVoiceResult> genderByVoiceUrl(
    String url, {
    RequestOptions? options,
  }) async {
    final href = url.trim();
    if (!_audioUrl.hasMatch(href)) {
      throw ArgumentError.value(url, 'url', 'must be an http or https URL');
    }
    return GenderByVoiceResult.fromJson(await _json(
      '/v1/voice-gender-recognition/api/url',
      {'url': href},
      options,
    ));
  }

  /// Speaker's age in years from a recording, with female, male and child
  /// profile probabilities. Not an age verification. Uses 5 credits.
  Future<VoiceAgeResult> voiceAge(
    FileInput file, {
    RequestOptions? options,
  }) async =>
      VoiceAgeResult.fromJson(
        await _single('/v1/voice-age/api', file, UploadKind.audio, options),
      );

  /// Whether a recording is likely real or AI-generated or cloned, with
  /// probabilities. A signal, not proof. Uses 5 credits.
  Future<DeepfakeVoiceResult> deepfakeVoiceDetection(
    FileInput file, {
    RequestOptions? options,
  }) async =>
      DeepfakeVoiceResult.fromJson(await _single(
        '/v1/deep-voice-fake/api',
        file,
        UploadKind.audio,
        options,
      ));

  /// Emotion expressed in a speech recording, with a score per emotion. Uses
  /// 5 credits.
  Future<SpeechEmotionResult> speechEmotion(
    FileInput file, {
    RequestOptions? options,
  }) async =>
      SpeechEmotionResult.fromJson(await _single(
        '/v1/speech-emotion/api',
        file,
        UploadKind.audio,
        options,
      ));

  /// Technical quality of a recording: speech, noise, loudness, clipping and
  /// an overall score. Uses 5 credits.
  Future<AudioQualityResult> audioQuality(
    FileInput file, {
    RequestOptions? options,
  }) async =>
      AudioQualityResult.fromJson(await _single(
        '/v1/audio/quality/api',
        file,
        UploadKind.audio,
        options,
      ));

  /// Whether two recordings are the same speaker, with a similarity score.
  /// Uses 5 credits.
  Future<SpeakerVerificationResult> speakerVerification(
    FileInput reference,
    FileInput candidate, {
    RequestOptions? options,
  }) async =>
      SpeakerVerificationResult.fromJson(parseResponse(await _upload(
        '/v1/speaker-verification/api',
        [
          await toUpload(reference, UploadKind.audio, 'reference'),
          await toUpload(candidate, UploadKind.audio, 'candidate'),
        ],
        options,
      )));

  // Images -------------------------------------------------------------------

  /// Male or female label with a score for each face or body in a photo
  /// (JPEG, PNG, WebP, BMP, GIF). Uses 5 credits.
  Future<GenderByImageResult> genderByImage(
    FileInput file, {
    RequestOptions? options,
  }) async =>
      GenderByImageResult.fromJson(await _single(
        '/v1/image-gender/api',
        file,
        UploadKind.image,
        options,
      ));

  /// Apparent age in years of each face or person in a photo. Not an age
  /// verification. Uses 5 credits.
  Future<AgeByImageResult> ageByImage(
    FileInput file, {
    RequestOptions? options,
  }) async =>
      AgeByImageResult.fromJson(await _single(
        '/v1/image-gender/api/age',
        file,
        UploadKind.image,
        options,
      ));

  // CSV ----------------------------------------------------------------------

  /// Checks a CSV of names (columns firstName/first_name and
  /// lastName/last_name) and returns its row count and headers. Uses no
  /// credits. Throws [QuotaExceededException] when the key has fewer credits
  /// left than the file has rows.
  Future<CsvValidationResult> validateCsv(
    FileInput file, {
    RequestOptions? options,
  }) async =>
      CsvValidationResult.fromJson(await _single(
        '/v1/voice-gender-recognition/api/csv/validate',
        file,
        UploadKind.csv,
        options,
      ));

  /// Gender, age, ethnicity and language for every row of a CSV of names.
  /// Uses 1 credit per row; a file with more rows than the key has credits
  /// left is refused.
  ///
  /// Rows are processed one after another, so a large file takes a while:
  /// keep files small enough to finish within the timeout. A retry would
  /// start the whole file again from the first row, so this method does not
  /// retry unless [RequestOptions.maxRetries] is given.
  Future<CsvProcessResult> processCsv(
    FileInput file, {
    RequestOptions? options,
  }) async =>
      CsvProcessResult.fromJson(parseResponse(await _csv(file, options)));

  /// The same as [processCsv], with the results as CSV text instead of an
  /// object.
  Future<String> processCsvAsText(
    FileInput file, {
    RequestOptions? options,
  }) async =>
      (await _csv(file, options, text: true)).text;

  // Account ------------------------------------------------------------------

  /// Checks your API key and returns the credits left. Uses no credits.
  Future<AccountResult> account({RequestOptions? options}) async =>
      AccountResult.fromJson(parseResponse(
        await send(_core, '/v1/account', options: options),
      ));

  // Helpers ------------------------------------------------------------------

  Future<Json> _json(
    String path,
    Map<String, String> body,
    RequestOptions? options,
  ) async =>
      parseResponse(await send(
        _core,
        path,
        body: Uint8List.fromList(utf8.encode(jsonEncode(body))),
        contentType: 'application/json',
        options: options,
      ));

  Future<Json> _single(
    String path,
    FileInput file,
    UploadKind kind,
    RequestOptions? options,
  ) async =>
      parseResponse(
        await _upload(path, [await toUpload(file, kind, 'file')], options),
      );

  Future<({int status, String text})> _csv(
    FileInput file,
    RequestOptions? options, {
    bool text = false,
  }) async =>
      _upload(
        '/v1/voice-gender-recognition/api/csv',
        [await toUpload(file, UploadKind.csv, 'file')],
        RequestOptions(
          timeout: options?.timeout,
          maxRetries: options?.maxRetries ?? 0,
          abortTrigger: options?.abortTrigger,
        ),
        fields: text ? const {'responseFormat': 'csv'} : const {},
        text: text,
      );

  Future<({int status, String text})> _upload(
    String path,
    List<Part> parts,
    RequestOptions? options, {
    Map<String, String> fields = const {},
    bool text = false,
  }) {
    final form = Multipart(parts, fields);
    return send(
      _core,
      path,
      body: form.bytes,
      contentType: form.contentType,
      options: options,
      text: text,
    );
  }
}

/// Decodes a successful JSON response.
Json parseResponse(({int status, String text}) response) =>
    parseJson(response.status, response.text);

Map<String, String> _nameBody(
  String firstName,
  String? lastName, {
  bool needsLastName = true,
}) {
  final first = firstName.trim();
  final last = (lastName ?? '').trim();
  if (first.isEmpty) {
    throw ArgumentError.value(firstName, 'firstName', 'is required');
  }
  if (last.isNotEmpty) return {'firstName': first, 'lastName': last};
  if (needsLastName) {
    throw ArgumentError.value(
      lastName,
      'lastName',
      'is required: this call needs both names',
    );
  }
  return {'firstName': first};
}
