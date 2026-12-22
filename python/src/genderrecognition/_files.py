from __future__ import annotations

import os
import re
import secrets
from typing import IO, Any, List, Mapping, Optional, Tuple, Union

#: Bytes of a file: ``bytes``, ``bytearray``, ``memoryview`` or an open binary file.
BinaryData = Union[bytes, bytearray, memoryview, IO[bytes]]

#: A file to upload. One of:
#:
#: - a local path (``str`` or ``pathlib.Path``);
#: - bytes, or an open file such as ``open("call.wav", "rb")`` or ``io.BytesIO``;
#: - a tuple ``(filename, data)`` or ``(filename, data, content_type)``, where
#:   ``data`` is any of the above.
#:
#: Web URLs are not downloaded: use ``gender_by_voice_url()`` for audio links,
#: or download the file yourself.
FileInput = Union[str, "os.PathLike[str]", BinaryData, Tuple[Any, ...]]

TYPE_BY_EXTENSION = {
    "wav": "audio/wav", "wave": "audio/wav", "mp3": "audio/mpeg", "m4a": "audio/mp4", "mp4": "audio/mp4",
    "aac": "audio/aac", "flac": "audio/flac", "ogg": "audio/ogg", "oga": "audio/ogg", "opus": "audio/opus",
    "webm": "audio/webm", "weba": "audio/webm", "wma": "audio/x-ms-wma", "amr": "audio/amr", "3gp": "audio/3gpp",
    "aif": "audio/aiff", "aiff": "audio/aiff", "au": "audio/basic", "mka": "audio/x-matroska",
    "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "webp": "image/webp", "bmp": "image/bmp",
    "gif": "image/gif", "csv": "text/csv",
}

EXTENSION_BY_TYPE = {
    "audio/wav": "wav", "audio/wave": "wav", "audio/x-wav": "wav", "audio/mpeg": "mp3", "audio/mp3": "mp3",
    "audio/mp4": "m4a", "audio/m4a": "m4a", "audio/x-m4a": "m4a", "audio/aac": "aac", "audio/flac": "flac",
    "audio/x-flac": "flac", "audio/ogg": "ogg", "audio/opus": "opus", "audio/webm": "webm",
    "audio/x-ms-wma": "wma", "audio/amr": "amr", "audio/3gpp": "3gp", "audio/aiff": "aiff",
    "audio/x-aiff": "aiff", "audio/basic": "au", "audio/x-matroska": "mka",
    "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "image/bmp": "bmp", "image/gif": "gif",
    "text/csv": "csv",
}

DEFAULT_NAME = {"audio": "audio", "image": "image", "csv": "names"}

# Extensions the API accepts. Most voice endpoints check the extension itself,
# whatever the MIME type says, so the name sent must end in one of these.
ALLOWED_EXTENSIONS = {
    "audio": frozenset({
        "wav", "mp3", "m4a", "flac", "ogg", "webm", "aac", "opus", "wma", "amr", "3gp", "aiff", "aif", "au", "wv", "ra",
        "ram", "ac3", "mka", "spx", "mid", "midi", "ape", "tta", "shn", "tak", "dsd", "dsf", "dff", "mp4",
    }),
    "image": frozenset({"jpg", "jpeg", "png", "webp", "bmp", "gif"}),
    "csv": frozenset({"csv"}),
}


class Upload:
    __slots__ = ("field", "filename", "content_type", "data")

    def __init__(self, field: str, filename: str, content_type: str, data: bytes) -> None:
        self.field = field
        self.filename = filename
        self.content_type = content_type
        self.data = data


def to_upload(value: Any, kind: str, field: str, filename: Optional[str] = None) -> Upload:
    """Read any FileInput into bytes with a name and content type the API accepts."""
    content_type: Optional[str] = None
    data = value
    if isinstance(value, tuple):
        if len(value) not in (2, 3):
            raise TypeError(f"{field} as a tuple must be (filename, data) or (filename, data, content_type).")
        if value[0] is not None and not isinstance(value[0], str):
            raise TypeError(f"{field}: the file name in the tuple must be a string.")
        filename = filename or value[0]
        data = value[1]
        if len(value) == 3:
            content_type = value[2]

    if isinstance(data, (str, os.PathLike)):
        raw, name = _read_path(data, field)
        filename = filename or name
    elif isinstance(data, (bytes, bytearray, memoryview)):
        raw = bytes(data)
    elif hasattr(data, "read"):
        raw = _read_stream(data, field)
        stream_name = getattr(data, "name", None)
        if not filename and isinstance(stream_name, str) and stream_name and not stream_name.startswith("<"):
            filename = os.path.basename(stream_name)
    else:
        raise TypeError(f"{field} must be a file path, bytes, an open file or a (filename, data) tuple, not {type(data).__name__}.")

    content_type = content_type or _type_from_name(filename) or ("text/csv" if kind == "csv" else sniff(raw[:16], kind)) or "application/octet-stream"
    name = _with_extension((filename or "").strip() or DEFAULT_NAME[kind], content_type, kind)
    return Upload(field, name, content_type, raw)


