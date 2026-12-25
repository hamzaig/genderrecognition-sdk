package com.genderrecognition;

import java.util.Map;

/** Result of {@link GenderRecognition#ethnicityByName(String, String)}. The confidence is 0 when there is no estimate. An estimate, not a fact about a person. */
public final class EthnicityByNameResult extends ApiResult {
    EthnicityByNameResult(Map<String, Object> fields) {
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
     * The ethnic-origin association of the name.
     *
     * @return the {@code ethnicity} field, or {@code null} when no estimate could be made
     */
    public String getEthnicity() {
        return Json.string(fields, "ethnicity");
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
