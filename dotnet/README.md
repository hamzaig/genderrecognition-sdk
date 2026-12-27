# GenderRecognition

The official .NET client for the [GenderRecognition.com API](https://www.genderrecognition.com/docs). It covers all 12 APIs, plus CSV processing for lists of names:

- **Names:** gender, age, ethnicity and language, one at a time or a whole CSV.
- **Voice:** gender, age, emotion, deepfake detection, audio quality and speaker verification.
- **Photos:** gender and age.

The package targets .NET 10 and .NET Standard 2.0, so it runs on .NET 10 or later and on .NET Framework 4.6.2 or later. On .NET 10 and later it has no dependencies; the .NET Standard 2.0 build references `System.Text.Json`. Nullable reference types are annotated.

```sh
dotnet add package GenderRecognition
```

## Quick start

Get a free API key at [genderrecognition.com/key](https://www.genderrecognition.com/key), then set it as `GENDERRECOGNITION_API_KEY`:

```csharp
using GenderRecognition;

using var client = new GenderRecognitionClient(); // or new GenderRecognitionClient("your_api_key")

GenderByNameResult result = await client.GenderByNameAsync("Alex", "Morgan");
Console.WriteLine($"{result.Gender} {result.Confidence} {result.RemainingRequests}"); // e.g. Unisex 85 2999
```

Every method returns a typed result with the fields of the API's JSON response, so the response examples in the [API reference](https://www.genderrecognition.com/docs) match what you get. A field the API adds later is kept in the result's `AdditionalFields`.

The client is safe to share between threads. Create one and reuse it.

## Methods

Every method is asynchronous and also takes an optional `RequestOptions` and `CancellationToken`.

| Method | What it returns | Credits used |
| --- | --- | --- |
| [`GenderByNameAsync(firstName, lastName?)`](https://www.genderrecognition.com/docs/name/gender-by-name) | `Gender`, `Confidence` | 1 |
| [`AgeByNameAsync(firstName, lastName)`](https://www.genderrecognition.com/docs/name/age-by-name) | `Age`, `Confidence` | 1 |
| [`EthnicityByNameAsync(firstName, lastName)`](https://www.genderrecognition.com/docs/name/ethnicity-by-name) | `Ethnicity`, `Confidence` | 1 |
| [`LanguageByNameAsync(firstName, lastName)`](https://www.genderrecognition.com/docs/name/language-by-name) | `Language`, `Confidence` | 1 |
| [`GenderByVoiceAsync(file, model)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `Gender` (female, male or unknown), `Confidence` | 5; `VoiceModel.V3` uses 10 |
| [`GenderByVoiceUrlAsync(url)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `Gender`, from a public audio URL (no `Confidence`) | 5 |
| [`VoiceAgeAsync(file)`](https://www.genderrecognition.com/docs/voice/age-by-voice) | `EstimatedAgeYears`, `Probabilities` | 5 |
| [`DeepfakeVoiceDetectionAsync(file)`](https://www.genderrecognition.com/docs/voice/deep-voice-fake) | `Prediction` (real or fake), `Probabilities` | 5 |
| [`SpeechEmotionAsync(file)`](https://www.genderrecognition.com/docs/voice/speech-emotion-recognition) | `PredictedEmotion`, `Expressions` | 5 |
| [`AudioQualityAsync(file)`](https://www.genderrecognition.com/docs/voice/audio-quality-checker) | `QualityScore`, noise, volume, clipping | 5 |
| [`SpeakerVerificationAsync(reference, candidate)`](https://www.genderrecognition.com/docs/voice/speaker-verification) | `SameSpeaker`, `Similarity` | 5 |
| [`GenderByImageAsync(file)`](https://www.genderrecognition.com/docs/image/gender-by-image) | `Detections` with `Gender`, `Probability` | 5 |
| [`AgeByImageAsync(file)`](https://www.genderrecognition.com/docs/image/age-by-image) | `Detections` with `Age` | 5 |
| [`ValidateCsvAsync(file)`](https://www.genderrecognition.com/docs/name/csv-processing) | row count and headers; throws if the key has too few credits | 0 |
| [`ProcessCsvAsync(file)`](https://www.genderrecognition.com/docs/name/csv-processing) | all four name estimates per row | 1 per row |
| [`ProcessCsvAsTextAsync(file)`](https://www.genderrecognition.com/docs/name/csv-processing) | the same results as CSV text | 1 per row |
| [`AccountAsync()`](https://www.genderrecognition.com/docs/authentication) | `RemainingRequests`, the credits left on the key | 0 |

`AccountAsync()` checks your API key and returns the credits left. Uses no credits.

```csharp
AccountResult account = await client.AccountAsync();
Console.WriteLine($"{account.RemainingRequests} credits left");
```

## Voice and image files

File methods take a `FileInput`:

- a local path: a `string` converts by itself, or use `FileInput.FromPath(path)`. A `file:` URL works too;
- bytes: `FileInput.FromBytes(bytes, "call.wav")`;
- a stream: `FileInput.FromStream(stream, "call.wav")`. The stream is read from its current position to its end and is left open.

Each of these also accepts a content type as its last argument.

The API checks each file's extension and type. The package takes them from the file name. When there is no usable name, it recognises WAV, MP3, M4A, FLAC, OGG, WebM, AAC, AMR, AIFF, WMA, JPEG, PNG, WebP, GIF and BMP from the first bytes and adds the extension. For other formats, pass a file name. Files can be up to 10 MB.

```csharp
VoiceAgeResult age = await client.VoiceAgeAsync("interview.mp3");

byte[] call = await File.ReadAllBytesAsync("call.wav");
GenderByVoiceResult voice = await client.GenderByVoiceAsync(FileInput.FromBytes(call, "call.wav"), VoiceModel.V3); // speaker-aware, 10 credits

DeepfakeVoiceResult fake = await client.DeepfakeVoiceDetectionAsync(FileInput.FromStream(uploadStream, "upload.webm"));
SpeakerVerificationResult same = await client.SpeakerVerificationAsync("enrolled.wav", "caller.wav");
GenderByImageResult faces = await client.GenderByImageAsync("team-photo.jpg");

foreach (ImageGenderDetection face in faces.Detections)
{
    Console.WriteLine($"{face.Category} {face.Gender} {face.Probability}");
}
```

File methods don't download web URLs, so your server never fetches an address a user typed. For audio, `GenderByVoiceUrlAsync(url)` lets the API download the file. For anything else, download the file yourself:

```csharp
byte[] image = await httpClient.GetByteArrayAsync(imageUrl);
AgeByImageResult fromUrl = await client.AgeByImageAsync(FileInput.FromBytes(image));
```

## CSV files of names

The CSV needs `firstName`/`first_name` and `lastName`/`last_name` columns. Validate it first: validation uses no credits, and throws `QuotaExceededException` when the key has fewer credits left than the file has rows.

```csharp
CsvValidationResult check = await client.ValidateCsvAsync("names.csv");
Console.WriteLine($"{check.CsvInfo?.RowCount} rows, {check.UserInfo?.RemainingRequests} credits left");

CsvProcessResult result = await client.ProcessCsvAsync("names.csv"); // 1 credit per row
Console.WriteLine($"{result.Summary?.ProcessedRows} {result.Data[0].Gender}");
```

Each row has `Gender`, `Age`, `Ethnicity` and `Language`, each with a `…Probability`. The row's own columns, under their own names, are in its `AdditionalFields`. Call `ProcessCsvAsTextAsync` to get the same result as CSV text instead.

Rows are processed one after another, so a large file takes a while. Split big lists into smaller files that finish within the timeout. A retry would start the whole file again from the first row, so the two CSV processing methods do not retry unless you set `MaxRetries` in the call's `RequestOptions`.

## Errors

Exceptions from a failed API call extend `GenderRecognitionException`. HTTP errors are `ApiException`s, with `StatusCode`, `Message`, `ResponseBody`, `ResponseJson` and `Headers`, plus `Code`, `DetailedMessage`, `Details` and `SuggestedAction` when the API sends them:

| Class | When |
| --- | --- |
| `AuthenticationException` | No key or an invalid key (401) |
| `QuotaExceededException` | Not enough credits left on the key (402, or 400 `RATE_LIMIT_EXCEEDED`) |
| `BadRequestException` | Other 4xx: a missing name, an unsupported file… |
| `RateLimitException` | 429 |
| `InternalServerException` | 5xx |
| `NotFoundException` | 404, usually a wrong `BaseUrl` |
| `ApiConnectionException` | The API could not be reached |
| `ApiTimeoutException` | No answer within the timeout |

```csharp
try
{
    await client.GenderByNameAsync("Alex", "Morgan");
}
catch (QuotaExceededException error)
{
    Console.WriteLine(error.Message); // upgrade at https://www.genderrecognition.com/pricing
}
```

Wrong arguments, such as a missing first name or an unknown model, throw an `ArgumentException` before any request is sent. A file path that can't be read throws .NET's own exception, such as `FileNotFoundException`. A missing API key throws `GenderRecognitionException` when the client is created.

## Timeouts, retries and cancelling

Set these on the client or on one call:

```csharp
using var client = new GenderRecognitionClient(new GenderRecognitionClientOptions
{
    Timeout = TimeSpan.FromSeconds(60),
    MaxRetries = 3,
});

using var cancel = new CancellationTokenSource(TimeSpan.FromSeconds(200));
await client.VoiceAgeAsync("long-call.wav", new RequestOptions { Timeout = TimeSpan.FromSeconds(120) }, cancel.Token);
```

- **`Timeout`:** the time for each attempt. The default is 5 minutes.
- **`MaxRetries`:** the default is 2, except for CSV processing, which does not retry. Retries happen after a connection error or HTTP 408, 429, 500, 502, 503 or 504, with backoff and `Retry-After`. A timeout is not retried.
- **`CancellationToken`:** cancels the call. The call then throws `OperationCanceledException`.

The API refunds the quota of a request that fails, so a retry normally costs nothing extra. A request is charged twice only when the first attempt finished on the server after the connection dropped. Set `MaxRetries = 0` to turn retries off.

Other client options:
- **`ApiKey`:** the key, when it does not come from the environment variable.
- **`BaseUrl`:** the API address.
- **`Headers`:** extra headers for every request.
- **`HttpClient`:** your own `HttpClient`, for example for a proxy or from `IHttpClientFactory`. The client does not dispose it. Its own `Timeout` (100 seconds unless you change it) also applies, so raise it or set it to `Timeout.InfiniteTimeSpan` for long calls. Its handler should not follow redirects (`AllowAutoRedirect = false`).

## Keep the key on your server

The key gives access to your quota, so call the API from server code. Don't put the key in desktop, browser or mobile app bundles.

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
