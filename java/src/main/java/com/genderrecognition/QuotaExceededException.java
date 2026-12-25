package com.genderrecognition;

/** Not enough credits left on the key (HTTP 402, or 400 with {@code RATE_LIMIT_EXCEEDED}). */
public class QuotaExceededException extends ApiException {
    private static final long serialVersionUID = 1L;

    QuotaExceededException(int status, String message, ErrorInfo info) {
        super(status, message, info);
    }
}
