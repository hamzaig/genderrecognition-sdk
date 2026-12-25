package com.genderrecognition;

/** HTTP 404 for anything other than an invalid key: usually a wrong {@code baseUrl}. */
public class NotFoundException extends ApiException {
    private static final long serialVersionUID = 1L;

    NotFoundException(int status, String message, ErrorInfo info) {
        super(status, message, info);
    }
}
