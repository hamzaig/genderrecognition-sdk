import asyncio
import io
import os
import pathlib
import tempfile
import unittest
from unittest import mock

from helpers import JPEG, PNG, MockApi, wav_bytes

import genderrecognition
from genderrecognition import (
    APIConnectionError,
    APIError,
    APITimeoutError,
    AsyncGenderRecognition,
    AuthenticationError,
    BadRequestError,
    GenderRecognition,
    GenderRecognitionError,
    InternalServerError,
    NotFoundError,
    QuotaExceededError,
    RateLimitError,
)
from genderrecognition._files import sniff

KEY = "test-key-123"
NAME_OK = {"success": True, "name": "Alex Valen", "gender": "Unisex", "confidence": 85, "remainingRequests": 2999}
QUOTA = {
    "error": {
        "code": "RATE_LIMIT_EXCEEDED",
        "message": "You have exceeded your free tier limit of 300 requests.",
        "detailedMessage": "Insufficient remaining requests. Required: 1, Available: 0",
        "details": {"limit": 300, "used": 300, "reset_date": "2026-07-01T00:00:00.000Z"},
        "suggested_action": "Please upgrade to a premium plan to continue using the API.",
    }
}
OK = lambda request, count: {"json": {"success": True}}  # noqa: E731


class ApiTest(unittest.TestCase):
    def api(self, handler=None, **options):
        api = MockApi(handler)
        self.addCleanup(api.close)
        return api, GenderRecognition(KEY, base_url=api.base_url, **options)

    def temp_file(self, name, data):
        folder = tempfile.mkdtemp(prefix="gvr-sdk-")
        path = os.path.join(folder, name)
        with open(path, "wb") as handle:
            handle.write(data)
        return path


class ClientSetup(unittest.TestCase):
    def test_version_and_exports(self):
        self.assertRegex(genderrecognition.__version__, r"^\d+\.\d+\.\d+$")
        for name in genderrecognition.__all__:
            self.assertTrue(hasattr(genderrecognition, name), name)

    def test_api_key_from_argument_or_environment(self):
        with mock.patch.dict(os.environ, {}, clear=False):
            os.environ.pop("GENDERRECOGNITION_API_KEY", None)
            with self.assertRaises(GenderRecognitionError) as caught:
                GenderRecognition()
            self.assertIn("GENDERRECOGNITION_API_KEY", str(caught.exception))
            with self.assertRaises(GenderRecognitionError):
                GenderRecognition("   ")
            os.environ["GENDERRECOGNITION_API_KEY"] = "from-env"
            self.assertIsInstance(GenderRecognition(), GenderRecognition)
            self.assertIsInstance(AsyncGenderRecognition(), AsyncGenderRecognition)

    def test_bad_options_are_refused(self):
        for options in ({"timeout": 0}, {"timeout": -1}, {"timeout": True}, {"max_retries": -1}, {"max_retries": 1.5}, {"max_retries": True}, {"base_url": "ftp://example.com"}):
            with self.subTest(options=options), self.assertRaises(ValueError):
                GenderRecognition(KEY, **options)

    def test_repr_never_shows_the_key(self):
        self.assertNotIn(KEY, repr(GenderRecognition(KEY)))
        self.assertNotIn(KEY, repr(AsyncGenderRecognition(KEY)))


