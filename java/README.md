# genderrecognition for Java

The official Java client for the [GenderRecognition.com API](https://www.genderrecognition.com/docs). It also works from Kotlin and other JVM languages. It covers all 12 APIs, plus CSV processing for lists of names:

- **Names:** gender, age, ethnicity and language, one at a time or a whole CSV.
- **Voice:** gender, age, emotion, deepfake detection, audio quality and speaker verification.
- **Photos:** gender and age.

It needs Java 11 or later: it uses the JDK's own `java.net.http.HttpClient`, which arrived in Java 11. It has one dependency, `jackson-databind`, for JSON.

Maven:

```xml
<dependency>
  <groupId>com.genderrecognition</groupId>
  <artifactId>genderrecognition</artifactId>
  <version>1.1.0</version>
</dependency>
```

Gradle:

```kotlin
implementation("com.genderrecognition:genderrecognition:1.1.0")
```

## Quick start

Get a free API key at [genderrecognition.com/key](https://www.genderrecognition.com/key), then set it as `GENDERRECOGNITION_API_KEY`:

```java
import com.genderrecognition.GenderByNameResult;
import com.genderrecognition.GenderRecognition;

GenderRecognition gvr = GenderRecognition.builder().build(); // or .apiKey("...") before build()

GenderByNameResult result = gvr.genderByName("Alex", "Morgan");
System.out.println(result.getGender() + " " + result.getConfidence() + " " + result.getRemainingRequests()); // e.g. Unisex 85.0 2999
```

In Kotlin:

```kotlin
val gvr = GenderRecognition.builder().build()
val result = gvr.genderByName("Alex", "Morgan")
println("${result.gender} ${result.confidence}")
```

A client is immutable and safe to share between threads: build one and reuse it. Calls block until the API answers.

Every method returns an immutable result object with a getter per field of the API's JSON response: `estimated_age_years` is `getEstimatedAgeYears()`, `same_speaker` is `isSameSpeaker()`. A getter returns `null` where the API sends `null` or leaves the field out. The API may add fields over time. They do not break parsing, and every field, known or not, is available by its JSON name from `result.get("field")` and `result.toMap()`, so the response examples in the [API reference](https://www.genderrecognition.com/docs) match what you get.

## Methods

| Method | What it returns | Credits used |
| --- | --- | --- |
| [`genderByName(firstName, lastName)`](https://www.genderrecognition.com/docs/name/gender-by-name) (`lastName` is optional) | `gender`, `confidence` | 1 |
| [`ageByName(firstName, lastName)`](https://www.genderrecognition.com/docs/name/age-by-name) | `age`, `confidence` | 1 |
| [`ethnicityByName(firstName, lastName)`](https://www.genderrecognition.com/docs/name/ethnicity-by-name) | `ethnicity`, `confidence` | 1 |
| [`languageByName(firstName, lastName)`](https://www.genderrecognition.com/docs/name/language-by-name) | `language`, `confidence` | 1 |
| [`genderByVoice(file, model)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender` (female, male or unknown), `confidence` | 5; `VoiceModel.V3` uses 10 |
| [`genderByVoiceUrl(url)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender`, from a public audio URL (no `confidence`) | 5 |
| [`voiceAge(file)`](https://www.genderrecognition.com/docs/voice/age-by-voice) | `estimated_age_years`, `probabilities` | 5 |
| [`deepfakeVoiceDetection(file)`](https://www.genderrecognition.com/docs/voice/deep-voice-fake) | `prediction` (real or fake), `probabilities` | 5 |
| [`speechEmotion(file)`](https://www.genderrecognition.com/docs/voice/speech-emotion-recognition) | `predicted_emotion`, `expressions` | 5 |
| [`audioQuality(file)`](https://www.genderrecognition.com/docs/voice/audio-quality-checker) | `quality_score`, noise, volume, clipping | 5 |
| [`speakerVerification(reference, candidate)`](https://www.genderrecognition.com/docs/voice/speaker-verification) | `same_speaker`, `similarity` | 5 |
| [`genderByImage(file)`](https://www.genderrecognition.com/docs/image/gender-by-image) | `detections` with `gender`, `probability` | 5 |
| [`ageByImage(file)`](https://www.genderrecognition.com/docs/image/age-by-image) | `detections` with `age` | 5 |
| [`validateCsv(file)`](https://www.genderrecognition.com/docs/name/csv-processing) | row count and headers; throws if the key has too few credits | 0 |
| [`processCsv(file)`](https://www.genderrecognition.com/docs/name/csv-processing), `processCsvAsText(file)` | all four name estimates per row, as a result object or as CSV text | 1 per row |
| [`account()`](https://www.genderrecognition.com/docs/authentication) | `remainingRequests`, the credits left on the key | 0 |

`account()` checks your API key and returns the credits left. Uses no credits.

```java
AccountResult account = gvr.account();
System.out.println(account.getRemainingRequests() + " credits left");
```

## Voice and image files

File methods accept:

- a `java.nio.file.Path`, such as `Path.of("call.wav")`;
- a `byte[]` with a file name;
- an `InputStream` with a file name (read to the end, not closed);
- a `FileInput`, which wraps any of the three and can also set the content type: `FileInput.of(bytes, "call.wav").withContentType("audio/wav")`.

The API checks each file's extension and type. The library takes them from the file name. When the name is `null` or has no usable extension, it recognises WAV, MP3, M4A, FLAC, OGG, WebM, AAC, AMR, AIFF, WMA, JPEG, PNG, WebP, GIF and BMP from the first bytes and adds the extension. For other formats, pass a file name with its extension. Files can be up to 10 MB.

```java
import com.genderrecognition.*;
import java.nio.file.Files;
import java.nio.file.Path;

VoiceAgeResult age = gvr.voiceAge(Path.of("interview.mp3"));
GenderByVoiceResult voice = gvr.genderByVoice(Files.readAllBytes(Path.of("call.wav")), "call.wav", VoiceModel.V3); // speaker-aware, 10 credits
DeepfakeVoiceResult fake = gvr.deepfakeVoiceDetection(uploadStream, "upload.webm");
SpeakerVerificationResult same = gvr.speakerVerification(Path.of("enrolled.wav"), Path.of("caller.wav"));
GenderByImageResult faces = gvr.genderByImage(Path.of("team-photo.jpg"));

for (GenderByImageResult.Detection face : faces.getDetections()) {
    System.out.println(face.getCategory() + " " + face.getGender() + " " + face.getProbability());
}
```

File methods don't download web URLs, so your server never fetches an address a user typed. For audio, `genderByVoiceUrl(url)` lets the API download the file. For anything else, download the file yourself and pass its bytes.

## CSV files of names

The CSV needs `firstName`/`first_name` and `lastName`/`last_name` columns. Validate it first: validation uses no credits, and throws `QuotaExceededException` when the key has fewer credits left than the file has rows.

```java
CsvValidationResult check = gvr.validateCsv(Path.of("names.csv"));
System.out.println(check.getCsvInfo().getRowCount() + " rows, " + check.getUserInfo().getRemainingRequests() + " credits left");

CsvProcessResult result = gvr.processCsv(Path.of("names.csv")); // one credit per row
System.out.println(result.getSummary().getProcessedRows() + " " + result.getData().get(0).getGender());

String csv = gvr.processCsvAsText(Path.of("names.csv")); // the same result as CSV text
```

Each row keeps its own columns (`row.get("column")`) and gains `gender`, `age`, `ethnicity` and `language`, each with a `…Probability`.

Rows are processed one after another, so a large file takes a while. Split big lists into smaller files that finish within the timeout. A retry would start the whole file again from the first row, so `processCsv` and `processCsvAsText` do not retry unless you pass `maxRetries` for the call.

## Errors

All exceptions are unchecked. Those from a failed API call extend `GenderRecognitionException`. HTTP errors are `ApiException`s, with `getStatus()`, `getMessage()`, `getBody()` and `getHeaders()`, plus `getCode()`, `getDetailedMessage()`, `getDetails()` and `getSuggestedAction()` when the API sends them:

| Class | When |
| --- | --- |
| `AuthenticationException` | No key or an invalid key (401) |
| `QuotaExceededException` | Not enough credits left on the key (402, or 400 `RATE_LIMIT_EXCEEDED`) |
| `BadRequestException` | Other 4xx: a missing name, an unsupported file… |
| `RateLimitException` | 429 |
| `InternalServerException` | 5xx |
| `NotFoundException` | 404, usually a wrong `baseUrl` |
| `ApiConnectionException` | The API could not be reached |
| `ApiTimeoutException` | No answer within the timeout (extends `ApiConnectionException`) |

```java
try {
    gvr.genderByName("Alex", "Morgan");
} catch (QuotaExceededException error) {
    System.out.println(error.getMessage()); // upgrade at https://www.genderrecognition.com/pricing
}
```

Building a client with no API key throws a `GenderRecognitionException`. Wrong arguments, such as a missing `firstName` or a URL that is not http(s), throw an `IllegalArgumentException` before any request is sent. A file that can't be read throws an `UncheckedIOException`.

## Timeouts, retries and cancelling

Set these on the client or on one call:

```java
GenderRecognition gvr = GenderRecognition.builder().timeout(Duration.ofSeconds(60)).maxRetries(3).build();

RequestOptions options = RequestOptions.builder().timeout(Duration.ofMinutes(2)).maxRetries(0).build();
gvr.voiceAge(FileInput.of(Path.of("long-call.wav")), options);
```

- **`timeout`:** how long to wait for each attempt, the response body included. The default is 5 minutes.
- **`maxRetries`:** the default is 2, except for `processCsv` and `processCsvAsText`, which do not retry. Retries happen after a connection error or HTTP 408, 429, 500, 502, 503 or 504, with backoff and `Retry-After`. A timeout is not retried.
- **Cancelling:** interrupt the calling thread. The call throws a `GenderRecognitionException` and leaves the thread's interrupt flag set.

The API refunds the credits of a request that fails, so a retry normally costs nothing extra. A request is charged twice only when the first attempt finished on the server after the connection dropped. Set `maxRetries(0)` to turn retries off.

Other builder options:

- **`baseUrl`:** the API address.
- **`header` / `headers`:** extra headers for every request.
- **`httpClient`:** your own `java.net.http.HttpClient`, for example for a proxy. The library's own client does not follow redirects; keep that setting on yours.

## Keep the key on your server

The key gives access to your credits, so call the API from server code. Don't put the key in an Android app or any other program you hand to users.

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
