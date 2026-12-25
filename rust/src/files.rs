use crate::error::Error;
use std::path::{Path, PathBuf};

/// A file to upload: a local path, or bytes held in memory.
///
/// Methods that take a file accept anything that converts into a `FileInput`:
/// a `&str`, `String`, `&Path` or `PathBuf` is read as a local path, and a
/// `Vec<u8>` or `&[u8]` is sent as the file's bytes.
///
/// ```
/// use genderrecognition::FileInput;
///
/// let from_path = FileInput::path("call.wav");
/// let from_bytes = FileInput::bytes(vec![0u8; 4]).file_name("upload.webm");
/// ```
///
/// Web URLs are not downloaded: use `gender_by_voice_url` for audio links, or
/// download the file yourself and pass its bytes.
#[derive(Debug, Clone)]
pub struct FileInput {
    source: Source,
    file_name: Option<String>,
    content_type: Option<String>,
}

#[derive(Debug, Clone)]
enum Source {
    Path(PathBuf),
    Bytes(Vec<u8>),
}

impl FileInput {
    /// A file on disk. It is read when the request is made, and keeps its own name.
    pub fn path(path: impl Into<PathBuf>) -> Self {
        Self {
            source: Source::Path(path.into()),
            file_name: None,
            content_type: None,
        }
    }

    /// The bytes of a file. Add [`file_name`](Self::file_name) when the format
    /// is not one the SDK recognises from the first bytes.
    pub fn bytes(data: impl Into<Vec<u8>>) -> Self {
        Self {
            source: Source::Bytes(data.into()),
            file_name: None,
            content_type: None,
        }
    }

    /// Reads a whole reader (an open file, a cursor, a decoder) into memory.
    pub fn reader(mut reader: impl std::io::Read) -> std::io::Result<Self> {
        let mut data = Vec::new();
        reader.read_to_end(&mut data)?;
        Ok(Self::bytes(data))
    }

    /// File name with extension to send, for example `call.wav`. Replaces the
    /// path's own name. The API checks the file type by its extension.
    pub fn file_name(mut self, name: impl Into<String>) -> Self {
        self.file_name = Some(name.into());
        self
    }

    /// MIME type to send, for example `audio/wav`. Worked out from the name or
    /// the first bytes when left out.
    pub fn content_type(mut self, content_type: impl Into<String>) -> Self {
        self.content_type = Some(content_type.into());
        self
    }
}

