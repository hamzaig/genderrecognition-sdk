from __future__ import annotations

import asyncio
import json
import os
import re
from typing import Any, Dict, List, Literal, Mapping, Optional, Tuple, Union, cast, overload

from ._core import Core
from ._errors import GenderRecognitionError
from ._files import FileInput, encode_multipart, to_upload
from ._types import (
    AccountResult,
    AgeByImageResult,
    AgeByNameResult,
    AudioQualityResult,
    CsvProcessResult,
    CsvValidationResult,
    DeepfakeVoiceResult,
    EthnicityByNameResult,
    GenderByImageResult,
    GenderByNameResult,
    GenderByVoiceResult,
    LanguageByNameResult,
    SpeakerVerificationResult,
    SpeechEmotionResult,
    VoiceAgeResult,
)

DEFAULT_BASE_URL = "https://api.genderrecognition.com"
#: Environment variable read when no ``api_key`` is given.
API_KEY_ENV = "GENDERRECOGNITION_API_KEY"

#: ``"v1"`` (default, 1 request), ``"v2"`` whole-clip analysis (1 request), or
#: ``"v3"`` speaker-aware analysis for calls and interviews (10 credits).
VoiceModel = Literal["v1", "v2", "v3"]
_VOICE_MODELS = ("v1", "v2", "v3")

# (form field, input, kind, filename)
_Part = Tuple[str, Any, str, Optional[str]]


