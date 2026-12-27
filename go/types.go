package genderrecognition

import "encoding/json"

// ResultBase holds the fields most successful responses share. The API may
// add fields over time: unknown fields are ignored by the typed fields and
// stay available in Raw.
type ResultBase struct {
	Success bool `json:"success"`
	// RemainingRequests is what is left on the key, as recorded when this
	// request reserved its quota. Nil when the API did not send it.
	RemainingRequests *int `json:"remainingRequests,omitempty"`
	// Message explains why no estimate could be made, for example when no
	// clear speech was found.
	Message string `json:"message,omitempty"`
	// Raw is the response body exactly as the API sent it.
	Raw json.RawMessage `json:"-"`
}

func (r *ResultBase) setRaw(data []byte) { r.Raw = append(json.RawMessage(nil), data...) }

// Name is the input of the name calls.
type Name struct {
	// FirstName is the given name, for example "Alex". Required.
	FirstName string
	// LastName is the family name, for example "Morgan". Required by every
	// name call except GenderByName.
	LastName string
}

// AccountResult is the answer of Account. RemainingRequests is the credits
// left on the key.
type AccountResult struct {
	ResultBase
}

// GenderByNameResult is the answer of GenderByName.
type GenderByNameResult struct {
	ResultBase
	Name string `json:"name"`
	// Gender is "Male", "Female", "Unisex" or "unknown".
	Gender string `json:"gender"`
	// Confidence is 0–100.
	Confidence float64 `json:"confidence"`
}

// AgeByNameResult is the answer of AgeByName.
type AgeByNameResult struct {
	ResultBase
	Name string `json:"name"`
	// Age is the typical age in years associated with the name.
	Age float64 `json:"age"`
	// Confidence is 0–100.
	Confidence float64 `json:"confidence"`
}

// EthnicityByNameResult is the answer of EthnicityByName.
type EthnicityByNameResult struct {
	ResultBase
	Name string `json:"name"`
	// Ethnicity is nil when no estimate could be made.
	Ethnicity *string `json:"ethnicity"`
	// Confidence is 0–100; 0 when there is no estimate.
	Confidence float64 `json:"confidence"`
}

// LanguageByNameResult is the answer of LanguageByName.
type LanguageByNameResult struct {
	ResultBase
	Name     string `json:"name"`
	Language string `json:"language"`
	// Confidence is 0–100.
	Confidence float64 `json:"confidence"`
}

// GenderByVoiceResult is the answer of GenderByVoice and GenderByVoiceURL.
type GenderByVoiceResult struct {
	ResultBase
	// Gender is "female", "male" or "unknown". "unknown" (v2 and v3 models)
	// means no clear speech was found.
	Gender string `json:"gender"`
	// Confidence is 0–100. Nil for GenderByVoiceURL, which does not send it.
	Confidence *float64 `json:"confidence,omitempty"`
	// Info is a note the URL endpoint adds when a request was slow.
	Info string `json:"info,omitempty"`
}

// VoiceAgeResult is the answer of VoiceAge.
type VoiceAgeResult struct {
	ResultBase
	EstimatedAgeYears float64 `json:"estimated_age_years"`
	// Confidence is 0–100.
	Confidence float64 `json:"confidence"`
	// Probabilities holds the voice profile probabilities, 0–100, under the
	// keys "male", "female" and "child".
	Probabilities map[string]float64 `json:"probabilities"`
}

// DeepfakeVoiceResult is the answer of DeepfakeVoiceDetection.
type DeepfakeVoiceResult struct {
	ResultBase
	// Prediction is "real" or "fake".
	Prediction string `json:"prediction"`
	// Confidence is 0–100. Nil when the API did not send it.
	Confidence *float64 `json:"confidence,omitempty"`
	// Probabilities holds the keys "real" and "fake" when the API sends them.
	Probabilities map[string]float64 `json:"probabilities"`
}

// SpeechEmotionResult is the answer of SpeechEmotion.
type SpeechEmotionResult struct {
	ResultBase
	// PredictedEmotion is one of "angry", "disgusted", "fearful", "happy",
	// "neutral", "other", "sad" and "surprised".
	PredictedEmotion string `json:"predicted_emotion"`
	// Confidence is 0–100.
	Confidence float64 `json:"confidence"`
	// Expressions is the score per emotion, 0–100.
	Expressions map[string]float64 `json:"expressions"`
}

// AudioQualityResult is the answer of AudioQuality.
type AudioQualityResult struct {
	ResultBase
	// QualityScore is the overall perceptual quality, 0–100. Nil when no
	// speech is detected.
	QualityScore *float64 `json:"quality_score"`
	// QualityLabel is "excellent", "good", "fair" or "poor". Nil when
	// QualityScore is nil.
	QualityLabel *string `json:"quality_label"`
	// MOSScore is the predicted mean opinion score, 1–5 (higher is better).
	// Nil when no speech is detected.
	MOSScore *float64             `json:"mos_score"`
	Speech   AudioQualitySpeech   `json:"speech"`
	Noise    AudioQualityNoise    `json:"noise"`
	Volume   AudioQualityVolume   `json:"volume"`
	Clipping AudioQualityClipping `json:"clipping"`
	Audio    AudioQualityAudio    `json:"audio"`
}

