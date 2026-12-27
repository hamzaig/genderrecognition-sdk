"""Response types. Every method returns the API's JSON as a plain ``dict``;
these TypedDicts describe its fields for editors and type checkers. The API may
add fields over time. Scores such as ``confidence`` are 0–100."""

from typing import Dict, List, Optional, TypedDict


class _Common(TypedDict, total=False):
    #: Requests left on the key, as recorded when this request reserved its quota.
    remainingRequests: int
    #: Explanation when no estimate could be made, for example when no clear speech was found.
    message: str


class _Result(_Common):
    success: bool


class AccountResult(TypedDict):
    success: bool
    #: Credits left on the key.
    remainingRequests: int


class GenderByNameResult(_Result):
    name: str
    #: For example "Male", "Female" or "Unisex".
    gender: str
    confidence: float


class AgeByNameResult(_Result):
    name: str
    #: Typical age in years associated with the name.
    age: float
    confidence: float


class EthnicityByNameResult(_Result):
    name: str
    #: None when no estimate could be made.
    ethnicity: Optional[str]
    #: 0–100; 0 when there is no estimate.
    confidence: float


class LanguageByNameResult(_Result):
    name: str
    language: str
    confidence: float


class _VoiceGenderOptional(_Common, total=False):
    #: Not sent by ``gender_by_voice_url()``.
    confidence: float
    #: A note the URL endpoint adds when a request was slow.
    info: str


class GenderByVoiceResult(_VoiceGenderOptional):
    success: bool
    #: "female" or "male"; "unknown" (v2 and v3 models) means no clear speech was found.
    gender: str


class VoiceAgeResult(_Result):
    estimated_age_years: float
    confidence: float
    #: Voice profile probabilities: "male", "female" and "child".
    probabilities: Dict[str, float]


class _DeepfakeOptional(_Common, total=False):
    confidence: float


class DeepfakeVoiceResult(_DeepfakeOptional):
    success: bool
    #: "real" or "fake".
    prediction: str
    #: "real" and "fake", when the model reports them.
    probabilities: Dict[str, float]


class SpeechEmotionResult(_Result):
    #: angry, disgusted, fearful, happy, neutral, other, sad or surprised.
    predicted_emotion: str
    confidence: float
    #: Score per emotion.
    expressions: Dict[str, float]


class SpeechInfo(TypedDict):
    detected: bool
    duration: float
    #: Percentage of the file that is speech.
    ratio: Optional[float]


class NoiseInfo(TypedDict):
    #: "low", "medium", "high", or None when noise can't be measured.
    level: Optional[str]
    snr_db: Optional[float]


class VolumeInfo(TypedDict):
    too_quiet: bool
    #: Loudness in dBFS; 0 is the loudest possible level.
    rms_dbfs: float


class ClippingInfo(TypedDict):
    detected: bool
    ratio: Optional[float]


class AudioFileInfo(TypedDict):
    duration: float
    sample_rate: int
    channels: int


class AudioQualityResult(_Result):
    #: Overall perceptual quality, 0–100. None when no speech is detected.
    quality_score: Optional[float]
    #: "excellent", "good", "fair" or "poor". None when quality_score is None.
    quality_label: Optional[str]
    #: Predicted mean opinion score, 1–5. None when no speech is detected.
    mos_score: Optional[float]
    speech: SpeechInfo
    noise: NoiseInfo
    volume: VolumeInfo
    clipping: ClippingInfo
    audio: AudioFileInfo


class AudioInfo(TypedDict):
    duration: float
    sample_rate: int


class SpeakerVerificationResult(_Result):
    same_speaker: bool
    similarity: float
    #: Similarity at or above which the recordings count as the same speaker.
    threshold: float
    reference_audio: AudioInfo
    candidate_audio: AudioInfo


class ImageGenderDetection(TypedDict):
    #: "face" or "person".
    category: str
    #: "female" or "male".
    gender: str
    probability: float


class GenderByImageResult(_Result):
    detections: List[ImageGenderDetection]


class ImageAgeDetection(TypedDict):
    #: Apparent age in years.
    age: float
    #: Confidence of the detection, 0–100.
    probability: float


class AgeByImageResult(_Result):
    detections: List[ImageAgeDetection]


class CsvInfo(TypedDict):
    #: Data rows, header excluded.
    rowCount: int
    headers: List[str]
    #: Up to the first five data rows.
    sampleData: List[Dict[str, str]]


class CsvUserInfo(TypedDict):
    remainingRequests: int
    #: Always True here: a file with too many rows raises QuotaExceededError instead.
    canProcess: bool


class CsvValidationResult(_Result):
    csvInfo: CsvInfo
    userInfo: CsvUserInfo


class CsvRow(TypedDict, total=False):
    """A row of the input, with its own column names, plus the estimates."""

    firstName: str
    lastName: str
    first_name: str
    last_name: str
    #: Set when the row could not be processed; the estimates are then None.
    error: str
    gender: Optional[str]
    genderProbability: Optional[float]
    age: Optional[float]
    ageProbability: Optional[float]
    ethnicity: Optional[str]
    ethnicityProbability: Optional[float]
    language: Optional[str]
    languageProbability: Optional[float]


class CsvSummary(TypedDict):
    totalRows: int
    processedRows: int
    remainingRequests: int


class CsvProcessResult(_Result):
    data: List[CsvRow]
    summary: CsvSummary


__all__ = [
    "AgeByImageResult",
    "AgeByNameResult",
    "AudioFileInfo",
    "AudioInfo",
    "AudioQualityResult",
    "ClippingInfo",
    "CsvInfo",
    "CsvProcessResult",
    "CsvRow",
    "CsvSummary",
    "CsvUserInfo",
    "CsvValidationResult",
    "DeepfakeVoiceResult",
    "EthnicityByNameResult",
    "GenderByImageResult",
    "GenderByNameResult",
    "GenderByVoiceResult",
    "ImageAgeDetection",
    "ImageGenderDetection",
    "LanguageByNameResult",
    "NoiseInfo",
    "SpeakerVerificationResult",
    "SpeechEmotionResult",
    "SpeechInfo",
    "VoiceAgeResult",
    "VolumeInfo",
]
