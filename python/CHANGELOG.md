# Changelog

## 1.2.0 (2026-12-27)

- `account()` checks the API key and returns the credits left (`remainingRequests`). It uses no credits.
- Errors now carry the code that the API sends next to a text error, for example `INVALID_API_KEY` for a wrong key. It was empty before.

## 1.1.0 (2026-12-24)

- Gender by name works with a first name alone: `gender_by_name("Maria")`. `last_name` stays required for age, ethnicity and language, as in the API.

## 1.0.1 (2026-12-23)

- The type hint for the ethnicity `confidence` now says 0–100. The API reports it on the same scale as the other name endpoints since 23 December 2026. No code change.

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
