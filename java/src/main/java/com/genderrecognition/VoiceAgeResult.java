package com.genderrecognition;

import java.util.Map;

/** Result of {@link GenderRecognition#voiceAge(FileInput)}. An estimate, not an age verification. */
public final class VoiceAgeResult extends ApiResult {
    private final Map<String, Double> probabilities;

    VoiceAgeResult(Map<String, Object> fields) {
        super(fields);
        this.probabilities = Json.numbers(fields.get("probabilities"));
    }

    /**
     * The speaker's estimated age.
     *
     * @return the {@code estimated_age_years} field
     */
    public double getEstimatedAgeYears() {
        return Json.numberOr0(fields, "estimated_age_years");
    }

    /**
     * Confidence of the estimate.
     *
     * @return 0 to 100
     */
    public double getConfidence() {
        return Json.numberOr0(fields, "confidence");
    }

    /**
     * Voice profile probabilities, 0 to 100, under {@code male}, {@code female} and {@code child}.
     *
     * @return an unmodifiable map
     */
    public Map<String, Double> getProbabilities() {
        return probabilities;
    }
}
