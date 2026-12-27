import Foundation

// Every field is optional: the API leaves fields out when no estimate could be made, and it may
// add fields over time. Unknown fields are ignored. Property names follow Swift style; the API's
// own field name is noted where it differs.

/// The state of your API key.
public struct AccountResult: Decodable, Sendable {
    public let success: Bool?
    /// Credits left on the key.
    public let remainingRequests: Int?
}

/// Gender most often associated with a name.
public struct GenderByNameResult: Decodable, Sendable {
    public let success: Bool?
    /// Credits left on the key, as recorded when this request reserved its quota.
    public let remainingRequests: Int?
    /// Explanation when no estimate could be made.
    public let message: String?
    public let name: String?
    /// `Male`, `Female`, `Unisex` or `unknown`.
    public let gender: String?
    /// 0–100.
    public let confidence: Double?
}

public struct AgeByNameResult: Decodable, Sendable {
    public let success: Bool?
    public let remainingRequests: Int?
    public let message: String?
    public let name: String?
    /// Typical age in years associated with the name.
    public let age: Double?
    /// 0–100.
    public let confidence: Double?
}

public struct EthnicityByNameResult: Decodable, Sendable {
    public let success: Bool?
    public let remainingRequests: Int?
    public let message: String?
    public let name: String?
    /// `nil` when no estimate could be made.
    public let ethnicity: String?
    /// 0–100; 0 when there is no estimate.
    public let confidence: Double?
}

public struct LanguageByNameResult: Decodable, Sendable {
    public let success: Bool?
    public let remainingRequests: Int?
    public let message: String?
    public let name: String?
    public let language: String?
    /// 0–100.
    public let confidence: Double?
}

public struct GenderByVoiceResult: Decodable, Sendable {
    public let success: Bool?
    public let remainingRequests: Int?
    /// Explanation when no estimate could be made, for example when no clear speech was found.
    public let message: String?
    /// `female`, `male` or `unknown` (v2 and v3 models: no clear speech was found).
    public let gender: String?
    /// 0–100. Not sent by `genderByVoiceUrl(_:)`.
    public let confidence: Double?
    /// A note the URL endpoint adds when a request was slow.
    public let info: String?
}

public struct VoiceAgeResult: Decodable, Sendable {
    public let success: Bool?
    public let remainingRequests: Int?
    public let message: String?
    /// API field `estimated_age_years`.
    public let estimatedAgeYears: Double?
    /// 0–100.
    public let confidence: Double?
    /// Voice profile probabilities (`male`, `female`, `child`), 0–100.
    public let probabilities: [String: Double]?

    enum CodingKeys: String, CodingKey {
        case success, remainingRequests, message, confidence, probabilities
        case estimatedAgeYears = "estimated_age_years"
    }
}

public struct DeepfakeVoiceResult: Decodable, Sendable {
    public let success: Bool?
    public let remainingRequests: Int?
    public let message: String?
    /// `real` or `fake`.
    public let prediction: String?
    /// 0–100.
    public let confidence: Double?
    /// `real` and `fake`, 0–100.
    public let probabilities: [String: Double]?
}

public struct SpeechEmotionResult: Decodable, Sendable {
    public let success: Bool?
    public let remainingRequests: Int?
    public let message: String?
    /// `angry`, `disgusted`, `fearful`, `happy`, `neutral`, `other`, `sad` or `surprised`. API field `predicted_emotion`.
    public let predictedEmotion: String?
    /// 0–100.
    public let confidence: Double?
    /// Score per emotion, 0–100.
    public let expressions: [String: Double]?

    enum CodingKeys: String, CodingKey {
        case success, remainingRequests, message, confidence, expressions
        case predictedEmotion = "predicted_emotion"
    }
}

public struct AudioQualityResult: Decodable, Sendable {
    public struct Speech: Decodable, Sendable {
        public let detected: Bool?
        public let duration: Double?
        /// The percentage of the file that is speech, 0–100.
        public let ratio: Double?
    }

    public struct Noise: Decodable, Sendable {
        /// `low`, `medium` or `high`; `nil` when background noise can't be measured.
        public let level: String?
        /// API field `snr_db`.
        public let snrDb: Double?

        enum CodingKeys: String, CodingKey {
            case level
            case snrDb = "snr_db"
        }
    }

    public struct Volume: Decodable, Sendable {
        /// API field `too_quiet`.
        public let tooQuiet: Bool?
        /// Loudness in dBFS; 0 is the loudest possible level. API field `rms_dbfs`.
        public let rmsDbfs: Double?

        enum CodingKeys: String, CodingKey {
            case tooQuiet = "too_quiet"
            case rmsDbfs = "rms_dbfs"
        }
    }

    public struct Clipping: Decodable, Sendable {
        public let detected: Bool?
        public let ratio: Double?
    }

    public struct Audio: Decodable, Sendable {
        public let duration: Double?
        /// API field `sample_rate`.
        public let sampleRate: Double?
        public let channels: Double?

        enum CodingKeys: String, CodingKey {
            case duration, channels
            case sampleRate = "sample_rate"
        }
    }

