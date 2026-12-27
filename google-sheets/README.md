# GenderRecognition.com for Google Sheets

An Apps Script add-on that fills the likely gender, age, ethnicity or language for a column of names, using the [GenderRecognition.com API](https://www.genderrecognition.com/docs). It is not in the Google Workspace Marketplace yet; until it is, you can add the script to your own sheet.

## Add it to a sheet

1. Open the sheet, then **Extensions > Apps Script**.
2. Replace the contents of `Code.gs` with [`Code.gs`](./Code.gs) from this folder.
3. In **Project Settings**, tick **Show "appsscript.json" manifest file in editor**, then replace `appsscript.json` with [`appsscript.json`](./appsscript.json).
4. Save, reload the sheet, and approve the permissions Google asks for.

The script asks for two permissions: the spreadsheet it is used in, and connecting to an external service. The only service it connects to is `api.genderrecognition.com`.

## Use it

1. **Extensions > GenderRecognition > Set API key** and paste your key. Create a free key at https://www.genderrecognition.com/key (300 credits, no card). The key is checked without using credits and stored for your Google account only.
2. Select the cells with first names. If you select two columns, the second is read as the last name. Gender works with first names alone; age, ethnicity and language need the last name too, so select both columns for those.
3. Choose **Fill gender for selected names** (or age, ethnicity, language). The result and its confidence (0 to 100) are written into the two columns to the right of the selection.

A fill uses 1 credit per name, asks before it starts, takes up to 1,000 names at a time and skips empty cells. It stops if the key is rejected or the credits run out.

## Custom functions

```
=GENDER_BY_NAME(A2)
=AGE_BY_NAME(A2, B2)
=ETHNICITY_BY_NAME(A2, B2)
=LANGUAGE_BY_NAME(A2, B2)
```

Each uses 1 credit the first time a name is looked up. Results are cached for six hours, so a recalculation in that time uses no credits; after that the sheet may look the name up again. For a long list, the menu is the better choice because it writes fixed values.

## Tests

```bash
node --test test/code.test.cjs
```

The tests run `Code.gs` with stand-ins for the Apps Script services and make no network request.

Results are model estimates, not facts about a person. Do not use a result on its own to make a decision about someone.
