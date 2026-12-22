import { APIConnectionError, APIError, APITimeoutError, errorFromResponse } from "./errors.js";
import { VERSION } from "./version.js";

/** The `fetch` the client calls. Any function with the standard fetch signature works. */
export type FetchFunction = (url: string, init: RequestInit) => Promise<Response>;

/** @internal */
export interface Core {
  apiKey: string;
  baseUrl: string;
  timeout: number;
  maxRetries: number;
  fetch: FetchFunction;
  headers: Record<string, string>;
}

/** Per-request settings. */
export interface RequestOptions {
  /** Cancels the request. The promise rejects with the signal's reason. */
  signal?: AbortSignal;
  /** Milliseconds to wait for each attempt. Overrides the client's `timeout`. */
  timeout?: number;
  /** Retries after a connection error or HTTP 408, 429, 500, 502, 503, 504. Overrides the client's `maxRetries`. */
  maxRetries?: number;
}

/** @internal */
export type RequestBody = { json: unknown } | { form: () => FormData };

// Statuses that can pass by themselves. The API tries to refund the quota of a
// failed request, so a retry normally costs nothing extra; it is charged twice
// only when the first attempt finished after the connection broke.
const RETRY_STATUSES = new Set([408, 429, 500, 502, 503, 504]);

/** @internal Sends one API request, retrying where that can help. */
export async function send(core: Core, path: string, body: RequestBody, options: RequestOptions = {}, as: "json" | "text" = "json"): Promise<unknown> {
  const timeout = options.timeout ?? core.timeout;
  const maxRetries = options.maxRetries ?? core.maxRetries;
  for (let attempt = 0; ; attempt += 1) {
    const deadline = startDeadline(timeout, options.signal);
    // Header names are case-insensitive, so set them one by one: extra headers
    // may replace Accept and User-Agent, but never the key or the content type.
    const headers = new Headers({
      Accept: as === "json" ? "application/json" : "text/csv, application/json",
      "User-Agent": `genderrecognition-node/${VERSION}`,
    });
    for (const [name, value] of Object.entries(core.headers)) headers.set(name, value);
    headers.set("apiKey", core.apiKey);
    let payload: BodyInit;
    if ("json" in body) {
      headers.set("Content-Type", "application/json");
      payload = JSON.stringify(body.json);
    } else {
      headers.delete("Content-Type"); // fetch adds it, with the multipart boundary
      payload = body.form();
    }

    let response: Response;
    let text: string;
    try {
      // Redirects are not followed: fetch would resend a redirected POST as a GET without its body.
      response = await core.fetch(core.baseUrl + path, { method: "POST", headers, body: payload, signal: deadline.signal, redirect: "manual" });
      text = await response.text();
    } catch (error) {
      deadline.clear();
      if (options.signal?.aborted) throw options.signal.reason ?? error;
      if (deadline.timedOut()) throw new APITimeoutError(`No response within ${timeout} ms.`, { cause: error });
      if (attempt < maxRetries) {
        await wait(backoff(attempt), options.signal);
        continue;
      }
      throw new APIConnectionError(`Could not reach ${core.baseUrl}: ${describe(error)}`, { cause: error });
    }
    deadline.clear();

    if (response.ok) return as === "text" ? text : parseJson(response.status, text, response.headers);
    if (response.type === "opaqueredirect" || (response.status >= 300 && response.status < 400)) {
      const location = response.headers.get("location") ?? "another address";
      throw new APIError(response.status, `The API redirected to ${location}. Check baseUrl.`, { body: text, headers: response.headers });
    }
    if (attempt < maxRetries && RETRY_STATUSES.has(response.status)) {
      await wait(retryDelay(response.headers, attempt), options.signal);
      continue;
    }
    throw errorFromResponse(response.status, parseLoose(text), response.headers);
  }
}

function parseJson(status: number, text: string, headers: Headers): unknown {
  if (!text.trim()) return {};
  try {
    return JSON.parse(text);
  } catch {
    throw new APIError(status, "The API returned a response that is not JSON.", { body: text, headers });
  }
}

function parseLoose(text: string): unknown {
  try {
    return JSON.parse(text);
  } catch {
    return text;
  }
}

function describe(error: unknown): string {
  const cause = (error as { cause?: { code?: unknown; message?: unknown } })?.cause;
  const reason = typeof cause?.code === "string" ? cause.code : typeof cause?.message === "string" ? cause.message : "";
  const message = error instanceof Error ? error.message : String(error);
  return reason && !message.includes(reason) ? `${message} (${reason})` : message;
}

// One controller per attempt: aborts on the timeout or when the caller's signal aborts.
function startDeadline(timeout: number, outer: AbortSignal | undefined) {
  const controller = new AbortController();
  let timedOut = false;
  const timer = setTimeout(() => {
    timedOut = true;
    controller.abort(new APITimeoutError(`No response within ${timeout} ms.`));
  }, timeout);
  const onAbort = () => controller.abort(outer?.reason);
  if (outer?.aborted) onAbort();
  else outer?.addEventListener("abort", onAbort, { once: true });
  return {
    signal: controller.signal,
    timedOut: () => timedOut,
    clear: () => {
      clearTimeout(timer);
      outer?.removeEventListener("abort", onAbort);
    },
  };
}

function backoff(attempt: number): number {
  return Math.min(8000, 500 * 2 ** attempt) * (0.75 + Math.random() * 0.5);
}

function retryDelay(headers: Headers, attempt: number): number {
  const value = headers.get("retry-after");
  if (value) {
    const seconds = Number(value);
    const ms = Number.isFinite(seconds) ? seconds * 1000 : Date.parse(value) - Date.now();
    if (Number.isFinite(ms) && ms >= 0) return Math.min(ms, 60_000);
  }
  return backoff(attempt);
}

function wait(ms: number, signal: AbortSignal | undefined): Promise<void> {
  return new Promise((resolve, reject) => {
    if (signal?.aborted) return reject(signal.reason);
    const onAbort = () => {
      clearTimeout(timer);
      reject(signal?.reason);
    };
    const timer = setTimeout(() => {
      signal?.removeEventListener("abort", onAbort);
      resolve();
    }, ms);
    signal?.addEventListener("abort", onAbort, { once: true });
  });
}