    public let success: Bool?
    public let remainingRequests: Int?
    public let message: String?
    /// Overall perceptual quality, 0–100. `nil` when no speech is detected. API field `quality_score`.
    public let qualityScore: Double?
    /// `excellent`, `good`, `fair` or `poor`. `nil` when `qualityScore` is `nil`. API field `quality_label`.
    public let qualityLabel: String?
    /// Predicted mean opinion score, 1–5 (higher is better). API field `mos_score`.
    public let mosScore: Double?
    public let speech: Speech?
    public let noise: Noise?
    public let volume: Volume?
    public let clipping: Clipping?
    public let audio: Audio?

    enum CodingKeys: String, CodingKey {
        case success, remainingRequests, message, speech, noise, volume, clipping, audio
        case qualityScore = "quality_score"
        case qualityLabel = "quality_label"
        case mosScore = "mos_score"
    }
}

public struct AudioInfo: Decodable, Sendable {
    public let duration: Double?
    /// API field `sample_rate`.
    public let sampleRate: Double?

    enum CodingKeys: String, CodingKey {
        case duration
        case sampleRate = "sample_rate"
    }
}

public struct SpeakerVerificationResult: Decodable, Sendable {
    public let success: Bool?
    public let remainingRequests: Int?
    public let message: String?
    /// API field `same_speaker`.
    public let sameSpeaker: Bool?
    /// 0–100.
    public let similarity: Double?
    /// Similarity at or above which the recordings count as the same speaker.
    public let threshold: Double?
    /// API field `reference_audio`.
    public let referenceAudio: AudioInfo?
    /// API field `candidate_audio`.
    public let candidateAudio: AudioInfo?

    enum CodingKeys: String, CodingKey {
        case success, remainingRequests, message, similarity, threshold
        case sameSpeaker = "same_speaker"
        case referenceAudio = "reference_audio"
        case candidateAudio = "candidate_audio"
    }
}

public struct ImageGenderDetection: Decodable, Sendable {
    /// `face` or `person`.
    public let category: String?
    /// `female` or `male`.
    public let gender: String?
    /// 0–100.
    public let probability: Double?
}

public struct GenderByImageResult: Decodable, Sendable {
    public let success: Bool?
    public let remainingRequests: Int?
    public let message: String?
    public let detections: [ImageGenderDetection]?
}

public struct ImageAgeDetection: Decodable, Sendable {
    /// Apparent age in years.
    public let age: Double?
    /// Confidence of the detection, 0–100.
    public let probability: Double?
}

public struct AgeByImageResult: Decodable, Sendable {
    public let success: Bool?
    public let remainingRequests: Int?
    public let message: String?
    public let detections: [ImageAgeDetection]?
}

public struct CsvValidationResult: Decodable, Sendable {
    public struct CsvInfo: Decodable, Sendable {
        /// Data rows, header excluded.
        public let rowCount: Int?
        public let headers: [String]?
        /// Up to the first five data rows.
        public let sampleData: [[String: JSONValue]]?
    }

    public struct UserInfo: Decodable, Sendable {
        public let remainingRequests: Int?
        /// Always `true` here: a file with too many rows is a `.quotaExceeded` error instead.
        public let canProcess: Bool?
    }

    public let success: Bool?
    public let remainingRequests: Int?
    public let message: String?
    public let csvInfo: CsvInfo?
    public let userInfo: UserInfo?
}

/// A row of the input, with its own column names, plus the estimates.
public struct CsvRow: Decodable, Sendable {
    /// Every column of the row, the input's own and the added ones.
    public let columns: [String: JSONValue]

    public init(from decoder: Decoder) throws {
        columns = try decoder.singleValueContainer().decode([String: JSONValue].self)
    }

    public subscript(column: String) -> JSONValue? { columns[column] }

    /// Set when the row could not be processed; the estimates are then `nil`.
    public var error: String? { columns["error"]?.stringValue }
    public var gender: String? { columns["gender"]?.stringValue }
    public var genderProbability: Double? { columns["genderProbability"]?.doubleValue }
    public var age: Double? { columns["age"]?.doubleValue }
    public var ageProbability: Double? { columns["ageProbability"]?.doubleValue }
    public var ethnicity: String? { columns["ethnicity"]?.stringValue }
    public var ethnicityProbability: Double? { columns["ethnicityProbability"]?.doubleValue }
    public var language: String? { columns["language"]?.stringValue }
    public var languageProbability: Double? { columns["languageProbability"]?.doubleValue }
}

public struct CsvProcessResult: Decodable, Sendable {
    public struct Summary: Decodable, Sendable {
        public let totalRows: Int?
        public let processedRows: Int?
        public let remainingRequests: Int?
    }

    public let success: Bool?
    public let remainingRequests: Int?
    public let message: String?
    public let data: [CsvRow]?
    public let summary: Summary?
}

/// The model for `genderByVoice(_:model:options:)`.
public enum VoiceModel: String, Sendable, CaseIterable {
    /// The default model. 5 credits.
    case v1
    /// Whole-clip analysis. 5 credits.
    case v2
    /// Speaker-aware analysis for calls and interviews. 10 credits.
    case v3
}

/// Per-request settings. A value left `nil` uses the client's own.
public struct RequestOptions: Sendable {
    /// Seconds to wait for each attempt.
    public var timeout: TimeInterval?
    /// Retries after a connection error or HTTP 408, 429, 500, 502, 503, 504.
    public var maxRetries: Int?

    public init(timeout: TimeInterval? = nil, maxRetries: Int? = nil) {
        self.timeout = timeout
        self.maxRetries = maxRetries
    }
}
