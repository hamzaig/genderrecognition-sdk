package com.genderrecognition;

import java.io.InputStream;
import java.nio.file.Path;
import java.util.Objects;

/**
 * A file to upload: a local path, bytes or a stream, with an optional file name and content type.
 *
 * <pre>{@code
 * FileInput.of(Path.of("call.wav"));
 * FileInput.of(bytes, "call.wav");
 * FileInput.of(stream, "photo.jpg").withContentType("image/jpeg");
 * }</pre>
 *
 * <p>The API checks each file's extension and type. The library takes them from the file name. When
 * there is no usable name, it recognises common audio and image formats from the first bytes and
 * adds the extension. Web URLs are not downloaded: use
 * {@link GenderRecognition#genderByVoiceUrl(String)} for audio links, or download the file yourself.
 */
public final class FileInput {
    final Path path;
    final byte[] bytes;
    final InputStream stream;
    final String filename;
    final String contentType;

    private FileInput(Path path, byte[] bytes, InputStream stream, String filename, String contentType) {
        this.path = path;
        this.bytes = bytes;
        this.stream = stream;
        this.filename = filename;
        this.contentType = contentType;
    }

    /**
     * A local file. Its own name is sent unless {@link #withFilename(String)} replaces it.
     *
     * @param path the file to read
     * @return the input
     */
    public static FileInput of(Path path) {
        return new FileInput(Objects.requireNonNull(path, "path"), null, null, null, null);
    }

    /**
     * The bytes of a file. The array is copied.
     *
     * @param data the file's contents
     * @param filename the file name with its extension, for example {@code call.wav}, or {@code null}
     *     to let the library recognise the format from the first bytes
     * @return the input
     */
    public static FileInput of(byte[] data, String filename) {
        return new FileInput(null, Objects.requireNonNull(data, "data").clone(), null, filename, null);
    }

    /**
     * A stream of a file's bytes. It is read to the end when the call is made, and it is not closed.
     * A stream can be read once, so an input made from one can be used for one call.
     *
     * @param stream the file's contents
     * @param filename the file name with its extension, for example {@code call.wav}, or {@code null}
     *     to let the library recognise the format from the first bytes
     * @return the input
     */
    public static FileInput of(InputStream stream, String filename) {
        return new FileInput(null, null, Objects.requireNonNull(stream, "stream"), filename, null);
    }

    /**
     * The same file with another name.
     *
     * @param filename the file name with its extension, for example {@code call.wav}
     * @return a new input
     */
    public FileInput withFilename(String filename) {
        return new FileInput(path, bytes, stream, filename, contentType);
    }

    /**
     * The same file with an explicit MIME type, for example {@code audio/wav}. Without one, the type
     * is worked out from the name or the first bytes.
     *
     * @param contentType the MIME type
     * @return a new input
     */
    public FileInput withContentType(String contentType) {
        if (contentType != null && (contentType.indexOf('\r') >= 0 || contentType.indexOf('\n') >= 0)) {
            throw new IllegalArgumentException("contentType must not contain line breaks.");
        }
        return new FileInput(path, bytes, stream, filename, contentType);
    }
}
