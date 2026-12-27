# genderrecognition

The official Rust client for the [GenderRecognition.com API](https://www.genderrecognition.com/docs). It covers all 12 APIs, plus CSV processing for lists of names:

- **Names:** gender, age, ethnicity and language, one at a time or a whole CSV.
- **Voice:** gender, age, emotion, deepfake detection, audio quality and speaker verification.
- **Photos:** gender and age.

The client is async and runs on [Tokio](https://tokio.rs). It uses `reqwest` (with rustls) for HTTP and `serde` for the typed results. It needs Rust 1.88 or later: the Rust project supports only the current stable release, and 1.88 is the oldest version the dependencies build on.

```sh
cargo add genderrecognition
cargo add tokio --features macros,rt-multi-thread
```

## Quick start

Get a free API key at [genderrecognition.com/key](https://www.genderrecognition.com/key), then set it as `GENDERRECOGNITION_API_KEY`:

```rust
use genderrecognition::Client;

#[tokio::main]
async fn main() -> Result<(), genderrecognition::Error> {
    let gvr = Client::from_env()?; // or Client::new("your_api_key")?

    let result = gvr.gender_by_name("Alex", Some("Morgan")).await?;
    println!("{} {} {:?}", result.gender, result.confidence, result.remaining_requests); // e.g. Unisex 85 Some(2999)
    Ok(())
}
```

Every method returns a struct with the fields of the API's JSON response, so the response examples in the [API reference](https://www.genderrecognition.com/docs) match what you get. A field the API leaves out takes its default value (`false`, `0`, an empty string or `None`). Fields this version does not know are kept in `extra`.

## Methods

| Method | What it returns | Credits used |
| --- | --- | --- |
| [`account()`](https://www.genderrecognition.com/docs/authentication) | `success`, `remaining_requests`; checks your API key | 0 |
| [`gender_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/gender-by-name) | `gender`, `confidence`; `last_name` is optional | 1 |
| [`age_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/age-by-name) | `age`, `confidence` | 1 |
| [`ethnicity_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/ethnicity-by-name) | `ethnicity`, `confidence` | 1 |
| [`language_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/language-by-name) | `language`, `confidence` | 1 |
| [`gender_by_voice(file, model)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender` (female, male or unknown), `confidence` | 5; `VoiceModel::V3` uses 10 |
| [`gender_by_voice_url(url)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender`, from a public audio URL (no `confidence`) | 5 |
| [`voice_age(file)`](https://www.genderrecognition.com/docs/voice/age-by-voice) | `estimated_age_years`, `probabilities` | 5 |
| [`deepfake_voice_detection(file)`](https://www.genderrecognition.com/docs/voice/deep-voice-fake) | `prediction` (real or fake), `probabilities` | 5 |
| [`speech_emotion(file)`](https://www.genderrecognition.com/docs/voice/speech-emotion-recognition) | `predicted_emotion`, `expressions` | 5 |
| [`audio_quality(file)`](https://www.genderrecognition.com/docs/voice/audio-quality-checker) | `quality_score`, noise, volume, clipping | 5 |
| [`speaker_verification(reference, candidate)`](https://www.genderrecognition.com/docs/voice/speaker-verification) | `same_speaker`, `similarity` | 5 |
| [`gender_by_image(file)`](https://www.genderrecognition.com/docs/image/gender-by-image) | `detections` with `gender`, `probability` | 5 |
| [`age_by_image(file)`](https://www.genderrecognition.com/docs/image/age-by-image) | `detections` with `age` | 5 |
| [`validate_csv(file)`](https://www.genderrecognition.com/docs/name/csv-processing) | row count and headers; fails if the key has too few credits | 0 |
| [`process_csv(file)`](https://www.genderrecognition.com/docs/name/csv-processing) | all four name estimates per row | 1 per row |
| [`process_csv_text(file)`](https://www.genderrecognition.com/docs/name/csv-processing) | the same result as CSV text | 1 per row |

## Account

Checks your API key and returns the credits left. Uses no credits.

```rust
let account = gvr.account().await?;
println!("{:?} credits left", account.remaining_requests);
```

## Voice and image files

File methods accept anything that converts into a `FileInput`:

- a local path: a `&str`, `String`, `&Path` or `PathBuf`;
- bytes: a `Vec<u8>` or `&[u8]`;
- `FileInput::path(..)`, `FileInput::bytes(..)` or `FileInput::reader(..)`, with `.file_name(..)` and `.content_type(..)` when you want to set them.

The API checks each file's extension and type. The SDK takes them from the file name. When there is no usable name, it recognises WAV, MP3, M4A, FLAC, OGG, WebM, AAC, AMR, AIFF, WMA, JPEG, PNG, WebP, GIF and BMP from the first bytes and adds the extension. For other formats, set `file_name`. Files can be up to 10 MB.

```rust
use genderrecognition::{FileInput, VoiceModel};

let age = gvr.voice_age("interview.mp3").await?;
let voice = gvr.gender_by_voice(std::fs::read("call.wav")?, VoiceModel::V3).await?; // speaker-aware, 10 credits
let fake = gvr.deepfake_voice_detection(FileInput::bytes(recording).file_name("upload.webm")).await?;
let same = gvr.speaker_verification("enrolled.wav", "caller.wav").await?;
let faces = gvr.gender_by_image("team-photo.jpg").await?;

for face in &faces.detections {
    println!("{} {} {}", face.category, face.gender, face.probability);
}
```

File methods don't download web URLs, so your server never fetches an address a user typed. For audio, `gender_by_voice_url(url)` lets the API download the file. For anything else, download the file yourself and pass its bytes.

## CSV files of names

The CSV needs `firstName`/`first_name` and `lastName`/`last_name` columns. Validate it first: validation uses no credits, and fails with `Error::QuotaExceeded` when the key has fewer credits left than the file has rows.

```rust
let check = gvr.validate_csv("names.csv").await?;
println!("{} rows, {} credits left", check.csv_info.row_count, check.user_info.remaining_requests);

let result = gvr.process_csv("names.csv").await?; // one credit per row
println!("{} {:?}", result.summary.processed_rows, result.data[0].gender);

let text = gvr.process_csv_text("names.csv").await?; // the same result as CSV text
```

Each row keeps its own columns in `columns` and gains `gender`, `age`, `ethnicity` and `language`, each with a probability.

Rows are processed one after another, so a large file takes a while. Split big lists into smaller files that finish within the timeout. A retry would start the whole file again from the first row, so `process_csv` and `process_csv_text` do not retry unless you ask with `with_max_retries`.

## Errors

Every method returns `Result<_, genderrecognition::Error>`. The variants for an HTTP error hold an `ApiError` with `status`, `message`, `body` and `headers`, plus `code`, `detailed_message`, `details` and `suggested_action` when the API sends them. `error.status()`, `error.code()` and `error.api()` read them from any variant.

| Variant | When |
| --- | --- |
| `Error::Authentication` | No key or an invalid key (401) |
| `Error::QuotaExceeded` | Not enough credits left on the key (402, or 400 `RATE_LIMIT_EXCEEDED`) |
| `Error::BadRequest` | Other 4xx: a missing name, an unsupported file |
| `Error::RateLimit` | 429 |
| `Error::Server` | 5xx |
| `Error::NotFound` | 404, usually a wrong base URL |
| `Error::Api` | Another unexpected answer: a redirect, or a success response that is not the expected JSON |
| `Error::Connection` | The API could not be reached |
| `Error::Timeout` | No answer within the timeout |
| `Error::MissingApiKey` | No key was given and `GENDERRECOGNITION_API_KEY` is not set |
| `Error::InvalidArgument` | A wrong argument, such as an empty `first_name`; no request is sent |
| `Error::Io` | A file path that can't be read |

```rust
use genderrecognition::Error;

match gvr.gender_by_name("Alex", Some("Morgan")).await {
    Ok(result) => println!("{}", result.gender),
    Err(Error::QuotaExceeded(details)) => println!("{}", details.message), // upgrade at https://www.genderrecognition.com/pricing
    Err(error) => return Err(error),
}
```

## Timeouts, retries and cancelling

Set these on the client, or on a copy of it for one call:

```rust
use std::time::Duration;

let gvr = Client::builder().timeout(Duration::from_secs(60)).max_retries(3).build()?;
let age = gvr.with_timeout(Duration::from_secs(120)).voice_age("long-call.wav").await?;
```

- **`timeout`:** the time allowed for each attempt. The default is 300 seconds (5 minutes).
- **`max_retries`:** the default is 2, except for CSV processing, which does not retry. Retries happen after a connection error or HTTP 408, 429, 500, 502, 503 or 504, with backoff and `Retry-After`. A timeout is not retried.
- **Cancelling:** drop the future of a call, for example with `tokio::select!`.

The API refunds the credits of a request that fails, so a retry normally costs nothing extra. A request is charged twice only when the first attempt finished on the server after the connection dropped. Use `max_retries(0)` to turn retries off.

Other builder settings:
- **`base_url`:** the API address.
- **`header`:** an extra header for every request.

A `Client` is cheap to clone, and clones share one connection pool.

## Keep the key on your server

The key gives access to your credits, so call the API from server code. Don't put the key in programs you hand out to users.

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
