package com.genderrecognition;

import java.util.Map;

/** Result of {@link GenderRecognition#deepfakeVoiceDetection(FileInput)}. A signal, not proof. */
public final class DeepfakeVoiceResult extends ApiResult {
    private final Map<String, Double> probabilities;

    DeepfakeVoiceResult(Map<String, Object> fields) {
        super(fields);
        this.probabilities = Json.numbers(fields.get("probabilities"));
    }

    /**
     * Whether the recording is likely real or AI-generated.
     *
     * @return {@code real} or {@code fake}
     */
    public String getPrediction() {
        return Json.string(fields, "prediction");
    }

    /**
     * Confidence of the estimate.
     *
     * @return 0 to 100, or {@code null} when the response has none
     */
    public Double getConfidence() {
        return Json.number(fields, "confidence");
    }

    /**
     * Probabilities under {@code real} and {@code fake}.
     *
     * @return an unmodifiable map
     */
    public Map<String, Double> getProbabilities() {
        return probabilities;
    }
}
