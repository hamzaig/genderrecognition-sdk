# genderrecognition for Go

The official Go client for the [GenderRecognition.com API](https://www.genderrecognition.com/docs). It covers all 12 APIs, plus CSV processing for lists of names:

- **Names:** gender, age, ethnicity and language, one at a time or a whole CSV.
- **Voice:** gender, age, emotion, deepfake detection, audio quality and speaker verification.
- **Photos:** gender and age.

The module uses the standard library only. It needs Go 1.26 or later.

```sh
go get github.com/hamzaig/genderrecognition-sdk/go
```

## Quick start

Get a free API key at [genderrecognition.com/key](https://www.genderrecognition.com/key), then set it as `GENDERRECOGNITION_API_KEY`:

```go
package main

import (
	"context"
	"fmt"
	"log"

	genderrecognition "github.com/hamzaig/genderrecognition-sdk/go"
)

func main() {
	client, err := genderrecognition.NewClient() // or NewClient(genderrecognition.WithAPIKey("..."))
	if err != nil {
		log.Fatal(err)
	}

	result, err := client.GenderByName(context.Background(), genderrecognition.Name{FirstName: "Alex", LastName: "Morgan"})
	if err != nil {
		log.Fatal(err)
	}
	fmt.Println(result.Gender, result.Confidence) // e.g. Unisex 85
}
```

Every method takes a `context.Context` first and returns a typed result. The fields follow the response examples in the [API reference](https://www.genderrecognition.com/docs). Fields the API adds later do not break parsing, and `result.Raw` holds the response body exactly as the API sent it.

## Methods

| Method | What it returns | Credits used |
| --- | --- | --- |
| [`Account(ctx)`](https://www.genderrecognition.com/docs/authentication) | `RemainingRequests`, the credits left on the key | 0 |
| [`GenderByName(ctx, name)`](https://www.genderrecognition.com/docs/name/gender-by-name) | `Gender`, `Confidence`; `LastName` is optional | 1 |
| [`AgeByName(ctx, name)`](https://www.genderrecognition.com/docs/name/age-by-name) | `Age`, `Confidence` | 1 |
| [`EthnicityByName(ctx, name)`](https://www.genderrecognition.com/docs/name/ethnicity-by-name) | `Ethnicity`, `Confidence` | 1 |
| [`LanguageByName(ctx, name)`](https://www.genderrecognition.com/docs/name/language-by-name) | `Language`, `Confidence` | 1 |
| [`GenderByVoice(ctx, file, WithVoiceModel(...))`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `Gender` (female, male or unknown), `Confidence` | 5; `VoiceModelV3` uses 10 |
| [`GenderByVoiceURL(ctx, url)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `Gender`, from a public audio URL (no `Confidence`) | 5 |
| [`VoiceAge(ctx, file)`](https://www.genderrecognition.com/docs/voice/age-by-voice) | `EstimatedAgeYears`, `Probabilities` | 5 |
| [`DeepfakeVoiceDetection(ctx, file)`](https://www.genderrecognition.com/docs/voice/deep-voice-fake) | `Prediction` (real or fake), `Probabilities` | 5 |
| [`SpeechEmotion(ctx, file)`](https://www.genderrecognition.com/docs/voice/speech-emotion-recognition) | `PredictedEmotion`, `Expressions` | 5 |
| [`AudioQuality(ctx, file)`](https://www.genderrecognition.com/docs/voice/audio-quality-checker) | `QualityScore`, noise, volume, clipping | 5 |
| [`SpeakerVerification(ctx, reference, candidate)`](https://www.genderrecognition.com/docs/voice/speaker-verification) | `SameSpeaker`, `Similarity` | 5 |
| [`GenderByImage(ctx, file)`](https://www.genderrecognition.com/docs/image/gender-by-image) | `Detections` with `Gender`, `Probability` | 5 |
| [`AgeByImage(ctx, file)`](https://www.genderrecognition.com/docs/image/age-by-image) | `Detections` with `Age` | 5 |
| [`ValidateCSV(ctx, file)`](https://www.genderrecognition.com/docs/name/csv-processing) | row count and headers; an error if the key has too few credits | 0 |
| [`ProcessCSV(ctx, file)`](https://www.genderrecognition.com/docs/name/csv-processing) | all four name estimates per row | 1 per row |
| [`ProcessCSVText(ctx, file)`](https://www.genderrecognition.com/docs/name/csv-processing) | the same result as CSV text | 1 per row |

`Account` checks your API key and returns the credits left. Uses no credits.

```go
account, err := client.Account(context.Background())
if err != nil {
	log.Fatal(err)
}
fmt.Println(*account.RemainingRequests) // e.g. 135
```

## Voice and image files

File methods take a `File`, made in one of three ways:

- `FileFromPath("call.wav")`: a local path;
- `FileFromReader(r, "call.wav")`: any `io.Reader`, with the file name to send;
- `FileFromBytes(data, "call.wav")`: bytes in memory, with the file name to send.

The API checks each file's extension and type. The SDK takes them from the file name. When the name is empty (or, for an `*os.File`, taken from the file), it recognises WAV, MP3, M4A, FLAC, OGG, WebM, AAC, AMR, AIFF, WMA, JPEG, PNG, WebP, GIF and BMP from the first bytes and adds the extension. For other formats, pass a file name. `file.WithFilename(name)` and `file.WithContentType(type)` replace what the SDK worked out. Files can be up to 10 MB.

```go
ctx := context.Background()

age, err := client.VoiceAge(ctx, genderrecognition.FileFromPath("interview.mp3"))

// Speaker-aware model, 10 credits.
voice, err := client.GenderByVoice(ctx, genderrecognition.FileFromBytes(recording, ""),
	genderrecognition.WithVoiceModel(genderrecognition.VoiceModelV3))

fake, err := client.DeepfakeVoiceDetection(ctx, genderrecognition.FileFromReader(request.Body, "upload.webm"))

same, err := client.SpeakerVerification(ctx,
	genderrecognition.FileFromPath("enrolled.wav"), genderrecognition.FileFromPath("caller.wav"))

faces, err := client.GenderByImage(ctx, genderrecognition.FileFromPath("team-photo.jpg"))
for _, face := range faces.Detections {
	fmt.Println(face.Category, face.Gender, face.Probability)
}
```

File methods don't download web URLs, so your server never fetches an address a user typed. For audio, `GenderByVoiceURL(ctx, url)` lets the API download the file. For anything else, download the file yourself and pass it with `FileFromReader` or `FileFromBytes`.

## CSV files of names

The CSV needs `firstName`/`first_name` and `lastName`/`last_name` columns. Validate it first: validation uses no credits, and returns a `*QuotaExceededError` when the key has fewer credits left than the file has rows.

```go
names := genderrecognition.FileFromPath("names.csv")

check, err := client.ValidateCSV(ctx, names)
fmt.Println(check.CSVInfo.RowCount, "rows,", check.UserInfo.RemainingRequests, "left on the key")

result, err := client.ProcessCSV(ctx, names) // 1 credit per row
fmt.Println(result.Summary.ProcessedRows, result.Data[0]["gender"])

text, err := client.ProcessCSVText(ctx, names) // the same result as CSV text
```

Each row is a `map[string]any` that keeps its own columns and gains `gender`, `age`, `ethnicity` and `language`, each with a `…Probability`.

Rows are processed one after another, so a large file takes a while. Split big lists into smaller files that finish within the timeout. A retry would start the whole file again from the first row, so `ProcessCSV` and `ProcessCSVText` do not retry unless you pass `WithRequestMaxRetries`.

## Errors

HTTP errors are typed, and each one unwraps to an `*APIError` with `StatusCode`, `Message`, `Body` and `Header`, plus `Code`, `DetailedMessage`, `Details` and `SuggestedAction` when the API sends them. Match them with `errors.As`:

| Type | When |
| --- | --- |
| `*AuthenticationError` | No key or an invalid key (401) |
| `*QuotaExceededError` | Not enough left on the key (402, or 400 `RATE_LIMIT_EXCEEDED`) |
| `*BadRequestError` | Other 4xx: a missing name, an unsupported file… |
| `*RateLimitError` | 429 |
| `*InternalServerError` | 5xx |
| `*NotFoundError` | 404, usually a wrong base URL |
| `*ConnectionError` | The API could not be reached |
| `*TimeoutError` | No answer within the timeout; it unwraps to a `*ConnectionError` |

```go
result, err := client.GenderByName(ctx, genderrecognition.Name{FirstName: "Alex", LastName: "Morgan"})

var quota *genderrecognition.QuotaExceededError
var apiError *genderrecognition.APIError
switch {
case errors.As(err, &quota):
	fmt.Println(quota.Message) // upgrade at https://www.genderrecognition.com/pricing
case errors.As(err, &apiError):
	fmt.Println(apiError.StatusCode, apiError.Message)
case err != nil:
	return err
}
```

Two more errors match with `errors.Is`:

- `ErrMissingAPIKey`: `NewClient` found no key.
- `ErrInvalidArgument`: a wrong argument, such as a missing `FirstName` or an unknown model. It is returned before any request is sent.

A file path that can't be read returns the `os` package's own error. A cancelled or expired context returns the context's error.

## Timeouts, retries and cancelling

Set these on the client or on one call:

```go
client, err := genderrecognition.NewClient(
	genderrecognition.WithTimeout(time.Minute),
	genderrecognition.WithMaxRetries(3),
)

ctx, cancel := context.WithTimeout(context.Background(), 200*time.Second)
defer cancel()
age, err := client.VoiceAge(ctx, genderrecognition.FileFromPath("long-call.wav"),
	genderrecognition.WithRequestTimeout(2*time.Minute))
```

- **`WithTimeout`, `WithRequestTimeout`:** the time for each attempt. The default is 5 minutes.
- **`WithMaxRetries`, `WithRequestMaxRetries`:** the default is 2, except for `ProcessCSV` and `ProcessCSVText`, which do not retry. Retries happen after a connection error or HTTP 408, 429, 500, 502, 503 or 504, with backoff and `Retry-After`. A timeout is not retried.
- **The context:** cancels the call, including the wait between retries. Its deadline covers the call as a whole.

The API refunds the quota of a request that fails, so a retry normally costs nothing extra. A request is charged twice only when the first attempt finished on the server after the connection dropped. Pass `WithMaxRetries(0)` to turn retries off.

Other client options:

- **`WithBaseURL`:** the API address.
- **`WithHeader`:** an extra header for every request.
- **`WithHTTPClient`:** your own `*http.Client`, for example for a proxy. Redirects are not followed.

A `Client` is safe for use by several goroutines at once.

## Keep the key on your server

The key gives access to your quota, so call the API from server code. Don't put the key in a program you hand out to users.

## Responsible use

Results are model estimates, not facts about a person. A name, a voice or a photo can't establish anyone's gender identity, legal age or ethnicity. Don't use a result on its own to make decisions about a person.

## Links

- [API reference](https://www.genderrecognition.com/docs)
- [Quotas](https://www.genderrecognition.com/docs/quotas)
- [OpenAPI spec](https://www.genderrecognition.com/openapi.json)
- [MCP server for AI assistants](https://www.genderrecognition.com/docs/mcp)
- [Source code](https://github.com/hamzaig/genderrecognition-sdk)
- [Pricing](https://www.genderrecognition.com/pricing)

MIT licence. © 2026 MoonSys LTD.
