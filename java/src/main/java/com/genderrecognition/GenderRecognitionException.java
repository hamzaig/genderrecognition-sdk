package com.genderrecognition;

/**
 * Base class of the exceptions this library throws for a failed API call, and for a missing API key.
 *
 * <p>Wrong arguments (a missing name, a bad URL) throw an {@link IllegalArgumentException} before
 * any request is sent. A file that cannot be read throws a {@link java.io.UncheckedIOException}.
 */
public class GenderRecognitionException extends RuntimeException {
    private static final long serialVersionUID = 1L;

    /**
     * Creates the exception.
     *
     * @param message what went wrong
     */
    public GenderRecognitionException(String message) {
        super(message);
    }

    /**
     * Creates the exception.
     *
     * @param message what went wrong
     * @param cause the underlying error, or {@code null}
     */
    public GenderRecognitionException(String message, Throwable cause) {
        super(message, cause);
    }
}
