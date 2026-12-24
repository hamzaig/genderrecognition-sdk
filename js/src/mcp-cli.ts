#!/usr/bin/env node
// `npx -y genderrecognition`: the local MCP server on stdin and stdout, one JSON message per line.
import { createInterface } from "node:readline";
import { GenderRecognition } from "./client.js";
import { createMcpHandler } from "./mcp.js";

let client: GenderRecognition | undefined;
const handle = createMcpHandler(() => (client ??= new GenderRecognition()));
const send = (message: object) => process.stdout.write(`${JSON.stringify(message)}\n`);

let pending = Promise.resolve();
createInterface({ input: process.stdin, crlfDelay: Infinity }).on("line", (line) => {
  if (!line.trim()) return;
  // Answers go out in the order the requests came in.
  pending = pending.then(async () => {
    let message: unknown;
    try {
      message = JSON.parse(line);
    } catch {
      send({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "Parse error" } });
      return;
    }
    const answer = await handle(message as object);
    if (answer) send(answer);
  });
});