class Names(ApiTest):
    def test_name_endpoints_post_json_with_the_key(self):
        api, gvr = self.api(lambda r, n: {"json": NAME_OK})
        calls = [
            (gvr.gender_by_name, "/v1/voice-gender-recognition/api/name"),
            (gvr.age_by_name, "/v1/voice-gender-recognition/api/age"),
            (gvr.ethnicity_by_name, "/v1/voice-gender-recognition/api/ethnicity"),
            (gvr.language_by_name, "/v1/voice-gender-recognition/api/language"),
        ]
        for method, path in calls:
            self.assertEqual(method(" Alex ", "Valen"), NAME_OK)
            request = api.requests[-1]
            self.assertEqual((request.method, request.path), ("POST", path))
            self.assertEqual(request.headers["apikey"], KEY)
            self.assertEqual(request.headers["content-type"], "application/json")
            self.assertEqual(request.headers["accept"], "application/json")
            self.assertEqual(request.headers["user-agent"], f"genderrecognition-python/{genderrecognition.__version__}")
            self.assertEqual(request.json(), {"firstName": "Alex", "lastName": "Valen"})

    def test_names_are_checked_before_any_request(self):
        api, gvr = self.api()
        for call in (gvr.age_by_name, gvr.ethnicity_by_name, gvr.language_by_name):
            with self.assertRaisesRegex(ValueError, "last_name is required"):
                call("Alex", "")
        with self.assertRaises(ValueError):
            gvr.gender_by_name("  ", "Valen")
        with self.assertRaises(TypeError):
            gvr.age_by_name("Alex", None)  # type: ignore[arg-type]
        self.assertEqual(api.requests, [])


class FirstNameAlone(ApiTest):
    def test_gender_by_name_works_with_a_first_name_alone(self):
        api, gvr = self.api(lambda r, n: {"json": NAME_OK})
        self.assertEqual(gvr.gender_by_name(" Maria "), NAME_OK)
        self.assertEqual(gvr.gender_by_name("Maria", "  "), NAME_OK)
        self.assertEqual([r.json() for r in api.requests], [{"firstName": "Maria"}, {"firstName": "Maria"}])


class Account(ApiTest):
    def test_account_sends_a_get_without_a_body(self):
        api, gvr = self.api(lambda r, n: {"json": {"success": True, "remainingRequests": 135}}, headers={"content-type": "text/plain"})
        self.assertEqual(gvr.account(), {"success": True, "remainingRequests": 135})
        self.assertEqual(len(api.requests), 1)
        request = api.requests[0]
        self.assertEqual((request.method, request.path), ("GET", "/v1/account"))
        self.assertEqual(request.headers["apikey"], KEY)
        self.assertEqual(request.headers["accept"], "application/json")
        self.assertEqual(request.headers["user-agent"], f"genderrecognition-python/{genderrecognition.__version__}")
        self.assertNotIn("content-type", request.headers)
        self.assertNotIn("content-length", request.headers)
        self.assertEqual(request.body, b"")

    def test_account_with_a_bad_key_is_an_authentication_error(self):
        api, gvr = self.api(lambda r, n: {"status": 401, "json": {"error": "Invalid API key", "code": "INVALID_API_KEY"}})
        with self.assertRaises(AuthenticationError) as caught:
            gvr.account()
        error = caught.exception
        self.assertEqual((error.status, error.message, error.code), (401, "Invalid API key", "INVALID_API_KEY"))
        self.assertEqual(len(api.requests), 1)


