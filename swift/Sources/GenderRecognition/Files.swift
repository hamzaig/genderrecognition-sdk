import Foundation

/// A file to upload: a local file, or bytes with a file name.
///
/// ```swift
/// .file(URL(fileURLWithPath: "call.wav"))
/// .data(recording, filename: "call.wav")
/// ```
///
/// Web URLs are not downloaded: use `genderByVoiceUrl(_:)` for audio links, or download the file yourself.
public struct FileInput: Sendable {
    enum Source: Sendable {
        case url(URL)
        case data(Data)
    }

    let source: Source
    /// File name with extension, for example `call.wav`. The API checks the type by MIME type or extension.
    public var filename: String?
    /// MIME type, for example `audio/wav`. Worked out from the name or the bytes when left out.
    public var contentType: String?

    /// A local file. `filename` replaces the file's own name.
    public static func file(_ url: URL, filename: String? = nil, contentType: String? = nil) -> FileInput {
        FileInput(source: .url(url), filename: filename, contentType: contentType)
    }

    /// The bytes of a file. Without a `filename`, common audio and image formats are recognised from the first bytes.
    public static func data(_ data: Data, filename: String? = nil, contentType: String? = nil) -> FileInput {
        FileInput(source: .data(data), filename: filename, contentType: contentType)
    }
}

enum UploadKind: String {
    case audio, image, csv

    var defaultName: String {
        switch self {
        case .audio: return "audio"
        case .image: return "image"
        case .csv: return "names"
        }
    }
}

struct Upload {
    let field: String
    let filename: String
    let contentType: String
    let data: Data
}

private let typeByExtension: [String: String] = [
    "wav": "audio/wav", "wave": "audio/wav", "mp3": "audio/mpeg", "m4a": "audio/mp4", "mp4": "audio/mp4",
    "aac": "audio/aac", "flac": "audio/flac", "ogg": "audio/ogg", "oga": "audio/ogg", "opus": "audio/opus",
    "webm": "audio/webm", "weba": "audio/webm", "wma": "audio/x-ms-wma", "amr": "audio/amr", "3gp": "audio/3gpp",
    "aif": "audio/aiff", "aiff": "audio/aiff", "au": "audio/basic", "mka": "audio/x-matroska",
    "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "webp": "image/webp", "bmp": "image/bmp",
    "gif": "image/gif", "csv": "text/csv",
]

private let extensionByType: [String: String] = [
    "audio/wav": "wav", "audio/wave": "wav", "audio/x-wav": "wav", "audio/mpeg": "mp3", "audio/mp3": "mp3",
    "audio/mp4": "m4a", "audio/m4a": "m4a", "audio/x-m4a": "m4a", "audio/aac": "aac", "audio/flac": "flac",
    "audio/x-flac": "flac", "audio/ogg": "ogg", "audio/opus": "opus", "audio/webm": "webm",
    "audio/x-ms-wma": "wma", "audio/amr": "amr", "audio/3gpp": "3gp", "audio/aiff": "aiff",
    "audio/x-aiff": "aiff", "audio/basic": "au", "audio/x-matroska": "mka",
    "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "image/bmp": "bmp", "image/gif": "gif",
    "text/csv": "csv",
]

// Extensions the API accepts. Most voice endpoints check the extension itself,
// whatever the MIME type says, so the name sent must end in one of these.
private let allowedExtensions: [UploadKind: Set<String>] = [
    .audio: [
        "wav", "mp3", "m4a", "flac", "ogg", "webm", "aac", "opus", "wma", "amr", "3gp", "aiff", "aif", "au", "wv", "ra",
        "ram", "ac3", "mka", "spx", "mid", "midi", "ape", "tta", "shn", "tak", "dsd", "dsf", "dff", "mp4",
    ],
    .image: ["jpg", "jpeg", "png", "webp", "bmp", "gif"],
    .csv: ["csv"],
]

/// Reads a `FileInput` into bytes with a name and content type the API accepts.
func toUpload(_ input: FileInput, kind: UploadKind, field: String) throws -> Upload {
    var filename = input.filename
    let bytes: Data
    switch input.source {
    case .data(let data):
        bytes = data
    case .url(let url):
        let scheme = (url.scheme ?? "").lowercased()
        if scheme == "http" || scheme == "https" {
            throw GenderRecognitionError.invalidArgument(
                message: "\(field) is a web URL (\(url.absoluteString)). Pass a local file URL or Data. "
                    + "For an audio link use genderByVoiceUrl(_:); for other files download them first."
            )
        }
        guard url.isFileURL else {
            throw GenderRecognitionError.invalidArgument(message: "\(field) must be a local file URL.")
        }
        bytes = try Data(contentsOf: url)
        if filename == nil { filename = url.lastPathComponent }
    }

    let contentType = input.contentType
        ?? typeFromName(filename)
        ?? (kind == .csv ? "text/csv" : sniff(bytes, kind: kind))
        ?? "application/octet-stream"
    let trimmedName = filename?.trimmed ?? ""
    let name = withExtension(trimmedName.isEmpty ? kind.defaultName : trimmedName, type: contentType, kind: kind)
    return Upload(field: field, filename: name, contentType: contentType, data: bytes)
}

