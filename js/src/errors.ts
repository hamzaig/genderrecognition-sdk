/**
 * Base class of the errors this package throws for a failed API call. Wrong
 * arguments (a missing name, an unsupported model) throw a plain `TypeError`
 * before any request; a file that can't be read throws Node's own error.
 */
export class GenderRecognitionError extends Error {
  constructor(message: string, options?: { cause?: unknown }) {
    super(message, options);
    this.name = new.target.name;
  }
}

export interface APIErrorInit {
  code?: string;
  detailedMessage?: string;
  details?: Record<string, unknown>;
  suggestedAction?: string;
  body?: unknown;
  headers?: Headers;
}

/** The API answered with an HTTP error status. */
export class APIError extends GenderRecognitionError {
  /** HTTP status code. */
  readonly status: number;
  /** Machine-readable code when the API sends one, for example `RATE_LIMIT_EXCEEDED`. */
  readonly code: string | undefined;
  /** Extra explanation when the API sends one, for example the required and available requests. */
  readonly detailedMessage: string | undefined;
  /** Structured details when the API sends them, for example `{ limit, used, reset_date }`. */
  readonly details: Record<string, unknown> | undefined;
  /** What the API suggests doing next, when it says. */
  readonly suggestedAction: string | undefined;
  /** The response body: parsed JSON, or the raw text when it is not JSON. */
  readonly body: unknown;
  /** The response headers. */
  readonly headers: Headers | undefined;

  constructor(status: number, message: string, init: APIErrorInit = {}) {
    super(message);
    this.status = status;
    this.code = init.code;
    this.detailedMessage = init.detailedMessage;
    this.details = init.details;
    this.suggestedAction = init.suggestedAction;
    this.body = init.body;
    this.headers = init.headers;
  }
}

/** HTTP 400 and other 4xx: the request was not valid (missing name, unsupported file type…). */
export class BadRequestError extends APIError {}
/** HTTP 401: no API key or an invalid key. An older 404 "Invalid API key" answer is treated the same. */
export class AuthenticationError extends APIError {}
/** Not enough requests left on the key (HTTP 402, or 400 with `RATE_LIMIT_EXCEEDED`). */
export class QuotaExceededError extends APIError {}
/** HTTP 404: usually a wrong `baseUrl`. */
export class NotFoundError extends APIError {}
/** HTTP 429: too many requests in a short time. */
export class RateLimitError extends APIError {}
/** HTTP 5xx: the API could not process the request. */
export class InternalServerError extends APIError {}
/** The API could not be reached (DNS, refused or reset connection). */
export class APIConnectionError extends GenderRecognitionError {}
/** No complete answer within the timeout. */
export class APITimeoutError extends APIConnectionError {}

/** @internal Picks the error class and message for an HTTP error response. */
export function errorFromResponse(status: number, body: unknown, headers?: Headers): APIError {
  const { message, init } = describe(status, body);
  const full = { ...init, body, headers };
  if (status === 401 || (status === 404 && /invalid api key/i.test(message))) {
    return new AuthenticationError(status, message, full);
  }
  if (status === 402 || init.code === "RATE_LIMIT_EXCEEDED" || /insufficient remaining requests/i.test(message)) {
    return new QuotaExceededError(status, message, full);
  }
  if (status === 429) return new RateLimitError(status, message, full);
  if (status === 404) return new NotFoundError(status, message, full);
  if (status >= 500) return new InternalServerError(status, message, full);
  if (status >= 400) return new BadRequestError(status, message, full);
  return new APIError(status, message, full);
}

// The API sends either { "error": "text", "code": "…" } (the code is not always there) or
// { "error": { code, message, detailedMessage, details, suggested_action } }.
function describe(status: number, body: unknown): { message: string; init: APIErrorInit } {
  let message = `Request failed with HTTP ${status}`;
  const init: APIErrorInit = {};
  if (body && typeof body === "object") {
    const { error, message: topMessage, code } = body as { error?: unknown; message?: unknown; code?: unknown };
    if (typeof error === "string" && error.trim()) {
      message = error;
    } else if (error && typeof error === "object") {
      const detail = error as Record<string, unknown>;
      if (typeof detail.message === "string" && detail.message) message = detail.message;
      else if (typeof detail.code === "string" && detail.code) message = detail.code;
      if (typeof detail.code === "string") init.code = detail.code;
      if (typeof detail.detailedMessage === "string") init.detailedMessage = detail.detailedMessage;
      if (detail.details && typeof detail.details === "object") init.details = detail.details as Record<string, unknown>;
      if (typeof detail.suggested_action === "string") init.suggestedAction = detail.suggested_action;
    } else if (typeof topMessage === "string" && topMessage.trim()) {
      message = topMessage;
    }
    if (init.code === undefined && typeof code === "string") init.code = code;
  } else if (typeof body === "string") {
    const text = body.trim();
    if (text && text.length <= 300 && !text.startsWith("<")) message = `${message}: ${text}`;
  }
  return { message, init };
}
