# Changelog

## 1.0.0 (2026-12-23)

First release.

- A client for all 12 GenderRecognition.com APIs and CSV processing:
  - **Names:** gender, age, ethnicity and language.
  - **Voice:** gender (v1, v2 and v3 models, file or URL), age, emotion, deepfake detection, audio quality and speaker verification.
  - **Photos:** gender and age.
  - **CSV:** validation and processing, as JSON or CSV output.
- `AsyncGenderRecognition` for `asyncio`.
- File inputs: paths, bytes, open files, or `(filename, data[, content_type])` tuples. The type is recognised from the first bytes when it is not given.
- Typed errors: `AuthenticationError`, `QuotaExceededError`, `BadRequestError`, `RateLimitError`, `InternalServerError`, `NotFoundError`, `APIConnectionError` and `APITimeoutError`.
- Timeouts, and retries with backoff and `Retry-After`.
- TypedDicts for every response. No dependencies.
