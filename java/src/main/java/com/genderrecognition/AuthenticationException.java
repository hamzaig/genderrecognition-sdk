package com.genderrecognition;

/** HTTP 401 (no API key) or 404 with "Invalid API key". */
public class AuthenticationException extends ApiException {
    private static final long serialVersionUID = 1L;

    AuthenticationException(int status, String message, ErrorInfo info) {
        super(status, message, info);
    }
}
