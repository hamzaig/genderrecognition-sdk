import { checkRetries, checkTimeout, send, type Core, type FetchFunction, type RequestBody, type RequestOptions } from "./core.js";
import { GenderRecognitionError } from "./errors.js";
import { isFileObject, toUpload, type FileInput, type FileObject, type UploadKind } from "./files.js";
import type {
  AccountResult,
  AgeByImageResult,
  AgeByNameResult,
  AudioQualityResult,
  CsvProcessResult,
  CsvValidationResult,
  DeepfakeVoiceResult,
  EthnicityByNameResult,
  FileRequestOptions,
  GenderByImageResult,
  GenderByNameResult,
  GenderByVoiceOptions,
  GenderByVoiceResult,
  LanguageByNameResult,
  NameInput,
  GenderNameInput,
  ProcessCsvOptions,
  SpeakerVerificationResult,
  SpeechEmotionResult,
  VoiceAgeResult,
} from "./types.js";

export const DEFAULT_BASE_URL = "https://api.genderrecognition.com";
/** Environment variable read when no `apiKey` option is given. */
export const API_KEY_ENV = "GENDERRECOGNITION_API_KEY";

export interface ClientOptions {
  /** Your API key. Defaults to the `GENDERRECOGNITION_API_KEY` environment variable. */
  apiKey?: string;
  /** Defaults to `https://api.genderrecognition.com`. */
  baseUrl?: string;
  /** Milliseconds to wait for each attempt. Default 300000 (5 minutes), which is also the longest Node.js fetch waits. */
  timeout?: number;
  /** Retries after a connection error or HTTP 408, 429, 500, 502, 503, 504. Default 2. `processCsv` does not retry unless asked per call. */
  maxRetries?: number;
  /** A `fetch` to use instead of the global one, for example for a proxy or in tests. */
  fetch?: FetchFunction;
  /** Extra headers sent with every request. */
  headers?: Record<string, string>;
}

const VOICE_MODELS = ["v1", "v2", "v3"] as const;

interface Part {
  field: string;
  input: FileInput;
  kind: UploadKind;
}

/**
 * Client for the GenderRecognition.com API.
 *
 * ```ts
 * import { GenderRecognition } from "genderrecognition";
 *
 * const gvr = new GenderRecognition(); // reads GENDERRECOGNITION_API_KEY
 * const result = await gvr.genderByName({ firstName: "Alex", lastName: "Morgan" });
 * ```
 *
 * Results are model estimates, not facts about a person. Every call uses your
 * key's quota: one request unless the method says otherwise.
 */
export class GenderRecognition {
  readonly #core: Core;

