# genderrecognition for PHP

The official PHP client for the [GenderRecognition.com API](https://www.genderrecognition.com/docs). It covers all 12 APIs, plus CSV processing for lists of names:

- **Names:** gender, age, ethnicity and language, one at a time or a whole CSV.
- **Voice:** gender, age, emotion, deepfake detection, audio quality and speaker verification.
- **Photos:** gender and age.

The package has no Composer dependencies: it uses PHP's `curl` and `json` extensions. It needs PHP 8.3 or later, the oldest version PHP still supports.

```sh
composer require genderrecognition/genderrecognition
```

## Quick start

Get a free API key at [genderrecognition.com/key](https://www.genderrecognition.com/key), then set it as `GENDERRECOGNITION_API_KEY`:

```php
<?php

require 'vendor/autoload.php';

use GenderRecognition\GenderRecognition;

$gvr = new GenderRecognition(); // or new GenderRecognition(apiKey: '...')

$result = $gvr->genderByName('Alex', 'Morgan');
echo $result['gender'], ' ', $result['confidence'], ' ', $result['remainingRequests'], "\n"; // e.g. Unisex 85 2999
```

Every method returns the API's JSON response as an array, unchanged, so the response examples in the [API reference](https://www.genderrecognition.com/docs) match what you get. Each method's `@return` type lists the documented fields for your editor and for static analysers. The API may add fields over time; they are passed through as they are.

## Methods

| Method | What it returns | Credits used |
| --- | --- | --- |
| [`genderByName($firstName, $lastName = null)`](https://www.genderrecognition.com/docs/name/gender-by-name) | `gender`, `confidence` | 1 |
| [`ageByName($firstName, $lastName)`](https://www.genderrecognition.com/docs/name/age-by-name) | `age`, `confidence` | 1 |
| [`ethnicityByName($firstName, $lastName)`](https://www.genderrecognition.com/docs/name/ethnicity-by-name) | `ethnicity`, `confidence` | 1 |
| [`languageByName($firstName, $lastName)`](https://www.genderrecognition.com/docs/name/language-by-name) | `language`, `confidence` | 1 |
| [`genderByVoice($file, model: 'v1')`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender` (female, male or unknown), `confidence` | 5; `model: 'v3'` uses 10 |
| [`genderByVoiceUrl($url)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender`, from a public audio URL (no `confidence`) | 5 |
| [`voiceAge($file)`](https://www.genderrecognition.com/docs/voice/age-by-voice) | `estimated_age_years`, `probabilities` | 5 |
| [`deepfakeVoiceDetection($file)`](https://www.genderrecognition.com/docs/voice/deep-voice-fake) | `prediction` (real or fake), `probabilities` | 5 |
| [`speechEmotion($file)`](https://www.genderrecognition.com/docs/voice/speech-emotion-recognition) | `predicted_emotion`, `expressions` | 5 |
| [`audioQuality($file)`](https://www.genderrecognition.com/docs/voice/audio-quality-checker) | `quality_score`, noise, volume, clipping | 5 |
| [`speakerVerification($reference, $candidate)`](https://www.genderrecognition.com/docs/voice/speaker-verification) | `same_speaker`, `similarity` | 5 |
| [`genderByImage($file)`](https://www.genderrecognition.com/docs/image/gender-by-image) | `detections` with `gender`, `probability` | 5 |
| [`ageByImage($file)`](https://www.genderrecognition.com/docs/image/age-by-image) | `detections` with `age` | 5 |
| [`validateCsv($file)`](https://www.genderrecognition.com/docs/name/csv-processing) | row count and headers; throws if the key has too few credits | 0 |
| [`processCsv($file, responseFormat: 'json')`](https://www.genderrecognition.com/docs/name/csv-processing) | all four name estimates per row, as an array or CSV text | 1 per row |
| [`account()`](https://www.genderrecognition.com/docs/authentication) | `remainingRequests`; checks your API key | 0 |

Most responses also have `success` and `remainingRequests`, the balance left on the key. Scores such as `confidence` and `probability` are on a scale of 0 to 100.

`account()` checks your API key and returns the credits left. Uses no credits.

```php
echo $gvr->account()['remainingRequests'], " credits left\n";
```

## Voice and image files

File methods accept:

- a local path as a `string` or an `SplFileInfo`, such as `'call.wav'`, or a `file:` URL;
- an open stream, such as `fopen('call.wav', 'rb')`. It is read from its current position and left open;
- `FileInput::fromBytes($bytes, 'call.wav')` for a file you hold as a string of bytes;
- `FileInput::fromStream($stream, 'call.wav')` or `FileInput::fromPath($path, 'call.wav')` to set the file name, and a content type as a third argument.

A plain string is always read as a path, never as file contents.

The API checks each file's extension and type. The SDK takes them from the file name. When there is no usable name, it recognises WAV, MP3, M4A, FLAC, OGG, WebM, AAC, AMR, AIFF, WMA, JPEG, PNG, WebP, GIF and BMP from the first bytes and adds the extension. For other formats, pass a file name. Files can be up to 10 MB.

```php
use GenderRecognition\FileInput;

$age = $gvr->voiceAge('interview.mp3');
$voice = $gvr->genderByVoice(fopen('call.wav', 'rb'), model: 'v3'); // speaker-aware, 10 credits
$fake = $gvr->deepfakeVoiceDetection(FileInput::fromBytes($recording, 'upload.webm'));
$same = $gvr->speakerVerification('enrolled.wav', 'caller.wav');
$faces = $gvr->genderByImage($_FILES['photo']['tmp_name'], filename: $_FILES['photo']['name']);

foreach ($faces['detections'] as $face) {
    echo $face['category'], ' ', $face['gender'], ' ', $face['probability'], "\n";
}
```

File methods don't download web URLs, and they refuse every other stream wrapper (`ftp://`, `php://`, `phar://`), so your server never fetches an address a user typed. For audio, `genderByVoiceUrl($url)` lets the API download the file. For anything else, download the file yourself and pass its bytes:

```php
$fromUrl = $gvr->ageByImage(FileInput::fromBytes($downloadedBytes, 'photo.jpg'));
```

## CSV files of names

The CSV needs `firstName`/`first_name` and `lastName`/`last_name` columns. Validate it first: validation uses no credits, and throws `QuotaExceededError` when the key has fewer credits left than the file has rows.

```php
$check = $gvr->validateCsv('names.csv');
echo $check['csvInfo']['rowCount'], ' rows, ', $check['userInfo']['remainingRequests'], " credits left\n";

$result = $gvr->processCsv('names.csv'); // 1 credit per row
echo $result['summary']['processedRows'], "\n";
print_r($result['data'][0]);
```

Each row keeps its own columns and gains `gender`, `age`, `ethnicity` and `language`, each with a `…Probability`. Pass `responseFormat: 'csv'` to get the same result as CSV text instead:

```php
file_put_contents('results.csv', $gvr->processCsv('names.csv', responseFormat: 'csv'));
```

Rows are processed one after another, so a large file takes a while. Split big lists into smaller files that finish within `timeout`. A retry would start the whole file again from the first row, so `processCsv` does not retry unless you pass `maxRetries`.

## Errors

Exceptions for a failed API call are in the `GenderRecognition\Exception` namespace and extend `GenderRecognitionError`. HTTP errors are `APIError`s, with `status`, `getMessage()` and `body`, plus `errorCode`, `detailedMessage`, `details` and `suggestedAction` when the API sends them, and the response `headers`:

| Class | When |
| --- | --- |
| `AuthenticationError` | No key or an invalid key (401) |
| `QuotaExceededError` | Not enough credits left on the key (402, or 400 `RATE_LIMIT_EXCEEDED`) |
| `BadRequestError` | Other 4xx: a missing name, an unsupported file… |
| `RateLimitError` | 429 |
| `InternalServerError` | 5xx |
| `NotFoundError` | 404, usually a wrong `baseUrl` |
| `APIConnectionError` | The API could not be reached |
| `APITimeoutError` | No answer within `timeout` |

```php
use GenderRecognition\Exception\APIError;
use GenderRecognition\Exception\QuotaExceededError;

try {
    $gvr->genderByName('Alex', 'Morgan');
} catch (QuotaExceededError $error) {
    echo $error->getMessage(), "\n"; // upgrade at https://www.genderrecognition.com/pricing
} catch (APIError $error) {
    echo $error->status, ' ', $error->errorCode, ' ', $error->getMessage(), "\n";
}
```

A missing API key throws `GenderRecognitionError` when the client is created. Wrong arguments, such as an empty first name or an unknown `model`, throw an `InvalidArgumentException` before any request is sent. A file that can't be read throws a `RuntimeException`.

## Timeouts and retries

Set these on the client or on one call:

```php
$gvr = new GenderRecognition(timeout: 60, maxRetries: 3);
$gvr->voiceAge('long-call.wav', timeout: 120);
```

- **`timeout`:** seconds for each attempt, as a number such as `60` or `2.5`. The default is 300 (5 minutes).
- **`maxRetries`:** the default is 2, except for `processCsv`, which does not retry. Retries happen after a connection error or HTTP 408, 429, 500, 502, 503 or 504. The wait before a retry is the response's `Retry-After`, up to 60 seconds; without one it starts at about half a second and doubles, up to 8 seconds. A timeout is not retried.

The API refunds the credits of a request that fails, so a retry normally costs nothing extra. A request is charged twice only when the first attempt finished on the server after the connection dropped. Set `maxRetries: 0` to turn retries off.

Other client options:

- **`apiKey`:** the key, when it is not in the `GENDERRECOGNITION_API_KEY` environment variable.
- **`baseUrl`:** the API address.
- **`headers`:** extra headers for every request, as an array of name to value.

Redirects are not followed. Calls block until the API answers: PHP has no way to cancel one from outside, so `timeout` is the limit.

## Keep the key on your server

The key gives access to your credits, so keep it in an environment variable or a secrets store, not in code you commit or in anything sent to a browser.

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
- [Source code](https://github.com/hamzaig/genderrecognition-sdk)

MIT licence. © 2026 MoonSys LTD.
