# n8n-nodes-genderrecognition

An [n8n](https://n8n.io) community node for the [GenderRecognition.com API](https://www.genderrecognition.com/developer-api). Use it in a workflow to predict gender, age, ethnicity and language from a name, and to analyze voice recordings and face photos.

## Install

In n8n, open **Settings → Community Nodes → Install** and enter `n8n-nodes-genderrecognition`. See the [n8n guide to community nodes](https://docs.n8n.io/integrations/community-nodes/installation/).

## Credentials

Create a free API key on the [API key page](https://www.genderrecognition.com/key) (a new account gets 300 credits, no card needed). In n8n, add a **GenderRecognition API** credential and paste the key. The credential test checks the key and uses no credits.

## Operations

**Name** (1 credit each): Get Gender, Get Age, Get Ethnicity, Get Language. Fields: First Name and Last Name. The last name is optional for Get Gender and required for the other three.

**Voice** (5 credits each; V3 uses 10):

- Get Gender, Get Gender (V2, Whole Clip), Get Gender (V3, Speaker Aware)
- Get Gender From URL: takes a public link to the audio
- Get Age, Get Emotion, Detect Deepfake, Check Audio Quality
- Verify Speaker: compares a reference and a candidate recording

**Image** (5 credits each): Get Gender, Get Age, from a face photo.

Voice and image operations read the file from a binary field of the input item (default `data`). Put a node that produces a file first, such as **HTTP Request** with the response format **File**, or **Read/Write Files from Disk**. Verify Speaker reads two binary fields, `reference` and `candidate` by default.

The node returns the API's JSON answer as the item, for example:

```json
{ "success": true, "name": "Alex Morgan", "gender": "Unisex", "confidence": 85, "remainingRequests": 299 }
```

## Errors

A wrong key answers `401` and an empty balance answers `402`; the node fails with the API's message. Turn on **Continue On Fail** to get the message as an `error` field instead.

## Links

- [API documentation](https://www.genderrecognition.com/docs)
- [Using the API in no-code tools](https://www.genderrecognition.com/docs/no-code)
- [Pricing](https://www.genderrecognition.com/pricing)
- [Source](https://github.com/hamzaig/genderrecognition-sdk/tree/main/n8n)

## License

MIT
