// Checks the built SDK against the live API.
//
//   node scripts/smoke.mjs --auth-only          wrong-key checks only (uses no quota)
//   GENDERRECOGNITION_API_KEY=... node scripts/smoke.mjs [--audio a.wav] [--image p.jpg]
//
// With a key it calls the four name endpoints (4 requests), plus voice age,
// gender by voice (v1) and gender by image when files are given.
import { AuthenticationError, GenderRecognition } from "../dist/esm/index.js";

const args = process.argv.slice(2);
const option = (name) => {
  const index = args.indexOf(name);
  return index >= 0 ? args[index + 1] : undefined;
};
const baseUrl = option("--base-url");
let failures = 0;

async function check(label, run) {
  try {
    const result = await run();
    console.log(`ok   ${label}${result ? `: ${result}` : ""}`);
  } catch (error) {
    failures += 1;
    console.log(`FAIL ${label}: ${error?.name}: ${error?.message}`);
  }
}

const wrong = new GenderRecognition({ apiKey: "sdk-smoke-test-invalid-key", baseUrl, maxRetries: 0 });
for (const [label, call] of [
  ["wrong key, name endpoint", () => wrong.genderByName({ firstName: "Alex", lastName: "Morgan" })],
  ["wrong key, upload endpoint", () => wrong.voiceAge(new Uint8Array([82, 73, 70, 70, 0, 0, 0, 0, 87, 65, 86, 69]))],
]) {
  await check(label, async () => {
    const error = await call().then(() => null, (e) => e);
    if (!(error instanceof AuthenticationError)) throw new Error(`expected AuthenticationError, got ${error?.name ?? "a result"}`);
    return `${error.status} ${error.message}`;
  });
}

if (!args.includes("--auth-only")) {
  if (!process.env.GENDERRECOGNITION_API_KEY) {
    console.log("Set GENDERRECOGNITION_API_KEY to run the calls that use quota, or pass --auth-only.");
    process.exit(failures ? 1 : 0);
  }
  const gvr = new GenderRecognition({ baseUrl });
  const name = { firstName: "Alex", lastName: "Morgan" };
  await check("genderByName", async () => { const r = await gvr.genderByName(name); return `${r.gender} ${r.confidence}, ${r.remainingRequests} left`; });
  await check("ageByName", async () => { const r = await gvr.ageByName(name); return `${r.age} (${r.confidence})`; });
  await check("ethnicityByName", async () => { const r = await gvr.ethnicityByName(name); return `${r.ethnicity} (${r.confidence})`; });
  await check("languageByName", async () => { const r = await gvr.languageByName(name); return `${r.language} (${r.confidence})`; });
  const audio = option("--audio");
  if (audio) {
    await check("genderByVoice", async () => { const r = await gvr.genderByVoice(audio); return `${r.gender} ${r.confidence ?? ""}`; });
    await check("voiceAge", async () => { const r = await gvr.voiceAge(audio); return `${r.estimated_age_years} years`; });
  }
  const image = option("--image");
  if (image) await check("genderByImage", async () => { const r = await gvr.genderByImage(image); return `${r.detections.length} detection(s)`; });
}
process.exit(failures ? 1 : 0);