class Uploads(ApiTest):
    def test_voice_model_picks_the_endpoint(self):
        api, gvr = self.api(lambda r, n: {"json": {"success": True, "gender": "female", "confidence": 92}})
        wav = wav_bytes()
        gvr.gender_by_voice(wav)
        gvr.gender_by_voice(wav, model="v2")
        gvr.gender_by_voice(wav, model="v3")
        self.assertEqual([r.path for r in api.requests], [
            "/v1/voice-gender-recognition/api",
            "/v1/voice-gender-recognition/api/v2",
            "/v1/voice-gender-recognition/api/v3",
        ])
        with self.assertRaises(ValueError):
            gvr.gender_by_voice(wav, model="v4")  # type: ignore[arg-type]
        self.assertEqual(len(api.requests), 3)

    def test_every_file_endpoint_uses_its_path_and_field(self):
        api, gvr = self.api(OK)
        wav = wav_bytes()
        calls = [
            (lambda: gvr.voice_age(wav), "/v1/voice-age/api"),
            (lambda: gvr.deepfake_voice_detection(wav), "/v1/deep-voice-fake/api"),
            (lambda: gvr.speech_emotion(wav), "/v1/speech-emotion/api"),
            (lambda: gvr.audio_quality(wav), "/v1/audio/quality/api"),
            (lambda: gvr.gender_by_image(PNG), "/v1/image-gender/api"),
            (lambda: gvr.age_by_image(JPEG), "/v1/image-gender/api/age"),
            (lambda: gvr.validate_csv(b"firstName,lastName\nAlex,Valen\n"), "/v1/voice-gender-recognition/api/csv/validate"),
        ]
        for call, path in calls:
            call()
            request = api.requests[-1]
            self.assertEqual(request.path, path)
            self.assertEqual(request.headers["apikey"], KEY)
            self.assertRegex(request.headers["content-type"], r"^multipart/form-data; boundary=")
            self.assertIn("file", request.form())

    def test_a_local_path_is_read_and_keeps_its_name(self):
        api, gvr = self.api(OK)
        path = self.temp_file("call.wav", wav_bytes())
        gvr.voice_age(path)
        gvr.voice_age(pathlib.Path(path))
        gvr.voice_age(pathlib.Path(path).as_uri())
        for request in api.requests:
            part = request.form()["file"]
            self.assertEqual((part["filename"], part["type"], part["data"]), ("call.wav", "audio/wav", wav_bytes()))
        with self.assertRaises(FileNotFoundError):
            gvr.voice_age(os.path.join(tempfile.gettempdir(), "no-such-file-gvr.wav"))

    def test_bytes_get_a_name_and_type_from_their_first_bytes(self):
        api, gvr = self.api(OK)
        gvr.voice_age(wav_bytes())
        gvr.gender_by_image(bytearray(PNG))
        gvr.age_by_image(memoryview(JPEG))
        gvr.voice_age(b"not audio")
        gvr.validate_csv(b"first_name,last_name\nMina,Orlani\n")
        parts = [r.form()["file"] for r in api.requests]
        self.assertEqual([(p["filename"], p["type"]) for p in parts], [
            ("audio.wav", "audio/wav"),
            ("image.png", "image/png"),
            ("image.jpg", "image/jpeg"),
            ("audio", "application/octet-stream"),
            ("names.csv", "text/csv"),
        ])
        self.assertEqual(parts[1]["data"], PNG)
        self.assertEqual(parts[2]["data"], JPEG)

    def test_open_files_and_tuples(self):
        api, gvr = self.api(OK)
        wav = wav_bytes()
        path = self.temp_file("take 2.flac", wav)
        with open(path, "rb") as handle:
            gvr.voice_age(handle)
        gvr.voice_age(io.BytesIO(wav))
        gvr.voice_age(("recording", wav))
        gvr.voice_age(wav, filename="named.wav")
        gvr.voice_age((None, wav, "audio/ogg"))
        gvr.voice_age(("clip.mp3", io.BytesIO(wav)))
        csv_path = self.temp_file("people.csv", b"firstName,lastName\nAlex,Valen\n")
        with open(csv_path, encoding="utf-8") as text_handle:
            gvr.validate_csv(text_handle)
        parts = [r.form()["file"] for r in api.requests]
        self.assertEqual([(p["filename"], p["type"]) for p in parts], [
            ("take 2.flac", "audio/flac"),
            ("audio.wav", "audio/wav"),
            ("recording.wav", "audio/wav"),
            ("named.wav", "audio/wav"),
            ("audio.ogg", "audio/ogg"),
            ("clip.mp3", "audio/mpeg"),
            ("people.csv", "text/csv"),
        ])
        for part in parts[:-1]:
            self.assertEqual(part["data"], wav)
        self.assertEqual(parts[-1]["data"], b"firstName,lastName\nAlex,Valen\n")

    def test_web_urls_and_wrong_inputs_are_refused_before_sending(self):
        api, gvr = self.api()
        with self.assertRaisesRegex(ValueError, "gender_by_voice_url"):
            gvr.gender_by_image("https://example.com/photo.jpg")
        with self.assertRaisesRegex(ValueError, "looks like file contents"):
            gvr.validate_csv("firstName,lastName\nAlex,Valen\n")
        with self.assertRaises(TypeError):
            gvr.voice_age(42)  # type: ignore[arg-type]
        with self.assertRaises(TypeError):
            gvr.voice_age(("a", "b", "c", "d"))
        self.assertEqual(api.requests, [])

    def test_gender_by_voice_url_sends_json(self):
        api, gvr = self.api(lambda r, n: {"json": {"success": True, "gender": "male", "remainingRequests": 2999}})
        self.assertEqual(gvr.gender_by_voice_url("https://cdn.example.com/clip.mp3")["gender"], "male")
        self.assertEqual(api.requests[0].path, "/v1/voice-gender-recognition/api/url")
        self.assertEqual(api.requests[0].json(), {"url": "https://cdn.example.com/clip.mp3"})
        for bad in ("ftp://example.com/a.wav", "", "https://"):
            with self.assertRaises(ValueError):
                gvr.gender_by_voice_url(bad)
        self.assertEqual(len(api.requests), 1)

    def test_speaker_verification_sends_both_files(self):
        api, gvr = self.api(lambda r, n: {"json": {"success": True, "same_speaker": True, "similarity": 87, "threshold": 70}})
        self.assertTrue(gvr.speaker_verification(wav_bytes(), ("candidate.wav", wav_bytes()))["same_speaker"])
        form = api.requests[0].form()
        self.assertEqual(api.requests[0].path, "/v1/speaker-verification/api")
        self.assertEqual(form["reference"]["filename"], "audio.wav")
        self.assertEqual(form["candidate"]["filename"], "candidate.wav")

    def test_process_csv_returns_json_or_csv_text(self):
        csv_out = "firstName,lastName,gender\nAlex,Valen,Unisex\n"

        def handler(request, count):
            if "responseFormat" in request.form():
                return {"text": csv_out, "headers": {}}
            return {"json": {"success": True, "data": [], "summary": {"totalRows": 0, "processedRows": 0, "remainingRequests": 5}}}

        api, gvr = self.api(handler)
        csv_in = b"firstName,lastName\nAlex,Valen\n"
        self.assertEqual(gvr.process_csv(csv_in)["summary"]["remainingRequests"], 5)
        self.assertEqual(gvr.process_csv(csv_in, response_format="csv"), csv_out)
        self.assertEqual(api.requests[1].form()["responseFormat"]["data"], b"csv")
        self.assertEqual(api.requests[1].headers["accept"], "text/csv, application/json")
        with self.assertRaises(ValueError):
            gvr.process_csv(csv_in, response_format="xml")  # type: ignore[call-overload]


