package com.genderrecognition;

import java.util.Map;

/** Result of {@link GenderRecognition#ageByName(String, String)}. An estimate, not a fact about a person. */
public final class AgeByNameResult extends ApiResult {
    AgeByNameResult(Map<String, Object> fields) {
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
     * Typical age in years associated with the name.
     *
     * @return the {@code age} field
     */
    public double getAge() {
        return Json.numberOr0(fields, "age");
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
