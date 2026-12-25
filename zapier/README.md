# Zapier integration for GenderRecognition.com

Source of the `GenderRecognition` app on [Zapier](https://zapier.com), built with the Zapier Platform CLI. It calls the [GenderRecognition.com API](https://www.genderrecognition.com/developer-api).

The app is in early access: add it to your Zapier account with the [invite link](https://zapier.com/developer/public-invite/254174/92631e6de86a9a7434908d7e72bd7393/).

## Connection

One field: the API key, sent in the `apiKey` header. Create a free key on the [API key page](https://www.genderrecognition.com/key). Zapier tests the key with `GET /v1/account`, which uses no credits.

## Actions

- Name (1 credit each): Get Gender by Name, Get Age by Name, Get Ethnicity by Name, Get Language by Name
- Voice (5 credits each): Get Gender by Voice (the speaker-aware model uses 10), Get Age by Voice, Get Emotion by Voice, Detect Deepfake Voice, Check Audio Quality, Verify Speaker
- Image (5 credits each): Get Gender by Image, Get Age by Image

Voice and image actions take a file from an earlier Zap step or a public link.

## Develop

```sh
npm ci --ignore-scripts
npm test
npx zapier-platform-cli validate
```

Release steps are in [PUBLISHING.md](../PUBLISHING.md). To use the API in Zapier without this app, see the [no-code guide](https://www.genderrecognition.com/docs/no-code).
