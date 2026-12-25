package com.genderrecognition;

import java.util.Map;

/** Result of {@link GenderRecognition#speechEmotion(FileInput)}. An estimate. */
public final class SpeechEmotionResult extends ApiResult {
    private final Map<String, Double> expressions;

    SpeechEmotionResult(Map<String, Object> fields) {
        super(fields);
        this.expressions = Json.numbers(fields.get("expressions"));
    }

    /**
     * The emotion with the highest score.
     *
     * @return {@code angry}, {@code disgusted}, {@code fearful}, {@code happy}, {@code neutral},
     *     {@code other}, {@code sad} or {@code surprised}
     */
    public String getPredictedEmotion() {
        return Json.string(fields, "predicted_emotion");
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
     * Score per emotion, 0 to 100.
     *
     * @return an unmodifiable map
     */
    public Map<String, Double> getExpressions() {
        return expressions;
    }
}