class GenderRecognition:
    """Client for the GenderRecognition.com API.

    .. code-block:: python

        from genderrecognition import GenderRecognition

        gvr = GenderRecognition()  # reads GENDERRECOGNITION_API_KEY
        result = gvr.gender_by_name("Alex", "Morgan")

    Every method returns the API's JSON response as a ``dict``. Results are
    model estimates, not facts about a person. Every call uses your key's
    quota: one request unless the method says otherwise.

    :param api_key: Your API key. Defaults to the ``GENDERRECOGNITION_API_KEY`` environment variable.
    :param base_url: Defaults to ``https://api.genderrecognition.com``.
    :param timeout: Seconds to wait for the API to answer each attempt. Default 300.
    :param max_retries: Retries after a connection error or HTTP 408, 429, 500, 502, 503, 504. Default 2.
        ``process_csv`` does not retry unless asked per call.
    :param headers: Extra headers sent with every request.
    """

    def __init__(
        self,
        api_key: Optional[str] = None,
        *,
        base_url: Optional[str] = None,
        timeout: float = 300.0,
        max_retries: int = 2,
        headers: Optional[Mapping[str, str]] = None,
    ) -> None:
        key = (api_key if api_key is not None else os.environ.get(API_KEY_ENV, "")).strip()
        if not key:
            raise GenderRecognitionError(
                f"Missing API key. Pass api_key=... or set the {API_KEY_ENV} environment variable. "
                "Get a free key at https://www.genderrecognition.com/key"
            )
        url = (base_url or DEFAULT_BASE_URL).rstrip("/")
        if not re.match(r"^https?://[^/\s]+", url, re.I):
            raise ValueError("base_url must be an http or https URL.")
        self._core = Core(key, url, _positive(timeout, "timeout"), _retries(max_retries), headers or {})

    def __repr__(self) -> str:
        return f"{type(self).__name__}(base_url={self._core.base_url!r})"

    # Names -------------------------------------------------------------------

    def gender_by_name(self, first_name: str, last_name: Optional[str] = None, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> GenderByNameResult:
        """Gender most often associated with a name. ``last_name`` is optional here (the other
        name calls need it). A name cannot tell a person's gender identity."""
        return cast(GenderByNameResult, self._json("/v1/voice-gender-recognition/api/name", _name_body(first_name, last_name, False), timeout, max_retries))

    def age_by_name(self, first_name: str, last_name: str, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> AgeByNameResult:
        """Typical age associated with a first and last name: a rough statistical estimate, not a person's age."""
        return cast(AgeByNameResult, self._json("/v1/voice-gender-recognition/api/age", _name_body(first_name, last_name), timeout, max_retries))

    def ethnicity_by_name(self, first_name: str, last_name: str, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> EthnicityByNameResult:
        """Ethnic-origin association of a name. Statistical only: never use it to classify or treat a person."""
        return cast(EthnicityByNameResult, self._json("/v1/voice-gender-recognition/api/ethnicity", _name_body(first_name, last_name), timeout, max_retries))

    def language_by_name(self, first_name: str, last_name: str, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> LanguageByNameResult:
        """Language most associated with a first and last name."""
        return cast(LanguageByNameResult, self._json("/v1/voice-gender-recognition/api/language", _name_body(first_name, last_name), timeout, max_retries))

    # Voice -------------------------------------------------------------------

    def gender_by_voice(
        self,
        file: FileInput,
        *,
        model: VoiceModel = "v1",
        filename: Optional[str] = None,
        timeout: Optional[float] = None,
        max_retries: Optional[int] = None,
    ) -> GenderByVoiceResult:
        """Voice gender (female or male; v2 and v3 answer unknown when there is no clear speech) from a recording.

        :param model: ``"v1"`` (default), ``"v2"`` whole-clip analysis, or ``"v3"`` speaker-aware
            analysis for calls (uses 10 credits).
        """
        if model not in _VOICE_MODELS:
            raise ValueError(f"model must be one of {', '.join(_VOICE_MODELS)}.")
        path = "/v1/voice-gender-recognition/api" if model == "v1" else f"/v1/voice-gender-recognition/api/{model}"
        return cast(GenderByVoiceResult, self._upload(path, [("file", file, "audio", filename)], timeout, max_retries))

    def gender_by_voice_url(self, url: str, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> GenderByVoiceResult:
        """Voice gender (v1 model) from a public http(s) audio URL.

        The API downloads the file itself: up to 10 MB, 3 redirects and 20 seconds.
        The result has ``gender`` but no ``confidence``.
        """
        href = str(url or "").strip()
        if not re.match(r"^https?://\S+$", href, re.I):
            raise ValueError("url must be an http or https URL.")
        return cast(GenderByVoiceResult, self._json("/v1/voice-gender-recognition/api/url", {"url": href}, timeout, max_retries))

    def voice_age(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> VoiceAgeResult:
        """Speaker's age in years from a recording, with female, male and child profile probabilities. Not an age verification."""
        return cast(VoiceAgeResult, self._upload("/v1/voice-age/api", [("file", file, "audio", filename)], timeout, max_retries))

    def deepfake_voice_detection(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> DeepfakeVoiceResult:
        """Whether a recording is likely real or AI-generated or cloned, with probabilities. A signal, not proof."""
        return cast(DeepfakeVoiceResult, self._upload("/v1/deep-voice-fake/api", [("file", file, "audio", filename)], timeout, max_retries))

    def speech_emotion(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> SpeechEmotionResult:
        """Emotion expressed in a speech recording, with a score per emotion."""
        return cast(SpeechEmotionResult, self._upload("/v1/speech-emotion/api", [("file", file, "audio", filename)], timeout, max_retries))

    def audio_quality(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> AudioQualityResult:
        """Technical quality of a recording: speech, noise, loudness, clipping and an overall score."""
        return cast(AudioQualityResult, self._upload("/v1/audio/quality/api", [("file", file, "audio", filename)], timeout, max_retries))

    def speaker_verification(self, reference: FileInput, candidate: FileInput, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> SpeakerVerificationResult:
        """Whether two recordings are the same speaker, with a similarity score."""
        parts: List[_Part] = [("reference", reference, "audio", None), ("candidate", candidate, "audio", None)]
        return cast(SpeakerVerificationResult, self._upload("/v1/speaker-verification/api", parts, timeout, max_retries))

    # Images ------------------------------------------------------------------

    def gender_by_image(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> GenderByImageResult:
        """Male or female label with a score for each face or body in a photo (JPEG, PNG, WebP, BMP, GIF)."""
        return cast(GenderByImageResult, self._upload("/v1/image-gender/api", [("file", file, "image", filename)], timeout, max_retries))

    def age_by_image(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> AgeByImageResult:
        """Apparent age in years of each face or person in a photo. Not an age verification."""
        return cast(AgeByImageResult, self._upload("/v1/image-gender/api/age", [("file", file, "image", filename)], timeout, max_retries))

    # CSV ---------------------------------------------------------------------

    def validate_csv(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> CsvValidationResult:
        """Check a CSV of names (columns firstName/first_name and lastName/last_name) and return its
        row count and headers. Uses no credits. Raises ``QuotaExceededError`` when the key has
        fewer requests left than rows."""
        return cast(CsvValidationResult, self._upload("/v1/voice-gender-recognition/api/csv/validate", [("file", file, "csv", filename)], timeout, max_retries))

    @overload
    def process_csv(
        self,
        file: FileInput,
        *,
        response_format: Literal["json"] = ...,
        filename: Optional[str] = ...,
        timeout: Optional[float] = ...,
        max_retries: Optional[int] = ...,
    ) -> CsvProcessResult: ...

    @overload
    def process_csv(
        self,
        file: FileInput,
        *,
        response_format: Literal["csv"],
        filename: Optional[str] = ...,
        timeout: Optional[float] = ...,
        max_retries: Optional[int] = ...,
    ) -> str: ...

    @overload
    def process_csv(
        self,
        file: FileInput,
        *,
        response_format: str,
        filename: Optional[str] = ...,
        timeout: Optional[float] = ...,
        max_retries: Optional[int] = ...,
    ) -> Union[CsvProcessResult, str]: ...

    def process_csv(
        self,
        file: FileInput,
        *,
        response_format: str = "json",
        filename: Optional[str] = None,
        timeout: Optional[float] = None,
        max_retries: Optional[int] = None,
    ) -> Union[CsvProcessResult, str]:
        """Gender, age, ethnicity and language for every row of a CSV of names.

        Uses one request per row; a file with more rows than the key has left is refused.

        Rows are processed one after another, so a large file takes a while: keep files small
        enough to finish within ``timeout``. A retry would start the whole file again from the
        first row, so this method does not retry unless you pass ``max_retries``.

        :param response_format: ``"json"`` (default) returns a dict; ``"csv"`` returns the results as CSV text.
        """
        if response_format not in ("json", "csv"):
            raise ValueError('response_format must be "json" or "csv".')
        as_csv = response_format == "csv"
        return cast(
            Union[CsvProcessResult, str],
            self._upload(
                "/v1/voice-gender-recognition/api/csv",
                [("file", file, "csv", filename)],
                timeout,
                0 if max_retries is None else max_retries,
                fields={"responseFormat": "csv"} if as_csv else None,
                as_text=as_csv,
            ),
        )

    # Account -----------------------------------------------------------------

    def account(self, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> AccountResult:
        """Checks your API key and returns the credits left. Uses no credits."""
        return cast(AccountResult, self._core.send("/v1/account", None, None, timeout=_positive_or_none(timeout), max_retries=_retries_or_none(max_retries)))

    # Helpers -----------------------------------------------------------------

    def _json(self, path: str, payload: Dict[str, str], timeout: Optional[float], max_retries: Optional[int]) -> Any:
        body = json.dumps(payload).encode("utf-8")
        return self._core.send(path, body, "application/json", timeout=_positive_or_none(timeout), max_retries=_retries_or_none(max_retries))

    def _upload(
        self,
        path: str,
        parts: List[_Part],
        timeout: Optional[float],
        max_retries: Optional[int],
        *,
        fields: Optional[Dict[str, str]] = None,
        as_text: bool = False,
    ) -> Any:
        timeout = _positive_or_none(timeout)
        max_retries = _retries_or_none(max_retries)
        uploads = [to_upload(value, kind, field, filename) for field, value, kind, filename in parts]
        body, content_type = encode_multipart(uploads, fields)
        accept = "text/csv, application/json" if as_text else "application/json"
        return self._core.send(path, body, content_type, accept=accept, as_text=as_text, timeout=timeout, max_retries=max_retries)


class AsyncGenderRecognition:
    """The same client for ``asyncio``. Each call runs the blocking client in a
    worker thread (``asyncio.to_thread``), so many calls can run at once.

    .. code-block:: python

        gvr = AsyncGenderRecognition()
        result = await gvr.gender_by_name("Alex", "Morgan")

    Cancelling the task stops the wait, but a request already sent still
    finishes in the background and uses quota.
    """

    def __init__(
        self,
        api_key: Optional[str] = None,
        *,
        base_url: Optional[str] = None,
        timeout: float = 300.0,
        max_retries: int = 2,
        headers: Optional[Mapping[str, str]] = None,
    ) -> None:
        self._client = GenderRecognition(api_key, base_url=base_url, timeout=timeout, max_retries=max_retries, headers=headers)

    def __repr__(self) -> str:
        return f"{type(self).__name__}(base_url={self._client._core.base_url!r})"

    async def gender_by_name(self, first_name: str, last_name: Optional[str] = None, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> GenderByNameResult:
        """Gender most often associated with a name. ``last_name`` is optional here."""
        return await asyncio.to_thread(self._client.gender_by_name, first_name, last_name, timeout=timeout, max_retries=max_retries)

    async def age_by_name(self, first_name: str, last_name: str, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> AgeByNameResult:
        """Typical age associated with a first and last name."""
        return await asyncio.to_thread(self._client.age_by_name, first_name, last_name, timeout=timeout, max_retries=max_retries)

    async def ethnicity_by_name(self, first_name: str, last_name: str, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> EthnicityByNameResult:
        """Ethnic-origin association of a name. Statistical only."""
        return await asyncio.to_thread(self._client.ethnicity_by_name, first_name, last_name, timeout=timeout, max_retries=max_retries)

    async def language_by_name(self, first_name: str, last_name: str, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> LanguageByNameResult:
        """Language most associated with a first and last name."""
        return await asyncio.to_thread(self._client.language_by_name, first_name, last_name, timeout=timeout, max_retries=max_retries)

    async def gender_by_voice(
        self,
        file: FileInput,
        *,
        model: VoiceModel = "v1",
        filename: Optional[str] = None,
        timeout: Optional[float] = None,
        max_retries: Optional[int] = None,
    ) -> GenderByVoiceResult:
        """Voice category from a recording. ``model="v3"`` uses 10 credits."""
        return await asyncio.to_thread(self._client.gender_by_voice, file, model=model, filename=filename, timeout=timeout, max_retries=max_retries)

    async def gender_by_voice_url(self, url: str, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> GenderByVoiceResult:
        """Voice gender (v1 model) from a public http(s) audio URL."""
        return await asyncio.to_thread(self._client.gender_by_voice_url, url, timeout=timeout, max_retries=max_retries)

    async def voice_age(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> VoiceAgeResult:
        """Speaker's age in years from a recording."""
        return await asyncio.to_thread(self._client.voice_age, file, filename=filename, timeout=timeout, max_retries=max_retries)

    async def deepfake_voice_detection(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> DeepfakeVoiceResult:
        """Whether a recording is likely real or AI-generated."""
        return await asyncio.to_thread(self._client.deepfake_voice_detection, file, filename=filename, timeout=timeout, max_retries=max_retries)

    async def speech_emotion(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> SpeechEmotionResult:
        """Emotion expressed in a speech recording."""
        return await asyncio.to_thread(self._client.speech_emotion, file, filename=filename, timeout=timeout, max_retries=max_retries)

    async def audio_quality(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> AudioQualityResult:
        """Technical quality of a recording."""
        return await asyncio.to_thread(self._client.audio_quality, file, filename=filename, timeout=timeout, max_retries=max_retries)

    async def speaker_verification(self, reference: FileInput, candidate: FileInput, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> SpeakerVerificationResult:
        """Whether two recordings are the same speaker."""
        return await asyncio.to_thread(self._client.speaker_verification, reference, candidate, timeout=timeout, max_retries=max_retries)

    async def gender_by_image(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> GenderByImageResult:
        """Male or female label with a score for each face or body in a photo."""
        return await asyncio.to_thread(self._client.gender_by_image, file, filename=filename, timeout=timeout, max_retries=max_retries)

    async def age_by_image(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> AgeByImageResult:
        """Apparent age in years of each face or person in a photo."""
        return await asyncio.to_thread(self._client.age_by_image, file, filename=filename, timeout=timeout, max_retries=max_retries)

    async def validate_csv(self, file: FileInput, *, filename: Optional[str] = None, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> CsvValidationResult:
        """Check a CSV of names. Uses no credits."""
        return await asyncio.to_thread(self._client.validate_csv, file, filename=filename, timeout=timeout, max_retries=max_retries)

    @overload
    async def process_csv(
        self,
        file: FileInput,
        *,
        response_format: Literal["json"] = ...,
        filename: Optional[str] = ...,
        timeout: Optional[float] = ...,
        max_retries: Optional[int] = ...,
    ) -> CsvProcessResult: ...

    @overload
    async def process_csv(
        self,
        file: FileInput,
        *,
        response_format: Literal["csv"],
        filename: Optional[str] = ...,
        timeout: Optional[float] = ...,
        max_retries: Optional[int] = ...,
    ) -> str: ...

    @overload
    async def process_csv(
        self,
        file: FileInput,
        *,
        response_format: str,
        filename: Optional[str] = ...,
        timeout: Optional[float] = ...,
        max_retries: Optional[int] = ...,
    ) -> Union[CsvProcessResult, str]: ...

    async def process_csv(
        self,
        file: FileInput,
        *,
        response_format: str = "json",
        filename: Optional[str] = None,
        timeout: Optional[float] = None,
        max_retries: Optional[int] = None,
    ) -> Union[CsvProcessResult, str]:
        """Gender, age, ethnicity and language for every row of a CSV of names. One request per row.
        Does not retry unless you pass ``max_retries``."""
        call: Any = self._client.process_csv
        result = await asyncio.to_thread(call, file, response_format=response_format, filename=filename, timeout=timeout, max_retries=max_retries)
        return cast(Union[CsvProcessResult, str], result)

    async def account(self, *, timeout: Optional[float] = None, max_retries: Optional[int] = None) -> AccountResult:
        """Checks your API key and returns the credits left. Uses no credits."""
        return await asyncio.to_thread(self._client.account, timeout=timeout, max_retries=max_retries)


def _name_body(first_name: Any, last_name: Any, needs_last_name: bool = True) -> Dict[str, str]:
    if last_name is None and not needs_last_name:
        last_name = ""
    if not isinstance(first_name, str) or not isinstance(last_name, str):
        raise TypeError("first_name and last_name must be strings.")
    first, last = first_name.strip(), last_name.strip()
    if not first:
        raise ValueError("first_name is required.")
    if last:
        return {"firstName": first, "lastName": last}
    if needs_last_name:
        raise ValueError("last_name is required: this call needs both names.")
    return {"firstName": first}


def _positive(value: Any, name: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not value > 0 or value != value or value == float("inf"):
        raise ValueError(f"{name} must be a number of seconds above 0.")
    return float(value)


def _retries(value: Any) -> int:
    if isinstance(value, bool) or not isinstance(value, int) or value < 0:
        raise ValueError("max_retries must be a whole number of 0 or more.")
    return value


def _positive_or_none(value: Any) -> Optional[float]:
    return None if value is None else _positive(value, "timeout")


def _retries_or_none(value: Any) -> Optional[int]:
    return None if value is None else _retries(value)