// AudioQualitySpeech describes the speech found in a recording.
type AudioQualitySpeech struct {
	Detected bool    `json:"detected"`
	Duration float64 `json:"duration"`
	// Ratio is the percentage of the file that is speech, 0–100.
	Ratio *float64 `json:"ratio"`
}

// AudioQualityNoise describes the background noise. Its fields are nil when
// the noise cannot be measured.
type AudioQualityNoise struct {
	// Level is "low", "medium" or "high".
	Level *string  `json:"level"`
	SNRdB *float64 `json:"snr_db"`
}

// AudioQualityVolume describes the loudness of a recording.
type AudioQualityVolume struct {
	TooQuiet bool `json:"too_quiet"`
	// RMSdBFS is the loudness in dBFS; 0 is the loudest possible level.
	RMSdBFS float64 `json:"rms_dbfs"`
}

// AudioQualityClipping describes clipping in a recording.
type AudioQualityClipping struct {
	Detected bool     `json:"detected"`
	Ratio    *float64 `json:"ratio"`
}

// AudioQualityAudio describes the audio file itself.
type AudioQualityAudio struct {
	Duration   float64 `json:"duration"`
	SampleRate float64 `json:"sample_rate"`
	Channels   float64 `json:"channels"`
}

// AudioInfo describes one of the recordings of a speaker verification.
type AudioInfo struct {
	Duration   float64 `json:"duration"`
	SampleRate float64 `json:"sample_rate"`
}

// SpeakerVerificationResult is the answer of SpeakerVerification.
type SpeakerVerificationResult struct {
	ResultBase
	SameSpeaker bool `json:"same_speaker"`
	// Similarity is 0–100.
	Similarity float64 `json:"similarity"`
	// Threshold is the similarity at or above which the recordings count as
	// the same speaker.
	Threshold      float64   `json:"threshold"`
	ReferenceAudio AudioInfo `json:"reference_audio"`
	CandidateAudio AudioInfo `json:"candidate_audio"`
}

// ImageGenderDetection is one face or person found by GenderByImage.
type ImageGenderDetection struct {
	// Category is "face" or "person".
	Category string `json:"category"`
	// Gender is "female" or "male".
	Gender string `json:"gender"`
	// Probability is 0–100.
	Probability float64 `json:"probability"`
}

// GenderByImageResult is the answer of GenderByImage.
type GenderByImageResult struct {
	ResultBase
	Detections []ImageGenderDetection `json:"detections"`
}

// ImageAgeDetection is one face or person found by AgeByImage.
type ImageAgeDetection struct {
	// Age is the apparent age in years.
	Age float64 `json:"age"`
	// Probability is the confidence of the detection, 0–100.
	Probability float64 `json:"probability"`
}

// AgeByImageResult is the answer of AgeByImage.
type AgeByImageResult struct {
	ResultBase
	Detections []ImageAgeDetection `json:"detections"`
}

// CSVInfo describes a validated CSV file.
type CSVInfo struct {
	// RowCount is the number of data rows, header excluded.
	RowCount int      `json:"rowCount"`
	Headers  []string `json:"headers"`
	// SampleData holds up to the first five data rows.
	SampleData []map[string]any `json:"sampleData"`
}

// CSVUserInfo is the quota part of a CSV validation.
type CSVUserInfo struct {
	RemainingRequests int `json:"remainingRequests"`
	// CanProcess is always true here: a file with too many rows is a
	// QuotaExceededError instead.
	CanProcess bool `json:"canProcess"`
}

// CSVValidationResult is the answer of ValidateCSV.
type CSVValidationResult struct {
	ResultBase
	CSVInfo  CSVInfo     `json:"csvInfo"`
	UserInfo CSVUserInfo `json:"userInfo"`
}

// CSVRow is a row of the input, with its own column names, plus the
// estimates: "gender", "age", "ethnicity" and "language", each with a
// "…Probability" value. A row that could not be processed has an "error"
// value, and its estimates are nil.
type CSVRow map[string]any

// CSVSummary is the summary of a processed CSV file.
type CSVSummary struct {
	TotalRows         int `json:"totalRows"`
	ProcessedRows     int `json:"processedRows"`
	RemainingRequests int `json:"remainingRequests"`
}

// CSVProcessResult is the answer of ProcessCSV.
type CSVProcessResult struct {
	ResultBase
	Data    []CSVRow   `json:"data"`
	Summary CSVSummary `json:"summary"`
}

// VoiceModel selects the model of GenderByVoice.
type VoiceModel string

const (
	// VoiceModelV1 is the default model. 5 credits.
	VoiceModelV1 VoiceModel = "v1"
	// VoiceModelV2 analyses the whole clip. 5 credits.
	VoiceModelV2 VoiceModel = "v2"
	// VoiceModelV3 is speaker-aware, for calls and interviews. 10 credits.
	VoiceModelV3 VoiceModel = "v3"
)
