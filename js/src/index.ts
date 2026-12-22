import { GenderRecognition } from "./client.js";

export { GenderRecognition, DEFAULT_BASE_URL, API_KEY_ENV } from "./client.js";
export type { ClientOptions } from "./client.js";
export type { FetchFunction, RequestOptions } from "./core.js";
export {
  GenderRecognitionError,
  APIError,
  BadRequestError,
  AuthenticationError,
  QuotaExceededError,
  NotFoundError,
  RateLimitError,
  InternalServerError,
  APIConnectionError,
  APITimeoutError,
} from "./errors.js";
export type { APIErrorInit } from "./errors.js";
export type { BinaryData, FileInput, FileObject } from "./files.js";
export type * from "./types.js";
export { VERSION } from "./version.js";

export default GenderRecognition;
