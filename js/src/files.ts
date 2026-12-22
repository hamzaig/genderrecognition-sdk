/** Bytes of a file: a Blob or File, a Buffer, a typed array, an ArrayBuffer or a stream of bytes. */
export type BinaryData =
  | Blob
  | ArrayBuffer
  | ArrayBufferView
  | ReadableStream<Uint8Array>
  | AsyncIterable<Uint8Array>;

/** A file with an explicit name or content type. */
export interface FileObject {
  /** The bytes, or a local file path (Node.js). */
  data: BinaryData | string | URL;
  /** File name with extension, for example `call.wav`. The API checks the type by MIME type or extension. */
  filename?: string;
  /** MIME type, for example `audio/wav`. Worked out from the name or the bytes when left out. */
  contentType?: string;
}

/**
 * A file to upload: a local path (Node.js), a `file:` URL, bytes, a Blob or
 * File, a stream (for example `fs.createReadStream()`), or a {@link FileObject}.
 * Web URLs are not downloaded: use `genderByVoiceUrl()` for audio links, or
 * fetch the file yourself.
 */
export type FileInput = string | URL | BinaryData | FileObject;

/** @internal */
export type UploadKind = "audio" | "image" | "csv";

/** @internal */
export interface Upload {
  blob: Blob;
  filename: string;
}

const TYPE_BY_EXTENSION: Record<string, string> = {
  wav: "audio/wav", wave: "audio/wav", mp3: "audio/mpeg", m4a: "audio/mp4", mp4: "audio/mp4",
  aac: "audio/aac", flac: "audio/flac", ogg: "audio/ogg", oga: "audio/ogg", opus: "audio/opus",
  webm: "audio/webm", weba: "audio/webm", wma: "audio/x-ms-wma", amr: "audio/amr", "3gp": "audio/3gpp",
  aif: "audio/aiff", aiff: "audio/aiff", au: "audio/basic", mka: "audio/x-matroska",
  jpg: "image/jpeg", jpeg: "image/jpeg", png: "image/png", webp: "image/webp", bmp: "image/bmp",
  gif: "image/gif", csv: "text/csv",
};

const EXTENSION_BY_TYPE: Record<string, string> = {
  "audio/wav": "wav", "audio/wave": "wav", "audio/x-wav": "wav", "audio/mpeg": "mp3", "audio/mp3": "mp3",
  "audio/mp4": "m4a", "audio/m4a": "m4a", "audio/x-m4a": "m4a", "audio/aac": "aac", "audio/flac": "flac",
  "audio/x-flac": "flac", "audio/ogg": "ogg", "audio/opus": "opus", "audio/webm": "webm",
  "audio/x-ms-wma": "wma", "audio/amr": "amr", "audio/3gpp": "3gp", "audio/aiff": "aiff",
  "audio/x-aiff": "aiff", "audio/basic": "au", "audio/x-matroska": "mka",
  "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "image/bmp": "bmp", "image/gif": "gif",
  "text/csv": "csv",
};

const DEFAULT_NAME: Record<UploadKind, string> = { audio: "audio", image: "image", csv: "names" };

// Extensions the API accepts. Most voice endpoints check the extension itself,
// whatever the MIME type says, so the name sent must end in one of these.
const ALLOWED_EXTENSIONS: Record<UploadKind, ReadonlySet<string>> = {
  audio: new Set([
    "wav", "mp3", "m4a", "flac", "ogg", "webm", "aac", "opus", "wma", "amr", "3gp", "aiff", "aif", "au", "wv", "ra",
    "ram", "ac3", "mka", "spx", "mid", "midi", "ape", "tta", "shn", "tak", "dsd", "dsf", "dff", "mp4",
  ]),
  image: new Set(["jpg", "jpeg", "png", "webp", "bmp", "gif"]),
  csv: new Set(["csv"]),
};

