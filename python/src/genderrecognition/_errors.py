from __future__ import annotations

import re
from typing import Any, Dict, Mapping, Optional, Tuple


class GenderRecognitionError(Exception):
    """Base class of the errors this package raises for a failed API call.

    Wrong arguments (a missing name, an unsupported model) raise ``TypeError``
    or ``ValueError`` before any request is sent; a file that can't be read
    raises Python's own ``OSError``.
    """


class APIError(GenderRecognitionError):
    """The API answered with an HTTP error status."""

    def __init__(
        self,
        status: int,
        message: str,
        *,
        code: Optional[str] = None,
        detailed_message: Optional[str] = None,
        details: Optional[Mapping[str, Any]] = None,
        suggested_action: Optional[str] = None,
        body: Any = None,
        headers: Optional[Mapping[str, str]] = None,
    ) -> None:
        super().__init__(message)
        #: HTTP status code.
        self.status = status
        self.message = message
        #: Machine-readable code when the API sends one, for example ``RATE_LIMIT_EXCEEDED``.
        self.code = code
        #: Extra explanation when the API sends one.
        self.detailed_message = detailed_message
        #: Structured details when the API sends them, for example ``{"limit", "used", "reset_date"}``.
        self.details = dict(details) if details is not None else None
        #: What the API suggests doing next, when it says.
        self.suggested_action = suggested_action
        #: The response body: parsed JSON, or the raw text when it is not JSON.
        self.body = body
        #: Response headers, with lower-case names.
        self.headers = dict(headers or {})


class BadRequestError(APIError):
    """HTTP 400 and other 4xx: the request was not valid (missing name, unsupported file type...)."""


class AuthenticationError(APIError):
    """HTTP 401: no API key or an invalid key. An older 404 "Invalid API key" answer is treated the same."""


class QuotaExceededError(APIError):
    """Not enough requests left on the key (HTTP 402, or 400 with ``RATE_LIMIT_EXCEEDED``)."""


class NotFoundError(APIError):
    """HTTP 404: usually a wrong ``base_url``."""


class RateLimitError(APIError):
    """HTTP 429: too many requests in a short time."""


class InternalServerError(APIError):
    """HTTP 5xx: the API could not process the request."""


class APIConnectionError(GenderRecognitionError):
    """The API could not be reached (DNS, refused or reset connection)."""


class APITimeoutError(APIConnectionError):
    """No answer within the timeout."""


def error_from_response(status: int, body: Any, headers: Optional[Mapping[str, str]] = None) -> APIError:
    """Pick the error class and message for an HTTP error response."""
    message, extra = _describe(status, body)
    kwargs: Dict[str, Any] = dict(extra, body=body, headers=headers)
    if status == 401 or (status == 404 and re.search(r"invalid api key", message, re.I)):
        return AuthenticationError(status, message, **kwargs)
    if status == 402 or extra.get("code") == "RATE_LIMIT_EXCEEDED" or re.search(r"insufficient remaining requests", message, re.I):
        return QuotaExceededError(status, message, **kwargs)
    if status == 429:
        return RateLimitError(status, message, **kwargs)
    if status == 404:
        return NotFoundError(status, message, **kwargs)
    if status >= 500:
        return InternalServerError(status, message, **kwargs)
    if status >= 400:
        return BadRequestError(status, message, **kwargs)
    return APIError(status, message, **kwargs)


# The API sends either {"error": "text", "code": "..."} (the code is not always there) or
# {"error": {"code", "message", "detailedMessage", "details", "suggested_action"}}.
def _describe(status: int, body: Any) -> Tuple[str, Dict[str, Any]]:
    message = f"Request failed with HTTP {status}"
    extra: Dict[str, Any] = {}
    if isinstance(body, dict):
        error = body.get("error")
        if isinstance(error, str) and error.strip():
            message = error
        elif isinstance(error, dict):
            if isinstance(error.get("message"), str) and error["message"]:
                message = error["message"]
            elif isinstance(error.get("code"), str) and error["code"]:
                message = error["code"]
            if isinstance(error.get("code"), str):
                extra["code"] = error["code"]
            if isinstance(error.get("detailedMessage"), str):
                extra["detailed_message"] = error["detailedMessage"]
            if isinstance(error.get("details"), dict):
                extra["details"] = error["details"]
            if isinstance(error.get("suggested_action"), str):
                extra["suggested_action"] = error["suggested_action"]
        elif isinstance(body.get("message"), str) and body["message"].strip():
            message = body["message"]
        if "code" not in extra and isinstance(body.get("code"), str):
            extra["code"] = body["code"]
    elif isinstance(body, str):
        text = body.strip()
        if text and len(text) <= 300 and not text.startswith("<"):
            message = f"{message}: {text}"
    return message, extra