def _read_path(path: Any, field: str) -> Tuple[bytes, str]:
    text = os.fspath(path)
    if isinstance(text, bytes):
        text = os.fsdecode(text)
    if re.match(r"^https?://", text, re.I):
        raise ValueError(
            f"{field} is a web URL ({text}). Pass a local file path or bytes. For an audio link use "
            "gender_by_voice_url(); for other files download them first, for example with urllib.request.urlopen(url).read()."
        )
    if "\n" in text:
        raise ValueError(f"{field} looks like file contents, but a str is read as a file path. Pass the contents as bytes: text.encode().")
    if text.lower().startswith("file:"):
        from urllib.parse import urlparse
        from urllib.request import url2pathname

        text = url2pathname(urlparse(text).path)
    with open(text, "rb") as handle:
        return handle.read(), os.path.basename(text)


def _read_stream(stream: Any, field: str) -> bytes:
    chunk = stream.read()
    if isinstance(chunk, str):
        return chunk.encode("utf-8")
    if isinstance(chunk, (bytes, bytearray, memoryview)):
        return bytes(chunk)
    raise TypeError(f"{field}.read() must return bytes.")


def _type_from_name(name: Optional[str]) -> Optional[str]:
    match = re.search(r"\.([A-Za-z0-9]+)$", name or "")
    return TYPE_BY_EXTENSION.get(match.group(1).lower()) if match else None


# A name that does not end in an extension the API accepts gets the one for
# its type added: "voice" and "voice.wave" become "voice.wav" and "voice.wave.wav".
def _with_extension(name: str, content_type: str, kind: str) -> str:
    match = re.search(r"\.([A-Za-z0-9]+)$", name)
    if match and match.group(1).lower() in ALLOWED_EXTENSIONS[kind]:
        return name
    extension = EXTENSION_BY_TYPE.get(content_type) or ("csv" if kind == "csv" else None)
    if extension and extension in ALLOWED_EXTENSIONS[kind]:
        return f"{name}.{extension}"
    return name


def sniff(head: bytes, kind: str) -> Optional[str]:
    """Recognise common audio and image formats from their first bytes."""
    if len(head) < 4:
        return None
    b0, b1, b2 = head[0], head[1], head[2]
    tag = head[:4]
    if tag == b"RIFF":
        form = head[8:12]
        if form == b"WAVE":
            return "audio/wav"
        if form == b"WEBP":
            return "image/webp"
        return None
    if tag == b"fLaC":
        return "audio/flac"
    if tag == b"OggS":
        return "audio/ogg"
    if tag == b"FORM" and head[8:11] == b"AIF":
        return "audio/aiff"
    if head[:5] == b"#!AMR":
        return "audio/amr"
    if head[:3] == b"ID3":
        return "audio/mpeg"
    if head[:4] == b"\x1a\x45\xdf\xa3":
        return "audio/webm"
    if head[:4] == b"\x30\x26\xb2\x75":  # ASF: WMA
        return "audio/x-ms-wma" if kind == "audio" else None
    if head[4:8] == b"ftyp":
        return "audio/mp4" if kind == "audio" else None
    if b0 == 0xFF and b1 == 0xD8 and b2 == 0xFF:
        return "image/jpeg"
    if b0 == 0x89 and head[1:4] == b"PNG":
        return "image/png"
    if tag == b"GIF8":
        return "image/gif"
    if b0 == 0xFF and (b1 & 0xF6) == 0xF0:
        return "audio/aac"
    if b0 == 0xFF and (b1 & 0xE0) == 0xE0 and (b1 & 0x06) != 0:
        return "audio/mpeg"
    if kind == "image" and b0 == 0x42 and b1 == 0x4D:
        return "image/bmp"
    return None


def encode_multipart(uploads: List[Upload], fields: Optional[Mapping[str, str]] = None) -> Tuple[bytes, str]:
    """Build a multipart/form-data body. Returns (body, content_type)."""
    boundary = "----genderrecognition" + secrets.token_hex(16)
    out = bytearray()
    for upload in uploads:
        out += f"--{boundary}\r\n".encode()
        out += f'Content-Disposition: form-data; name="{_quote(upload.field)}"; filename="{_quote(upload.filename)}"\r\n'.encode()
        out += f"Content-Type: {upload.content_type}\r\n\r\n".encode()
        out += upload.data
        out += b"\r\n"
    for key, value in (fields or {}).items():
        out += f'--{boundary}\r\nContent-Disposition: form-data; name="{_quote(key)}"\r\n\r\n'.encode()
        out += str(value).encode() + b"\r\n"
    out += f"--{boundary}--\r\n".encode()
    return bytes(out), f"multipart/form-data; boundary={boundary}"


# Same escaping browsers use for form-data names.
def _quote(value: str) -> str:
    return value.replace("\r", "%0D").replace("\n", "%0A").replace('"', "%22")
