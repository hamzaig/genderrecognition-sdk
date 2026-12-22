import assert from "node:assert/strict";
import { test } from "node:test";
import { sniff } from "../dist/esm/files.js";

const bytes = (...parts) => Buffer.concat(parts.map((p) => (typeof p === "string" ? Buffer.from(p, "latin1") : Buffer.from(p))));

test("file types are recognised from their first bytes", () => {
  const cases = [
    [bytes("RIFF", [0, 0, 0, 0], "WAVEfmt "), "audio", "audio/wav"],
    [bytes("RIFF", [0, 0, 0, 0], "WEBPVP8 "), "image", "image/webp"],
    [bytes("fLaC", [0, 0, 0, 34]), "audio", "audio/flac"],
    [bytes("OggS", [0, 2, 0, 0]), "audio", "audio/ogg"],
    [bytes("FORM", [0, 0, 0, 0], "AIFF"), "audio", "audio/aiff"],
    [bytes("#!AMR\n"), "audio", "audio/amr"],
    [bytes("ID3", [4, 0, 0, 0]), "audio", "audio/mpeg"],
    [bytes([0xff, 0xfb, 0x90, 0x64]), "audio", "audio/mpeg"],
    [bytes([0xff, 0xf3, 0x84, 0x64]), "audio", "audio/mpeg"],
    [bytes([0xff, 0xf1, 0x50, 0x80]), "audio", "audio/aac"],
    [bytes([0x1a, 0x45, 0xdf, 0xa3, 0x9f]), "audio", "audio/webm"],
    [bytes([0x30, 0x26, 0xb2, 0x75, 0x8e, 0x66, 0xcf, 0x11]), "audio", "audio/x-ms-wma"],
    [bytes([0x30, 0x26, 0xb2, 0x75, 0x8e, 0x66, 0xcf, 0x11]), "image", undefined],
    [bytes([0, 0, 0, 0x20], "ftypM4A "), "audio", "audio/mp4"],
    [bytes([0, 0, 0, 0x20], "ftypheic"), "image", undefined],
    [bytes([0xff, 0xd8, 0xff, 0xe0]), "image", "image/jpeg"],
    [bytes([0x89], "PNG\r\n"), "image", "image/png"],
    [bytes("GIF89a"), "image", "image/gif"],
    [bytes("BM", [0x36, 0, 0, 0]), "image", "image/bmp"],
    [bytes("BM", [0x36, 0, 0, 0]), "audio", undefined],
    [bytes("abc"), "audio", undefined],
    [bytes("hello world"), "audio", undefined],
  ];
  for (const [data, kind, type] of cases) assert.equal(sniff(new Uint8Array(data), kind), type, `${data.toString("hex")} as ${kind}`);
});
