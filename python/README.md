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

Get a free API key (300 requests) at [genderrecognition.com/key](https://www.genderrecognition.com/key), then set it as `GENDERRECOGNITION_API_KEY`:

```python
from genderrecognition import GenderRecognition

gvr = GenderRecognition()  # or GenderRecognition("your-api-key")

result = gvr.gender_by_name("Alex", "Morgan")
print(result["gender"], result["confidence"], result["remainingRequests"])  # e.g. Unisex 85 2999
```

Every method returns the API's JSON response as a `dict`, unchanged, so the response examples in the [API reference](https://www.genderrecognition.com/docs) match what you get. TypedDicts such as `GenderByNameResult` describe the fields for your editor.

## Methods

| Method | What it returns | Requests used |
| --- | --- | --- |
| [`gender_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/gender-by-name) | `gender`, `confidence` | 1 |
| [`age_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/age-by-name) | `age`, `confidence` | 1 |
| [`ethnicity_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/ethnicity-by-name) | `ethnicity`, `confidence` | 1 |
| [`language_by_name(first_name, last_name)`](https://www.genderrecognition.com/docs/name/language-by-name) | `language`, `confidence` | 1 |
| [`gender_by_voice(file, model="v1")`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender` (female, male, child or unknown), `confidence` | 1; `model="v3"` uses 2 |
| [`gender_by_voice_url(url)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | the same, from a public audio URL | 1 |
| [`voice_age(file)`](https://www.genderrecognition.com/docs/voice/age-by-voice) | `estimated_age_years`, `probabilities` | 1 |
| [`deepfake_voice_detection(file)`](https://www.genderrecognition.com/docs/voice/deep-voice-fake) | `prediction` (real or fake), `probabilities` | 1 |
| [`speech_emotion(file)`](https://www.genderrecognition.com/docs/voice/speech-emotion-recognition) | `predicted_emotion`, `expressions` | 1 |
| [`audio_quality(file)`](https://www.genderrecognition.com/docs/voice/audio-quality-checker) | `quality_score`, noise, volume, clipping | 1 |
| [`speaker_verification(reference, candidate)`](https://www.genderrecognition.com/docs/voice/speaker-verification) | `same_speaker`, `similarity` | 1 |
| [`gender_by_image(file)`](https://www.genderrecognition.com/docs/image/gender-by-image) | `detections` with `gender`, `probability` | 1 |
| [`age_by_image(file)`](https://www.genderrecognition.com/docs/image/age-by-image) | `detections` with `age` | 1 |
| [`validate_csv(file)`](https://www.genderrecognition.com/docs/name/csv-processing) | row count, headers, whether the key has enough requests | 0 |
| [`process_csv(file, response_format="json")`](https://www.genderrecognition.com/docs/name/csv-processing) | all four name estimates per row, as a dict or CSV text | 1 per row |

## Voice and image files

File methods accept:

- a local path, as a `str` or `pathlib.Path`;
- `bytes`, `bytearray` or `memoryview`;
- an open file, such as `open("call.wav", "rb")` or `io.BytesIO`;
- a tuple `(filename, data)` or `(filename, data, content_type)`.

The API accepts a file when its type or extension is supported. When the input has neither, the package recognises WAV, MP3, M4A, FLAC, OGG, WebM, AAC, AMR, AIFF, WMA, JPEG, PNG, WebP, GIF and BMP from the first bytes. You can also pass `filename=`. Files can be up to 10 MB.

```python
age = gvr.voice_age("interview.mp3")
voice = gvr.gender_by_voice("call.wav", model="v3")  # speaker-aware, 2 requests
fake = gvr.deepfake_voice_detection(recording_bytes, filename="upload.webm")
same = gvr.speaker_verification("enrolled.wav", "caller.wav")
faces = gvr.gender_by_image("team-photo.jpg")

for face in faces["detections"]:
    print(face["category"], face["gender"], face["probability"])
```

A `str` is always read as a path. Pass file contents as bytes, for example `csv_text.encode()`.

File methods don't download web URLs, so your server never fetches an address a user typed. For audio, `gender_by_voice_url(url)` lets the API download the file. For anything else, download it yourself and pass the bytes.

## CSV files of names

The CSV needs `firstName`/`first_name` and `lastName`/`last_name` columns. Validate it first: validation uses no requests and tells you whether the key has enough requests left.

```python
check = gvr.validate_csv("names.csv")
if check["userInfo"]["canProcess"]:
    result = gvr.process_csv("names.csv")
    print(result["summary"]["processedRows"], result["data"][0])

    csv_text = gvr.process_csv("names.csv", response_format="csv")  # str
```

## Errors

Every error extends `GenderRecognitionError`. HTTP errors are `APIError`s, with `status`, `message`, `code`, `details` and `body`:

| Class | When |
| --- | --- |
| `AuthenticationError` | No key (401) or an invalid key (404 "Invalid API key") |
| `QuotaExceededError` | Not enough requests left on the key (402, or 400 `RATE_LIMIT_EXCEEDED`) |
| `BadRequestError` | Other 4xx: a missing name, an unsupported file… |
| `RateLimitError` | 429 |
| `InternalServerError` | 5xx |
| `NotFoundError` | 404 for anything but the key, usually a wrong `base_url` |
| `APIConnectionError` | The API could not be reached |
| `APITimeoutError` | No answer within `timeout` |

```python
from genderrecognition import QuotaExceededError

try:
    gvr.gender_by_name("Alex", "Morgan")
except QuotaExceededError as error:
    print(error.message, (error.details or {}).get("reset_date"))  # upgrade at https://www.genderrecognition.com/pricing
```

Wrong arguments, such as an empty `last_name` or an unknown `model`, raise `ValueError` or `TypeError` before any request is sent.

## Timeouts and retries

Set these on the client or on one call:

```python
gvr = GenderRecognition(timeout=60, max_retries=3)
gvr.voice_age("long-call.wav", timeout=300)
```

- **`timeout`:** seconds to wait for the API to answer each attempt. The default is 300.
- **`max_retries`:** the default is 2. Retries happen after a connection error or HTTP 408, 429, 500, 502, 503 or 504, with backoff and `Retry-After`. A timeout is not retried.

The API tries to refund the quota of a request that fails, so a retry normally costs nothing extra. It can be charged twice only when the first attempt finished after the connection dropped. Set `max_retries=0` to turn retries off.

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