/** @internal Reads any {@link FileInput} into a Blob with a name and content type the API accepts. */
export async function toUpload(input: FileInput, kind: UploadKind, field: string): Promise<Upload> {
  let filename: string | undefined;
  let contentType: string | undefined;
  let data: unknown = input;
  if (isFileObject(input)) {
    filename = input.filename;
    contentType = input.contentType;
    data = input.data;
  }

  let bytes: Uint8Array<ArrayBuffer> | undefined;
  let blob: Blob | undefined;
  let blobType: string | undefined;
  if (typeof data === "string" || data instanceof URL) {
    const file = await readLocalFile(data, field);
    bytes = file.bytes;
    filename ??= file.name;
  } else if (isBlob(data)) {
    blob = data;
    filename ??= nameOf(data);
    const type = data.type.split(";")[0]?.trim().toLowerCase();
    if (type && type !== "application/octet-stream") blobType = type;
  } else if (data instanceof ArrayBuffer) {
    bytes = new Uint8Array(data.slice(0));
  } else if (ArrayBuffer.isView(data)) {
    bytes = copy(new Uint8Array(data.buffer, data.byteOffset, data.byteLength));
  } else if (isReadableStream(data) || isAsyncIterable(data)) {
    // fs.createReadStream() keeps its path: use the file's name, as for a path.
    const path = (data as { path?: unknown }).path;
    if (typeof path === "string" && path) filename ??= baseName(path);
    bytes = await collect(data, field);
  } else {
    throw new TypeError(`${field} must be a file path, Blob, File, Buffer, Uint8Array, ArrayBuffer or stream.`);
  }

  // A Blob's own type counts when it is one the API knows for this endpoint.
  // Others (a browser labels an .mp4 or .webm recording video/*, some servers
  // send image/jpg) give way to the file name and the first bytes.
  contentType ??=
    (blobType && fits(blobType, kind) ? blobType : undefined) ??
    typeFromName(filename) ??
    (kind === "csv" ? "text/csv" : sniff(bytes ?? (await head(blob!)), kind)) ??
    blobType ??
    "application/octet-stream";
  const name = withExtension(filename?.trim() || DEFAULT_NAME[kind], contentType, kind);
  const out = blob ? (blob.type === contentType ? blob : blob.slice(0, blob.size, contentType)) : new Blob([bytes!], { type: contentType });
  return { blob: out, filename: name };
}

/** @internal */
export function isFileObject(value: unknown): value is FileObject {
  return !!value && typeof value === "object" && "data" in value && !isBlob(value) && !ArrayBuffer.isView(value);
}

function fits(type: string, kind: UploadKind): boolean {
  if (kind === "csv") return type === "text/csv";
  return type.startsWith(`${kind}/`) && EXTENSION_BY_TYPE[type] !== undefined;
}

function isBlob(value: unknown): value is Blob {
  return typeof Blob !== "undefined" && value instanceof Blob;
}

function isReadableStream(value: unknown): value is ReadableStream<Uint8Array> {
  return !!value && typeof (value as ReadableStream).getReader === "function";
}

function isAsyncIterable(value: unknown): value is AsyncIterable<Uint8Array> {
  return !!value && typeof (value as AsyncIterable<Uint8Array>)[Symbol.asyncIterator] === "function";
}

function nameOf(blob: Blob): string | undefined {
  const name = (blob as { name?: unknown }).name;
  return typeof name === "string" && name ? baseName(name) : undefined;
}

function baseName(path: string): string {
  return path.split(/[\\/]/).pop() ?? path;
}

function copy(view: Uint8Array): Uint8Array<ArrayBuffer> {
  const out = new Uint8Array(view.byteLength);
  out.set(view);
  return out;
}

async function readLocalFile(source: string | URL, field: string): Promise<{ bytes: Uint8Array<ArrayBuffer>; name: string }> {
  const text = typeof source === "string" ? source : source.href;
  if (typeof source === "string" && /[\r\n]/.test(source)) {
    throw new TypeError(`${field} looks like file contents, but a string is read as a file path. Pass the contents as bytes, for example Buffer.from(text).`);
  }
  if (/^https?:\/\//i.test(text)) {
    throw new TypeError(
      `${field} is a web URL (${text}). Pass a local file path, a Blob or bytes. ` +
        "For an audio link use genderByVoiceUrl(); for other files download them first, " +
        "for example: await (await fetch(url)).blob()",
    );
  }
  const location = typeof source === "string" && /^file:/i.test(source) ? new URL(source) : source;
  if (location instanceof URL && location.protocol !== "file:") {
    throw new TypeError(`${field} must be a local file path or a file: URL.`);
  }
  let fs: typeof import("node:fs/promises");
  try {
    fs = await import("node:fs/promises");
  } catch {
    throw new TypeError(`File paths work in Node.js only. Pass ${field} as a Blob or bytes.`);
  }
  const data = await fs.readFile(location);
  const path = location instanceof URL ? decodeURIComponent(location.pathname) : location;
  return { bytes: copy(data), name: baseName(path) };
}

