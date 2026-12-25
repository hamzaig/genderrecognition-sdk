package com.genderrecognition;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.SecureRandom;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Reads file inputs and builds multipart bodies. */
final class Uploads {
    private Uploads() {}

    /** What an endpoint accepts. */
    enum Kind {
        AUDIO("audio",
                "wav", "mp3", "m4a", "flac", "ogg", "webm", "aac", "opus", "wma", "amr", "3gp", "aiff", "aif", "au", "wv", "ra",
                "ram", "ac3", "mka", "spx", "mid", "midi", "ape", "tta", "shn", "tak", "dsd", "dsf", "dff", "mp4"),
        IMAGE("image", "jpg", "jpeg", "png", "webp", "bmp", "gif"),
        CSV("names", "csv");

        final String defaultName;
        // Extensions the API accepts. Most voice endpoints check the extension itself,
        // whatever the MIME type says, so the name sent must end in one of these.
        final Set<String> extensions;

        Kind(String defaultName, String... extensions) {
            this.defaultName = defaultName;
            this.extensions = new HashSet<>(Arrays.asList(extensions));
        }
    }

    /** One file, ready to send. */
    static final class Upload {
        final String field;
        final String filename;
        final String contentType;
        final byte[] data;

        Upload(String field, String filename, String contentType, byte[] data) {
            this.field = field;
            this.filename = filename;
            this.contentType = contentType;
            this.data = data;
        }
    }

    /** A request body with its content type. */
    static final class Body {
        final String contentType;
        final byte[] bytes;

        Body(String contentType, byte[] bytes) {
            this.contentType = contentType;
            this.bytes = bytes;
        }
    }

    private static final Map<String, String> TYPE_BY_EXTENSION = pairs(
            "wav", "audio/wav", "wave", "audio/wav", "mp3", "audio/mpeg", "m4a", "audio/mp4", "mp4", "audio/mp4",
            "aac", "audio/aac", "flac", "audio/flac", "ogg", "audio/ogg", "oga", "audio/ogg", "opus", "audio/opus",
            "webm", "audio/webm", "weba", "audio/webm", "wma", "audio/x-ms-wma", "amr", "audio/amr", "3gp", "audio/3gpp",
            "aif", "audio/aiff", "aiff", "audio/aiff", "au", "audio/basic", "mka", "audio/x-matroska",
            "jpg", "image/jpeg", "jpeg", "image/jpeg", "png", "image/png", "webp", "image/webp", "bmp", "image/bmp",
            "gif", "image/gif", "csv", "text/csv");

    private static final Map<String, String> EXTENSION_BY_TYPE = pairs(
            "audio/wav", "wav", "audio/wave", "wav", "audio/x-wav", "wav", "audio/mpeg", "mp3", "audio/mp3", "mp3",
            "audio/mp4", "m4a", "audio/m4a", "m4a", "audio/x-m4a", "m4a", "audio/aac", "aac", "audio/flac", "flac",
            "audio/x-flac", "flac", "audio/ogg", "ogg", "audio/opus", "opus", "audio/webm", "webm",
            "audio/x-ms-wma", "wma", "audio/amr", "amr", "audio/3gpp", "3gp", "audio/aiff", "aiff",
            "audio/x-aiff", "aiff", "audio/basic", "au", "audio/x-matroska", "mka",
            "image/jpeg", "jpg", "image/png", "png", "image/webp", "webp", "image/bmp", "bmp", "image/gif", "gif",
            "text/csv", "csv");

    private static final Pattern EXTENSION = Pattern.compile("\\.([A-Za-z0-9]+)$");
    private static final Pattern WEB_URL = Pattern.compile("^https?:/", Pattern.CASE_INSENSITIVE);
    private static final SecureRandom RANDOM = new SecureRandom();

    private static Map<String, String> pairs(String... values) {
        Map<String, String> out = new HashMap<>();
        for (int i = 0; i < values.length; i += 2) out.put(values[i], values[i + 1]);
        return out;
    }

    /** Reads a {@link FileInput} into bytes with a name and content type the API accepts. */
    static Upload toUpload(FileInput input, Kind kind, String field) {
        if (input == null) throw new IllegalArgumentException(field + " is required.");
        String filename = input.filename;
        byte[] data;
        if (input.path != null) {
            data = readPath(input.path, field);
            Path last = input.path.getFileName();
            if (isBlank(filename) && last != null) filename = last.toString();
        } else if (input.bytes != null) {
            data = input.bytes;
        } else {
            try {
                data = input.stream.readAllBytes();
            } catch (IOException error) {
                throw new UncheckedIOException(field + ": the stream could not be read.", error);
            }
        }

        String contentType = isBlank(input.contentType) ? null : input.contentType.trim();
        if (contentType == null) contentType = typeFromName(filename);
        if (contentType == null) contentType = kind == Kind.CSV ? "text/csv" : sniff(data, kind);
        if (contentType == null) contentType = "application/octet-stream";
        String name = withExtension(isBlank(filename) ? kind.defaultName : filename.trim(), contentType, kind);
        return new Upload(field, name, contentType, data);
    }

