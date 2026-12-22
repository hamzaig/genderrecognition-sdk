import { createServer } from "node:http";

// A local stand-in for the API. `handler(request, count)` returns
// { status, json | text, headers, delay } for each request it receives.
export async function mockApi(handler = () => ({ json: { success: true } })) {
  const requests = [];
  const server = createServer(async (req, res) => {
    res.on("error", () => {});
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const record = { method: req.method, path: req.url, headers: req.headers, body: Buffer.concat(chunks) };
    requests.push(record);
    const reply = (await handler(record, requests.length)) ?? {};
    if (reply.delay) await new Promise((resolve) => setTimeout(resolve, reply.delay));
    if (res.destroyed) return;
    const isJson = reply.json !== undefined;
    res.writeHead(reply.status ?? 200, { "content-type": isJson ? "application/json" : "text/plain", ...reply.headers });
    res.end(isJson ? JSON.stringify(reply.json) : (reply.text ?? ""));
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  return {
    baseUrl: `http://127.0.0.1:${server.address().port}`,
    requests,
    close: () =>
      new Promise((resolve) => {
        server.closeAllConnections?.();
        server.close(resolve);
      }),
  };
}

export function formOf(record) {
  return new Response(record.body, { headers: { "content-type": record.headers["content-type"] } }).formData();
}

export function jsonOf(record) {
  return JSON.parse(record.body.toString("utf8"));
}

// A valid 16 kHz mono WAV file with a few silent samples.
export function wavBytes() {
  const bytes = Buffer.alloc(52);
  bytes.write("RIFF", 0);
  bytes.writeUInt32LE(44, 4);
  bytes.write("WAVE", 8);
  bytes.write("fmt ", 12);
  bytes.writeUInt32LE(16, 16);
  bytes.writeUInt16LE(1, 20);
  bytes.writeUInt16LE(1, 22);
  bytes.writeUInt32LE(16000, 24);
  bytes.writeUInt32LE(32000, 28);
  bytes.writeUInt16LE(2, 32);
  bytes.writeUInt16LE(16, 34);
  bytes.write("data", 36);
  bytes.writeUInt32LE(8, 40);
  return bytes;
}

export const PNG = Buffer.from("89504e470d0a1a0a0000000d49484452", "hex");
export const JPEG = Buffer.from("ffd8ffe000104a46494600010100", "hex");
