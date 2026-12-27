# Changelog

## 1.1.0 (2026-12-27)

- `account()` checks the API key and returns the credits left (`remainingRequests`). It uses no credits.
- Errors now carry the code that the API sends next to a text error, for example `INVALID_API_KEY` for a wrong key. It was empty before.

## 1.0.0 (2026-12-25)

First release.

- `GenderRecognition` client with all 15 API calls: gender, age, ethnicity and language by name; gender by voice (models v1, v2 and v3) and by audio URL; voice age; deepfake voice detection; speech emotion; audio quality; speaker verification; gender and age by image; CSV validation and CSV processing (as an object or as CSV text).
- File inputs as bytes, a stream or a local path, with the file name and type the API expects.
- Typed, immutable results that keep the API's JSON in `raw`.
- Exceptions by cause: `AuthenticationException`, `QuotaExceededException`, `BadRequestException`, `NotFoundException`, `RateLimitException`, `InternalServerException`, `ApiConnectionException` and `ApiTimeoutException`.
- Timeouts, retries with backoff and `Retry-After`, and cancelling with `abortTrigger`.
