"""A local stand-in for the API, for the tests."""

import json
import struct
import threading
import time
from email import policy
from email.parser import BytesParser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Recorded:
    def __init__(self, method, path, headers, body):
        self.method = method
        self.path = path
        self.headers = headers  # lower-case names
        self.body = body

    def json(self):
        return json.loads(self.body.decode("utf-8"))

    def form(self):
        """Parse multipart/form-data with the standard library's email parser."""
        head = b"Content-Type: " + self.headers["content-type"].encode() + b"\r\nMIME-Version: 1.0\r\n\r\n"
        message = BytesParser(policy=policy.default).parsebytes(head + self.body)
        assert message.is_multipart(), "body is not multipart"
        fields = {}
        for part in message.iter_parts():
            name = part.get_param("name", header="content-disposition")
            fields[name] = {
                "filename": part.get_filename(),
                "type": part.get_content_type() if part.get("content-type") else None,
                "data": part.get_payload(decode=True),
            }
        return fields


class MockApi:
    """``handler(request, count)`` returns a dict: status, json or text, headers, delay, drop."""

    def __init__(self, handler=None):
        self.requests = []
        self.handler = handler or (lambda request, count: {"json": {"success": True}})
        api = self

        class Handler(BaseHTTPRequestHandler):
            def do_POST(self):
                length = int(self.headers.get("Content-Length") or 0)
                body = self.rfile.read(length)
                record = Recorded(self.command, self.path, {k.lower(): v for k, v in self.headers.items()}, body)
                api.requests.append(record)
                reply = api.handler(record, len(api.requests)) or {}
                if reply.get("delay"):
                    time.sleep(reply["delay"])
                if reply.get("drop"):
                    self.close_connection = True
                    return
                if "json" in reply:
                    payload = json.dumps(reply["json"]).encode()
                    content_type = "application/json; charset=utf-8"
                else:
                    payload = reply.get("text", "").encode()
                    content_type = "text/plain; charset=utf-8"
                try:
                    self.send_response(reply.get("status", 200))
                    self.send_header("Content-Type", content_type)
                    self.send_header("Content-Length", str(len(payload)))
                    for key, value in reply.get("headers", {}).items():
                        self.send_header(key, value)
                    self.end_headers()
                    self.wfile.write(payload)
                except (BrokenPipeError, ConnectionResetError):
                    pass

            do_GET = do_POST

            def log_message(self, format, *args):  # keep test output quiet
                pass

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.server.daemon_threads = True
        self.thread = threading.Thread(target=self.server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True)
        self.thread.start()
        self.base_url = f"http://127.0.0.1:{self.server.server_address[1]}"

    def close(self):
        self.server.shutdown()
        self.server.server_close()

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()


def wav_bytes():
    """A valid 16 kHz mono WAV file with a few silent samples (52 bytes)."""
    header = b"RIFF" + struct.pack("<I", 44) + b"WAVE" + b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, 16000, 32000, 2, 16)
    return header + b"data" + struct.pack("<I", 8) + b"\x00" * 8


PNG = bytes.fromhex("89504e470d0a1a0a0000000d49484452")
JPEG = bytes.fromhex("ffd8ffe000104a46494600010100")
