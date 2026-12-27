# Changelog

## 1.1.0 (2026-12-27)

- `Account(ctx)` checks the API key and returns the credits left (`RemainingRequests`). It uses no credits.
- Errors now carry the code that the API sends next to a text error, for example `INVALID_API_KEY` for a wrong key. It was empty before.

## 1.0.0 (2026-12-25)

First release.

- A client for all 12 GenderRecognition.com APIs and CSV processing:
  - **Names:** gender, age, ethnicity and language.
  - **Voice:** gender (models v1, v2 and v3, or from an audio URL), age, deepfake detection, speech emotion, audio quality and speaker verification.
  - **Images:** gender and age.
  - **CSV:** validation, and processing with the result as typed data or as CSV text.
- Files from a path, an `io.Reader` or bytes. The file name and content type are worked out from the name or the first bytes.
- Typed results, with the unchanged response body in `Raw`.
- Typed errors for `errors.As`, all unwrapping to `*APIError`; `ErrMissingAPIKey` and `ErrInvalidArgument` for `errors.Is`.
- A timeout per attempt (5 minutes by default) and retries (2 by default) with backoff and `Retry-After`. CSV processing does not retry unless asked.
- Standard library only. Go 1.26 or later.
