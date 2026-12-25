package com.genderrecognition;

import java.util.Map;

/**
 * Fields most successful responses share. The API may add fields over time: every field of the
 * response, known or not, is available from {@link #get(String)} and {@link #toMap()}.
 */
public abstract class ApiResult {
    final Map<String, Object> fields;

    ApiResult(Map<String, Object> fields) {
        this.fields = fields;
    }

    /**
     * Whether the API reported success.
     *
     * @return the {@code success} field
     */
    public boolean isSuccess() {
        return Json.bool(fields, "success");
    }

    /**
     * Credits left on the key, as recorded when this request reserved its credits.
     *
     * @return the {@code remainingRequests} field, or {@code null} when the response has none
     */
    public Integer getRemainingRequests() {
        return Json.integer(fields, "remainingRequests");
    }

    /**
     * Explanation when no estimate could be made, for example when no clear speech was found.
     *
     * @return the {@code message} field, or {@code null}
     */
    public String getMessage() {
        return Json.string(fields, "message");
    }

    /**
     * Any field of the response by its name in the API's JSON, for example {@code "confidence"}.
     *
     * @param field the JSON field name
     * @return a {@code String}, {@code Number}, {@code Boolean}, {@code Map} or {@code List}, or {@code null}
     */
    public Object get(String field) {
        return fields.get(field);
    }

    /**
     * The whole response as the API sent it.
     *
     * @return an unmodifiable map
     */
    public Map<String, Object> toMap() {
        return fields;
    }

    @Override
    public boolean equals(Object other) {
        return other != null && other.getClass() == getClass() && ((ApiResult) other).fields.equals(fields);
    }

    @Override
    public int hashCode() {
        return fields.hashCode();
    }

    @Override
    public String toString() {
        return getClass().getSimpleName() + fields;
    }
}