private func fileExtension(_ name: String?) -> String? {
    guard let name, let dot = name.lastIndex(of: ".") else { return nil }
    let ext = name[name.index(after: dot)...]
    guard !ext.isEmpty, ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
    return ext.lowercased()
}

private func typeFromName(_ name: String?) -> String? {
    fileExtension(name).flatMap { typeByExtension[$0] }
}

// A name that does not end in an extension the API accepts gets the one for
// its type added: "voice" and "voice.wave" become "voice.wav" and "voice.wave.wav".
private func withExtension(_ name: String, type: String, kind: UploadKind) -> String {
    let allowed = allowedExtensions[kind] ?? []
    if let current = fileExtension(name), allowed.contains(current) { return name }
    guard let ext = extensionByType[type] ?? (kind == .csv ? "csv" : nil), allowed.contains(ext) else { return name }
    return "\(name).\(ext)"
}

/// Recognises common audio and image formats from their first bytes.
func sniff(_ data: Data, kind: UploadKind) -> String? {
    let bytes = [UInt8](data.prefix(16))
    guard bytes.count >= 4 else { return nil }
    func ascii(_ start: Int, _ end: Int) -> String {
        guard start < bytes.count else { return "" }
        return String(bytes[start..<min(end, bytes.count)].map { Character(UnicodeScalar($0)) })
    }
    let (b0, b1, b2, b3) = (bytes[0], bytes[1], bytes[2], bytes[3])
    let tag = ascii(0, 4)
    if tag == "RIFF" {
        let form = ascii(8, 12)
        if form == "WAVE" { return "audio/wav" }
        if form == "WEBP" { return "image/webp" }
        return nil
    }
    if tag == "fLaC" { return "audio/flac" }
    if tag == "OggS" { return "audio/ogg" }
    if tag == "FORM", ascii(8, 11) == "AIF" { return "audio/aiff" }
    if ascii(0, 5) == "#!AMR" { return "audio/amr" }
    if ascii(0, 3) == "ID3" { return "audio/mpeg" }
    if b0 == 0x1a, b1 == 0x45, b2 == 0xdf, b3 == 0xa3 { return "audio/webm" }
    if b0 == 0x30, b1 == 0x26, b2 == 0xb2, b3 == 0x75 { return kind == .audio ? "audio/x-ms-wma" : nil }
    if ascii(4, 8) == "ftyp" { return kind == .audio ? "audio/mp4" : nil }
    if b0 == 0xff, b1 == 0xd8, b2 == 0xff { return "image/jpeg" }
    if b0 == 0x89, ascii(1, 4) == "PNG" { return "image/png" }
    if tag == "GIF8" { return "image/gif" }
    if b0 == 0xff, (b1 & 0xf6) == 0xf0 { return "audio/aac" }
    if b0 == 0xff, (b1 & 0xe0) == 0xe0, (b1 & 0x06) != 0 { return "audio/mpeg" }
    if kind == .image, b0 == 0x42, b1 == 0x4d { return "image/bmp" }
    return nil
}

/// Builds a multipart/form-data body. Returns the body and its Content-Type.
func encodeMultipart(_ uploads: [Upload], fields: [(String, String)] = []) -> (body: Data, contentType: String) {
    let boundary = "----genderrecognition" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    var out = Data()
    for upload in uploads {
        out.append(Data("--\(boundary)\r\n".utf8))
        out.append(Data("Content-Disposition: form-data; name=\"\(quote(upload.field))\"; filename=\"\(quote(upload.filename))\"\r\n".utf8))
        out.append(Data("Content-Type: \(upload.contentType)\r\n\r\n".utf8))
        out.append(upload.data)
        out.append(Data("\r\n".utf8))
    }
    for (key, value) in fields {
        out.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(quote(key))\"\r\n\r\n".utf8))
        out.append(Data("\(value)\r\n".utf8))
    }
    out.append(Data("--\(boundary)--\r\n".utf8))
    return (out, "multipart/form-data; boundary=\(boundary)")
}

// Same escaping browsers use for form-data names.
private func quote(_ value: String) -> String {
    value.replacingOccurrences(of: "\r", with: "%0D")
        .replacingOccurrences(of: "\n", with: "%0A")
        .replacingOccurrences(of: "\"", with: "%22")
}
