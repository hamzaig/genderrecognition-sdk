from __future__ import annotations

import http.client
import json
import random
import socket
import ssl
import time
import urllib.error
import urllib.request
from email.utils import parsedate_to_datetime
from typing import Any, Dict, Mapping, Optional

from ._errors import APIConnectionError, APIError, APITimeoutError, error_from_response
from ._version import __version__

USER_AGENT = f"genderrecognition-python/{__version__}"

# Statuses that can pass by themselves. The API refunds the quota of a failed
# request, so a retry normally costs nothing extra; it is charged twice only
# when the first attempt finished on the server after the connection broke.
RETRY_STATUSES = frozenset({408, 429, 500, 502, 503, 504})


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    # urllib would resend a redirected POST as a GET without its body.
    def redirect_request(self, req, fp, code, msg, headers, newurl):  # type: ignore[no-untyped-def]
        return None


def _ssl_context() -> ssl.SSLContext:
    context = ssl.create_default_context()
    # Some Python installs (python.org builds on macOS) start with an empty CA
    # store. Use certifi's bundle then, when it is installed.
    if not context.cert_store_stats().get("x509_ca"):
        try:
            import certifi  # type: ignore[import-not-found]
        except ImportError:
            pass
        else:
            context.load_verify_locations(certifi.where())
    return context


class Core:
    def __init__(self, api_key: str, base_url: str, timeout: float, max_retries: int, headers: Mapping[str, str]) -> None:
        self.api_key = api_key
        self.base_url = base_url
        self.timeout = timeout
        self.max_retries = max_retries
        self.headers = dict(headers)
        self._opener = urllib.request.build_opener(urllib.request.HTTPSHandler(context=_ssl_context()), _NoRedirect())

    def __repr__(self) -> str:  # never show the key
        return f"Core(base_url={self.base_url!r})"

    def send(
        self,
        path: str,
        body: Optional[bytes],
        content_type: Optional[str],
        *,
        accept: str = "application/json",
        as_text: bool = False,
        timeout: Optional[float] = None,
        max_retries: Optional[int] = None,
    ) -> Any:
        timeout = self.timeout if timeout is None else timeout
        max_retries = self.max_retries if max_retries is None else max_retries
        url = self.base_url + path
        # urllib capitalises header names, so a later key wins over an earlier one
        # that differs only in case: extra headers may replace Accept and
        # User-Agent, but never Content-Type or the key.
        headers = {"Accept": accept, "User-Agent": USER_AGENT}
        headers.update((key, value) for key, value in self.headers.items() if key.lower() not in ("apikey", "content-type"))
        # No body means a GET, which has no Content-Type.
        if content_type is not None:
            headers["Content-Type"] = content_type
        headers["apiKey"] = self.api_key

        attempt = 0
        while True:
            request = urllib.request.Request(url, data=body, headers=headers, method="GET" if body is None else "POST")
            try:
                with self._opener.open(request, timeout=timeout) as response:
                    status = response.status
                    response_headers = _lower(response.headers)
                    raw = response.read()
            except urllib.error.HTTPError as error:
                status = error.code
                response_headers = _lower(error.headers)
                try:
                    raw = error.read()
                except Exception:
                    raw = b""
                finally:
                    error.close()
            except urllib.error.URLError as error:
                reason = error.reason
                if isinstance(reason, (socket.timeout, TimeoutError)):
                    raise APITimeoutError(f"No response within {timeout:g} s.") from error
                if isinstance(reason, ssl.SSLCertVerificationError):
                    raise APIConnectionError(
                        f"Could not verify the TLS certificate of {self.base_url}: {reason}. "
                        "On macOS, run 'Install Certificates.command' from your Python folder, or pip install certifi."
                    ) from error
                if attempt < max_retries:
                    _sleep(_backoff(attempt))
                    attempt += 1
                    continue
                raise APIConnectionError(f"Could not reach {self.base_url}: {reason}") from error
            except (socket.timeout, TimeoutError) as error:
                raise APITimeoutError(f"No response within {timeout:g} s.") from error
            except (http.client.HTTPException, OSError) as error:
                if attempt < max_retries:
                    _sleep(_backoff(attempt))
                    attempt += 1
                    continue
                raise APIConnectionError(f"Could not reach {self.base_url}: {error!r}") from error

            if 200 <= status < 300:
                text = _decode(raw, response_headers)
                return text if as_text else _parse_json(status, text, response_headers)
            if 300 <= status < 400:
                location = response_headers.get("location", "another address")
                raise APIError(status, f"The API redirected to {location}. Check base_url.", body=_decode(raw, response_headers), headers=response_headers)
            if attempt < max_retries and status in RETRY_STATUSES:
                _sleep(_retry_delay(response_headers, attempt))
                attempt += 1
                continue
            raise error_from_response(status, _parse_loose(_decode(raw, response_headers)), response_headers)


def _lower(headers: Any) -> Dict[str, str]:
    return {key.lower(): value for key, value in (headers.items() if headers is not None else [])}


def _decode(raw: bytes, headers: Mapping[str, str]) -> str:
    charset = "utf-8"
    for piece in headers.get("content-type", "").split(";")[1:]:
        key, _, value = piece.strip().partition("=")
        if key.lower() == "charset" and value:
            charset = value.strip('"')
    try:
        text = raw.decode(charset, errors="replace")
    except LookupError:
        text = raw.decode("utf-8", errors="replace")
    return text[1:] if text.startswith("\ufeff") else text


def _parse_json(status: int, text: str, headers: Mapping[str, str]) -> Any:
    if not text.strip():
        return {}
    try:
        return json.loads(text)
    except ValueError:
        raise APIError(status, "The API returned a response that is not JSON.", body=text, headers=headers) from None


def _parse_loose(text: str) -> Any:
    try:
        return json.loads(text)
    except ValueError:
        return text


def _backoff(attempt: int) -> float:
    return min(8.0, 0.5 * 2**attempt) * (0.75 + random.random() * 0.5)


def _retry_delay(headers: Mapping[str, str], attempt: int) -> float:
    value = headers.get("retry-after")
    if value:
        try:
            seconds = float(value)
        except ValueError:
            try:
                seconds = parsedate_to_datetime(value).timestamp() - time.time()
            except (TypeError, ValueError, IndexError, OverflowError):
                seconds = -1.0
        if seconds >= 0:
            return min(seconds, 60.0)
    return _backoff(attempt)


def _sleep(seconds: float) -> None:
    time.sleep(seconds)
