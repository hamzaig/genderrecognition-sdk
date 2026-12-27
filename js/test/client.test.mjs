import assert from "node:assert/strict";
import { createReadStream, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { Readable } from "node:stream";
import { test } from "node:test";
import { pathToFileURL } from "node:url";
import DefaultExport, {
  APIConnectionError,
  APIError,
  APITimeoutError,
  AuthenticationError,
  BadRequestError,
  GenderRecognition,
  GenderRecognitionError,
  InternalServerError,
  NotFoundError,
  QuotaExceededError,
  RateLimitError,
  VERSION,
} from "../dist/esm/index.js";
import { formOf, JPEG, jsonOf, mockApi, PNG, wavBytes } from "./helpers.mjs";

const KEY = "test-key-123";
const NAME_OK = { success: true, name: "Alex Valen", gender: "Unisex", confidence: 85, remainingRequests: 2999 };
const QUOTA = {
  error: {
    code: "RATE_LIMIT_EXCEEDED",
    message: "You have exceeded your free tier limit of 300 requests.",
    detailedMessage: "Insufficient remaining requests. Required: 1, Available: 0",
    details: { limit: 300, used: 300, reset_date: "2026-07-01T00:00:00.000Z" },
    suggested_action: "Please upgrade to a premium plan to continue using the API.",
  },
};

async function withApi(handler, run, clientOptions = {}) {
  const api = await mockApi(handler);
  try {
    const client = new GenderRecognition({ apiKey: KEY, baseUrl: api.baseUrl, ...clientOptions });
    await run(client, api);
  } finally {
    await api.close();
  }
}

const tempFile = (name, bytes) => {
  const path = join(mkdtempSync(join(tmpdir(), "gvr-sdk-")), name);
  writeFileSync(path, bytes);
  return path;
};

test("VERSION matches package.json and the default export is the client", () => {
  const pkg = JSON.parse(readFileSync(new URL("../package.json", import.meta.url), "utf8"));
  assert.equal(VERSION, pkg.version);
  assert.equal(DefaultExport, GenderRecognition);
});

test("the client needs an API key, from options or the environment", () => {
  const saved = process.env.GENDERRECOGNITION_API_KEY;
  delete process.env.GENDERRECOGNITION_API_KEY;
  try {
    assert.throws(() => new GenderRecognition(), (error) => error instanceof GenderRecognitionError && /GENDERRECOGNITION_API_KEY/.test(error.message));
    assert.throws(() => new GenderRecognition({ apiKey: "   " }), GenderRecognitionError);
    process.env.GENDERRECOGNITION_API_KEY = "from-env";
    assert.ok(new GenderRecognition());
  } finally {
    if (saved === undefined) delete process.env.GENDERRECOGNITION_API_KEY;
    else process.env.GENDERRECOGNITION_API_KEY = saved;
  }
});

test("bad client options are refused", () => {
  assert.throws(() => new GenderRecognition({ apiKey: KEY, timeout: 0 }), TypeError);
  assert.throws(() => new GenderRecognition({ apiKey: KEY, maxRetries: -1 }), TypeError);
  assert.throws(() => new GenderRecognition({ apiKey: KEY, maxRetries: 1.5 }), TypeError);
  assert.throws(() => new GenderRecognition({ apiKey: KEY, timeout: 2 ** 31 }), TypeError);
  assert.throws(() => new GenderRecognition({ apiKey: KEY, timeout: Infinity }), TypeError);
  assert.throws(() => new GenderRecognition({ apiKey: KEY, baseUrl: "ftp://example.com" }), TypeError);
  assert.ok(new GenderRecognition({ apiKey: KEY, baseUrl: "" }));
});

test("bad per-call options are refused before any request", async () => {
  await withApi(undefined, async (gvr, api) => {
    const name = { firstName: "Alex", lastName: "Valen" };
    for (const timeout of [0, -5, Infinity, NaN, 2 ** 31, "60"]) await assert.rejects(gvr.genderByName(name, { timeout }), TypeError, `timeout ${timeout}`);
    for (const maxRetries of [-1, 1.5, NaN]) await assert.rejects(gvr.voiceAge(wavBytes(), { maxRetries }), TypeError, `maxRetries ${maxRetries}`);
    assert.equal(api.requests.length, 0);
  });
});

test("a key that can't be a header fails at once and leaves no timer behind", async () => {
  const gvr = new GenderRecognition({ apiKey: "bad\nkey", baseUrl: "http://127.0.0.1:9" });
  await assert.rejects(gvr.genderByName({ firstName: "Alex", lastName: "Valen" }), TypeError);
  const timers = process.getActiveResourcesInfo().filter((name) => name === "Timeout").length;
  assert.equal(timers, 0);
});

test("name endpoints post JSON with the key and return the API's JSON", async () => {
  await withApi(() => ({ json: NAME_OK }), async (gvr, api) => {
    const calls = [
      ["genderByName", "/v1/voice-gender-recognition/api/name"],
      ["ageByName", "/v1/voice-gender-recognition/api/age"],
      ["ethnicityByName", "/v1/voice-gender-recognition/api/ethnicity"],
      ["languageByName", "/v1/voice-gender-recognition/api/language"],
    ];
    for (const [method, path] of calls) {
      const result = await gvr[method]({ firstName: " Alex ", lastName: "Valen" });
      assert.deepEqual(result, NAME_OK);
      const request = api.requests.at(-1);
      assert.equal(request.method, "POST");
      assert.equal(request.path, path);
      assert.equal(request.headers.apikey, KEY);
      assert.equal(request.headers["content-type"], "application/json");
      assert.equal(request.headers.accept, "application/json");
      assert.equal(request.headers["user-agent"], `genderrecognition-node/${VERSION}`);
      assert.deepEqual(jsonOf(request), { firstName: "Alex", lastName: "Valen" });
    }
  });
});

test("account sends a GET without a body and returns the credits left", async () => {
  await withApi(() => ({ json: { success: true, remainingRequests: 135 } }), async (gvr, api) => {
    assert.deepEqual(await gvr.account(), { success: true, remainingRequests: 135 });
    assert.equal(api.requests.length, 1);
    const request = api.requests[0];
    assert.equal(request.method, "GET");
    assert.equal(request.path, "/v1/account");
    assert.equal(request.headers.apikey, KEY);
    assert.equal(request.headers.accept, "application/json");
    assert.equal(request.headers["user-agent"], `genderrecognition-node/${VERSION}`);
    assert.equal(request.headers["content-type"], undefined);
    assert.equal(request.body.length, 0);
  }, { headers: { "Content-Type": "text/plain" } });
});

test("account with a bad key is an AuthenticationError", async () => {
  await withApi(() => ({ status: 401, json: { error: "Invalid API key", code: "INVALID_API_KEY" } }), async (gvr, api) => {
    await assert.rejects(gvr.account(), (error) => error instanceof AuthenticationError && error.status === 401 && error.code === "INVALID_API_KEY" && error.message === "Invalid API key");
    assert.equal(api.requests.length, 1);
  });
});

test("names are checked before any request is sent", async () => {
  await withApi(undefined, async (gvr, api) => {
    for (const method of ["ageByName", "ethnicityByName", "languageByName"]) {
      await assert.rejects(gvr[method]({ firstName: "Alex" }), /lastName is required/);
    }
    await assert.rejects(gvr.genderByName({ firstName: "", lastName: "Valen" }), TypeError);
    await assert.rejects(gvr.ageByName("Alex Valen"), TypeError);
    assert.equal(api.requests.length, 0);
  });
});

test("gender by name works with a first name alone", async () => {
  await withApi(() => ({ json: NAME_OK }), async (gvr, api) => {
    assert.deepEqual(await gvr.genderByName({ firstName: " Maria " }), NAME_OK);
    assert.deepEqual(await gvr.genderByName({ firstName: "Maria", lastName: "  " }), NAME_OK);
    assert.deepEqual(api.requests.map(jsonOf), [{ firstName: "Maria" }, { firstName: "Maria" }]);
  });
});

test("the voice model picks the endpoint", async () => {
  await withApi(() => ({ json: { success: true, gender: "female", confidence: 92 } }), async (gvr, api) => {
    const wav = wavBytes();
    await gvr.genderByVoice(wav);
    await gvr.genderByVoice(wav, { model: "v2" });
    await gvr.genderByVoice(wav, { model: "v3" });
    assert.deepEqual(api.requests.map((r) => r.path), [
      "/v1/voice-gender-recognition/api",
      "/v1/voice-gender-recognition/api/v2",
      "/v1/voice-gender-recognition/api/v3",
    ]);
    await assert.rejects(gvr.genderByVoice(wav, { model: "v4" }), TypeError);
    assert.equal(api.requests.length, 3);
  });
});

test("every file endpoint uploads to its documented path and field", async () => {
  await withApi(() => ({ json: { success: true } }), async (gvr, api) => {
    const wav = wavBytes();
    const calls = [
      [() => gvr.voiceAge(wav), "/v1/voice-age/api"],
      [() => gvr.deepfakeVoiceDetection(wav), "/v1/deep-voice-fake/api"],
      [() => gvr.speechEmotion(wav), "/v1/speech-emotion/api"],
      [() => gvr.audioQuality(wav), "/v1/audio/quality/api"],
      [() => gvr.genderByImage(PNG), "/v1/image-gender/api"],
      [() => gvr.ageByImage(JPEG), "/v1/image-gender/api/age"],
      [() => gvr.validateCsv(Buffer.from("firstName,lastName\nAlex,Valen\n")), "/v1/voice-gender-recognition/api/csv/validate"],
    ];
    for (const [call, path] of calls) {
      await call();
      const request = api.requests.at(-1);
      assert.equal(request.path, path);
      assert.equal(request.headers.apikey, KEY);
      assert.match(request.headers["content-type"], /^multipart\/form-data; boundary=/);
      const form = await formOf(request);
      assert.ok(form.get("file") instanceof Blob, `${path} sends a file field`);
    }
  });
});

test("a local path is read and keeps its name", async () => {
  await withApi(() => ({ json: { success: true } }), async (gvr, api) => {
    const path = tempFile("call.wav", wavBytes());
    await gvr.voiceAge(path);
    await gvr.voiceAge(pathToFileURL(path));
    await gvr.voiceAge(pathToFileURL(path).href);
    for (const request of api.requests) {
      const file = (await formOf(request)).get("file");
      assert.equal(file.name, "call.wav");
      assert.equal(file.type, "audio/wav");
      assert.equal(file.size, 52);
    }
    await assert.rejects(gvr.voiceAge(join(tmpdir(), "no-such-file-gvr.wav")), /ENOENT/);
  });
});

test("bytes get a file name and type from their first bytes", async () => {
  await withApi(() => ({ json: { success: true } }), async (gvr, api) => {
    await gvr.voiceAge(wavBytes());
    await gvr.genderByImage(new Uint8Array(PNG));
    await gvr.ageByImage(JPEG.buffer.slice(JPEG.byteOffset, JPEG.byteOffset + JPEG.byteLength));
    await gvr.voiceAge(Buffer.from("not audio"));
    await gvr.validateCsv(Buffer.from("first_name,last_name\nMina,Orlani\n"));
    const files = await Promise.all(api.requests.map(async (r) => (await formOf(r)).get("file")));
    assert.deepEqual(files.map((f) => [f.name, f.type]), [
      ["audio.wav", "audio/wav"],
      ["image.png", "image/png"],
      ["image.jpg", "image/jpeg"],
      ["audio", "application/octet-stream"],
      ["names.csv", "text/csv"],
    ]);
  });
});

test("Blob, File, stream and { data, filename } inputs", async () => {
  await withApi(() => ({ json: { success: true } }), async (gvr, api) => {
    const wav = wavBytes();
    await gvr.voiceAge(new Blob([wav], { type: "audio/mpeg" }));
    if (typeof File === "function") await gvr.voiceAge(new File([wav], "take 2.flac"));
    await gvr.voiceAge(Readable.from([wav.subarray(0, 20), wav.subarray(20)]));
    await gvr.voiceAge(createReadStream(tempFile("from-disk.wma", wav)));
    await gvr.voiceAge(new Response(wav).body);
    await gvr.voiceAge({ data: wav, filename: "recording" });
    await gvr.voiceAge(wav, { filename: "named.wav" });
    await gvr.voiceAge({ data: wav, contentType: "audio/ogg" });
    const files = await Promise.all(api.requests.map(async (r) => (await formOf(r)).get("file")));
    const expected = [
      ["audio.mp3", "audio/mpeg"],
      ...(typeof File === "function" ? [["take 2.flac", "audio/flac"]] : []),
      ["audio.wav", "audio/wav"],
      ["from-disk.wma", "audio/x-ms-wma"],
      ["audio.wav", "audio/wav"],
      ["recording.wav", "audio/wav"],
      ["named.wav", "audio/wav"],
      ["audio.ogg", "audio/ogg"],
    ];
    assert.deepEqual(files.map((f) => [f.name, f.type]), expected);
    for (const file of files) assert.equal(file.size, 52);
  });
});

test("web URLs are not downloaded by file methods", async () => {
  await withApi(undefined, async (gvr, api) => {
    await assert.rejects(gvr.genderByImage("https://example.com/photo.jpg"), (error) => error instanceof TypeError && /genderByVoiceUrl/.test(error.message));
    await assert.rejects(gvr.voiceAge(new URL("https://example.com/a.wav")), TypeError);
    await assert.rejects(gvr.voiceAge(42), TypeError);
    assert.equal(api.requests.length, 0);
  });
});

test("genderByVoiceUrl sends the URL as JSON", async () => {
  await withApi(() => ({ json: { success: true, gender: "male", remainingRequests: 2999 } }), async (gvr, api) => {
    const result = await gvr.genderByVoiceUrl("https://cdn.example.com/clip.mp3");
    assert.equal(result.gender, "male");
    assert.equal(api.requests[0].path, "/v1/voice-gender-recognition/api/url");
    assert.deepEqual(jsonOf(api.requests[0]), { url: "https://cdn.example.com/clip.mp3" });
    await assert.rejects(gvr.genderByVoiceUrl("ftp://example.com/a.wav"), TypeError);
    await assert.rejects(gvr.genderByVoiceUrl(""), TypeError);
    assert.equal(api.requests.length, 1);
  });
});

test("speakerVerification sends reference and candidate files", async () => {
  await withApi(() => ({ json: { success: true, same_speaker: true, similarity: 87, threshold: 70 } }), async (gvr, api) => {
    const result = await gvr.speakerVerification(wavBytes(), { data: wavBytes(), filename: "candidate.wav" });
    assert.equal(result.same_speaker, true);
    const form = await formOf(api.requests[0]);
    assert.equal(api.requests[0].path, "/v1/speaker-verification/api");
    assert.equal(form.get("reference").name, "audio.wav");
    assert.equal(form.get("candidate").name, "candidate.wav");
  });
});

test("processCsv returns JSON by default and CSV text on request", async () => {
  const csvOut = "firstName,lastName,gender\nAlex,Valen,Unisex\n";
  await withApi(async (request) => {
    const form = await formOf(request);
    return form.get("responseFormat") === "csv" ? { text: csvOut, headers: { "content-type": "text/csv" } } : { json: { success: true, data: [], summary: { totalRows: 0, processedRows: 0, remainingRequests: 5 } } };
  }, async (gvr, api) => {
    const json = await gvr.processCsv(Buffer.from("firstName,lastName\nAlex,Valen\n"));
    assert.equal(json.summary.remainingRequests, 5);
    const text = await gvr.processCsv(Buffer.from("firstName,lastName\nAlex,Valen\n"), { responseFormat: "csv" });
    assert.equal(text, csvOut);
    assert.equal((await formOf(api.requests[0])).get("responseFormat"), null);
    assert.equal(api.requests[1].headers.accept, "text/csv, application/json");
    await assert.rejects(gvr.processCsv(Buffer.from("a"), { responseFormat: "xml" }), TypeError);
  });
});

test("HTTP errors become typed errors with the API's details", async () => {
  const cases = [
    [401, { error: "API key is required" }, AuthenticationError, "API key is required"],
    [404, { error: "Invalid API key" }, AuthenticationError, "Invalid API key"],
    [404, { error: "Route not found" }, NotFoundError, "Route not found"],
    [400, QUOTA, QuotaExceededError, QUOTA.error.message],
    [400, { error: "Insufficient remaining requests" }, QuotaExceededError, "Insufficient remaining requests"],
    [402, {}, QuotaExceededError, "Request failed with HTTP 402"],
    [400, { error: "First name is required" }, BadRequestError, "First name is required"],
    [415, "Unsupported", BadRequestError, "Request failed with HTTP 415: Unsupported"],
    [429, { error: "Too many requests from this IP, please try again after some time", status: 429 }, RateLimitError, "Too many requests from this IP, please try again after some time"],
    [500, { error: "Internal server error" }, InternalServerError, "Internal server error"],
    [502, "<html><body>Bad gateway</body></html>", InternalServerError, "Request failed with HTTP 502"],
  ];
  for (const [status, body, ErrorClass, message] of cases) {
    const reply = typeof body === "string" ? { status, text: body } : { status, json: body };
    await withApi(() => reply, async (gvr) => {
      const error = await gvr.genderByName({ firstName: "Alex", lastName: "Valen" }).catch((e) => e);
      assert.ok(error instanceof ErrorClass, `${status} -> ${ErrorClass.name}, got ${error?.name}`);
      assert.ok(error instanceof APIError && error instanceof GenderRecognitionError);
      assert.equal(error.name, ErrorClass.name);
      assert.equal(error.status, status);
      assert.equal(error.message, message);
      assert.deepEqual(error.body, body);
    }, { maxRetries: 0 });
  }
  await withApi(() => ({ status: 400, json: QUOTA }), async (gvr) => {
    const error = await gvr.voiceAge(wavBytes()).catch((e) => e);
    assert.equal(error.code, "RATE_LIMIT_EXCEEDED");
    assert.equal(error.detailedMessage, QUOTA.error.detailedMessage);
    assert.deepEqual(error.details, QUOTA.error.details);
    assert.equal(error.suggestedAction, QUOTA.error.suggested_action);
    assert.ok(error.headers.get("content-type").startsWith("application/json"));
  });
});

test("retries 503 and 429, honouring Retry-After, then succeeds", async () => {
  await withApi((_, count) => (count < 3 ? { status: count === 1 ? 503 : 429, json: { error: "busy" }, headers: { "retry-after": "0" } } : { json: NAME_OK }), async (gvr, api) => {
    const result = await gvr.genderByName({ firstName: "Alex", lastName: "Valen" });
    assert.deepEqual(result, NAME_OK);
    assert.equal(api.requests.length, 3);
  });
});

test("no retry for a 400, and maxRetries 0 turns retries off", async () => {
  await withApi(() => ({ status: 400, json: { error: "Last name is required" } }), async (gvr, api) => {
    await assert.rejects(gvr.genderByName({ firstName: "Alex", lastName: "Valen" }), BadRequestError);
    assert.equal(api.requests.length, 1);
  });
  await withApi(() => ({ status: 503, json: { error: "busy" }, headers: { "retry-after": "0" } }), async (gvr, api) => {
    await assert.rejects(gvr.genderByName({ firstName: "Alex", lastName: "Valen" }, { maxRetries: 0 }), InternalServerError);
    assert.equal(api.requests.length, 1);
    await assert.rejects(gvr.genderByName({ firstName: "Alex", lastName: "Valen" }, { maxRetries: 1 }), InternalServerError);
    assert.equal(api.requests.length, 3);
  });
});

test("a dropped connection is retried, then reported as APIConnectionError", async () => {
  let calls = 0;
  const flaky = async (url, init) => {
    calls += 1;
    if (calls === 1) throw new TypeError("fetch failed", { cause: Object.assign(new Error("socket hang up"), { code: "ECONNRESET" }) });
    return fetch(url, init);
  };
  await withApi(() => ({ json: NAME_OK }), async (gvr) => {
    assert.deepEqual(await gvr.genderByName({ firstName: "Alex", lastName: "Valen" }), NAME_OK);
    assert.equal(calls, 2);
  }, { fetch: flaky });

  const api = await mockApi();
  const deadUrl = api.baseUrl;
  await api.close();
  const gvr = new GenderRecognition({ apiKey: KEY, baseUrl: deadUrl, maxRetries: 0 });
  const error = await gvr.genderByName({ firstName: "Alex", lastName: "Valen" }).catch((e) => e);
  assert.ok(error instanceof APIConnectionError && !(error instanceof APITimeoutError));
  assert.match(error.message, /^Could not reach http:\/\/127\.0\.0\.1:\d+: /);
});

test("a slow answer times out without a retry", async () => {
  await withApi(() => ({ json: NAME_OK, delay: 1500 }), async (gvr, api) => {
    const error = await gvr.genderByName({ firstName: "Alex", lastName: "Valen" }, { timeout: 150 }).catch((e) => e);
    assert.ok(error instanceof APITimeoutError && error instanceof APIConnectionError);
    assert.equal(error.message, "No response within 150 ms.");
    assert.equal(api.requests.length, 1);
  });
});

test("an AbortSignal cancels the request", async () => {
  await withApi(() => ({ json: NAME_OK, delay: 1500 }), async (gvr, api) => {
    const controller = new AbortController();
    setTimeout(() => controller.abort(), 100);
    const error = await gvr.genderByName({ firstName: "Alex", lastName: "Valen" }, { signal: controller.signal }).catch((e) => e);
    assert.equal(error.name, "AbortError");
    await assert.rejects(gvr.genderByName({ firstName: "Alex", lastName: "Valen" }, { signal: AbortSignal.abort() }), { name: "AbortError" });
    assert.equal(api.requests.length, 1);
  });
});

test("a success response that is not JSON is an APIError; an empty one is {}", async () => {
  await withApi(() => ({ text: "<html>ok</html>" }), async (gvr) => {
    const error = await gvr.genderByName({ firstName: "Alex", lastName: "Valen" }).catch((e) => e);
    assert.ok(error instanceof APIError);
    assert.equal(error.status, 200);
  });
  await withApi(() => ({ text: "" }), async (gvr) => {
    assert.deepEqual(await gvr.genderByName({ firstName: "Alex", lastName: "Valen" }), {});
  });
});

test("extra headers are sent but never replace the key; baseUrl may end with a slash", async () => {
  await withApi(() => ({ json: NAME_OK }), async (_, api) => {
    const gvr = new GenderRecognition({ apiKey: KEY, baseUrl: `${api.baseUrl}/`, headers: { "X-Trace": "abc", APIKEY: "other", "content-type": "text/plain", "user-agent": "my-app/2" } });
    await gvr.genderByName({ firstName: "Alex", lastName: "Valen" });
    await gvr.voiceAge(wavBytes());
    assert.equal(api.requests[0].path, "/v1/voice-gender-recognition/api/name");
    for (const request of api.requests) {
      assert.equal(request.headers.apikey, KEY);
      assert.equal(request.headers["x-trace"], "abc");
      assert.equal(request.headers["user-agent"], "my-app/2");
    }
    assert.equal(api.requests[0].headers["content-type"], "application/json");
    assert.match(api.requests[1].headers["content-type"], /^multipart\/form-data; boundary=/);
    assert.ok((await formOf(api.requests[1])).get("file") instanceof Blob);
  });
});

test("a Blob type that does not fit the endpoint gives way to the name and the bytes", async () => {
  await withApi(() => ({ json: { success: true } }), async (gvr, api) => {
    await gvr.validateCsv(new Blob(["firstName,lastName\nAlex,Valen\n"], { type: "application/vnd.ms-excel" }));
    await gvr.voiceAge(new Blob([wavBytes()], { type: "video/webm" }));
    await gvr.voiceAge({ data: new Blob([wavBytes()], { type: "video/mp4" }), filename: "clip.mp4" });
    await gvr.voiceAge(new Blob(["not audio"], { type: "video/quicktime" }));
    await gvr.voiceAge({ data: new Blob([wavBytes()], { type: "audio/x-wav" }), contentType: "video/mp4" });
    const files = await Promise.all(api.requests.map(async (r) => (await formOf(r)).get("file")));
    assert.deepEqual(files.map((f) => [f.name, f.type]), [
      ["names.csv", "text/csv"],
      ["audio.wav", "audio/wav"],
      ["clip.mp4", "audio/mp4"],
      ["audio", "video/quicktime"],
      ["audio", "video/mp4"],
    ]);
  });
});

test("redirects are not followed", async () => {
  await withApi(() => ({ status: 308, text: "", headers: { location: "https://elsewhere.example/v1" } }), async (gvr, api) => {
    const error = await gvr.genderByName({ firstName: "Alex", lastName: "Valen" }).catch((e) => e);
    assert.ok(error instanceof APIError);
    assert.equal(error.status, 308);
    assert.equal(error.message, "The API redirected to https://elsewhere.example/v1. Check baseUrl.");
    assert.equal(api.requests.length, 1);
  });
});

test("the name sent always ends in an extension the API accepts", async () => {
  await withApi(() => ({ json: { success: true } }), async (gvr, api) => {
    const wav = wavBytes();
    await gvr.voiceAge(wav, { filename: "voice.wave" });
    await gvr.voiceAge(wav, { filename: "upload.bin" });
    await gvr.voiceAge({ data: Buffer.from("OggS\0\0\0\0"), filename: "clip.oga" });
    await gvr.voiceAge(tempFile("call.2024", wav));
    await gvr.voiceAge(tempFile("video.MP4", Buffer.concat([Buffer.from([0, 0, 0, 0x20]), Buffer.from("ftypisom")])));
    await gvr.genderByImage(new Blob([JPEG], { type: "image/jpg" }));
    await gvr.genderByImage(JPEG, { filename: "photo.jfif" });
    await gvr.validateCsv(Buffer.from("ID3,lastName\nAlex,Valen\n"));
    await gvr.validateCsv(Buffer.from("firstName,lastName\n"), { filename: "people.txt" });
    const files = await Promise.all(api.requests.map(async (r) => (await formOf(r)).get("file")));
    assert.deepEqual(files.map((f) => [f.name, f.type]), [
      ["voice.wave.wav", "audio/wav"],
      ["upload.bin.wav", "audio/wav"],
      ["clip.oga.ogg", "audio/ogg"],
      ["call.2024.wav", "audio/wav"],
      ["video.MP4", "audio/mp4"],
      ["image.jpg", "image/jpeg"],
      ["photo.jfif.jpg", "image/jpeg"],
      ["names.csv", "text/csv"],
      ["people.txt.csv", "text/csv"],
    ]);
  });
});

test("file contents passed as a string are refused with a hint", async () => {
  await withApi(undefined, async (gvr, api) => {
    await assert.rejects(gvr.validateCsv("firstName,lastName\nAlex,Valen\n"), (error) => error instanceof TypeError && /file contents/.test(error.message));
    assert.equal(api.requests.length, 0);
  });
});

test("processCsv does not retry unless asked", async () => {
  await withApi(() => ({ status: 503, json: { error: "busy" }, headers: { "retry-after": "0" } }), async (gvr, api) => {
    const csv = Buffer.from("firstName,lastName\nAlex,Valen\n");
    await assert.rejects(gvr.processCsv(csv), InternalServerError);
    assert.equal(api.requests.length, 1);
    await assert.rejects(gvr.processCsv(csv, { responseFormat: "csv" }), InternalServerError);
    assert.equal(api.requests.length, 2);
    await assert.rejects(gvr.processCsv(csv, { maxRetries: 1 }), InternalServerError);
    assert.equal(api.requests.length, 4);
    await assert.rejects(gvr.validateCsv(csv), InternalServerError);
    assert.equal(api.requests.length, 7);
  }, { maxRetries: 2 });
});

test("Node's own 5-minute fetch limit is a timeout, not a retry", async () => {
  let calls = 0;
  const stalled = async () => {
    calls += 1;
    throw new TypeError("fetch failed", { cause: Object.assign(new Error("Headers Timeout Error"), { code: "UND_ERR_HEADERS_TIMEOUT" }) });
  };
  const gvr = new GenderRecognition({ apiKey: KEY, fetch: stalled, maxRetries: 2 });
  const error = await gvr.genderByName({ firstName: "Alex", lastName: "Valen" }).catch((e) => e);
  assert.ok(error instanceof APITimeoutError);
  assert.match(error.message, /5 minutes/);
  assert.equal(calls, 1);
});

test("a 403 from a proxy is not reported as a key problem", async () => {
  await withApi(() => ({ status: 403, text: "Forbidden" }), async (gvr) => {
    const error = await gvr.genderByName({ firstName: "Alex", lastName: "Valen" }).catch((e) => e);
    assert.ok(error instanceof BadRequestError && !(error instanceof AuthenticationError));
    assert.equal(error.status, 403);
  });
});
