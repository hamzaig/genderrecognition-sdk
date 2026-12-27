# Changelog

## 1.1.0 (2026-12-27)

- `account()` checks the API key and returns the credits left (`remainingRequests`). It uses no credits.
- Errors now carry the code that the API sends next to a text error, for example `INVALID_API_KEY` for a wrong key. It was empty before.
- PHP 8.3 or later is now required: security support for PHP 8.2 ends on 2026-12-31.

## 1.0.0 (2026-12-25)

First release.

- `GenderRecognition` client with 15 methods: gender, age, ethnicity and language by name; gender by voice (models `v1`, `v2`, `v3`) and by audio URL; voice age; deepfake voice detection; speech emotion; audio quality; speaker verification; gender and age by image; CSV validation and CSV processing (JSON or CSV text).
- File inputs: a local path, an `SplFileInfo`, an open stream, or `FileInput::fromBytes()`, `fromStream()` and `fromPath()` with a file name and content type.
- Typed exceptions for API errors, connection errors and timeouts.
- Timeouts, and retries with backoff and `Retry-After`.
- No dependencies beyond the `curl` and `json` extensions. PHP 8.2 or later.
