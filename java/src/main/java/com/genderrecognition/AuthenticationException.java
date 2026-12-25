package com.genderrecognition;

/** HTTP 401: no API key or an invalid key. An older 404 "Invalid API key" answer is treated the same. */
public class AuthenticationException extends ApiException {
    private static final long serialVersionUID = 1L;

    AuthenticationException(int status, String message, ErrorInfo info) {
        super(status, message, info);
    }
}
