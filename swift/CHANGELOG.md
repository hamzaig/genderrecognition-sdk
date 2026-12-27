# Changelog

## 1.1.0 (2026-12-27)

- `account()` checks the API key and returns the credits left (`remainingRequests`). It uses no credits.
- Errors now carry the code that the API sends next to a text error, for example `INVALID_API_KEY` for a wrong key. It was empty before.

## 1.0.0 (2026-12-25)

First release.

- A client for all 12 GenderRecognition.com APIs and CSV processing:
  - **Names:** gender, age, ethnicity and language.
  - **Voice:** gender (v1, v2 and v3 models, file or URL), age, emotion, deepfake detection, audio quality and speaker verification.
  - **Photos:** gender and age.
  - **CSV:** validation and processing, as a typed result or CSV text.
- `async`/`await` with `URLSession`. Foundation only, no dependencies.
- File inputs: a file `URL`, or `Data` with a file name. The type is recognised from the first bytes when it is not given.
- `Decodable` results that ignore fields they don't know.
- One `GenderRecognitionError` enum: `.authentication`, `.quotaExceeded`, `.badRequest`, `.rateLimit`, `.server`, `.notFound`, `.connection` and `.timeout`.
- Timeouts, retries with backoff and `Retry-After`, and task cancellation.