class Extensions(ApiTest):
    def test_the_name_sent_always_ends_in_an_accepted_extension(self):
        api, gvr = self.api(OK)
        wav = wav_bytes()
        gvr.voice_age(wav, filename="voice.wave")
        gvr.voice_age(wav, filename="upload.bin")
        gvr.voice_age(("clip.oga", b"OggS\0\0\0\0"))
        gvr.voice_age(self.temp_file("call.2024", wav))
        gvr.voice_age(self.temp_file("video.MP4", b"\0\0\0\x20ftypisom"))
        gvr.gender_by_image(JPEG, filename="photo.jfif")
        gvr.validate_csv(b"ID3,lastName\nAlex,Valen\n")
        gvr.validate_csv(b"firstName,lastName\n", filename="people.txt")
        parts = [r.form()["file"] for r in api.requests]
        self.assertEqual([(p["filename"], p["type"]) for p in parts], [
            ("voice.wave.wav", "audio/wav"),
            ("upload.bin.wav", "audio/wav"),
            ("clip.oga.ogg", "audio/ogg"),
            ("call.2024.wav", "audio/wav"),
            ("video.MP4", "audio/mp4"),
            ("photo.jfif.jpg", "image/jpeg"),
            ("names.csv", "text/csv"),
            ("people.txt.csv", "text/csv"),
        ])

    def test_process_csv_does_not_retry_unless_asked(self):
        api, gvr = self.api(lambda r, n: {"status": 503, "json": {"error": "busy"}, "headers": {"Retry-After": "0"}}, max_retries=2)
        csv_in = b"firstName,lastName\nAlex,Valen\n"
        with self.assertRaises(InternalServerError):
            gvr.process_csv(csv_in)
        self.assertEqual(len(api.requests), 1)
        with self.assertRaises(InternalServerError):
            gvr.process_csv(csv_in, response_format="csv")
        self.assertEqual(len(api.requests), 2)
        with self.assertRaises(InternalServerError):
            gvr.process_csv(csv_in, max_retries=1)
        self.assertEqual(len(api.requests), 4)
        with self.assertRaises(InternalServerError):
            gvr.validate_csv(csv_in)
        self.assertEqual(len(api.requests), 7)

    def test_bad_per_call_options_are_refused_before_any_request(self):
        api, gvr = self.api()
        for timeout in (0, -5, float("inf"), float("nan"), "60", True):
            with self.subTest(timeout=timeout), self.assertRaises(ValueError):
                gvr.gender_by_name("Alex", "Valen", timeout=timeout)
        for retries in (-1, 1.5, True):
            with self.subTest(retries=retries), self.assertRaises(ValueError):
                gvr.voice_age(wav_bytes(), max_retries=retries)
        self.assertEqual(api.requests, [])

    def test_a_403_from_a_proxy_is_not_reported_as_a_key_problem(self):
        api, gvr = self.api(lambda r, n: {"status": 403, "text": "Forbidden"})
        with self.assertRaises(BadRequestError) as caught:
            gvr.gender_by_name("Alex", "Valen")
        self.assertNotIsInstance(caught.exception, AuthenticationError)
        self.assertEqual(caught.exception.status, 403)


