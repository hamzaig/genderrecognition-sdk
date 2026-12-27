# GenderRecognition for Swift

The official Swift client for the [GenderRecognition.com API](https://www.genderrecognition.com/docs). It covers all 12 APIs, plus CSV processing for lists of names:

- **Names:** gender, age, ethnicity and language, one at a time or a whole CSV.
- **Voice:** gender, age, emotion, deepfake detection, audio quality and speaker verification.
- **Photos:** gender and age.

The package uses Foundation only and has no dependencies. It needs Swift 5.9 or later, and its minimum platform versions are iOS 15, macOS 12, tvOS 15 and watchOS 8. Its tests also pass on Linux.

> **Do not ship your API key inside an app.** Anyone can read a key out of an app that is installed on their device. Call the API from your own server and let your app talk to that server. See [Keep the key on your server](#keep-the-key-on-your-server).

## Install

Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/hamzaig/genderrecognition-sdk.git", from: "1.1.0"),
],
targets: [
    .target(name: "MyServer", dependencies: [
        .product(name: "GenderRecognition", package: "genderrecognition-sdk"),
    ]),
]
```

In Xcode, choose **File > Add Package Dependencies** and enter `https://github.com/hamzaig/genderrecognition-sdk.git`.

## Quick start

Get a free API key at [genderrecognition.com/key](https://www.genderrecognition.com/key), then set it as `GENDERRECOGNITION_API_KEY`:

```swift
import GenderRecognition

let gvr = try GenderRecognitionClient() // or try GenderRecognitionClient(apiKey: "...")

let result = try await gvr.genderByName(firstName: "Alex", lastName: "Morgan")
print(result.gender ?? "-", result.confidence ?? 0, result.remainingRequests ?? 0) // e.g. Unisex 85.0 2999
```

Every method returns a `Decodable` struct with the fields of the API's JSON response. Property names follow Swift style, so the API's `estimated_age_years` is `estimatedAgeYears`. Every property is optional, because the API leaves a field out when it has no estimate, and fields the SDK does not know are ignored.

## Methods

| Method | What it returns | Credits used |
| --- | --- | --- |
| [`account()`](https://www.genderrecognition.com/docs/authentication) | `success`, `remainingRequests`; checks your API key | 0 |
| [`genderByName(firstName:lastName:)`](https://www.genderrecognition.com/docs/name/gender-by-name) | `gender`, `confidence`; `lastName` is optional | 1 |
| [`ageByName(firstName:lastName:)`](https://www.genderrecognition.com/docs/name/age-by-name) | `age`, `confidence` | 1 |
| [`ethnicityByName(firstName:lastName:)`](https://www.genderrecognition.com/docs/name/ethnicity-by-name) | `ethnicity`, `confidence` | 1 |
| [`languageByName(firstName:lastName:)`](https://www.genderrecognition.com/docs/name/language-by-name) | `language`, `confidence` | 1 |
| [`genderByVoice(_:model:)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender` (female, male or unknown), `confidence` | 5; `model: .v3` uses 10 |
| [`genderByVoiceUrl(_:)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender`, from a public audio URL (no `confidence`) | 5 |
| [`voiceAge(_:)`](https://www.genderrecognition.com/docs/voice/age-by-voice) | `estimatedAgeYears`, `probabilities` | 5 |
| [`deepfakeVoiceDetection(_:)`](https://www.genderrecognition.com/docs/voice/deep-voice-fake) | `prediction` (real or fake), `probabilities` | 5 |
| [`speechEmotion(_:)`](https://www.genderrecognition.com/docs/voice/speech-emotion-recognition) | `predictedEmotion`, `expressions` | 5 |
| [`audioQuality(_:)`](https://www.genderrecognition.com/docs/voice/audio-quality-checker) | `qualityScore`, noise, volume, clipping | 5 |
| [`speakerVerification(reference:candidate:)`](https://www.genderrecognition.com/docs/voice/speaker-verification) | `sameSpeaker`, `similarity` | 5 |
| [`genderByImage(_:)`](https://www.genderrecognition.com/docs/image/gender-by-image) | `detections` with `gender`, `probability` | 5 |
| [`ageByImage(_:)`](https://www.genderrecognition.com/docs/image/age-by-image) | `detections` with `age` | 5 |
| [`validateCsv(_:)`](https://www.genderrecognition.com/docs/name/csv-processing) | row count and headers; throws if the key has too few credits | 0 |
| [`processCsv(_:)`](https://www.genderrecognition.com/docs/name/csv-processing) and `processCsvText(_:)` | all four name estimates per row, as a typed result or CSV text | 1 per row |

All methods are `async throws`. The client is `Sendable`, so one client can be shared between tasks.

## Account

Checks your API key and returns the credits left. Uses no credits.

```swift
let account = try await gvr.account()
print(account.remainingRequests ?? 0, "credits left")
```

## Voice and image files

File methods take a `FileInput`:

- `.file(url)`: a local file `URL`;
- `.data(data, filename: "call.wav")`: the bytes of a file, with its name.

Both accept `filename:` and `contentType:` to replace what the SDK works out.

The API checks each file's extension and type. The SDK takes them from the file name. When there is no usable name, it recognises WAV, MP3, M4A, FLAC, OGG, WebM, AAC, AMR, AIFF, WMA, JPEG, PNG, WebP, GIF and BMP from the first bytes and adds the extension. For other formats, pass `filename`. Files can be up to 10 MB.

```swift
let age = try await gvr.voiceAge(.file(URL(fileURLWithPath: "interview.mp3")))
let voice = try await gvr.genderByVoice(.data(recording, filename: "call.wav"), model: .v3) // speaker-aware, 10 credits
let fake = try await gvr.deepfakeVoiceDetection(.data(upload, filename: "upload.webm"))
let same = try await gvr.speakerVerification(
    reference: .file(URL(fileURLWithPath: "enrolled.wav")),
    candidate: .file(URL(fileURLWithPath: "caller.wav"))
)
let faces = try await gvr.genderByImage(.file(URL(fileURLWithPath: "team-photo.jpg")))

for face in faces.detections ?? [] {
    print(face.category ?? "-", face.gender ?? "-", face.probability ?? 0)
}
```

File methods don't download web URLs, so your server never fetches an address a user typed. For audio, `genderByVoiceUrl(_:)` lets the API download the file. For anything else, download the file yourself and pass its `Data`.

## CSV files of names

The CSV needs `firstName`/`first_name` and `lastName`/`last_name` columns. Validate it first: validation uses no credits, and throws `.quotaExceeded` when the key has fewer credits left than the file has rows.

```swift
let names = FileInput.file(URL(fileURLWithPath: "names.csv"))

let check = try await gvr.validateCsv(names)
print(check.csvInfo?.rowCount ?? 0, "rows,", check.userInfo?.remainingRequests ?? 0, "credits left")

let result = try await gvr.processCsv(names) // 1 credit per row
print(result.summary?.processedRows ?? 0, result.data?.first?.gender ?? "-")
```

Each row keeps its own columns and gains `gender`, `age`, `ethnicity` and `language`, each with a `…Probability`. Read your own columns with `row["team"]` or `row.columns`. Call `processCsvText(_:)` to get the same result as CSV text instead.

Rows are processed one after another, so a large file takes a while. Split big lists into smaller files that finish within `timeout`. A retry would start the whole file again from the first row, so `processCsv` and `processCsvText` do not retry unless you pass `maxRetries`.

## Errors

Every error the SDK throws itself is a `GenderRecognitionError`. The cases that come from an HTTP response carry an `APIErrorResponse` with `status`, `message` and `body`, plus `code`, `detailedMessage`, `details` and `suggestedAction` when the API sends them:

| Case | When |
| --- | --- |
| `.authentication` | No key or an invalid key (401) |
| `.quotaExceeded` | Not enough credits left on the key (402, or 400 `RATE_LIMIT_EXCEEDED`) |
| `.badRequest` | Other 4xx: a missing name, an unsupported file… |
| `.rateLimit` | 429 |
| `.server` | 5xx |
| `.notFound` | 404, usually a wrong `baseURL` |
| `.api` | Any other answer that is not a result: a redirect, or a success response the SDK could not read |
| `.connection` | The API could not be reached |
| `.timeout` | No answer within `timeout` |
| `.missingAPIKey` | No key was given and `GENDERRECOGNITION_API_KEY` is not set |
| `.invalidArgument` | A wrong argument, such as an empty `firstName`; thrown before any request is sent |

```swift
do {
    _ = try await gvr.genderByName(firstName: "Alex", lastName: "Morgan")
} catch GenderRecognitionError.quotaExceeded(let response) {
    print(response.message) // upgrade at https://www.genderrecognition.com/pricing
} catch let error as GenderRecognitionError {
    print(error.status ?? 0, error.message)
}
```

A file that can't be read throws Foundation's own error. A cancelled task throws `CancellationError`.

## Timeouts, retries and cancelling

Set these on the client or on one call:

```swift
let gvr = try GenderRecognitionClient(timeout: 60, maxRetries: 3)
let age = try await gvr.voiceAge(.file(longCall), options: RequestOptions(timeout: 120, maxRetries: 0))
```

- **`timeout`:** seconds for each attempt. The default is 300 (5 minutes).
- **`maxRetries`:** the default is 2, except for `processCsv` and `processCsvText`, which do not retry. Retries happen after a connection error or HTTP 408, 429, 500, 502, 503 or 504, with backoff and `Retry-After`. A timeout is not retried.
- **Cancelling:** cancel the Swift `Task` that makes the call.

The API refunds the quota of a request that fails, so a retry normally costs nothing extra. A request is charged twice only when the first attempt finished on the server after the connection dropped. Set `maxRetries: 0` to turn retries off.

Other client options:
- **`baseURL`:** the API address.
- **`headers`:** extra headers for every request.
- **`configuration`:** the `URLSessionConfiguration` of the client's session, for example for a proxy.

The client does not follow redirects, so the key is never sent to another address.

## Keep the key on your server

The key gives access to your quota, so call the API from server code. Don't put the key in an iOS, macOS, tvOS or watchOS app, in its `Info.plist`, or in a file the app downloads: anyone with the app can extract it and spend your credits.

Use this package in server-side Swift (Vapor, Hummingbird, a command-line tool or a job), where the key comes from the environment. In an app, send the name, recording or photo to your own server, and let the server call the API and return the result.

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
