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
  - **CSV:** validation and processing, as a typed result or as CSV text.
- File inputs: a `Path`, a `byte[]` or an `InputStream` with a file name. The type is recognised from the first bytes when there is no usable name.
- Unchecked exceptions: `AuthenticationException`, `QuotaExceededException`, `BadRequestException`, `RateLimitException`, `InternalServerException`, `NotFoundException`, `ApiConnectionException` and `ApiTimeoutException`.
- Timeouts, and retries with backoff and `Retry-After`.
- Immutable result classes for every response. Fields the library does not know stay available from `get()` and `toMap()`.
- Java 11 or later. One dependency: `jackson-databind`.