class Errors(ApiTest):
    def test_http_errors_become_typed_errors(self):
        cases = [
            (401, {"error": "API key is required"}, AuthenticationError, "API key is required"),
            (404, {"error": "Invalid API key"}, AuthenticationError, "Invalid API key"),
            (404, {"error": "Route not found"}, NotFoundError, "Route not found"),
            (400, QUOTA, QuotaExceededError, QUOTA["error"]["message"]),
            (400, {"error": "Insufficient remaining requests"}, QuotaExceededError, "Insufficient remaining requests"),
            (402, {}, QuotaExceededError, "Request failed with HTTP 402"),
            (400, {"error": "First name is required"}, BadRequestError, "First name is required"),
            (415, "Unsupported", BadRequestError, "Request failed with HTTP 415: Unsupported"),
            (429, {"error": "Too many requests from this IP, please try again after some time", "status": 429}, RateLimitError, "Too many requests from this IP, please try again after some time"),
            (500, {"error": "Internal server error"}, InternalServerError, "Internal server error"),
            (502, "<html><body>Bad gateway</body></html>", InternalServerError, "Request failed with HTTP 502"),
        ]
        for status, body, error_class, message in cases:
            with self.subTest(status=status, body=body):
                reply = {"status": status, "text": body} if isinstance(body, str) else {"status": status, "json": body}
                api, gvr = self.api(lambda r, n, reply=reply: reply, max_retries=0)
                with self.assertRaises(error_class) as caught:
                    gvr.gender_by_name("Alex", "Valen")
                error = caught.exception
                self.assertIsInstance(error, APIError)
                self.assertIsInstance(error, GenderRecognitionError)
                self.assertEqual((error.status, error.message, str(error)), (status, message, message))
                self.assertEqual(error.body, body)

        api, gvr = self.api(lambda r, n: {"status": 400, "json": QUOTA})
        with self.assertRaises(QuotaExceededError) as caught:
            gvr.voice_age(wav_bytes())
        error = caught.exception
        self.assertEqual(error.code, "RATE_LIMIT_EXCEEDED")
        self.assertEqual(error.detailed_message, QUOTA["error"]["detailedMessage"])
        self.assertEqual(error.details, QUOTA["error"]["details"])
        self.assertEqual(error.suggested_action, QUOTA["error"]["suggested_action"])
        self.assertTrue(error.headers["content-type"].startswith("application/json"))

    def test_retries_503_and_429_then_succeeds(self):
        def handler(request, count):
            if count < 3:
                return {"status": 503 if count == 1 else 429, "json": {"error": "busy"}, "headers": {"Retry-After": "0"}}
            return {"json": NAME_OK}

        api, gvr = self.api(handler)
        self.assertEqual(gvr.gender_by_name("Alex", "Valen"), NAME_OK)
        self.assertEqual(len(api.requests), 3)

    def test_no_retry_for_400_and_max_retries_0(self):
        api, gvr = self.api(lambda r, n: {"status": 400, "json": {"error": "Last name is required"}})
        with self.assertRaises(BadRequestError):
            gvr.gender_by_name("Alex", "Valen")
        self.assertEqual(len(api.requests), 1)

        api, gvr = self.api(lambda r, n: {"status": 503, "json": {"error": "busy"}, "headers": {"Retry-After": "0"}})
        with self.assertRaises(InternalServerError):
            gvr.gender_by_name("Alex", "Valen", max_retries=0)
        self.assertEqual(len(api.requests), 1)
        with self.assertRaises(InternalServerError):
            gvr.gender_by_name("Alex", "Valen", max_retries=1)
        self.assertEqual(len(api.requests), 3)

    def test_a_dropped_connection_is_retried(self):
        api, gvr = self.api(lambda r, n: {"drop": True} if n == 1 else {"json": NAME_OK})
        with mock.patch("genderrecognition._core._sleep"):
            self.assertEqual(gvr.gender_by_name("Alex", "Valen"), NAME_OK)
        self.assertEqual(len(api.requests), 2)

    def test_an_unreachable_api_is_a_connection_error(self):
        api = MockApi()
        dead_url = api.base_url
        api.close()
        gvr = GenderRecognition(KEY, base_url=dead_url, max_retries=0)
        with self.assertRaises(APIConnectionError) as caught:
            gvr.gender_by_name("Alex", "Valen")
        self.assertNotIsInstance(caught.exception, APITimeoutError)
        self.assertRegex(str(caught.exception), r"^Could not reach http://127\.0\.0\.1:\d+: ")

    def test_a_slow_answer_times_out_without_a_retry(self):
        api, gvr = self.api(lambda r, n: {"json": NAME_OK, "delay": 1.5})
        with self.assertRaises(APITimeoutError) as caught:
            gvr.gender_by_name("Alex", "Valen", timeout=0.2)
        self.assertIsInstance(caught.exception, APIConnectionError)
        self.assertEqual(str(caught.exception), "No response within 0.2 s.")
        self.assertEqual(len(api.requests), 1)

    def test_success_that_is_not_json(self):
        api, gvr = self.api(lambda r, n: {"text": "<html>ok</html>"})
        with self.assertRaises(APIError) as caught:
            gvr.gender_by_name("Alex", "Valen")
        self.assertEqual(caught.exception.status, 200)
        api, gvr = self.api(lambda r, n: {"text": ""})
        self.assertEqual(gvr.gender_by_name("Alex", "Valen"), {})

    def test_redirects_are_not_followed(self):
        api, gvr = self.api(lambda r, n: {"status": 308, "text": "", "headers": {"Location": "https://elsewhere.example/v1"}})
        with self.assertRaisesRegex(APIError, "redirected to https://elsewhere.example/v1"):
            gvr.gender_by_name("Alex", "Valen")
        self.assertEqual(len(api.requests), 1)

    def test_extra_headers_never_replace_the_key(self):
        api = MockApi(lambda r, n: {"json": NAME_OK})
        self.addCleanup(api.close)
        gvr = GenderRecognition(KEY, base_url=api.base_url + "/", headers={"X-Trace": "abc", "APIKEY": "other", "content-type": "text/plain"})
        gvr.gender_by_name("Alex", "Valen")
        request = api.requests[0]
        self.assertEqual(request.path, "/v1/voice-gender-recognition/api/name")
        self.assertEqual((request.headers["apikey"], request.headers["x-trace"]), (KEY, "abc"))
        self.assertEqual(request.headers["content-type"], "application/json")


