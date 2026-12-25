package com.genderrecognition;

import java.util.Map;

/** Result of {@link GenderRecognition#genderByName(String, String)}. An estimate, not a fact about a person. */
public final class GenderByNameResult extends ApiResult {
    GenderByNameResult(Map<String, Object> fields) {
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
     * The gender most often associated with the name.
     *
     * @return {@code Male}, {@code Female}, {@code Unisex} or {@code unknown}; the API may add values
     */
    public String getGender() {
        return Json.string(fields, "gender");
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
