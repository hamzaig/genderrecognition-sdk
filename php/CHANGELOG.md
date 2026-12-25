# Changelog

## 1.0.0 (2026-12-25)

First release.

- `GenderRecognition` client with 15 methods: gender, age, ethnicity and language by name; gender by voice (models `v1`, `v2`, `v3`) and by audio URL; voice age; deepfake voice detection; speech emotion; audio quality; speaker verification; gender and age by image; CSV validation and CSV processing (JSON or CSV text).
- File inputs: a local path, an `SplFileInfo`, an open stream, or `FileInput::fromBytes()`, `fromStream()` and `fromPath()` with a file name and content type.
- Typed exceptions for API errors, connection errors and timeouts.
- Timeouts, and retries with backoff and `Retry-After`.
- No dependencies beyond the `curl` and `json` extensions. PHP 8.2 or later.
