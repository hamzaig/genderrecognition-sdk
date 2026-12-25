# GenderRecognition.com app for Make

Source of the GenderRecognition custom app for [Make](https://www.make.com). The app is not in Make's directory yet. Until it is, call the API from Make with the HTTP module; the settings are in the [no-code guide](https://www.genderrecognition.com/docs/no-code).

## What is here

- `generate.cjs` writes the app's sections into `src/` from the Zapier action definitions in `../zapier/creates.js`, so both integrations describe the API the same way.
- `src/` holds the generated sections: the base, the API key connection, and 13 action modules (name, voice and image).
- `upload.mjs` uploads the sections to a private Make custom app with the Make TypeScript SDK.

## Commands

```bash
npm ci --ignore-scripts
npm run generate   # rewrite src/ after a change
npm run plan       # dry run: lists what would be uploaded
npm run upload     # creates or updates the private app
```

`npm run upload` reads `MAKE_API_KEY` and `MAKE_ZONE` from `.env.local`, which is git-ignored. The key needs the scopes `sdk-apps:read` and `sdk-apps:write`. The script never publishes the app.

API documentation: https://www.genderrecognition.com/docs
