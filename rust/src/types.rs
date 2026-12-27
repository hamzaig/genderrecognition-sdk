use serde::Deserialize;
use serde_json::{Map, Value};

/// Model for [`Client::gender_by_voice`](crate::Client::gender_by_voice).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum VoiceModel {
    /// The default model. 5 credits.
    #[default]
    V1,
    /// Whole-clip analysis. 5 credits.
    V2,
    /// Speaker-aware analysis for calls and interviews. 10 credits.
    V3,
}

/// Result of [`Client::account`](crate::Client::account).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct AccountResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Result of [`Client::gender_by_name`](crate::Client::gender_by_name).
///
/// As in every result here, a field the API leaves out takes its default
/// value (`false`, `0`, an empty string or `None`), and fields this version
/// does not know are kept in `extra`.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct GenderByNameResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key, as recorded when this request reserved its credits.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// Explanation when no estimate could be made.
    pub message: Option<String>,
    /// The name the estimate is for.
    pub name: String,
    /// `Male`, `Female`, `Unisex` or `unknown`.
    pub gender: String,
    /// 0–100.
    pub confidence: f64,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Result of [`Client::age_by_name`](crate::Client::age_by_name).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct AgeByNameResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key, as recorded when this request reserved its credits.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// Explanation when no estimate could be made.
    pub message: Option<String>,
    /// The name the estimate is for.
    pub name: String,
    /// Typical age in years associated with the name.
    pub age: f64,
    /// 0–100.
    pub confidence: f64,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Result of [`Client::ethnicity_by_name`](crate::Client::ethnicity_by_name).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct EthnicityByNameResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key, as recorded when this request reserved its credits.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// Explanation when no estimate could be made.
    pub message: Option<String>,
    /// The name the estimate is for.
    pub name: String,
    /// `None` when no estimate could be made.
    pub ethnicity: Option<String>,
    /// 0–100; 0 when there is no estimate.
    pub confidence: f64,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Result of [`Client::language_by_name`](crate::Client::language_by_name).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct LanguageByNameResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key, as recorded when this request reserved its credits.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// Explanation when no estimate could be made.
    pub message: Option<String>,
    /// The name the estimate is for.
    pub name: String,
    /// Language most associated with the name.
    pub language: String,
    /// 0–100.
    pub confidence: f64,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Result of [`Client::gender_by_voice`](crate::Client::gender_by_voice) and
/// [`Client::gender_by_voice_url`](crate::Client::gender_by_voice_url).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct GenderByVoiceResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key, as recorded when this request reserved its credits.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// Explanation when no estimate could be made, for example when no clear speech was found.
    pub message: Option<String>,
    /// `female`, `male`, or `unknown` (v2 and v3 models) when no clear speech was found.
    pub gender: String,
    /// 0–100. Not sent by the URL call.
    pub confidence: Option<f64>,
    /// A note the URL endpoint adds when a request was slow.
    pub info: Option<String>,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Result of [`Client::voice_age`](crate::Client::voice_age).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct VoiceAgeResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key, as recorded when this request reserved its credits.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// Explanation when no estimate could be made.
    pub message: Option<String>,
    /// Estimated age of the speaker in years.
    pub estimated_age_years: f64,
    /// 0–100.
    pub confidence: f64,
    /// Voice profile probabilities, 0–100: `male`, `female` and `child`.
    pub probabilities: Map<String, Value>,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Result of [`Client::deepfake_voice_detection`](crate::Client::deepfake_voice_detection).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct DeepfakeVoiceResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key, as recorded when this request reserved its credits.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// Explanation when no estimate could be made.
    pub message: Option<String>,
    /// `real` or `fake`.
    pub prediction: String,
    /// 0–100.
    pub confidence: Option<f64>,
    /// Probabilities, 0–100.
    pub probabilities: DeepfakeProbabilities,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Probabilities in a [`DeepfakeVoiceResult`], 0–100.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct DeepfakeProbabilities {
    /// Probability that the recording is a real voice.
    pub real: Option<f64>,
    /// Probability that the recording is AI-generated or cloned.
    pub fake: Option<f64>,
}

/// Result of [`Client::speech_emotion`](crate::Client::speech_emotion).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct SpeechEmotionResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key, as recorded when this request reserved its credits.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// Explanation when no estimate could be made.
    pub message: Option<String>,
    /// `angry`, `disgusted`, `fearful`, `happy`, `neutral`, `other`, `sad` or `surprised`.
    pub predicted_emotion: String,
    /// 0–100.
    pub confidence: f64,
    /// Score per emotion, 0–100.
    pub expressions: Map<String, Value>,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Result of [`Client::audio_quality`](crate::Client::audio_quality).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct AudioQualityResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key, as recorded when this request reserved its credits.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// Explanation when no estimate could be made.
    pub message: Option<String>,
    /// Overall perceptual quality, 0–100. `None` when no speech is detected.
    pub quality_score: Option<f64>,
    /// `excellent`, `good`, `fair` or `poor`. `None` when `quality_score` is `None`.
    pub quality_label: Option<String>,
    /// Predicted mean opinion score, 1–5 (higher is better). `None` when no speech is detected.
    pub mos_score: Option<f64>,
    /// Speech found in the file.
    pub speech: SpeechInfo,
    /// Background noise.
    pub noise: NoiseInfo,
    /// Loudness.
    pub volume: VolumeInfo,
    /// Clipping.
    pub clipping: ClippingInfo,
    /// The file itself.
    pub audio: AudioInfo,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Speech found in a recording.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct SpeechInfo {
    /// Whether speech was detected.
    pub detected: bool,
    /// Seconds of speech.
    pub duration: f64,
    /// Percentage of the file that is speech, 0–100.
    pub ratio: Option<f64>,
}