async function collect(stream: ReadableStream<Uint8Array> | AsyncIterable<Uint8Array>, field: string): Promise<Uint8Array<ArrayBuffer>> {
  const chunks: Uint8Array[] = [];
  let size = 0;
  const add = (chunk: unknown) => {
    const piece = typeof chunk === "string" ? new TextEncoder().encode(chunk) : chunk;
    if (!(piece instanceof Uint8Array)) throw new TypeError(`${field} stream must yield bytes.`);
    chunks.push(piece);
    size += piece.byteLength;
  };
  if (isReadableStream(stream)) {
    const reader = stream.getReader();
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      add(value);
    }
  } else {
    for await (const chunk of stream) add(chunk);
  }
  const out = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    out.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return out;
}

async function head(blob: Blob): Promise<Uint8Array> {
  return new Uint8Array(await blob.slice(0, 16).arrayBuffer());
}

function typeFromName(name: string | undefined): string | undefined {
  const match = /\.([a-z0-9]+)$/i.exec(name ?? "");
  return match ? TYPE_BY_EXTENSION[match[1]!.toLowerCase()] : undefined;
}

// A name that does not end in an extension the API accepts gets the one for
// its type added: "voice" and "voice.wave" become "voice.wav" and "voice.wave.wav".
function withExtension(name: string, type: string, kind: UploadKind): string {
  const current = /\.([a-z0-9]+)$/i.exec(name)?.[1]?.toLowerCase();
  if (current && ALLOWED_EXTENSIONS[kind].has(current)) return name;
  const extension = EXTENSION_BY_TYPE[type] ?? (kind === "csv" ? "csv" : undefined);
  return extension && ALLOWED_EXTENSIONS[kind].has(extension) ? `${name}.${extension}` : name;
}

const ascii = (bytes: Uint8Array, start: number, end: number) => String.fromCharCode(...bytes.subarray(start, end));

/** @internal Recognises common audio and image formats from their first bytes. */
export function sniff(bytes: Uint8Array, kind: UploadKind): string | undefined {
  if (bytes.length < 4) return undefined;
  const [b0, b1, b2] = [bytes[0]!, bytes[1]!, bytes[2]!];
  const tag = ascii(bytes, 0, 4);
  if (tag === "RIFF") {
    const form = ascii(bytes, 8, 12);
    if (form === "WAVE") return "audio/wav";
    if (form === "WEBP") return "image/webp";
    return undefined;
  }
  if (tag === "fLaC") return "audio/flac";
  if (tag === "OggS") return "audio/ogg";
  if (tag === "FORM" && ascii(bytes, 8, 11) === "AIF") return "audio/aiff";
  if (ascii(bytes, 0, 5) === "#!AMR") return "audio/amr";
  if (ascii(bytes, 0, 3) === "ID3") return "audio/mpeg";
  if (b0 === 0x1a && b1 === 0x45 && b2 === 0xdf && bytes[3] === 0xa3) return "audio/webm";
  if (b0 === 0x30 && b1 === 0x26 && b2 === 0xb2 && bytes[3] === 0x75) return kind === "audio" ? "audio/x-ms-wma" : undefined;
  if (ascii(bytes, 4, 8) === "ftyp") return kind === "audio" ? "audio/mp4" : undefined;
  if (b0 === 0xff && b1 === 0xd8 && b2 === 0xff) return "image/jpeg";
  if (b0 === 0x89 && tag.slice(1) === "PNG") return "image/png";
  if (ascii(bytes, 0, 4) === "GIF8") return "image/gif";
  if (b0 === 0xff && (b1 & 0xf6) === 0xf0) return "audio/aac";
  if (b0 === 0xff && (b1 & 0xe0) === 0xe0 && (b1 & 0x06) !== 0) return "audio/mpeg";
  if (kind === "image" && b0 === 0x42 && b1 === 0x4d) return "image/bmp";
  return undefined;
}
