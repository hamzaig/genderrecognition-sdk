package com.genderrecognition;

/** HTTP 429: too many requests in a short time. */
public class RateLimitException extends ApiException {
    private static final long serialVersionUID = 1L;

    RateLimitException(int status, String message, ErrorInfo info) {
        super(status, message, info);
    }
}
