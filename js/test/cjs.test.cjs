const assert = require("node:assert/strict");
const { mkdtempSync, writeFileSync } = require("node:fs");
const { tmpdir } = require("node:os");
const { join } = require("node:path");
const { test } = require("node:test");
const sdk = require("../dist/cjs/index.js");

test("the CommonJS build exports the client, errors and version", () => {
  assert.equal(typeof sdk.GenderRecognition, "function");
  assert.equal(sdk.default, sdk.GenderRecognition);
  assert.equal(require("genderrecognition").GenderRecognition, sdk.GenderRecognition);
  const error = new sdk.QuotaExceededError(402, "No requests left");
  assert.ok(error instanceof sdk.APIError && error instanceof sdk.GenderRecognitionError && error instanceof Error);
  assert.equal(error.name, "QuotaExceededError");
  assert.equal(error.status, 402);
  assert.equal(sdk.VERSION, require("../package.json").version);
});

test("the CommonJS build uploads a local file", async () => {
  const { mockApi, formOf, wavBytes } = await import("./helpers.mjs");
  const api = await mockApi(() => ({ json: { success: true, estimated_age_years: 32 } }));
  try {
    const path = join(mkdtempSync(join(tmpdir(), "gvr-cjs-")), "voice.wav");
    writeFileSync(path, wavBytes());
    const gvr = new sdk.GenderRecognition({ apiKey: "k", baseUrl: api.baseUrl });
    const result = await gvr.voiceAge(path);
    assert.equal(result.estimated_age_years, 32);
    const file = (await formOf(api.requests[0])).get("file");
    assert.equal(file.name, "voice.wav");
    assert.equal(file.type, "audio/wav");
  } finally {
    await api.close();
  }
});
