package com.genderrecognition;

/** HTTP 404: usually a wrong {@code baseUrl}. */
public class NotFoundException extends ApiException {
    private static final long serialVersionUID = 1L;

    NotFoundException(int status, String message, ErrorInfo info) {
        super(status, message, info);
    }
}
