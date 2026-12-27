# Changelog

## 1.1.0 (2026-12-27)

- `account()` checks the API key and returns the credits left (`remaining_requests`). It uses no credits.
- Errors now carry the code that the API sends next to a text error, for example `INVALID_API_KEY` for a wrong key. It was empty before.

## 1.0.0 (2026-12-25)

First release.

- An async client for all 12 GenderRecognition.com APIs and CSV processing:
  - **Names:** gender, age, ethnicity and language.
  - **Voice:** gender (v1, v2 and v3 models, from a file or a public URL), age, emotion, deepfake detection, audio quality and speaker verification.
  - **Photos:** gender and age.
  - **CSV:** validation, and processing with the result as typed rows or as CSV text.
- File inputs from a path, bytes or a reader. The file name and content type come from the name or the first bytes.
- One `Error` enum with a variant per kind of failure, and accessors for the HTTP status and the API's error code.
- Retries with backoff and `Retry-After` after a connection error or HTTP 408, 429, 500, 502, 503 or 504. A timeout for each attempt.
- Typed results that keep fields this version does not know.
