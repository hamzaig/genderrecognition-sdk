package com.genderrecognition;

import java.util.List;
import java.util.Locale;
import java.util.Map;

/** Picks the exception class and message for an HTTP error response. */
final class Errors {
    private Errors() {}

    static ApiException fromResponse(int status, Object body, Map<String, List<String>> headers) {
        ApiException.ErrorInfo info = new ApiException.ErrorInfo();
        String message = describe(status, body, info);
        info.body = body;
        info.headers = headers;
        String lower = message.toLowerCase(Locale.ROOT);
        if (status == 401 || (status == 404 && lower.contains("invalid api key"))) {
            return new AuthenticationException(status, message, info);
        }
        if (status == 402 || "RATE_LIMIT_EXCEEDED".equals(info.code) || lower.contains("insufficient remaining requests")) {
            return new QuotaExceededException(status, message, info);
        }
        if (status == 429) return new RateLimitException(status, message, info);
        if (status == 404) return new NotFoundException(status, message, info);
        if (status >= 500) return new InternalServerException(status, message, info);
        if (status >= 400) return new BadRequestException(status, message, info);
        return new ApiException(status, message, info);
    }

    // The API sends either { "error": "text", "code": "..." } (the code is not always there) or
    // { "error": { code, message, detailedMessage, details, suggested_action } }.
    private static String describe(int status, Object body, ApiException.ErrorInfo info) {
        String message = "Request failed with HTTP " + status;
        if (body instanceof Map) {
            Map<String, Object> fields = Json.map(body);
            Object error = fields.get("error");
            String top = Json.string(fields, "message");
            if (error instanceof String && !((String) error).trim().isEmpty()) {
                message = (String) error;
            } else if (error instanceof Map) {
                Map<String, Object> detail = Json.map(error);
                String text = Json.string(detail, "message");
                String code = Json.string(detail, "code");
                if (text != null && !text.isEmpty()) message = text;
                else if (code != null && !code.isEmpty()) message = code;
                info.code = code;
                info.detailedMessage = Json.string(detail, "detailedMessage");
                if (detail.get("details") instanceof Map) info.details = Json.map(detail.get("details"));
                info.suggestedAction = Json.string(detail, "suggested_action");
            } else if (top != null && !top.trim().isEmpty()) {
                message = top;
            }
            if (info.code == null) info.code = Json.string(fields, "code");
        } else if (body instanceof String) {
            String text = ((String) body).trim();
            if (!text.isEmpty() && text.length() <= 300 && !text.startsWith("<")) message = message + ": " + text;
        }
        return message;
    }
}
