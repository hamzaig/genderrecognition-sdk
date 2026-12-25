package com.genderrecognition;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;

/** Result of {@link GenderRecognition#ageByImage(FileInput)}. Estimates, not an age verification. */
public final class AgeByImageResult extends ApiResult {
    private final List<Detection> detections;

    AgeByImageResult(Map<String, Object> fields) {
        super(fields);
        List<Detection> list = new ArrayList<>();
        for (Map<String, Object> item : Json.maps(fields.get("detections"))) list.add(new Detection(item));
        this.detections = Collections.unmodifiableList(list);
    }

    /**
     * One entry per face or person found in the photo.
     *
     * @return an unmodifiable list, empty when nothing was found
     */
    public List<Detection> getDetections() {
        return detections;
    }

    /** One face or person in the photo. */
    public static final class Detection {
        private final Map<String, Object> fields;

        Detection(Map<String, Object> fields) {
            this.fields = fields;
        }

        /**
         * Apparent age in years.
         *
         * @return the {@code age} field
         */
        public double getAge() {
            return Json.numberOr0(fields, "age");
        }

        /**
         * Confidence of the detection.
         *
         * @return 0 to 100
         */
        public double getProbability() {
            return Json.numberOr0(fields, "probability");
        }

        /**
         * This object as the API sent it.
         *
         * @return an unmodifiable map
         */
        public Map<String, Object> toMap() {
            return fields;
        }
    }
}
