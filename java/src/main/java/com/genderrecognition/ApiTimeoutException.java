package com.genderrecognition;

/** No complete answer within the timeout. */
public class ApiTimeoutException extends ApiConnectionException {
    private static final long serialVersionUID = 1L;

    ApiTimeoutException(String message, Throwable cause) {
        super(message, cause);
    }
}
