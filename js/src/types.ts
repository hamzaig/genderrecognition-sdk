import type { RequestOptions } from "./core.js";

/** A string that may also be another value than the listed ones. */
type Loose<T extends string> = T | (string & {});

/** Fields most successful responses share. The API may add fields over time. */
export interface ResultBase {
  success: boolean;
  /** Requests left on the key, as recorded when this request reserved its quota. */
  remainingRequests?: number;
  /** Explanation when no estimate could be made, for example when no clear speech was found. */
  message?: string;
  [field: string]: unknown;
}

export interface AccountResult extends ResultBase {
  /** Credits left on the key. */
  remainingRequests: number;
}

export interface NameInput {
  /** Given name, for example "Alex". */
  firstName: string;
  /** Family name, for example "Morgan". Required by the API. */
  lastName: string;
}

/** The name for `genderByName`, the one name call that works with a first name alone. */
export interface GenderNameInput {
  /** Given name, for example "Alex". */
  firstName: string;
  /** Family name, for example "Morgan". Optional. */
  lastName?: string;
}

export interface GenderByNameResult extends ResultBase {
  name: string;
  gender: Loose<"Male" | "Female" | "Unisex" | "unknown">;
  /** 0–100. */
  confidence: number;
}

export interface AgeByNameResult extends ResultBase {
  name: string;
  /** Typical age in years associated with the name. */
  age: number;
  /** 0–100. */
  confidence: number;
}

export interface EthnicityByNameResult extends ResultBase {
  name: string;
  /** `null` when no estimate could be made. */
  ethnicity: string | null;
  /** 0–100; 0 when there is no estimate. */
  confidence: number;
}

export interface LanguageByNameResult extends ResultBase {
  name: string;
  language: string;
  /** 0–100. */
  confidence: number;
}

export interface GenderByVoiceResult extends ResultBase {
  /** `unknown` (v2 and v3 models) means no clear speech was found. */
  gender: Loose<"female" | "male" | "unknown">;
  /** 0–100. Not sent by `genderByVoiceUrl()`. */
  confidence?: number;
  /** A note the URL endpoint adds when a request was slow. */
  info?: string;
}

export interface VoiceAgeResult extends ResultBase {
  estimated_age_years: number;
  /** 0–100. */
  confidence: number;
  /** Voice profile probabilities, 0–100. */
  probabilities: { male: number; female: number; child: number; [profile: string]: number };
}

export interface DeepfakeVoiceResult extends ResultBase {
  prediction: Loose<"real" | "fake">;
  /** 0–100. */
  confidence?: number;
  probabilities: { real?: number; fake?: number };
}

export interface SpeechEmotionResult extends ResultBase {
  predicted_emotion: Loose<"angry" | "disgusted" | "fearful" | "happy" | "neutral" | "other" | "sad" | "surprised">;
  /** 0–100. */
  confidence: number;
  /** Score per emotion, 0–100. */
  expressions: Record<string, number>;
}

export interface AudioQualityResult extends ResultBase {
  /** Overall perceptual quality, 0–100. `null` when no speech is detected. */
  quality_score: number | null;
  /** Bucket for `quality_score`. `null` when `quality_score` is `null`. */
  quality_label: Loose<"excellent" | "good" | "fair" | "poor"> | null;
  /** Predicted mean opinion score, 1–5 (higher is better). `null` when no speech is detected. */
  mos_score: number | null;
  /** `ratio` is the percentage of the file that is speech, 0–100. */
  speech: { detected: boolean; duration: number; ratio: number | null };
  /** `null` values when background noise can't be measured. */
  noise: { level: Loose<"low" | "medium" | "high"> | null; snr_db: number | null };
  /** `rms_dbfs` is loudness in dBFS; 0 is the loudest possible level. */
  volume: { too_quiet: boolean; rms_dbfs: number };
  clipping: { detected: boolean; ratio: number | null };
  audio: { duration: number; sample_rate: number; channels: number };
}

export interface AudioInfo {
  duration: number;
  sample_rate: number;
  [field: string]: unknown;
}

export interface SpeakerVerificationResult extends ResultBase {
  same_speaker: boolean;
  /** 0–100. */
  similarity: number;
  /** Similarity at or above which the recordings count as the same speaker. */
  threshold: number;
  reference_audio: AudioInfo;
  candidate_audio: AudioInfo;
}

export interface ImageGenderDetection {
  category: Loose<"face" | "person">;
  gender: Loose<"female" | "male">;
  /** 0–100. */
  probability: number;
  [field: string]: unknown;
}

export interface GenderByImageResult extends ResultBase {
  detections: ImageGenderDetection[];
}

export interface ImageAgeDetection {
  /** Apparent age in years. */
  age: number;
  /** Confidence of the detection, 0–100. */
  probability: number;
  [field: string]: unknown;
}

export interface AgeByImageResult extends ResultBase {
  detections: ImageAgeDetection[];
}

export interface CsvValidationResult extends ResultBase {
  csvInfo: {
    /** Data rows, header excluded. */
    rowCount: number;
    headers: string[];
    /** Up to the first five data rows. */
    sampleData: Record<string, string>[];
  };
  /** `canProcess` is always `true` here: a file with too many rows is a `QuotaExceededError` instead. */
  userInfo: { remainingRequests: number; canProcess: boolean };
}

/** A row of the input, with its own column names, plus the estimates. */
export interface CsvRow {
  firstName?: string;
  lastName?: string;
  first_name?: string;
  last_name?: string;
  /** Set when the row could not be processed; the estimates are then `null`. */
  error?: string;
  gender?: string | null;
  genderProbability?: number | null;
  age?: number | null;
  ageProbability?: number | null;
  ethnicity?: string | null;
  ethnicityProbability?: number | null;
  language?: string | null;
  languageProbability?: number | null;
  [column: string]: unknown;
}

export interface CsvProcessResult extends ResultBase {
  data: CsvRow[];
  summary: { totalRows: number; processedRows: number; remainingRequests: number; [field: string]: unknown };
}

/** Options for calls that upload one file. */
export interface FileRequestOptions extends RequestOptions {
  /** File name with extension to send, for example `call.wav`. Replaces the input's own name. */
  filename?: string;
}

export type VoiceModel = "v1" | "v2" | "v3";

export interface GenderByVoiceOptions extends FileRequestOptions {
  /**
   * `v1` (default, 1 request), `v2` whole-clip analysis (1 request), or
   * `v3` speaker-aware analysis for calls and interviews (10 credits).
   */
  model?: VoiceModel;
}

export interface ProcessCsvOptions extends FileRequestOptions {
  /** `json` (default) returns an object; `csv` returns the results as CSV text. */
  responseFormat?: "json" | "csv";
}