class Async(unittest.IsolatedAsyncioTestCase):
    async def test_calls_run_concurrently_and_errors_propagate(self):
        api = MockApi(lambda r, n: {"json": NAME_OK, "delay": 0.3})
        self.addCleanup(api.close)
        gvr = AsyncGenderRecognition(KEY, base_url=api.base_url)
        loop = asyncio.get_running_loop()
        started = loop.time()
        results = await asyncio.gather(*(gvr.gender_by_name("Alex", f"Valen{i}") for i in range(4)))
        self.assertLess(loop.time() - started, 1.0)
        self.assertEqual(results, [NAME_OK] * 4)
        self.assertEqual(sorted(r.json()["lastName"] for r in api.requests), ["Valen0", "Valen1", "Valen2", "Valen3"])
        with self.assertRaises(ValueError):
            await gvr.age_by_name("Alex", "")
        self.assertEqual(await gvr.process_csv(b"firstName,lastName\nA,B\n"), NAME_OK)

    async def test_async_account(self):
        api = MockApi(lambda r, n: {"json": {"success": True, "remainingRequests": 135}})
        self.addCleanup(api.close)
        gvr = AsyncGenderRecognition(KEY, base_url=api.base_url)
        self.assertEqual(await gvr.account(), {"success": True, "remainingRequests": 135})
        self.assertEqual((api.requests[0].method, api.requests[0].path), ("GET", "/v1/account"))

    async def test_async_errors(self):
        api = MockApi(lambda r, n: {"status": 404, "json": {"error": "Invalid API key"}})
        self.addCleanup(api.close)
        gvr = AsyncGenderRecognition(KEY, base_url=api.base_url)
        with self.assertRaises(AuthenticationError):
            await gvr.voice_age(wav_bytes())


