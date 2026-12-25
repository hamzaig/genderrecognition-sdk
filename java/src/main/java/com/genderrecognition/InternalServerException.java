package com.genderrecognition;

/** HTTP 5xx: the API could not process the request. */
public class InternalServerException extends ApiException {
    private static final long serialVersionUID = 1L;

    InternalServerException(int status, String message, ErrorInfo info) {
        super(status, message, info);
    }
}
