# genderrecognition

The official JavaScript and TypeScript client for the [GenderRecognition.com API](https://www.genderrecognition.com/docs). It covers all 12 APIs, plus CSV processing for lists of names:

- **Names:** gender, age, ethnicity and language, one at a time or a whole CSV.
- **Voice:** gender, age, emotion, deepfake detection, audio quality and speaker verification.
- **Photos:** gender and age.

The package has no dependencies and ships types, ESM and CommonJS builds. It runs on Node.js 18 or later and other runtimes with `fetch`, such as Bun.

```sh
npm install genderrecognition
```

## Quick start

Get a free API key (300 credits) at [genderrecognition.com/key](https://www.genderrecognition.com/key), then set it as `GENDERRECOGNITION_API_KEY`:

```ts
import { GenderRecognition } from "genderrecognition";

const gvr = new GenderRecognition(); // or new GenderRecognition({ apiKey: "..." })

const result = await gvr.genderByName({ firstName: "Alex", lastName: "Morgan" });
console.log(result.gender, result.confidence, result.remainingRequests); // e.g. Unisex 85 299
```

Every method returns the API's JSON response unchanged, so the response examples in the [API reference](https://www.genderrecognition.com/docs) match what you get.

## Methods

| Method | What it returns | Credits used |
| --- | --- | --- |
| [`genderByName({ firstName, lastName? })`](https://www.genderrecognition.com/docs/name/gender-by-name) | `gender`, `confidence` | 1 |
| [`ageByName({ firstName, lastName })`](https://www.genderrecognition.com/docs/name/age-by-name) | `age`, `confidence` | 1 |
| [`ethnicityByName({ firstName, lastName })`](https://www.genderrecognition.com/docs/name/ethnicity-by-name) | `ethnicity`, `confidence` | 1 |
| [`languageByName({ firstName, lastName })`](https://www.genderrecognition.com/docs/name/language-by-name) | `language`, `confidence` | 1 |
| [`genderByVoice(file, { model })`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender` (female, male or unknown), `confidence` | 5; `model: "v3"` uses 10 |
| [`genderByVoiceUrl(url)`](https://www.genderrecognition.com/docs/voice/gender-by-voice) | `gender`, from a public audio URL (no `confidence`) | 5 |
| [`voiceAge(file)`](https://www.genderrecognition.com/docs/voice/age-by-voice) | `estimated_age_years`, `probabilities` | 5 |
| [`deepfakeVoiceDetection(file)`](https://www.genderrecognition.com/docs/voice/deep-voice-fake) | `prediction` (real or fake), `probabilities` | 5 |
| [`speechEmotion(file)`](https://www.genderrecognition.com/docs/voice/speech-emotion-recognition) | `predicted_emotion`, `expressions` | 5 |
| [`audioQuality(file)`](https://www.genderrecognition.com/docs/voice/audio-quality-checker) | `quality_score`, noise, volume, clipping | 5 |
| [`speakerVerification(reference, candidate)`](https://www.genderrecognition.com/docs/voice/speaker-verification) | `same_speaker`, `similarity` | 5 |
| [`genderByImage(file)`](https://www.genderrecognition.com/docs/image/gender-by-image) | `detections[]` with `gender`, `probability` | 5 |
| [`ageByImage(file)`](https://www.genderrecognition.com/docs/image/age-by-image) | `detections[]` with `age` | 5 |
| [`validateCsv(file)`](https://www.genderrecognition.com/docs/name/csv-processing) | row count and headers; throws if the key has too few credits | 0 |
| [`processCsv(file, { responseFormat })`](https://www.genderrecognition.com/docs/name/csv-processing) | all four name estimates per row, as JSON or CSV text | 1 per row |
| [`account()`](https://www.genderrecognition.com/docs/authentication) | `remainingRequests`, the credits left on the key | 0 |

## Checking your key

`account()` checks your API key and returns the credits left. Uses no credits.

```ts
const { remainingRequests } = await gvr.account();
console.log(remainingRequests, "credits left");
```

## Voice and image files

File methods accept:

- a local path, such as `"call.wav"`, or a `file:` URL (Node.js only);
- a `Buffer`, `Uint8Array` or `ArrayBuffer`;
- a `Blob` or `File`;
- a stream, such as `fs.createReadStream()` or `response.body`;
- `{ data, filename, contentType }`.

The API checks each file's extension and type. The SDK takes them from the file name. When there is no usable name, it recognises WAV, MP3, M4A, FLAC, OGG, WebM, AAC, AMR, AIFF, WMA, JPEG, PNG, WebP, GIF and BMP from the first bytes and adds the extension. For other formats, pass `filename`. Files can be up to 10 MB.

```ts
import { readFile } from "node:fs/promises";

const age = await gvr.voiceAge("interview.mp3");
const voice = await gvr.genderByVoice(await readFile("call.wav"), { model: "v3" }); // speaker-aware, 10 credits
const fake = await gvr.deepfakeVoiceDetection(recordingBlob, { filename: "upload.webm" });
const same = await gvr.speakerVerification("enrolled.wav", "caller.wav");
const faces = await gvr.genderByImage("team-photo.jpg");

for (const face of faces.detections) console.log(face.category, face.gender, face.probability);
```

File methods don't download web URLs, so your server never fetches an address a user typed. For audio, `genderByVoiceUrl(url)` lets the API download the file. For anything else, fetch the file yourself:

```ts
const fromUrl = await gvr.ageByImage(await (await fetch(imageUrl)).blob());
```

## CSV files of names

The CSV needs `firstName`/`first_name` and `lastName`/`last_name` columns. Validate it first: validation uses no credits, and throws `QuotaExceededError` when the key has fewer requests left than the file has rows.

```ts
const check = await gvr.validateCsv("names.csv");
console.log(check.csvInfo.rowCount, "rows,", check.userInfo.remainingRequests, "credits left");

const result = await gvr.processCsv("names.csv"); // one credit per row
console.log(result.summary.processedRows, result.data[0]);
```

Each row keeps its own columns and gains `gender`, `age`, `ethnicity` and `language`, each with a `…Probability`. Pass `{ responseFormat: "csv" }` to get the same result as CSV text instead.

Rows are processed one after another, so a large file takes a while. Split big lists into smaller files that finish within `timeout`. A retry would start the whole file again from the first row, so `processCsv` does not retry unless you pass `maxRetries`.

## Errors

Errors from a failed API call extend `GenderRecognitionError`. HTTP errors are `APIError`s, with `status`, `message` and `body`, plus `code` and `details` when the API sends them:

| Class | When |
| --- | --- |
| `AuthenticationError` | No key or an invalid key (401) |
| `QuotaExceededError` | Not enough credits left on the key (402, or 400 `RATE_LIMIT_EXCEEDED`) |
| `BadRequestError` | Other 4xx: a missing name, an unsupported file… |
| `RateLimitError` | 429 |
| `InternalServerError` | 5xx |
| `NotFoundError` | 404, usually a wrong `baseUrl` |
| `APIConnectionError` | The API could not be reached |
| `APITimeoutError` | No answer within `timeout` |

```ts
import { QuotaExceededError } from "genderrecognition";

try {
  await gvr.genderByName({ firstName: "Alex", lastName: "Morgan" });
} catch (error) {
  if (error instanceof QuotaExceededError) {
    console.log(error.message); // upgrade at https://www.genderrecognition.com/pricing
  } else {
    throw error;
  }
}
```

Wrong arguments, such as a missing `firstName` or an unknown `model`, throw a `TypeError` before any request is sent. A file path that can't be read throws Node's own error.

## Timeouts, retries and cancelling

Set these on the client or on one call:

```ts
const gvr = new GenderRecognition({ timeout: 60_000, maxRetries: 3 });
await gvr.voiceAge("long-call.wav", { timeout: 120_000, signal: AbortSignal.timeout(200_000) });
```

- **`timeout`:** milliseconds for each attempt. The default is 300000 (5 minutes). Node.js fetch itself stops waiting after 5 minutes, so a larger value has no effect there.
- **`maxRetries`:** the default is 2, except for `processCsv`, which does not retry. Retries happen after a connection error or HTTP 408, 429, 500, 502, 503 or 504, with backoff and `Retry-After`. A timeout is not retried.
- **`signal`:** an `AbortSignal` that cancels the call.

The API refunds the quota of a request that fails, so a retry normally costs nothing extra. A request is charged twice only when the first attempt finished on the server after the connection dropped. Set `maxRetries: 0` to turn retries off.

Other client options:
- **`baseUrl`:** the API address.
- **`headers`:** extra headers for every request.
- **`fetch`:** your own `fetch`, for example for a proxy.

## CommonJS

```js
const { GenderRecognition } = require("genderrecognition");
```

## MCP server

The package includes a local [Model Context Protocol](https://modelcontextprotocol.io) server, so a coding agent or a chat app can call the API as tools. It runs on your computer, which lets the tools read local audio, image and CSV files by path.

```json
{
  "mcpServers": {
    "genderrecognition": {
      "command": "npx",
      "args": ["-y", "genderrecognition"],
      "env": { "GENDERRECOGNITION_API_KEY": "your_api_key" }
    }
  }
}
```

In Claude Code:

```bash
claude mcp add genderrecognition -e GENDERRECOGNITION_API_KEY=your_api_key -- npx -y genderrecognition
```

It has 14 tools: `gender_by_name`, `age_by_name`, `ethnicity_by_name`, `language_by_name`, `gender_by_voice`, `voice_age`, `deepfake_voice_detection`, `speech_emotion`, `audio_quality`, `speaker_verification`, `gender_by_image`, `age_by_image`, `validate_csv` and `process_csv`. Each call spends credits from your key, the same as a direct API call. There is also a hosted server at `https://www.genderrecognition.com/mcp`, which needs no install but cannot read your local files.

## Keep the key on your server

The key gives access to your quota, so call the API from server code. Don't put the key in browser or mobile app bundles.

## Responsible use

Results are model estimates, not facts about a person. A name, a voice or a photo can't establish anyone's gender identity, legal age or ethnicity. Don't use a result on its own to make decisions about a person.

## Links

- [API reference](https://www.genderrecognition.com/docs)
- [Quotas](https://www.genderrecognition.com/docs/quotas)
- [OpenAPI spec](https://www.genderrecognition.com/openapi.json)
- [MCP server for AI assistants](https://www.genderrecognition.com/docs/mcp)
- [Python package](https://pypi.org/project/genderrecognition/)
- [Pricing](https://www.genderrecognition.com/pricing)

MIT licence. © 2026 MoonSys LTD.
