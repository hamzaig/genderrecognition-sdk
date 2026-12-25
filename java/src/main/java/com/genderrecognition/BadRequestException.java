package com.genderrecognition;

/** HTTP 400 and other 4xx: the request was not valid (a missing name, an unsupported file type). */
public class BadRequestException extends ApiException {
    private static final long serialVersionUID = 1L;

    BadRequestException(int status, String message, ErrorInfo info) {
        super(status, message, info);
    }
}