/// Background noise of a recording. Values are `None` when it can't be measured.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct NoiseInfo {
    /// `low`, `medium` or `high`.
    pub level: Option<String>,
    /// Signal-to-noise ratio in dB.
    pub snr_db: Option<f64>,
}

/// Loudness of a recording.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct VolumeInfo {
    /// Whether the recording is too quiet.
    pub too_quiet: bool,
    /// Loudness in dBFS; 0 is the loudest possible level.
    pub rms_dbfs: f64,
}

/// Clipping in a recording.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct ClippingInfo {
    /// Whether clipping was detected.
    pub detected: bool,
    /// Share of clipped samples.
    pub ratio: Option<f64>,
}

/// Technical facts about an audio file.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct AudioInfo {
    /// Length in seconds.
    pub duration: f64,
    /// Samples per second.
    pub sample_rate: f64,
    /// Number of channels, when the API sends it.
    pub channels: Option<f64>,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Result of [`Client::speaker_verification`](crate::Client::speaker_verification).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct SpeakerVerificationResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key, as recorded when this request reserved its credits.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// Explanation when no estimate could be made.
    pub message: Option<String>,
    /// Whether the two recordings are estimated to be the same speaker.
    pub same_speaker: bool,
    /// 0–100.
    pub similarity: f64,
    /// Similarity at or above which the recordings count as the same speaker.
    pub threshold: f64,
    /// The first recording.
    pub reference_audio: AudioInfo,
    /// The second recording.
    pub candidate_audio: AudioInfo,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Result of [`Client::gender_by_image`](crate::Client::gender_by_image).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct GenderByImageResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key, as recorded when this request reserved its credits.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// Explanation when no estimate could be made.
    pub message: Option<String>,
    /// One entry per face or person found.
    pub detections: Vec<ImageGenderDetection>,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// One face or person in a [`GenderByImageResult`].
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct ImageGenderDetection {
    /// `face` or `person`.
    pub category: String,
    /// `female` or `male`.
    pub gender: String,
    /// 0–100.
    pub probability: f64,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Result of [`Client::age_by_image`](crate::Client::age_by_image).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct AgeByImageResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key, as recorded when this request reserved its credits.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// Explanation when no estimate could be made.
    pub message: Option<String>,
    /// One entry per face or person found.
    pub detections: Vec<ImageAgeDetection>,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// One face or person in an [`AgeByImageResult`].
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct ImageAgeDetection {
    /// Apparent age in years.
    pub age: f64,
    /// Confidence of the detection, 0–100.
    pub probability: f64,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// Result of [`Client::validate_csv`](crate::Client::validate_csv).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct CsvValidationResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// A note from the API, when it sends one.
    pub message: Option<String>,
    /// What the API found in the file.
    #[serde(rename = "csvInfo")]
    pub csv_info: CsvInfo,
    /// The key's credits.
    #[serde(rename = "userInfo")]
    pub user_info: CsvUserInfo,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// The file described in a [`CsvValidationResult`].
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct CsvInfo {
    /// Data rows, header excluded.
    #[serde(rename = "rowCount")]
    pub row_count: i64,
    /// Column names.
    pub headers: Vec<String>,
    /// Up to the first five data rows.
    #[serde(rename = "sampleData")]
    pub sample_data: Vec<Map<String, Value>>,
}

/// The key's credits in a [`CsvValidationResult`].
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct CsvUserInfo {
    /// Credits left on the key.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: i64,
    /// Always `true` here: a file with too many rows is an `Error::QuotaExceeded` instead.
    #[serde(rename = "canProcess")]
    pub can_process: bool,
}

/// Result of [`Client::process_csv`](crate::Client::process_csv).
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct CsvProcessResult {
    /// Whether the API processed the request.
    pub success: bool,
    /// Credits left on the key.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: Option<i64>,
    /// A note from the API, when it sends one.
    pub message: Option<String>,
    /// One entry per row of the input.
    pub data: Vec<CsvRow>,
    /// Totals for the file.
    pub summary: CsvSummary,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

/// A row of the input plus the estimates.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct CsvRow {
    /// Set when the row could not be processed; the estimates are then `None`.
    pub error: Option<String>,
    /// Gender estimate.
    pub gender: Option<String>,
    /// 0–100.
    #[serde(rename = "genderProbability")]
    pub gender_probability: Option<f64>,
    /// Age estimate in years.
    pub age: Option<f64>,
    /// 0–100.
    #[serde(rename = "ageProbability")]
    pub age_probability: Option<f64>,
    /// Ethnicity estimate.
    pub ethnicity: Option<String>,
    /// 0–100.
    #[serde(rename = "ethnicityProbability")]
    pub ethnicity_probability: Option<f64>,
    /// Language estimate.
    pub language: Option<String>,
    /// 0–100.
    #[serde(rename = "languageProbability")]
    pub language_probability: Option<f64>,
    /// The row's own columns, under the names the file gave them (for example `firstName` or `first_name`).
    #[serde(flatten)]
    pub columns: Map<String, Value>,
}

/// Totals in a [`CsvProcessResult`].
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(default)]
pub struct CsvSummary {
    /// Rows in the file.
    #[serde(rename = "totalRows")]
    pub total_rows: i64,
    /// Rows that were processed.
    #[serde(rename = "processedRows")]
    pub processed_rows: i64,
    /// Credits left on the key.
    #[serde(rename = "remainingRequests")]
    pub remaining_requests: i64,
    /// Fields the API sent that this version does not know.
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}
