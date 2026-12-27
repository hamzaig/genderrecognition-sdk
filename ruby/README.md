# genderrecognition

The official Ruby client for the [GenderRecognition.com API](https://www.genderrecognition.com/docs). It covers all 12 APIs, plus CSV processing for lists of names:

- **Names:** gender, age, ethnicity and language, one at a time or a whole CSV.
- **Voice:** gender, age, emotion, deepfake detection, audio quality and speaker verification.
- **Photos:** gender and age.

The gem has no dependencies: it uses only Ruby's standard library. It needs Ruby 3.3 or later.

```sh
gem install genderrecognition
```

Or in a `Gemfile`:

```ruby
gem "genderrecognition"
```

## Quick start

Get a free API key at [genderrecognition.com/key](https://www.genderrecognition.com/key), then set it as `GENDERRECOGNITION_API_KEY`:

```ruby
require "genderrecognition"

gvr = GenderRecognition::Client.new # or GenderRecognition::Client.new(api_key: "...")

result = gvr.gender_by_name("Alex", "Morgan")
puts result.gender, result.confidence, result.remaining_requests # e.g. Unisex 85 2999
```

Every method returns a frozen result object, such as `GenderRecognition::GenderByNameResult`. Known fields have reader methods. The API's JSON is kept unchanged, so the response examples in the [API reference](https://www.genderrecognition.com/docs) match what you get:

```ruby
result.to_h                  # the whole response as a Hash with String keys
result["remainingRequests"]  # any field by its name in the API, including fields added later
result.success?              # true when the API answered with "success": true
```

`remaining_requests` is the number of credits left on the key.

## Methods

| Method | What it returns | Credits used |
| --- | --- | --- |
| [`account`](https://www.genderrecognition.com/docs/authentication) | `remaining_requests`, the credits left on the key | 0 |
| [`gender_by_name(first_name, last_name = nil)`](https://www.genderrecognition.com/docs/name/gender-by-name) | `gender`, `confidence` | 1 |
| [`age_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/age-by-name) | `age`, `confidence` | 1 |
| [`ethnicity_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/ethnicity-by-name) | `ethnicity`, `confidence` | 1 |
| [`language_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/language-by-name) | `language`, `confidence` | 1 |
| [`gender_by_voice(file, model: "v1")`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender` (female, male or unknown), `confidence` | 5; `model: "v3"` uses 10 |
| [`gender_by_voice_url(url)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender`, from a public audio URL (no `confidence`) | 5 |
| [`voice_age(file)`](https://www.genderrecognition.com/docs/voice/age-by-voice) | `estimated_age_years`, `probabilities` | 5 |
| [`deepfake_voice_detection(file)`](https://www.genderrecognition.com/docs/voice/deep-voice-fake) | `prediction` (real or fake), `probabilities` | 5 |
| [`speech_emotion(file)`](https://www.genderrecognition.com/docs/voice/speech-emotion-recognition) | `predicted_emotion`, `expressions` | 5 |
| [`audio_quality(file)`](https://www.genderrecognition.com/docs/voice/audio-quality-checker) | `quality_score`, `noise`, `volume`, `clipping` | 5 |
| [`speaker_verification(reference, candidate)`](https://www.genderrecognition.com/docs/voice/speaker-verification) | `same_speaker`, `similarity` | 5 |
| [`gender_by_image(file)`](https://www.genderrecognition.com/docs/image/gender-by-image) | `detections` with `gender`, `probability` | 5 |
| [`age_by_image(file)`](https://www.genderrecognition.com/docs/image/age-by-image) | `detections` with `age` | 5 |
| [`validate_csv(file)`](https://www.genderrecognition.com/docs/name/csv-processing) | row count and headers; raises if the key has too few credits | 0 |
| [`process_csv(file, response_format: "json")`](https://www.genderrecognition.com/docs/name/csv-processing) | all four name estimates per row, as a result object or CSV text | 1 per row |

`account` checks your API key and returns the credits left. Uses no credits.

```ruby
puts gvr.account.remaining_requests # e.g. 135
```

## Voice and image files

File methods accept:

- a local path, as a `String` or a `Pathname`, such as `"call.wav"`;
- an IO: an open `File`, a `Tempfile`, a `StringIO`, or any object with `read`;
- bytes with a file name: `GenderRecognition::Upload.new(bytes, filename: "call.wav")`.

A plain `String` is always read as a path, so wrap file contents in an `Upload`. An `Upload` can also hold an IO or a `Pathname`, and takes `content_type:` when you want to set it yourself.

The API checks each file's extension and type. The SDK takes them from the file name. When there is no usable name, it recognises WAV, MP3, M4A, FLAC, OGG, WebM, AAC, AMR, AIFF, WMA, JPEG, PNG, WebP, GIF and BMP from the first bytes and adds the extension. For other formats, pass `filename:`. Files can be up to 10 MB.

```ruby
age = gvr.voice_age("interview.mp3")
voice = gvr.gender_by_voice(File.open("call.wav", "rb"), model: "v3") # speaker-aware, 10 credits
fake = gvr.deepfake_voice_detection(GenderRecognition::Upload.new(recording_bytes, filename: "upload.webm"))
same = gvr.speaker_verification("enrolled.wav", "caller.wav")
faces = gvr.gender_by_image(Pathname.new("team-photo.jpg"))

faces.detections.each { |face| puts face.category, face.gender, face.probability }
```

File methods don't download web URLs, so your server never fetches an address a user typed. For audio, `gender_by_voice_url(url)` lets the API download the file. For anything else, download the file yourself and pass the bytes in an `Upload`.

## CSV files of names

The CSV needs `firstName`/`first_name` and `lastName`/`last_name` columns. Validate it first: validation uses no credits, and raises `QuotaExceededError` when the key has fewer credits left than the file has rows.

```ruby
check = gvr.validate_csv("names.csv")
puts "#{check.csv_info.row_count} rows, #{check.user_info.remaining_requests} credits left"

result = gvr.process_csv("names.csv") # one credit per row
puts result.summary.processed_rows
row = result.data.first
puts row.first_name, row.gender, row.gender_probability, row["any_other_column"]
```

Each row keeps its own columns and gains `gender`, `age`, `ethnicity` and `language`, each with a `...Probability`. Pass `response_format: "csv"` to get the same result as CSV text (a `String`) instead.

Rows are processed one after another, so a large file takes a while. Split big lists into smaller files that finish within `timeout`. A retry would start the whole file again from the first row, so `process_csv` does not retry unless you pass `max_retries:`.

## Errors

Errors from a failed API call inherit from `GenderRecognition::Error`. HTTP errors are `GenderRecognition::APIError`s, with `status`, `message`, `body` and `headers`, plus `code`, `detailed_message`, `details` and `suggested_action` when the API sends them:

| Class | When |
| --- | --- |
| `AuthenticationError` | No key or an invalid key (401) |
| `QuotaExceededError` | Not enough credits left on the key (402, or 400 `RATE_LIMIT_EXCEEDED`) |
| `BadRequestError` | Other 4xx: a missing name, an unsupported file... |
| `RateLimitError` | 429 |
| `InternalServerError` | 5xx |
| `NotFoundError` | 404, usually a wrong `base_url` |
| `APIConnectionError` | The API could not be reached |
| `APITimeoutError` | No answer within `timeout` (a kind of `APIConnectionError`) |

```ruby
begin
  gvr.gender_by_name("Alex", "Morgan")
rescue GenderRecognition::QuotaExceededError => error
  puts error.message # upgrade at https://www.genderrecognition.com/pricing
rescue GenderRecognition::APIError => error
  puts error.status, error.code, error.message
end
```

Wrong arguments, such as an empty `first_name` or an unknown `model`, raise an `ArgumentError` before any request is sent. A missing API key raises `GenderRecognition::Error` when the client is created. A file path that can't be read raises Ruby's own error, such as `Errno::ENOENT`.

## Timeouts and retries

Set these on the client or on one call:

```ruby
gvr = GenderRecognition::Client.new(timeout: 60, max_retries: 3)
gvr.voice_age("long-call.wav", timeout: 120, max_retries: 0)
```

- **`timeout`:** seconds for each attempt. The default is 300 (5 minutes). It limits connecting, sending the request and each wait for data from the API.
- **`max_retries`:** the default is 2, except for `process_csv`, which does not retry. Retries happen after a connection error or HTTP 408, 429, 500, 502, 503 or 504. The wait before a retry follows the `Retry-After` header (up to 60 seconds) when the API sends one; otherwise it starts near half a second and doubles, up to about 8 seconds. A timeout is not retried.

The API refunds the quota of a request that fails, so a retry normally costs nothing extra. A request is charged twice only when the first attempt finished on the server after the connection dropped. Set `max_retries: 0` to turn retries off.

Other client options:

- **`base_url`:** the API address. The default is `https://api.genderrecognition.com`.
- **`headers`:** a Hash of extra headers for every request.

Redirects are not followed. A client can be shared between threads: it keeps no state between calls and opens a new connection for each request.

## Keep the key on your server

The key gives access to your quota, so call the API from server code. Don't put the key in browser or mobile app bundles, and don't commit it to a repository.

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
