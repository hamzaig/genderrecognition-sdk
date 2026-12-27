using System;
using System.Collections.Generic;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace GenderRecognition
{
    /// <summary>Fields most successful responses share. The API may add fields over time: those it adds are in <see cref="AdditionalFields"/>.</summary>
    public class ApiResult
    {
        /// <summary>Whether the request succeeded.</summary>
        [JsonPropertyName("success")]
        public bool Success { get; init; }

        /// <summary>Credits left on the key, as recorded when this request reserved its quota.</summary>
        [JsonPropertyName("remainingRequests")]
        public long? RemainingRequests { get; init; }

        /// <summary>Explanation when no estimate could be made, for example when no clear speech was found.</summary>
        [JsonPropertyName("message")]
        public string? Message { get; init; }

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>Result of the account check: <see cref="ApiResult.RemainingRequests"/> is the credits left on the key.</summary>
    public sealed class AccountResult : ApiResult
    {
    }

    /// <summary>Result of gender by name. An estimate, not a fact about a person.</summary>
    public sealed class GenderByNameResult : ApiResult
    {
        /// <summary>The name the estimate is for.</summary>
        [JsonPropertyName("name")]
        public string Name { get; init; } = "";

        /// <summary><c>Male</c>, <c>Female</c>, <c>Unisex</c> or <c>unknown</c>.</summary>
        [JsonPropertyName("gender")]
        public string Gender { get; init; } = "";

        /// <summary>0 to 100.</summary>
        [JsonPropertyName("confidence")]
        public double Confidence { get; init; }
    }

    /// <summary>Result of age by name. A rough statistical estimate, not a person's age.</summary>
    public sealed class AgeByNameResult : ApiResult
    {
        /// <summary>The name the estimate is for.</summary>
        [JsonPropertyName("name")]
        public string Name { get; init; } = "";

        /// <summary>Typical age in years associated with the name.</summary>
        [JsonPropertyName("age")]
        public double Age { get; init; }

        /// <summary>0 to 100.</summary>
        [JsonPropertyName("confidence")]
        public double Confidence { get; init; }
    }

    /// <summary>Result of ethnicity by name. A statistical association only.</summary>
    public sealed class EthnicityByNameResult : ApiResult
    {
        /// <summary>The name the estimate is for.</summary>
        [JsonPropertyName("name")]
        public string Name { get; init; } = "";

        /// <summary><c>null</c> when no estimate could be made.</summary>
        [JsonPropertyName("ethnicity")]
        public string? Ethnicity { get; init; }

        /// <summary>0 to 100; 0 when there is no estimate.</summary>
        [JsonPropertyName("confidence")]
        public double Confidence { get; init; }
    }

    /// <summary>Result of language by name.</summary>
    public sealed class LanguageByNameResult : ApiResult
    {
        /// <summary>The name the estimate is for.</summary>
        [JsonPropertyName("name")]
        public string Name { get; init; } = "";

        /// <summary>Language most associated with the name.</summary>
        [JsonPropertyName("language")]
        public string Language { get; init; } = "";

        /// <summary>0 to 100.</summary>
        [JsonPropertyName("confidence")]
        public double Confidence { get; init; }
    }

    /// <summary>Result of gender by voice. An estimate, not a fact about a person.</summary>
    public sealed class GenderByVoiceResult : ApiResult
    {
        /// <summary><c>female</c>, <c>male</c> or <c>unknown</c>. <c>unknown</c> (v2 and v3 models) means no clear speech was found.</summary>
        [JsonPropertyName("gender")]
        public string Gender { get; init; } = "";

        /// <summary>0 to 100. Not sent for an audio URL.</summary>
        [JsonPropertyName("confidence")]
        public double? Confidence { get; init; }

        /// <summary>A note the URL endpoint adds when a request was slow.</summary>
        [JsonPropertyName("info")]
        public string? Info { get; init; }
    }

    /// <summary>Voice profile probabilities, 0 to 100.</summary>
    public sealed class VoiceProfileProbabilities
    {
        /// <summary>Probability of a male voice profile.</summary>
        [JsonPropertyName("male")]
        public double Male { get; init; }

        /// <summary>Probability of a female voice profile.</summary>
        [JsonPropertyName("female")]
        public double Female { get; init; }

        /// <summary>Probability of a child voice profile.</summary>
        [JsonPropertyName("child")]
        public double Child { get; init; }

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>Result of voice age. An estimate, not an age verification.</summary>
    public sealed class VoiceAgeResult : ApiResult
    {
        /// <summary>Estimated age of the speaker in years.</summary>
        [JsonPropertyName("estimated_age_years")]
        public double EstimatedAgeYears { get; init; }

        /// <summary>0 to 100.</summary>
        [JsonPropertyName("confidence")]
        public double Confidence { get; init; }

        /// <summary>Voice profile probabilities. <c>null</c> when the API leaves them out.</summary>
        [JsonPropertyName("probabilities")]
        public VoiceProfileProbabilities? Probabilities { get; init; }
    }

    /// <summary>Probabilities that a recording is real or fake, 0 to 100.</summary>
    public sealed class DeepfakeProbabilities
    {
        /// <summary>Probability that the recording is real.</summary>
        [JsonPropertyName("real")]
        public double? Real { get; init; }

        /// <summary>Probability that the recording is AI-generated or cloned.</summary>
        [JsonPropertyName("fake")]
        public double? Fake { get; init; }

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>Result of deepfake voice detection. A signal, not proof.</summary>
    public sealed class DeepfakeVoiceResult : ApiResult
    {
        /// <summary><c>real</c> or <c>fake</c>.</summary>
        [JsonPropertyName("prediction")]
        public string Prediction { get; init; } = "";

        /// <summary>0 to 100.</summary>
        [JsonPropertyName("confidence")]
        public double? Confidence { get; init; }

        /// <summary>Probability of each answer. <c>null</c> when the API leaves them out.</summary>
        [JsonPropertyName("probabilities")]
        public DeepfakeProbabilities? Probabilities { get; init; }
    }

    /// <summary>Result of speech emotion recognition.</summary>
    public sealed class SpeechEmotionResult : ApiResult
    {
        /// <summary><c>angry</c>, <c>disgusted</c>, <c>fearful</c>, <c>happy</c>, <c>neutral</c>, <c>other</c>, <c>sad</c> or <c>surprised</c>.</summary>
        [JsonPropertyName("predicted_emotion")]
        public string PredictedEmotion { get; init; } = "";

        /// <summary>0 to 100.</summary>
        [JsonPropertyName("confidence")]
        public double Confidence { get; init; }

        /// <summary>Score per emotion, 0 to 100.</summary>
        [JsonPropertyName("expressions")]
        public IReadOnlyDictionary<string, double> Expressions { get; init; } = new Dictionary<string, double>();
    }

    /// <summary>How much of a recording is speech.</summary>
    public sealed class SpeechInfo
    {
        /// <summary>Whether speech was found.</summary>
        [JsonPropertyName("detected")]
        public bool Detected { get; init; }

        /// <summary>Seconds of speech.</summary>
        [JsonPropertyName("duration")]
        public double Duration { get; init; }

        /// <summary>Percentage of the file that is speech, 0 to 100.</summary>
        [JsonPropertyName("ratio")]
        public double? Ratio { get; init; }

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>Background noise of a recording. The values are <c>null</c> when noise can't be measured.</summary>
    public sealed class NoiseInfo
    {
        /// <summary><c>low</c>, <c>medium</c> or <c>high</c>.</summary>
        [JsonPropertyName("level")]
        public string? Level { get; init; }

        /// <summary>Signal-to-noise ratio in dB.</summary>
        [JsonPropertyName("snr_db")]
        public double? SnrDb { get; init; }

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>Loudness of a recording.</summary>
    public sealed class VolumeInfo
    {
        /// <summary>Whether the recording is too quiet.</summary>
        [JsonPropertyName("too_quiet")]
        public bool TooQuiet { get; init; }

        /// <summary>Loudness in dBFS; 0 is the loudest possible level.</summary>
        [JsonPropertyName("rms_dbfs")]
        public double RmsDbfs { get; init; }

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>Clipping in a recording.</summary>
    public sealed class ClippingInfo
    {
        /// <summary>Whether clipping was found.</summary>
        [JsonPropertyName("detected")]
        public bool Detected { get; init; }

        /// <summary>Share of clipped samples.</summary>
        [JsonPropertyName("ratio")]
        public double? Ratio { get; init; }

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>Technical facts about a recording.</summary>
    public sealed class AudioInfo
    {
        /// <summary>Length in seconds.</summary>
        [JsonPropertyName("duration")]
        public double Duration { get; init; }

        /// <summary>Samples per second.</summary>
        [JsonPropertyName("sample_rate")]
        public int SampleRate { get; init; }

        /// <summary>Number of channels. Sent by audio quality only.</summary>
        [JsonPropertyName("channels")]
        public int? Channels { get; init; }

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>Result of the audio quality check.</summary>
    public sealed class AudioQualityResult : ApiResult
    {
        /// <summary>Overall perceptual quality, 0 to 100. <c>null</c> when no speech is detected.</summary>
        [JsonPropertyName("quality_score")]
        public double? QualityScore { get; init; }

        /// <summary><c>excellent</c>, <c>good</c>, <c>fair</c> or <c>poor</c>. <c>null</c> when <see cref="QualityScore"/> is <c>null</c>.</summary>
        [JsonPropertyName("quality_label")]
        public string? QualityLabel { get; init; }

        /// <summary>Predicted mean opinion score, 1 to 5 (higher is better). <c>null</c> when no speech is detected.</summary>
        [JsonPropertyName("mos_score")]
        public double? MosScore { get; init; }

        /// <summary>How much of the file is speech.</summary>
        [JsonPropertyName("speech")]
        public SpeechInfo? Speech { get; init; }

        /// <summary>Background noise.</summary>
        [JsonPropertyName("noise")]
        public NoiseInfo? Noise { get; init; }

        /// <summary>Loudness.</summary>
        [JsonPropertyName("volume")]
        public VolumeInfo? Volume { get; init; }

        /// <summary>Clipping.</summary>
        [JsonPropertyName("clipping")]
        public ClippingInfo? Clipping { get; init; }

        /// <summary>Length, sample rate and channels.</summary>
        [JsonPropertyName("audio")]
        public AudioInfo? Audio { get; init; }
    }

    /// <summary>Result of speaker verification. An estimate, not proof of identity.</summary>
    public sealed class SpeakerVerificationResult : ApiResult
    {
        /// <summary>Whether the two recordings count as the same speaker.</summary>
        [JsonPropertyName("same_speaker")]
        public bool SameSpeaker { get; init; }

        /// <summary>0 to 100.</summary>
        [JsonPropertyName("similarity")]
        public double Similarity { get; init; }

        /// <summary>Similarity at or above which the recordings count as the same speaker.</summary>
        [JsonPropertyName("threshold")]
        public double Threshold { get; init; }

        /// <summary>Facts about the reference recording.</summary>
        [JsonPropertyName("reference_audio")]
        public AudioInfo? ReferenceAudio { get; init; }

        /// <summary>Facts about the candidate recording.</summary>
        [JsonPropertyName("candidate_audio")]
        public AudioInfo? CandidateAudio { get; init; }
    }

    /// <summary>One face or person found in a photo, with a gender estimate.</summary>
    public sealed class ImageGenderDetection
    {
        /// <summary><c>face</c> or <c>person</c>.</summary>
        [JsonPropertyName("category")]
        public string Category { get; init; } = "";

        /// <summary><c>female</c> or <c>male</c>.</summary>
        [JsonPropertyName("gender")]
        public string Gender { get; init; } = "";

        /// <summary>0 to 100.</summary>
        [JsonPropertyName("probability")]
        public double Probability { get; init; }

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>Result of gender by image. Estimates, not facts about a person.</summary>
    public sealed class GenderByImageResult : ApiResult
    {
        /// <summary>One entry per face or person found.</summary>
        [JsonPropertyName("detections")]
        public IReadOnlyList<ImageGenderDetection> Detections { get; init; } = Array.Empty<ImageGenderDetection>();
    }

    /// <summary>One face or person found in a photo, with an age estimate.</summary>
    public sealed class ImageAgeDetection
    {
        /// <summary>Apparent age in years.</summary>
        [JsonPropertyName("age")]
        public double Age { get; init; }

        /// <summary>Confidence of the detection, 0 to 100.</summary>
        [JsonPropertyName("probability")]
        public double Probability { get; init; }

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>Result of age by image. Estimates, not an age verification.</summary>
    public sealed class AgeByImageResult : ApiResult
    {
        /// <summary>One entry per face or person found.</summary>
        [JsonPropertyName("detections")]
        public IReadOnlyList<ImageAgeDetection> Detections { get; init; } = Array.Empty<ImageAgeDetection>();
    }

    /// <summary>What the API found in a CSV file.</summary>
    public sealed class CsvInfo
    {
        /// <summary>Data rows, header excluded.</summary>
        [JsonPropertyName("rowCount")]
        public int RowCount { get; init; }

        /// <summary>The column names.</summary>
        [JsonPropertyName("headers")]
        public IReadOnlyList<string> Headers { get; init; } = Array.Empty<string>();

        /// <summary>Up to the first five data rows.</summary>
        [JsonPropertyName("sampleData")]
        public IReadOnlyList<IReadOnlyDictionary<string, string?>> SampleData { get; init; } = Array.Empty<IReadOnlyDictionary<string, string?>>();

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>The key's quota at the time of a CSV validation.</summary>
    public sealed class CsvUserInfo
    {
        /// <summary>Credits left on the key.</summary>
        [JsonPropertyName("remainingRequests")]
        public long RemainingRequests { get; init; }

        /// <summary>Always <c>true</c> here: a file with too many rows is a <see cref="QuotaExceededException"/> instead.</summary>
        [JsonPropertyName("canProcess")]
        public bool CanProcess { get; init; }

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>Result of CSV validation.</summary>
    public sealed class CsvValidationResult : ApiResult
    {
        /// <summary>Row count, headers and sample rows.</summary>
        [JsonPropertyName("csvInfo")]
        public CsvInfo? CsvInfo { get; init; }

        /// <summary>The key's quota.</summary>
        [JsonPropertyName("userInfo")]
        public CsvUserInfo? UserInfo { get; init; }
    }

    /// <summary>A row of the input plus the estimates. The row's own columns, under their own names, are in <see cref="AdditionalFields"/>.</summary>
    public sealed class CsvRow
    {
        /// <summary>Set when the row could not be processed; the estimates are then <c>null</c>.</summary>
        [JsonPropertyName("error")]
        public string? Error { get; init; }

        /// <summary>Gender most often associated with the name.</summary>
        [JsonPropertyName("gender")]
        public string? Gender { get; init; }

        /// <summary>0 to 100.</summary>
        [JsonPropertyName("genderProbability")]
        public double? GenderProbability { get; init; }

        /// <summary>Typical age in years associated with the name.</summary>
        [JsonPropertyName("age")]
        public double? Age { get; init; }

        /// <summary>0 to 100.</summary>
        [JsonPropertyName("ageProbability")]
        public double? AgeProbability { get; init; }

        /// <summary>Ethnic-origin association of the name.</summary>
        [JsonPropertyName("ethnicity")]
        public string? Ethnicity { get; init; }

        /// <summary>0 to 100.</summary>
        [JsonPropertyName("ethnicityProbability")]
        public double? EthnicityProbability { get; init; }

        /// <summary>Language most associated with the name.</summary>
        [JsonPropertyName("language")]
        public string? Language { get; init; }

        /// <summary>0 to 100.</summary>
        [JsonPropertyName("languageProbability")]
        public double? LanguageProbability { get; init; }

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>Totals of a processed CSV file.</summary>
    public sealed class CsvSummary
    {
        /// <summary>Rows in the file.</summary>
        [JsonPropertyName("totalRows")]
        public int TotalRows { get; init; }

        /// <summary>Rows that were processed.</summary>
        [JsonPropertyName("processedRows")]
        public int ProcessedRows { get; init; }

        /// <summary>Credits left on the key.</summary>
        [JsonPropertyName("remainingRequests")]
        public long RemainingRequests { get; init; }

        /// <summary>Fields of the response that have no property here.</summary>
        [JsonExtensionData]
        public IDictionary<string, JsonElement>? AdditionalFields { get; init; }
    }

    /// <summary>Result of CSV processing.</summary>
    public sealed class CsvProcessResult : ApiResult
    {
        /// <summary>One entry per row of the file.</summary>
        [JsonPropertyName("data")]
        public IReadOnlyList<CsvRow> Data { get; init; } = Array.Empty<CsvRow>();

        /// <summary>Totals.</summary>
        [JsonPropertyName("summary")]
        public CsvSummary? Summary { get; init; }
    }
}
