package com.genderrecognition;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;

/** Result of {@link GenderRecognition#genderByImage(FileInput)}. Estimates, not facts about a person. */
public final class GenderByImageResult extends ApiResult {
    private final List<Detection> detections;

    GenderByImageResult(Map<String, Object> fields) {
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
         * What was detected.
         *
         * @return {@code face} or {@code person}
         */
        public String getCategory() {
            return Json.string(fields, "category");
        }

        /**
         * The estimated label.
         *
         * @return {@code female} or {@code male}
         */
        public String getGender() {
            return Json.string(fields, "gender");
        }

        /**
         * Score of the label.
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
