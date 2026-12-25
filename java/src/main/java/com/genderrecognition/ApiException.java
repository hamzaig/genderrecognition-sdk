package com.genderrecognition;

import java.util.Collections;
import java.util.List;
import java.util.Map;

/** The API answered with an HTTP error status. */
public class ApiException extends GenderRecognitionException {
    private static final long serialVersionUID = 1L;

    /** The HTTP status code. */
    private final int status;
    /** The API's error code, or null. */
    private final String code;
    /** The API's extra explanation, or null. */
    private final String detailedMessage;
    private final transient Map<String, Object> details;
    /** What the API suggests doing next, or null. */
    private final String suggestedAction;
    private final transient Object body;
    private final transient Map<String, List<String>> headers;

    ApiException(int status, String message, ErrorInfo info) {
        super(message);
        this.status = status;
        this.code = info.code;
        this.detailedMessage = info.detailedMessage;
        this.details = info.details;
        this.suggestedAction = info.suggestedAction;
        this.body = info.body;
        this.headers = info.headers == null ? Collections.emptyMap() : info.headers;
    }

    /**
     * The HTTP status code.
     *
     * @return the status, for example 400
     */
    public int getStatus() {
        return status;
    }

    /**
     * The machine-readable code, when the API sends one, for example {@code RATE_LIMIT_EXCEEDED}.
     *
     * @return the code, or {@code null}
     */
    public String getCode() {
        return code;
    }

    /**
     * Extra explanation, when the API sends one, for example the required and available credits.
     *
     * @return the explanation, or {@code null}
     */
    public String getDetailedMessage() {
        return detailedMessage;
    }

    /**
     * Structured details, when the API sends them, for example {@code limit}, {@code used} and
     * {@code reset_date}.
     *
     * @return an unmodifiable map, or {@code null}
     */
    public Map<String, Object> getDetails() {
        return details;
    }

    /**
     * What the API suggests doing next, when it says.
     *
     * @return the suggestion, or {@code null}
     */
    public String getSuggestedAction() {
        return suggestedAction;
    }

    /**
     * The response body: parsed JSON (a {@code Map}, a {@code List} or a simple value), or the raw
     * text when it is not JSON.
     *
     * @return the body, or {@code null}
     */
    public Object getBody() {
        return body;
    }

    /**
     * The response headers. Names are not case-sensitive.
     *
     * @return an unmodifiable map, never {@code null}
     */
    public Map<String, List<String>> getHeaders() {
        return headers;
    }

    /** What an error response carried. */
    static final class ErrorInfo {
        String code;
        String detailedMessage;
        Map<String, Object> details;
        String suggestedAction;
        Object body;
        Map<String, List<String>> headers;
    }
}
