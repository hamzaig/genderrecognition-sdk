# genderrecognition

The official Python client for the [GenderRecognition.com API](https://www.genderrecognition.com/docs). It covers all 12 APIs, plus CSV processing for lists of names:

- **Names:** gender, age, ethnicity and language, one at a time or a whole CSV.
- **Voice:** gender, age, emotion, deepfake detection, audio quality and speaker verification.
- **Photos:** gender and age.

The package has no dependencies, ships type hints and includes an `asyncio` client. It needs Python 3.9 or later.

```sh
pip install genderrecognition
```

## Quick start

Get a free API key (300 credits) at [genderrecognition.com/key](https://www.genderrecognition.com/key), then set it as `GENDERRECOGNITION_API_KEY`:

```python
from genderrecognition import GenderRecognition

gvr = GenderRecognition()  # or GenderRecognition("your-api-key")

result = gvr.gender_by_name("Alex", "Morgan")
print(result["gender"], result["confidence"], result["remainingRequests"])  # e.g. Unisex 85 299
```

Every method returns the API's JSON response as a `dict`, unchanged, so the response examples in the [API reference](https://www.genderrecognition.com/docs) match what you get. TypedDicts such as `GenderByNameResult` describe the fields for your editor.

## Methods

| Method | What it returns | Credits used |
| --- | --- | --- |
| [`gender_by_name(first_name, last_name=None)`](https://www.genderrecognition.com/docs/name/gender-by-name) | `gender`, `confidence` | 1 |
| [`age_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/age-by-name) | `age`, `confidence` | 1 |
| [`ethnicity_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/ethnicity-by-name) | `ethnicity`, `confidence` | 1 |
| [`language_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/language-by-name) | `language`, `confidence` | 1 |
| [`gender_by_voice(file, model="v1")`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender` (female, male or unknown), `confidence` | 5; `model="v3"` uses 10 |
| [`gender_by_voice_url(url)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender`, from a public audio URL (no `confidence`) | 5 |
| [`voice_age(file)`](https://www.genderrecognition.com/docs/voice/age-by-voice) | `estimated_age_years`, `probabilities` | 5 |
| [`deepfake_voice_detection(file)`](https://www.genderrecognition.com/docs/voice/deep-voice-fake) | `prediction` (real or fake), `probabilities` | 5 |
| [`speech_emotion(file)`](https://www.genderrecognition.com/docs/voice/speech-emotion-recognition) | `predicted_emotion`, `expressions` | 5 |
| [`audio_quality(file)`](https://www.genderrecognition.com/docs/voice/audio-quality-checker) | `quality_score`, noise, volume, clipping | 5 |
| [`speaker_verification(reference, candidate)`](https://www.genderrecognition.com/docs/voice/speaker-verification) | `same_speaker`, `similarity` | 5 |
| [`gender_by_image(file)`](https://www.genderrecognition.com/docs/image/gender-by-image) | `detections` with `gender`, `probability` | 5 |
| [`age_by_image(file)`](https://www.genderrecognition.com/docs/image/age-by-image) | `detections` with `age` | 5 |
| [`validate_csv(file)`](https://www.genderrecognition.com/docs/name/csv-processing) | row count and headers; raises if the key has too few credits | 0 |
| [`process_csv(file, response_format="json")`](https://www.genderrecognition.com/docs/name/csv-processing) | all four name estimates per row, as a dict or CSV text | 1 per row |
| [`account()`](https://www.genderrecognition.com/docs/authentication) | `remainingRequests`, the credits left on the key | 0 |

## Checking your key

`account()` checks your API key and returns the credits left. Uses no credits.

```python
account = gvr.account()
print(account["remainingRequests"], "credits left")
```

## Voice and image files

File methods accept:

- a local path, as a `str` or `pathlib.Path`;
- `bytes`, `bytearray` or `memoryview`;
- an open file, such as `open("call.wav", "rb")` or `io.BytesIO`;
- a tuple `(filename, data)` or `(filename, data, content_type)`.

The API checks each file's extension and type. The package takes them from the file name. When there is no usable name, it recognises WAV, MP3, M4A, FLAC, OGG, WebM, AAC, AMR, AIFF, WMA, JPEG, PNG, WebP, GIF and BMP from the first bytes and adds the extension. For other formats, pass `filename=`. Files can be up to 10 MB.

```python
age = gvr.voice_age("interview.mp3")
voice = gvr.gender_by_voice("call.wav", model="v3")  # speaker-aware, 10 credits
fake = gvr.deepfake_voice_detection(recording_bytes, filename="upload.webm")
same = gvr.speaker_verification("enrolled.wav", "caller.wav")
faces = gvr.gender_by_image("team-photo.jpg")

for face in faces["detections"]:
    print(face["category"], face["gender"], face["probability"])
```

A `str` is always read as a path. Pass file contents as bytes, for example `csv_text.encode()`.

File methods don't download web URLs, so your server never fetches an address a user typed. For audio, `gender_by_voice_url(url)` lets the API download the file. For anything else, download it yourself and pass the bytes.

## CSV files of names

The CSV needs `firstName`/`first_name` and `lastName`/`last_name` columns. Validate it first: validation uses no credits, and raises `QuotaExceededError` when the key has fewer requests left than the file has rows.

```python
check = gvr.validate_csv("names.csv")
print(check["csvInfo"]["rowCount"], "rows,", check["userInfo"]["remainingRequests"], "credits left")

result = gvr.process_csv("names.csv")  # one credit per row
print(result["summary"]["processedRows"], result["data"][0])
```

Each row keeps its own columns and gains `gender`, `age`, `ethnicity` and `language`, each with a `…Probability`. Pass `response_format="csv"` to get the same result as CSV text instead.

Rows are processed one after another, so a large file takes a while. Split big lists into smaller files that finish within `timeout`. A retry would start the whole file again from the first row, so `process_csv` does not retry unless you pass `max_retries`.

## Errors

Errors from a failed API call extend `GenderRecognitionError`. HTTP errors are `APIError`s, with `status`, `message` and `body`, plus `code` and `details` when the API sends them:

| Class | When |
| --- | --- |
| `AuthenticationError` | No key or an invalid key (401) |
| `QuotaExceededError` | Not enough credits left on the key (402, or 400 `RATE_LIMIT_EXCEEDED`) |
| `BadRequestError` | Other 4xx: a missing name, an unsupported file… |
| `RateLimitError` | 429 |
| `InternalServerError` | 5xx |
| `NotFoundError` | 404, usually a wrong `base_url` |
| `APIConnectionError` | The API could not be reached |
| `APITimeoutError` | No answer within `timeout` |

```python
from genderrecognition import QuotaExceededError

try:
    gvr.gender_by_name("Alex", "Morgan")
except QuotaExceededError as error:
    print(error.message)  # upgrade at https://www.genderrecognition.com/pricing
```

Wrong arguments, such as an empty `first_name` or an unknown `model`, raise `ValueError` or `TypeError` before any request is sent. A file path that can't be read raises Python's own `OSError`.

## Timeouts and retries

Set these on the client or on one call:

```python
gvr = GenderRecognition(timeout=60, max_retries=3)
gvr.voice_age("long-call.wav", timeout=300)
```

- **`timeout`:** seconds to wait for the API to answer each attempt. The default is 300.
- **`max_retries`:** the default is 2, except for `process_csv`, which does not retry. Retries happen after a connection error or HTTP 408, 429, 500, 502, 503 or 504, with backoff and `Retry-After`. A timeout is not retried.

The API refunds the quota of a request that fails, so a retry normally costs nothing extra. A request is charged twice only when the first attempt finished on the server after the connection dropped. Set `max_retries=0` to turn retries off.

Other client options:
- **`base_url`:** the API address.
- **`headers`:** extra headers for every request.

Proxies set in `HTTPS_PROXY` are used.

## asyncio

`AsyncGenderRecognition` has the same methods. Each call runs in a worker thread, so calls can run at the same time:

```python
import asyncio
from genderrecognition import AsyncGenderRecognition

people = [("Alex", "Morgan"), ("Mina", "Orlani"), ("Sam", "Rivera")]

async def main():
    gvr = AsyncGenderRecognition()
    results = await asyncio.gather(*(gvr.gender_by_name(first, last) for first, last in people))
    print(results)

asyncio.run(main())
```

Cancelling a task stops the wait, but a request already sent still finishes and uses quota.

## Keep the key on your server

The key gives access to your quota. Keep it out of client apps and public repositories.

## Responsible use

Results are model estimates, not facts about a person. A name, a voice or a photo can't establish anyone's gender identity, legal age or ethnicity. Don't use a result on its own to make decisions about a person.

## Links

- [API reference](https://www.genderrecognition.com/docs)
- [Quotas](https://www.genderrecognition.com/docs/quotas)
- [OpenAPI spec](https://www.genderrecognition.com/openapi.json)
- [MCP server for AI assistants](https://www.genderrecognition.com/docs/mcp)
- [JavaScript package](https://www.npmjs.com/package/genderrecognition)
- [Pricing](https://www.genderrecognition.com/pricing)

MIT licence. © 2026 MoonSys LTD.
