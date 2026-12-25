package com.genderrecognition;

import java.util.Map;

/** Result of the voice gender calls. An estimate, not a fact about a person. */
public final class GenderByVoiceResult extends ApiResult {
    GenderByVoiceResult(Map<String, Object> fields) {
        super(fields);
    }

    /**
     * The estimated voice gender.
     *
     * @return {@code female}, {@code male}, or {@code unknown} (v2 and v3 models) when no clear speech was found
     */
    public String getGender() {
        return Json.string(fields, "gender");
    }

    /**
     * Confidence of the estimate.
     *
     * @return 0 to 100, or {@code null}: the URL call does not send it
     */
    public Double getConfidence() {
        return Json.number(fields, "confidence");
    }

    /**
     * A note the URL endpoint adds when a request was slow.
     *
     * @return the {@code info} field, or {@code null}
     */
    public String getInfo() {
        return Json.string(fields, "info");
    }
}