class Sniffing(unittest.TestCase):
    def test_file_types_from_first_bytes(self):
        cases = [
            (b"RIFF\0\0\0\0WAVEfmt ", "audio", "audio/wav"),
            (b"RIFF\0\0\0\0WEBPVP8 ", "image", "image/webp"),
            (b"fLaC\0\0\0\x22", "audio", "audio/flac"),
            (b"OggS\0\x02\0\0", "audio", "audio/ogg"),
            (b"FORM\0\0\0\0AIFF", "audio", "audio/aiff"),
            (b"#!AMR\n", "audio", "audio/amr"),
            (b"ID3\x04\0\0\0", "audio", "audio/mpeg"),
            (b"\xff\xfb\x90\x64", "audio", "audio/mpeg"),
            (b"\xff\xf3\x84\x64", "audio", "audio/mpeg"),
            (b"\xff\xf1\x50\x80", "audio", "audio/aac"),
            (b"\x1a\x45\xdf\xa3\x9f", "audio", "audio/webm"),
            (b"\x30\x26\xb2\x75\x8e\x66\xcf\x11", "audio", "audio/x-ms-wma"),
            (b"\x30\x26\xb2\x75\x8e\x66\xcf\x11", "image", None),
            (b"\0\0\0\x20ftypM4A ", "audio", "audio/mp4"),
            (b"\0\0\0\x20ftypheic", "image", None),
            (b"\xff\xd8\xff\xe0", "image", "image/jpeg"),
            (b"\x89PNG\r\n", "image", "image/png"),
            (b"GIF89a", "image", "image/gif"),
            (b"BM\x36\0\0\0", "image", "image/bmp"),
            (b"BM\x36\0\0\0", "audio", None),
            (b"abc", "audio", None),
            (b"hello world", "audio", None),
        ]
        for data, kind, expected in cases:
            with self.subTest(data=data, kind=kind):
                self.assertEqual(sniff(data, kind), expected)


if __name__ == "__main__":
    unittest.main()