impl From<&str> for FileInput {
    fn from(path: &str) -> Self {
        Self::path(path)
    }
}
impl From<String> for FileInput {
    fn from(path: String) -> Self {
        Self::path(path)
    }
}
impl From<&Path> for FileInput {
    fn from(path: &Path) -> Self {
        Self::path(path)
    }
}
impl From<PathBuf> for FileInput {
    fn from(path: PathBuf) -> Self {
        Self::path(path)
    }
}
impl From<Vec<u8>> for FileInput {
    fn from(data: Vec<u8>) -> Self {
        Self::bytes(data)
    }
}
impl From<&[u8]> for FileInput {
    fn from(data: &[u8]) -> Self {
        Self::bytes(data)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Kind {
    Audio,
    Image,
    Csv,
}

#[derive(Debug)]
pub(crate) struct Upload {
    pub data: Vec<u8>,
    pub file_name: String,
    pub content_type: String,
}

const TYPE_BY_EXTENSION: &[(&str, &str)] = &[
    ("wav", "audio/wav"),
    ("wave", "audio/wav"),
    ("mp3", "audio/mpeg"),
    ("m4a", "audio/mp4"),
    ("mp4", "audio/mp4"),
    ("aac", "audio/aac"),
    ("flac", "audio/flac"),
    ("ogg", "audio/ogg"),
    ("oga", "audio/ogg"),
    ("opus", "audio/opus"),
    ("webm", "audio/webm"),
    ("weba", "audio/webm"),
    ("wma", "audio/x-ms-wma"),
    ("amr", "audio/amr"),
    ("3gp", "audio/3gpp"),
    ("aif", "audio/aiff"),
    ("aiff", "audio/aiff"),
    ("au", "audio/basic"),
    ("mka", "audio/x-matroska"),
    ("jpg", "image/jpeg"),
    ("jpeg", "image/jpeg"),
    ("png", "image/png"),
    ("webp", "image/webp"),
    ("bmp", "image/bmp"),
    ("gif", "image/gif"),
    ("csv", "text/csv"),
];

const EXTENSION_BY_TYPE: &[(&str, &str)] = &[
    ("audio/wav", "wav"),
    ("audio/wave", "wav"),
    ("audio/x-wav", "wav"),
    ("audio/mpeg", "mp3"),
    ("audio/mp3", "mp3"),
    ("audio/mp4", "m4a"),
    ("audio/m4a", "m4a"),
    ("audio/x-m4a", "m4a"),
    ("audio/aac", "aac"),
    ("audio/flac", "flac"),
    ("audio/x-flac", "flac"),
    ("audio/ogg", "ogg"),
    ("audio/opus", "opus"),
    ("audio/webm", "webm"),
    ("audio/x-ms-wma", "wma"),
    ("audio/amr", "amr"),
    ("audio/3gpp", "3gp"),
    ("audio/aiff", "aiff"),
    ("audio/x-aiff", "aiff"),
    ("audio/basic", "au"),
    ("audio/x-matroska", "mka"),
    ("image/jpeg", "jpg"),
    ("image/png", "png"),
    ("image/webp", "webp"),
    ("image/bmp", "bmp"),
    ("image/gif", "gif"),
    ("text/csv", "csv"),
];

// Extensions the API accepts. Most voice endpoints check the extension itself,
// whatever the MIME type says, so the name sent must end in one of these.
const AUDIO_EXTENSIONS: &[&str] = &[
    "wav", "mp3", "m4a", "flac", "ogg", "webm", "aac", "opus", "wma", "amr", "3gp", "aiff", "aif",
    "au", "wv", "ra", "ram", "ac3", "mka", "spx", "mid", "midi", "ape", "tta", "shn", "tak", "dsd",
    "dsf", "dff", "mp4",
];
const IMAGE_EXTENSIONS: &[&str] = &["jpg", "jpeg", "png", "webp", "bmp", "gif"];
const CSV_EXTENSIONS: &[&str] = &["csv"];

fn allowed(kind: Kind) -> &'static [&'static str] {
    match kind {
        Kind::Audio => AUDIO_EXTENSIONS,
        Kind::Image => IMAGE_EXTENSIONS,
        Kind::Csv => CSV_EXTENSIONS,
    }
}

fn lookup(table: &[(&str, &'static str)], key: &str) -> Option<&'static str> {
    table
        .iter()
        .find(|(name, _)| *name == key)
        .map(|(_, value)| *value)
}

/// Reads a [`FileInput`] into bytes with a name and content type the API accepts.
pub(crate) async fn to_upload(input: FileInput, kind: Kind, field: &str) -> Result<Upload, Error> {
    let FileInput {
        source,
        mut file_name,
        content_type,
    } = input;
    let data = match source {
        Source::Bytes(data) => data,
        Source::Path(path) => {
            check_path(&path, field)?;
            let data = tokio::fs::read(&path).await?;
            if file_name.is_none() {
                file_name = path
                    .file_name()
                    .map(|name| name.to_string_lossy().into_owned());
            }
            data
        }
    };
    let content_type = content_type
        .or_else(|| type_from_name(file_name.as_deref()).map(str::to_owned))
        .or_else(|| {
            if kind == Kind::Csv {
                Some("text/csv")
            } else {
                sniff(&data, kind)
            }
            .map(str::to_owned)
        })
        .unwrap_or_else(|| "application/octet-stream".to_owned());
    let name = file_name
        .as_deref()
        .map(str::trim)
        .filter(|name| !name.is_empty())
        .unwrap_or(match kind {
            Kind::Audio => "audio",
            Kind::Image => "image",
            Kind::Csv => "names",
        });
    let file_name = with_extension(name, &content_type, kind);
    Ok(Upload {
        data,
        file_name,
        content_type,
    })
}

fn check_path(path: &Path, field: &str) -> Result<(), Error> {
    let text = path.to_string_lossy();
    if text.contains('\n') || text.contains('\r') {
        return Err(Error::InvalidArgument(format!(
            "{field} looks like file contents, but a string is read as a file path. Pass the contents as bytes, for example FileInput::bytes(text)."
        )));
    }
    let lower = text.to_ascii_lowercase();
    if lower.starts_with("http://") || lower.starts_with("https://") {
        return Err(Error::InvalidArgument(format!(
            "{field} is a web URL ({text}). Pass a local file path or bytes. For an audio link use gender_by_voice_url(); for other files download them first and pass the bytes."
        )));
    }
    Ok(())
}

// The text after the last dot, when it is letters and digits only.
fn extension(name: &str) -> Option<String> {
    let (_, ext) = name.rsplit_once('.')?;
    (!ext.is_empty() && ext.bytes().all(|b| b.is_ascii_alphanumeric()))
        .then(|| ext.to_ascii_lowercase())
}

fn type_from_name(name: Option<&str>) -> Option<&'static str> {
    lookup(TYPE_BY_EXTENSION, &extension(name?)?)
}

// A name that does not end in an extension the API accepts gets the one for
// its type added: "voice" and "voice.wave" become "voice.wav" and "voice.wave.wav".
fn with_extension(name: &str, content_type: &str, kind: Kind) -> String {
    if extension(name).is_some_and(|current| allowed(kind).contains(&current.as_str())) {
        return name.to_owned();
    }
    let extension =
        lookup(EXTENSION_BY_TYPE, content_type).or((kind == Kind::Csv).then_some("csv"));
    match extension {
        Some(extension) if allowed(kind).contains(&extension) => format!("{name}.{extension}"),
        _ => name.to_owned(),
    }
}

/// Recognises common audio and image formats from their first bytes.
pub(crate) fn sniff(bytes: &[u8], kind: Kind) -> Option<&'static str> {
    if bytes.len() < 4 {
        return None;
    }
    let at = |start: usize, tag: &[u8]| bytes.get(start..start + tag.len()) == Some(tag);
    let (b0, b1) = (bytes[0], bytes[1]);
    if at(0, b"RIFF") {
        return if at(8, b"WAVE") {
            Some("audio/wav")
        } else if at(8, b"WEBP") {
            Some("image/webp")
        } else {
            None
        };
    }
    if at(0, b"fLaC") {
        return Some("audio/flac");
    }
    if at(0, b"OggS") {
        return Some("audio/ogg");
    }
    if at(0, b"FORM") && at(8, b"AIF") {
        return Some("audio/aiff");
    }
    if at(0, b"#!AMR") {
        return Some("audio/amr");
    }
    if at(0, b"ID3") {
        return Some("audio/mpeg");
    }
    if at(0, &[0x1a, 0x45, 0xdf, 0xa3]) {
        return Some("audio/webm");
    }
    if at(0, &[0x30, 0x26, 0xb2, 0x75]) {
        return (kind == Kind::Audio).then_some("audio/x-ms-wma");
    }
    if at(4, b"ftyp") {
        return (kind == Kind::Audio).then_some("audio/mp4");
    }
    if at(0, &[0xff, 0xd8, 0xff]) {
        return Some("image/jpeg");
    }
    if at(0, b"\x89PNG") {
        return Some("image/png");
    }
    if at(0, b"GIF8") {
        return Some("image/gif");
    }
    if b0 == 0xff && (b1 & 0xf6) == 0xf0 {
        return Some("audio/aac");
    }
    if b0 == 0xff && (b1 & 0xe0) == 0xe0 && (b1 & 0x06) != 0 {
        return Some("audio/mpeg");
    }
    if kind == Kind::Image && at(0, b"BM") {
        return Some("image/bmp");
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn file_types_are_recognised_from_their_first_bytes() {
        use Kind::{Audio, Image};
        let cases: Vec<(Vec<u8>, Kind, Option<&str>)> = vec![
            (b"RIFF\0\0\0\0WAVEfmt ".to_vec(), Audio, Some("audio/wav")),
            (b"RIFF\0\0\0\0WEBPVP8 ".to_vec(), Image, Some("image/webp")),
            (b"RIFF\0\0\0\0AVI LIST".to_vec(), Audio, None),
            (b"fLaC\0\0\0\x22".to_vec(), Audio, Some("audio/flac")),
            (b"OggS\0\x02\0\0".to_vec(), Audio, Some("audio/ogg")),
            (b"FORM\0\0\0\0AIFF".to_vec(), Audio, Some("audio/aiff")),
            (b"#!AMR\n".to_vec(), Audio, Some("audio/amr")),
            (b"ID3\x04\0\0\0".to_vec(), Audio, Some("audio/mpeg")),
            (vec![0xff, 0xfb, 0x90, 0x64], Audio, Some("audio/mpeg")),
            (vec![0xff, 0xf3, 0x84, 0x64], Audio, Some("audio/mpeg")),
            (vec![0xff, 0xf1, 0x50, 0x80], Audio, Some("audio/aac")),
            (
                vec![0x1a, 0x45, 0xdf, 0xa3, 0x9f],
                Audio,
                Some("audio/webm"),
            ),
            (
                vec![0x30, 0x26, 0xb2, 0x75, 0x8e, 0x66, 0xcf, 0x11],
                Audio,
                Some("audio/x-ms-wma"),
            ),
            (
                vec![0x30, 0x26, 0xb2, 0x75, 0x8e, 0x66, 0xcf, 0x11],
                Image,
                None,
            ),
            (b"\0\0\0\x20ftypM4A ".to_vec(), Audio, Some("audio/mp4")),
            (b"\0\0\0\x20ftypheic".to_vec(), Image, None),
            (vec![0xff, 0xd8, 0xff, 0xe0], Image, Some("image/jpeg")),
            (b"\x89PNG\r\n".to_vec(), Image, Some("image/png")),
            (b"GIF89a".to_vec(), Image, Some("image/gif")),
            (b"BM\x36\0\0\0".to_vec(), Image, Some("image/bmp")),
            (b"BM\x36\0\0\0".to_vec(), Audio, None),
            (b"abc".to_vec(), Audio, None),
            (b"hello world".to_vec(), Audio, None),
        ];
        for (data, kind, expected) in cases {
            assert_eq!(sniff(&data, kind), expected, "{data:?} as {kind:?}");
        }
    }

    #[test]
    fn names_end_in_an_extension_the_api_accepts() {
        assert_eq!(
            with_extension("voice.wave", "audio/wav", Kind::Audio),
            "voice.wave.wav"
        );
        assert_eq!(
            with_extension("video.MP4", "audio/mp4", Kind::Audio),
            "video.MP4"
        );
        assert_eq!(
            with_extension("audio", "application/octet-stream", Kind::Audio),
            "audio"
        );
        assert_eq!(
            with_extension("people.txt", "text/csv", Kind::Csv),
            "people.txt.csv"
        );
        assert_eq!(
            with_extension("photo.jfif", "image/jpeg", Kind::Image),
            "photo.jfif.jpg"
        );
        assert_eq!(type_from_name(Some("a.b.OGA")), Some("audio/ogg"));
        assert_eq!(type_from_name(Some("noext")), None);
    }
}
