# genderrecognition

The official Dart client for the [GenderRecognition.com API](https://www.genderrecognition.com/docs), usable from Dart and Flutter. It covers all 12 APIs, plus CSV processing for lists of names:

- **Names:** gender, age, ethnicity and language, one at a time or a whole CSV.
- **Voice:** gender, age, emotion, deepfake detection, audio quality and speaker verification.
- **Photos:** gender and age.

The package has one dependency, [`package:http`](https://pub.dev/packages/http). It needs Dart 3.4 or later (Flutter 3.22 or later), the oldest SDK its HTTP dependency supports, and is tested on Dart 3.4 and on the current stable release.

```sh
dart pub add genderrecognition
```

> **Do not ship your API key inside a mobile or web app.** Anyone can read a key out of an app bundle or a web page, and then use your credits. Use this package in server code (a Dart backend, a cloud function, a command-line tool) and let your Flutter app call your own server. See [Keep the key on your server](#keep-the-key-on-your-server).

## Quick start

Get a free API key at [genderrecognition.com/key](https://www.genderrecognition.com/key), then set it as `GENDERRECOGNITION_API_KEY`:

```dart
import 'package:genderrecognition/genderrecognition.dart';

Future<void> main() async {
  final gvr = GenderRecognition(); // or GenderRecognition(apiKey: '...')

  final result = await gvr.genderByName(firstName: 'Alex', lastName: 'Morgan');
  print('${result.gender} ${result.confidence} ${result.remainingRequests}'); // e.g. Unisex 85 2999

  gvr.close();
}
```

Every method returns a typed result. The API's JSON response is kept unchanged in `result.raw`, so the response examples in the [API reference](https://www.genderrecognition.com/docs) match what you get, and a field the API adds later can be read from `raw` at once. A field the API leaves out is `null`.

## Methods

| Method | What it returns | Credits used |
| --- | --- | --- |
| [`genderByName(firstName:, lastName:)`](https://www.genderrecognition.com/docs/name/gender-by-name) | `gender`, `confidence`; `lastName` is optional | 1 |
| [`ageByName(firstName:, lastName:)`](https://www.genderrecognition.com/docs/name/age-by-name) | `age`, `confidence` | 1 |
| [`ethnicityByName(firstName:, lastName:)`](https://www.genderrecognition.com/docs/name/ethnicity-by-name) | `ethnicity`, `confidence` | 1 |
| [`languageByName(firstName:, lastName:)`](https://www.genderrecognition.com/docs/name/language-by-name) | `language`, `confidence` | 1 |
| [`genderByVoice(file, model:)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender` (female, male or unknown), `confidence` | 5; `VoiceModel.v3` uses 10 |
| [`genderByVoiceUrl(url)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender`, from a public audio URL (no `confidence`) | 5 |
| [`voiceAge(file)`](https://www.genderrecognition.com/docs/voice/age-by-voice) | `estimatedAgeYears`, `probabilities` | 5 |
| [`deepfakeVoiceDetection(file)`](https://www.genderrecognition.com/docs/voice/deep-voice-fake) | `prediction` (real or fake), `probabilities` | 5 |
| [`speechEmotion(file)`](https://www.genderrecognition.com/docs/voice/speech-emotion-recognition) | `predictedEmotion`, `expressions` | 5 |
| [`audioQuality(file)`](https://www.genderrecognition.com/docs/voice/audio-quality-checker) | `qualityScore`, `noise`, `volume`, `clipping` | 5 |
| [`speakerVerification(reference, candidate)`](https://www.genderrecognition.com/docs/voice/speaker-verification) | `sameSpeaker`, `similarity` | 5 |
| [`genderByImage(file)`](https://www.genderrecognition.com/docs/image/gender-by-image) | `detections` with `gender`, `probability` | 5 |
| [`ageByImage(file)`](https://www.genderrecognition.com/docs/image/age-by-image) | `detections` with `age` | 5 |
| [`validateCsv(file)`](https://www.genderrecognition.com/docs/name/csv-processing) | row count and headers; throws if the key has too few credits | 0 |
| [`processCsv(file)`](https://www.genderrecognition.com/docs/name/csv-processing) | all four name estimates per row; `processCsvAsText(file)` returns the same as CSV text | 1 per row |
| [`account()`](https://www.genderrecognition.com/docs/authentication) | `remainingRequests`; checks your API key | 0 |

Result fields use Dart names: the API's `estimated_age_years` is `estimatedAgeYears`, `same_speaker` is `sameSpeaker`, and so on. `raw` keeps the API's own names.

`account()` checks your API key and returns the credits left. Uses no credits.

```dart
final account = await gvr.account();
print('${account.remainingRequests} credits left');
```

## Voice and image files

File methods take a `FileInput`:

- `FileInput.path('call.wav')`: a local path or a `file:` URI. This works where `dart:io` exists (the Dart VM, Flutter on mobile and desktop), not on the web.
- `FileInput.bytes(bytes, filename: 'call.wav')`: a `Uint8List` or any `List<int>`.
- `FileInput.stream(stream, filename: 'call.wav', length: size)`: a `Stream<List<int>>`, such as `File.openRead()`. The stream is read completely before the first attempt, so that a retry can send it again. When `length` is given, the stream must yield exactly that many bytes.

Each one also accepts `contentType`.

The API checks each file's extension and type. The SDK takes them from the file name. When there is no usable name, it recognises WAV, MP3, M4A, FLAC, OGG, WebM, AAC, AMR, AIFF, WMA, JPEG, PNG, WebP, GIF and BMP from the first bytes and adds the extension. For other formats, pass `filename`. Files can be up to 10 MB.

```dart
final age = await gvr.voiceAge(FileInput.path('interview.mp3'));
final voice = await gvr.genderByVoice(
  FileInput.bytes(recordedBytes, filename: 'call.wav'),
  model: VoiceModel.v3, // speaker-aware, 10 credits
);
final same = await gvr.speakerVerification(
  FileInput.path('enrolled.wav'),
  FileInput.path('caller.wav'),
);
final faces = await gvr.genderByImage(FileInput.path('team-photo.jpg'));

for (final face in faces.detections) {
  print('${face.category} ${face.gender} ${face.probability}');
}
```

File methods don't download web URLs, so your server never fetches an address a user typed. For audio, `genderByVoiceUrl(url)` lets the API download the file. For anything else, download the file yourself and pass its bytes.

## CSV files of names

The CSV needs `firstName`/`first_name` and `lastName`/`last_name` columns. Validate it first: validation uses no credits, and throws `QuotaExceededException` when the key has fewer credits left than the file has rows.

```dart
final check = await gvr.validateCsv(FileInput.path('names.csv'));
print('${check.csvInfo.rowCount} rows, ${check.userInfo.remainingRequests} credits left');

final result = await gvr.processCsv(FileInput.path('names.csv')); // 1 credit per row
print('${result.summary.processedRows} ${result.data.first.gender}');
```

Each row keeps its own columns (in `row.raw`) and gains `gender`, `age`, `ethnicity` and `language`, each with a `…Probability`. Call `processCsvAsText(file)` to get the same result as CSV text instead.

Rows are processed one after another, so a large file takes a while. Split big lists into smaller files that finish within `timeout`. A retry would start the whole file again from the first row, so `processCsv` and `processCsvAsText` do not retry unless you pass `maxRetries`.

## Errors

Exceptions from a failed API call extend `GenderRecognitionException`. HTTP errors are `ApiException`s, with `status`, `message`, `body` and `headers`, plus `code`, `detailedMessage`, `details` and `suggestedAction` when the API sends them:

| Class | When |
| --- | --- |
| `AuthenticationException` | No key or an invalid key (401) |
| `QuotaExceededException` | Not enough credits left on the key (402, or 400 `RATE_LIMIT_EXCEEDED`) |
| `BadRequestException` | Other 4xx: a missing name, an unsupported file… |
| `RateLimitException` | 429 |
| `InternalServerException` | 5xx |
| `NotFoundException` | 404, usually a wrong `baseUrl` |
| `ApiConnectionException` | The API could not be reached |
| `ApiTimeoutException` | No answer within `timeout` (a kind of `ApiConnectionException`) |

```dart
try {
  await gvr.genderByName(firstName: 'Alex', lastName: 'Morgan');
} on QuotaExceededException catch (error) {
  print(error.message); // upgrade at https://www.genderrecognition.com/pricing
}
```

Wrong arguments, such as a blank `firstName` or a web URL passed as a file, throw an `ArgumentError` before any request is sent. A missing API key throws `GenderRecognitionException` when the client is created. A file path that can't be read throws the platform's own exception, such as `FileSystemException`.

## Timeouts, retries and cancelling

Set these on the client or on one call:

```dart
final gvr = GenderRecognition(
  timeout: const Duration(seconds: 60),
  maxRetries: 3,
);
await gvr.voiceAge(
  FileInput.path('long-call.wav'),
  options: const RequestOptions(timeout: Duration(minutes: 2)),
);
```

- **`timeout`:** how long to wait for each attempt. The default is 5 minutes.
- **`maxRetries`:** the default is 2, except for `processCsv` and `processCsvAsText`, which do not retry. Retries happen after a connection error or HTTP 408, 429, 500, 502, 503 or 504, with backoff (0.5 s, 1 s, 2 s… up to 8 s, varied by a quarter either way) and `Retry-After` (up to 60 seconds). A timeout is not retried.
- **`abortTrigger`:** a `Future` that cancels the call when it completes. The call then throws `RequestAbortedException` from `package:http`.

The API refunds the credits of a request that fails, so a retry normally costs nothing extra. A request is charged twice only when the first attempt finished on the server after the connection dropped. Set `maxRetries: 0` to turn retries off.

Other client options:

- **`baseUrl`:** the API address.
- **`headers`:** extra headers for every request. They never replace the key.
- **`client`:** your own `http.Client`, for example for a proxy or in tests. You close it yourself; `gvr.close()` closes only a client the SDK created.

## Keep the key on your server

The key gives access to your credits, so call the API from server code. Don't put the key in a Flutter app for Android, iOS or desktop, or in a web build: a key inside an app bundle or a web page can be read by anyone who has the app. This includes keys passed with `--dart-define` and keys in asset files.

For a Flutter app, send the name, recording or photo to your own server, let the server call this API with the key, and send the result back to the app. The `GENDERRECOGNITION_API_KEY` environment variable is read only where environment variables exist (not on the web).

## Responsible use

Results are model estimates, not facts about a person. A name, a voice or a photo can't establish anyone's gender identity, legal age or ethnicity. Don't use a result on its own to make decisions about a person.

## Links

- [API reference](https://www.genderrecognition.com/docs)
- [Quotas](https://www.genderrecognition.com/docs/quotas)
- [OpenAPI spec](https://www.genderrecognition.com/openapi.json)
- [MCP server for AI assistants](https://www.genderrecognition.com/docs/mcp)
- [JavaScript package](https://www.npmjs.com/package/genderrecognition)
- [Python package](https://pypi.org/project/genderrecognition/)
- [Pricing](https://www.genderrecognition.com/pricing)

MIT licence. © 2026 MoonSys LTD.