    private static byte[] readPath(Path path, String field) {
        String text = path.toString();
        if (text.indexOf('\n') >= 0 || text.indexOf('\r') >= 0) {
            throw new IllegalArgumentException(field + " looks like file contents, but a Path is read as a file path. "
                    + "Pass the contents as bytes, for example text.getBytes(StandardCharsets.UTF_8), with a file name.");
        }
        if (WEB_URL.matcher(text).find()) {
            throw new IllegalArgumentException(field + " is a web URL (" + text + "). Pass a local file path, bytes or a stream. "
                    + "For an audio link use genderByVoiceUrl(); for other files download them first.");
        }
        try {
            return Files.readAllBytes(path);
        } catch (IOException error) {
            throw new UncheckedIOException(field + ": the file could not be read: " + text, error);
        }
    }

    private static boolean isBlank(String value) {
        return value == null || value.trim().isEmpty();
    }

    private static String typeFromName(String name) {
        Matcher match = EXTENSION.matcher(name == null ? "" : name);
        return match.find() ? TYPE_BY_EXTENSION.get(match.group(1).toLowerCase(Locale.ROOT)) : null;
    }

    // A name that does not end in an extension the API accepts gets the one for
    // its type added: "voice" and "voice.wave" become "voice.wav" and "voice.wave.wav".
    private static String withExtension(String name, String type, Kind kind) {
        Matcher match = EXTENSION.matcher(name);
        if (match.find() && kind.extensions.contains(match.group(1).toLowerCase(Locale.ROOT))) return name;
        String extension = EXTENSION_BY_TYPE.get(type.toLowerCase(Locale.ROOT));
        if (extension == null && kind == Kind.CSV) extension = "csv";
        return extension != null && kind.extensions.contains(extension) ? name + "." + extension : name;
    }

    private static boolean has(byte[] bytes, int offset, String tag) {
        if (bytes.length < offset + tag.length()) return false;
        for (int i = 0; i < tag.length(); i += 1) {
            if ((bytes[offset + i] & 0xff) != tag.charAt(i)) return false;
        }
        return true;
    }

    /** Recognises common audio and image formats from their first bytes. */
    static String sniff(byte[] bytes, Kind kind) {
        if (bytes.length < 4) return null;
        int b0 = bytes[0] & 0xff;
        int b1 = bytes[1] & 0xff;
        int b2 = bytes[2] & 0xff;
        int b3 = bytes[3] & 0xff;
        if (has(bytes, 0, "RIFF")) {
            if (has(bytes, 8, "WAVE")) return "audio/wav";
            if (has(bytes, 8, "WEBP")) return "image/webp";
            return null;
        }
        if (has(bytes, 0, "fLaC")) return "audio/flac";
        if (has(bytes, 0, "OggS")) return "audio/ogg";
        if (has(bytes, 0, "FORM") && has(bytes, 8, "AIF")) return "audio/aiff";
        if (has(bytes, 0, "#!AMR")) return "audio/amr";
        if (has(bytes, 0, "ID3")) return "audio/mpeg";
        if (b0 == 0x1a && b1 == 0x45 && b2 == 0xdf && b3 == 0xa3) return "audio/webm";
        if (b0 == 0x30 && b1 == 0x26 && b2 == 0xb2 && b3 == 0x75) return kind == Kind.AUDIO ? "audio/x-ms-wma" : null;
        if (has(bytes, 4, "ftyp")) return kind == Kind.AUDIO ? "audio/mp4" : null;
        if (b0 == 0xff && b1 == 0xd8 && b2 == 0xff) return "image/jpeg";
        if (b0 == 0x89 && has(bytes, 1, "PNG")) return "image/png";
        if (has(bytes, 0, "GIF8")) return "image/gif";
        if (b0 == 0xff && (b1 & 0xf6) == 0xf0) return "audio/aac";
        if (b0 == 0xff && (b1 & 0xe0) == 0xe0 && (b1 & 0x06) != 0) return "audio/mpeg";
        if (kind == Kind.IMAGE && b0 == 0x42 && b1 == 0x4d) return "image/bmp";
        return null;
    }

    /** Builds a multipart/form-data body from files and plain fields. */
    static Body multipart(List<Upload> uploads, Map<String, String> fields) {
        byte[] seed = new byte[16];
        RANDOM.nextBytes(seed);
        StringBuilder boundary = new StringBuilder("----genderrecognition");
        for (byte b : seed) boundary.append(String.format("%02x", b & 0xff));

        ByteArrayOutputStream out = new ByteArrayOutputStream();
        for (Upload upload : uploads) {
            text(out, "--" + boundary + "\r\n"
                    + "Content-Disposition: form-data; name=\"" + quoted(upload.field) + "\"; filename=\"" + quoted(upload.filename) + "\"\r\n"
                    + "Content-Type: " + upload.contentType + "\r\n\r\n");
            out.write(upload.data, 0, upload.data.length);
            text(out, "\r\n");
        }
        for (Map.Entry<String, String> field : fields.entrySet()) {
            text(out, "--" + boundary + "\r\n"
                    + "Content-Disposition: form-data; name=\"" + quoted(field.getKey()) + "\"\r\n\r\n"
                    + field.getValue() + "\r\n");
        }
        text(out, "--" + boundary + "--\r\n");
        return new Body("multipart/form-data; boundary=" + boundary, out.toByteArray());
    }

    private static void text(ByteArrayOutputStream out, String value) {
        byte[] bytes = value.getBytes(StandardCharsets.UTF_8);
        out.write(bytes, 0, bytes.length);
    }

    // The escaping browsers use for names inside Content-Disposition.
    private static String quoted(String value) {
        return value.replace("\r", "%0D").replace("\n", "%0A").replace("\"", "%22");
    }
}
