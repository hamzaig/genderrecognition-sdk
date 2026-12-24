import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { createMcpHandler, TOOLS } from "../dist/esm/mcp.js";
import { VERSION } from "../dist/esm/index.js";

const fake = (calls) => new Proxy({}, { get: (_, method) => async (...args) => { calls.push([method, ...args]); return { ok: method, remainingRequests: 7 }; } });

test("initialize, ping and the tool list need no API key", async () => {
  const handle = createMcpHandler(() => { throw new Error("no key"); });
  const init = await handle({ jsonrpc: "2.0", id: 1, method: "initialize", params: { protocolVersion: "2025-03-26" } });
  assert.equal(init.result.protocolVersion, "2025-03-26");
  assert.equal(init.result.serverInfo.version, VERSION);
  assert.equal((await handle({ id: 2, method: "initialize", params: { protocolVersion: "1999-01-01" } })).result.protocolVersion, "2025-06-18");
  assert.deepEqual((await handle({ id: 3, method: "ping" })).result, {});
  assert.equal(await handle({ method: "notifications/initialized" }), undefined);
  const { tools } = (await handle({ id: 4, method: "tools/list" })).result;
  assert.equal(tools.length, 14);
  for (const tool of tools) {
    assert.match(tool.name, /^[a-z_]+$/);
    assert.equal(tool.inputSchema.type, "object");
    assert.ok(tool.description.length > 40, tool.name);
    assert.equal("run" in tool, false);
  }
  assert.equal((await handle({ id: 5, method: "nope" })).error.code, -32601);
});

test("each tool calls its client method with the given arguments", async () => {
  const calls = [];
  const handle = createMcpHandler(() => fake(calls));
  const call = (name, args) => handle({ id: 1, method: "tools/call", params: { name, arguments: args } });
  const ok = await call("gender_by_name", { firstName: "Maria" });
  assert.equal(JSON.parse(ok.result.content[0].text).remainingRequests, 7);
  await call("gender_by_voice", { file: "a.wav", model: "v3" });
  await call("gender_by_voice", { url: "https://example.com/a.wav" });
  await call("speaker_verification", { reference: "r.wav", candidate: "c.wav" });
  await call("process_csv", { file: "names.csv", responseFormat: "csv" });
  assert.deepEqual(calls, [
    ["genderByName", { firstName: "Maria" }],
    ["genderByVoice", "a.wav", { model: "v3" }],
    ["genderByVoiceUrl", "https://example.com/a.wav"],
    ["speakerVerification", "r.wav", "c.wav"],
    ["processCsv", "names.csv", { responseFormat: "csv" }],
  ]);
  for (const tool of TOOLS) {
    const args = Object.fromEntries(tool.inputSchema.required.map((key) => [key, "x"]));
    if (tool.name === "gender_by_voice") args.file = "x";
    assert.equal((await call(tool.name, args)).result.isError, undefined, tool.name);
  }
});

test("a missing argument, a missing key and an unknown tool are reported, not thrown", async () => {
  const handle = createMcpHandler(() => { throw new Error("Missing API key."); });
  const missingKey = await handle({ id: 1, method: "tools/call", params: { name: "voice_age", arguments: { file: "a.wav" } } });
  assert.equal(missingKey.result.isError, true);
  assert.match(missingKey.result.content[0].text, /Missing API key/);
  const missingArg = await createMcpHandler(() => fake([]))({ id: 2, method: "tools/call", params: { name: "age_by_name", arguments: { firstName: "A" } } });
  assert.match(missingArg.result.content[0].text, /lastName/);
  assert.equal((await handle({ id: 3, method: "tools/call", params: { name: "x" } })).error.code, -32602);
});

test("the command answers over stdin and stdout, one line per message", async () => {
  const child = spawn(process.execPath, [fileURLToPath(new URL("../dist/esm/mcp-cli.js", import.meta.url))], { env: { ...process.env, GENDERRECOGNITION_API_KEY: "" } });
  let out = "";
  child.stdout.on("data", (chunk) => { out += chunk; });
  child.stdin.write('{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}\n');
  child.stdin.write('{"jsonrpc":"2.0","method":"notifications/initialized"}\nnot json\n');
  child.stdin.write('{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"voice_age","arguments":{"file":"a.wav"}}}\n');
  child.stdin.end();
  await new Promise((resolve) => child.on("close", resolve));
  const lines = out.trim().split("\n").map((line) => JSON.parse(line));
  assert.equal(lines.length, 3);
  assert.equal(lines[0].result.serverInfo.name, "genderrecognition");
  assert.equal(lines[1].error.code, -32700);
  assert.match(lines[2].result.content[0].text, /Missing API key/);
});
