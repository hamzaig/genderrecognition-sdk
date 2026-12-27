"""Official Python client for the GenderRecognition.com API.

.. code-block:: python

    from genderrecognition import GenderRecognition

    gvr = GenderRecognition()  # reads GENDERRECOGNITION_API_KEY
    print(gvr.gender_by_name("Alex", "Morgan"))

Docs: https://www.genderrecognition.com/docs
"""

from ._client import API_KEY_ENV, DEFAULT_BASE_URL, AsyncGenderRecognition, GenderRecognition, VoiceModel
from ._errors import (
    APIConnectionError,
    APIError,
    APITimeoutError,
    AuthenticationError,
    BadRequestError,
    GenderRecognitionError,
    InternalServerError,
    NotFoundError,
    QuotaExceededError,
    RateLimitError,
)
from ._files import BinaryData, FileInput
from ._types import (
    AccountResult,
    AgeByImageResult,
    AgeByNameResult,
    AudioFileInfo,
    AudioInfo,
    AudioQualityResult,
    ClippingInfo,
    CsvInfo,
    CsvProcessResult,
    CsvRow,
    CsvSummary,
    CsvUserInfo,
    CsvValidationResult,
    DeepfakeVoiceResult,
    EthnicityByNameResult,
    GenderByImageResult,
    GenderByNameResult,
    GenderByVoiceResult,
    ImageAgeDetection,
    ImageGenderDetection,
    LanguageByNameResult,
    NoiseInfo,
    SpeakerVerificationResult,
    SpeechEmotionResult,
    SpeechInfo,
    VoiceAgeResult,
    VolumeInfo,
)
from ._version import __version__

__all__ = [
    "API_KEY_ENV",
    "DEFAULT_BASE_URL",
    "AsyncGenderRecognition",
    "GenderRecognition",
    "VoiceModel",
    "FileInput",
    "BinaryData",
    "GenderRecognitionError",
    "APIError",
    "BadRequestError",
    "AuthenticationError",
    "QuotaExceededError",
    "NotFoundError",
    "RateLimitError",
    "InternalServerError",
    "APIConnectionError",
    "APITimeoutError",
    "AccountResult",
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
    "__version__",
]
