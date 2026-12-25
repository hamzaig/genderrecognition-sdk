package com.genderrecognition;

import java.util.Map;

/** Result of {@link GenderRecognition#languageByName(String, String)}. An estimate, not a fact about a person. */
public final class LanguageByNameResult extends ApiResult {
    LanguageByNameResult(Map<String, Object> fields) {
        super(fields);
    }

    /**
     * The name the estimate is for.
     *
     * @return the {@code name} field, or {@code null}
     */
    public String getName() {
        return Json.string(fields, "name");
    }

    /**
     * The language most associated with the name.
     *
     * @return the {@code language} field
     */
    public String getLanguage() {
        return Json.string(fields, "language");
    }

    /**
     * Confidence of the estimate.
     *
     * @return 0 to 100
     */
    public double getConfidence() {
        return Json.numberOr0(fields, "confidence");
    }
}
