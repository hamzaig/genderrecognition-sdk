# GenderRecognition.com SDKs

Official client libraries for the [GenderRecognition.com API](https://www.genderrecognition.com/docs):

- **Names:** gender, age, ethnicity and language.
- **Voice:** gender, age, emotion, deepfake detection, audio quality and speaker verification.
- **Photos:** gender and age.

| Language | Install | Guide |
| --- | --- | --- |
| JavaScript and TypeScript | `npm install genderrecognition` | [js/README.md](js/README.md) |
| Python | `pip install genderrecognition` | [python/README.md](python/README.md) |
| Go | `go get github.com/hamzaig/genderrecognition-sdk/go` | [go/README.md](go/README.md) |
| PHP | `composer require genderrecognition/genderrecognition` | [php/README.md](php/README.md) |
| Ruby | `gem install genderrecognition` | [ruby/README.md](ruby/README.md) |
| Java and Kotlin | Maven `com.genderrecognition:genderrecognition` | [java/README.md](java/README.md) |
| .NET (C#) | `dotnet add package GenderRecognition` | [dotnet/README.md](dotnet/README.md) |
| Rust | `cargo add genderrecognition` | [rust/README.md](rust/README.md) |
| Swift | Swift Package Manager, this repository's URL | [swift/README.md](swift/README.md) |
| Dart and Flutter | `dart pub add genderrecognition` | [dart/README.md](dart/README.md) |

All ten SDKs are released on their registries.

All SDKs cover the same API methods, with the same errors, timeouts and retries. Get a free API key (300 credits) at [genderrecognition.com/key](https://www.genderrecognition.com/key).

## A quick look

JavaScript or TypeScript:

```ts
import { GenderRecognition } from "genderrecognition";

const gvr = new GenderRecognition(); // reads GENDERRECOGNITION_API_KEY
const name = await gvr.genderByName({ firstName: "Alex", lastName: "Morgan" });
const voice = await gvr.voiceAge("interview.mp3");
```

Python:

```python
from genderrecognition import GenderRecognition

gvr = GenderRecognition()  # reads GENDERRECOGNITION_API_KEY
name = gvr.gender_by_name("Alex", "Morgan")
voice = gvr.voice_age("interview.mp3")
```

## Other ways to use the API

- [API reference](https://www.genderrecognition.com/docs) and the [OpenAPI spec](https://www.genderrecognition.com/openapi.json)
- [MCP server](https://www.genderrecognition.com/docs/mcp) for Claude, ChatGPT and other AI assistants
- [Postman collection](postman/) with one request for each endpoint, also in a [public Postman workspace](https://www.postman.com/hamzaig-3995145/genderrecognition-com-api)
- [No-code guide](https://www.genderrecognition.com/docs/no-code) for Zapier, Make, n8n and Pipedream, an [n8n community node](n8n/) the source of the [Zapier integration](zapier/) and of the [Make app](make/)
- [Google Sheets script](google-sheets/) that fills gender, age, ethnicity or language for a column of names
- [RapidAPI listing](https://rapidapi.com/hamzaig/api/gender-recognition-api-name-voice-and-image) with a free plan of 100 requests a month

## Development

JavaScript (Node.js 18 or later):

```sh
cd js
npm ci
npm run build
npm test
```

Python (3.9 or later, no packages needed):

```sh
cd python
PYTHONPATH=src python -m unittest discover -s tests
```

The tests run against a local mock server and use no API quota. Each package also has a smoke script for the live API: `node scripts/smoke.mjs --auth-only` and `python scripts/smoke.py --auth-only` use no quota; without `--auth-only` they need `GENDERRECOGNITION_API_KEY` and use a few requests.

Releases are described in [PUBLISHING.md](PUBLISHING.md).

## Responsible use

Results are model estimates, not facts about a person. A name, a voice or a photo can't establish anyone's gender identity, legal age or ethnicity. Don't use a result on its own to make decisions about a person.

## Licence

MIT. © 2026 MoonSys LTD.

The other SDKs: each folder's README and its workflow in `.github/workflows/` show how to run its tests.
