# Changelog

## 1.1.0 (2026-12-27)

- `account` checks the API key and returns the credits left (`remaining_requests`). It uses no credits.
- Errors now carry the code that the API sends next to a text error, for example `INVALID_API_KEY` for a wrong key. It was empty before.

## 1.0.0 (2026-12-25)

First release.

- `GenderRecognition::Client` for all 12 GenderRecognition.com APIs and CSV processing:
  - **Names:** gender, age, ethnicity and language.
  - **Voice:** gender (v1, v2 and v3 models, file or URL), age, emotion, deepfake detection, audio quality and speaker verification.
  - **Photos:** gender and age.
  - **CSV:** validation and processing, as a result object or CSV text.
- File inputs: a path (`String` or `Pathname`), an IO, or `GenderRecognition::Upload.new(bytes, filename: ...)`. The type is recognised from the first bytes when it is not given.
- Result objects with reader methods that keep the API's JSON (`to_h`, `[]`).
- Typed errors: `AuthenticationError`, `QuotaExceededError`, `BadRequestError`, `RateLimitError`, `InternalServerError`, `NotFoundError`, `APIConnectionError` and `APITimeoutError`.
- Timeouts, and retries with backoff and `Retry-After`.
- No dependencies. Ruby 3.3 or later.
