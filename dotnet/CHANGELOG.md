# Changelog

## 1.1.0 (2026-12-27)

- `AccountAsync()` checks the API key and returns the credits left (`RemainingRequests`). It uses no credits.
- Errors now carry the code that the API sends next to a text error, for example `INVALID_API_KEY` for a wrong key. It was empty before.

## 1.0.0 (2026-12-25)

First release.

- A client for all 12 GenderRecognition.com APIs and CSV processing:
  - **Names:** gender, age, ethnicity and language.
  - **Voice:** gender (v1, v2 and v3 models, file or URL), age, emotion, deepfake detection, audio quality and speaker verification.
  - **Photos:** gender and age.
  - **CSV:** validation and processing, as typed results or CSV text.
- File inputs: a path, bytes or a stream, with an optional file name and content type. The type is recognised from the first bytes when it is not given.
- Typed results for every response. Fields the API adds later are kept in `AdditionalFields`.
- Typed exceptions: `AuthenticationException`, `QuotaExceededException`, `BadRequestException`, `RateLimitException`, `InternalServerException`, `NotFoundException`, `ApiConnectionException` and `ApiTimeoutException`.
- Timeouts, retries with backoff and `Retry-After`, and `CancellationToken` support.
- Targets .NET 10 and .NET Standard 2.0. No dependencies on .NET 10 and later.