  constructor(options: ClientOptions = {}) {
    const apiKey = (options.apiKey ?? readEnv(API_KEY_ENV) ?? "").trim();
    if (!apiKey) {
      throw new GenderRecognitionError(
        `Missing API key. Pass { apiKey } or set the ${API_KEY_ENV} environment variable. ` +
          "Get a free key at https://www.genderrecognition.com/key",
      );
    }
    const fetchFunction = options.fetch ?? (typeof fetch === "function" ? (url: string, init: RequestInit) => fetch(url, init) : undefined);
    if (!fetchFunction) throw new GenderRecognitionError("fetch is not available here. Use Node.js 18 or later, or pass { fetch }.");
    const baseUrl = (options.baseUrl || DEFAULT_BASE_URL).trim().replace(/\/+$/, "");
    if (!/^https?:\/\/[^/\s]+/i.test(baseUrl)) throw new TypeError("baseUrl must be an http or https URL.");
    this.#core = {
      apiKey,
      baseUrl,
      timeout: options.timeout === undefined ? 300_000 : checkTimeout(options.timeout),
      maxRetries: options.maxRetries === undefined ? 2 : checkRetries(options.maxRetries),
      fetch: fetchFunction,
      headers: { ...options.headers },
    };
  }

  // Names --------------------------------------------------------------------

  /**
   * Gender most often associated with a name. `lastName` is optional here (the other name
   * calls need it). A name cannot tell a person's gender identity.
   */
  async genderByName(name: GenderNameInput, options?: RequestOptions): Promise<GenderByNameResult> {
    return this.#json("/v1/voice-gender-recognition/api/name", nameBody(name, false), options);
  }

  /** Typical age associated with a first and last name: a rough statistical estimate, not a person's age. */
  async ageByName(name: NameInput, options?: RequestOptions): Promise<AgeByNameResult> {
    return this.#json("/v1/voice-gender-recognition/api/age", nameBody(name), options);
  }

  /** Ethnic-origin association of a name. Statistical only: never use it to classify or treat a person. */
  async ethnicityByName(name: NameInput, options?: RequestOptions): Promise<EthnicityByNameResult> {
    return this.#json("/v1/voice-gender-recognition/api/ethnicity", nameBody(name), options);
  }

  /** Language most associated with a first and last name. */
  async languageByName(name: NameInput, options?: RequestOptions): Promise<LanguageByNameResult> {
    return this.#json("/v1/voice-gender-recognition/api/language", nameBody(name), options);
  }

  // Voice ----------------------------------------------------------------------

  /**
   * Voice gender (female or male; v2 and v3 answer unknown when there is no
   * clear speech) from a recording. `model`: `v1` (default), `v2` whole-clip
   * analysis, or `v3` speaker-aware analysis for calls (uses 10 credits).
   */
  async genderByVoice(file: FileInput, options: GenderByVoiceOptions = {}): Promise<GenderByVoiceResult> {
    const model = options.model ?? "v1";
    if (!VOICE_MODELS.includes(model)) throw new TypeError(`model must be one of ${VOICE_MODELS.join(", ")}.`);
    const path = model === "v1" ? "/v1/voice-gender-recognition/api" : `/v1/voice-gender-recognition/api/${model}`;
    return this.#upload(path, [{ field: "file", input: named(file, options.filename), kind: "audio" }], options);
  }

  /**
   * Voice gender (v1 model) from a public http(s) audio URL. The API downloads
   * the file itself: up to 10 MB, 3 redirects and 20 seconds. The result has
   * `gender` but no `confidence`.
   */
  async genderByVoiceUrl(url: string | URL, options?: RequestOptions): Promise<GenderByVoiceResult> {
    const href = String(url ?? "").trim();
    if (!/^https?:\/\/\S+$/i.test(href)) throw new TypeError("url must be an http or https URL.");
    return this.#json("/v1/voice-gender-recognition/api/url", { url: href }, options);
  }

  /** Speaker's age in years from a recording, with female, male and child profile probabilities. Not an age verification. */
  async voiceAge(file: FileInput, options: FileRequestOptions = {}): Promise<VoiceAgeResult> {
    return this.#single("/v1/voice-age/api", file, "audio", options);
  }

  /** Whether a recording is likely real or AI-generated or cloned, with probabilities. A signal, not proof. */
  async deepfakeVoiceDetection(file: FileInput, options: FileRequestOptions = {}): Promise<DeepfakeVoiceResult> {
    return this.#single("/v1/deep-voice-fake/api", file, "audio", options);
  }

  /** Emotion expressed in a speech recording, with a score per emotion. */
  async speechEmotion(file: FileInput, options: FileRequestOptions = {}): Promise<SpeechEmotionResult> {
    return this.#single("/v1/speech-emotion/api", file, "audio", options);
  }

  /** Technical quality of a recording: speech, noise, loudness, clipping and an overall score. */
  async audioQuality(file: FileInput, options: FileRequestOptions = {}): Promise<AudioQualityResult> {
    return this.#single("/v1/audio/quality/api", file, "audio", options);
  }

  /** Whether two recordings are the same speaker, with a similarity score. */
  async speakerVerification(reference: FileInput, candidate: FileInput, options?: RequestOptions): Promise<SpeakerVerificationResult> {
    return this.#upload(
      "/v1/speaker-verification/api",
      [
        { field: "reference", input: reference, kind: "audio" },
        { field: "candidate", input: candidate, kind: "audio" },
      ],
      options,
    );
  }

  // Images ---------------------------------------------------------------------

  /** Male or female label with a score for each face or body in a photo (JPEG, PNG, WebP, BMP, GIF). */
  async genderByImage(file: FileInput, options: FileRequestOptions = {}): Promise<GenderByImageResult> {
    return this.#single("/v1/image-gender/api", file, "image", options);
  }

  /** Apparent age in years of each face or person in a photo. Not an age verification. */
  async ageByImage(file: FileInput, options: FileRequestOptions = {}): Promise<AgeByImageResult> {
    return this.#single("/v1/image-gender/api/age", file, "image", options);
  }

  // CSV ------------------------------------------------------------------------

  /**
   * Checks a CSV of names (columns firstName/first_name and lastName/last_name)
   * and returns its row count and headers. Uses no credits. Throws
   * `QuotaExceededError` when the key has fewer requests left than rows.
   */
  async validateCsv(file: FileInput, options: FileRequestOptions = {}): Promise<CsvValidationResult> {
    return this.#single("/v1/voice-gender-recognition/api/csv/validate", file, "csv", options);
  }

  /**
   * Gender, age, ethnicity and language for every row of a CSV of names. Uses
   * one request per row; a file with more rows than the key has left is refused.
   *
   * Rows are processed one after another, so a large file takes a while: keep
   * files small enough to finish within `timeout`. A retry would start the whole
   * file again from the first row, so this method does not retry unless you
   * pass `maxRetries`.
   */
  processCsv(file: FileInput, options: ProcessCsvOptions & { responseFormat: "csv" }): Promise<string>;
  processCsv(file: FileInput, options?: ProcessCsvOptions & { responseFormat?: "json" }): Promise<CsvProcessResult>;
  processCsv(file: FileInput, options: ProcessCsvOptions): Promise<CsvProcessResult | string>;
  async processCsv(file: FileInput, options: ProcessCsvOptions = {}): Promise<CsvProcessResult | string> {
    const format = options.responseFormat ?? "json";
    if (format !== "json" && format !== "csv") throw new TypeError('responseFormat must be "json" or "csv".');
    const parts = [{ field: "file", input: named(file, options.filename), kind: "csv" as const }];
    const request = { signal: options.signal, timeout: options.timeout, maxRetries: options.maxRetries ?? 0 };
    return this.#upload("/v1/voice-gender-recognition/api/csv", parts, request, format === "csv" ? { responseFormat: "csv" } : {}, format === "csv" ? "text" : "json");
  }

  // Account --------------------------------------------------------------------

  /** Checks your API key and returns the credits left. Uses no credits. */
  async account(options?: RequestOptions): Promise<AccountResult> {
    return send(this.#core, "/v1/account", null, options) as Promise<AccountResult>;
  }

  // Helpers --------------------------------------------------------------------

  #json<T>(path: string, json: unknown, options?: RequestOptions): Promise<T> {
    return send(this.#core, path, { json }, options) as Promise<T>;
  }

  #single<T>(path: string, file: FileInput, kind: UploadKind, options: FileRequestOptions): Promise<T> {
    return this.#upload(path, [{ field: "file", input: named(file, options.filename), kind }], options);
  }

  async #upload<T>(path: string, parts: Part[], options: RequestOptions = {}, fields: Record<string, string> = {}, as: "json" | "text" = "json"): Promise<T> {
    const uploads = await Promise.all(parts.map((part) => toUpload(part.input, part.kind, part.field)));
    const body: RequestBody = {
      form: () => {
        const form = new FormData();
        uploads.forEach((upload, index) => form.append(parts[index]!.field, upload.blob, upload.filename));
        for (const [key, value] of Object.entries(fields)) form.append(key, value);
        return form;
      },
    };
    return send(this.#core, path, body, options, as) as Promise<T>;
  }
}

function nameBody(name: GenderNameInput, needsLastName = true): GenderNameInput {
  if (!name || typeof name !== "object") throw new TypeError("Pass the name as { firstName, lastName }.");
  const firstName = typeof name.firstName === "string" ? name.firstName.trim() : "";
  const lastName = typeof name.lastName === "string" ? name.lastName.trim() : "";
  if (!firstName) throw new TypeError("firstName is required.");
  if (lastName) return { firstName, lastName };
  if (needsLastName) throw new TypeError("lastName is required: this call needs both names.");
  return { firstName };
}

function named(file: FileInput, filename: string | undefined): FileInput {
  if (!filename) return file;
  if (isFileObject(file)) return { ...file, filename };
  return { data: file as FileObject["data"], filename };
}

function readEnv(name: string): string | undefined {
  const env = (globalThis as { process?: { env?: Record<string, string | undefined> } }).process?.env;
  return env?.[name];
}
