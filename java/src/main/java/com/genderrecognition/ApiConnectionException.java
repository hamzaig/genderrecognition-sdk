package com.genderrecognition;

/** The API could not be reached (DNS, a refused or reset connection). */
public class ApiConnectionException extends GenderRecognitionException {
    private static final long serialVersionUID = 1L;

    ApiConnectionException(String message, Throwable cause) {
        super(message, cause);
    }
}
