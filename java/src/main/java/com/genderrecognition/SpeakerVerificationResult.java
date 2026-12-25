package com.genderrecognition;

import java.util.Map;

/** Result of {@link GenderRecognition#speakerVerification(FileInput, FileInput)}. An estimate, not proof of identity. */
public final class SpeakerVerificationResult extends ApiResult {
    private final AudioInfo referenceAudio;
    private final AudioInfo candidateAudio;

    SpeakerVerificationResult(Map<String, Object> fields) {
        super(fields);
        this.referenceAudio = new AudioInfo(Json.map(fields.get("reference_audio")));
        this.candidateAudio = new AudioInfo(Json.map(fields.get("candidate_audio")));
    }

    /**
     * Whether the two recordings count as the same speaker.
     *
     * @return the {@code same_speaker} field
     */
    public boolean isSameSpeaker() {
        return Json.bool(fields, "same_speaker");
    }

    /**
     * How similar the two voices are.
     *
     * @return 0 to 100
     */
    public double getSimilarity() {
        return Json.numberOr0(fields, "similarity");
    }

    /**
     * Similarity at or above which the recordings count as the same speaker.
     *
     * @return the {@code threshold} field
     */
    public double getThreshold() {
        return Json.numberOr0(fields, "threshold");
    }

    /**
     * Facts about the reference recording.
     *
     * @return the {@code reference_audio} object
     */
    public AudioInfo getReferenceAudio() {
        return referenceAudio;
    }

    /**
     * Facts about the candidate recording.
     *
     * @return the {@code candidate_audio} object
     */
    public AudioInfo getCandidateAudio() {
        return candidateAudio;
    }

    /** Facts about one recording. */
    public static final class AudioInfo {
        private final Map<String, Object> fields;

        AudioInfo(Map<String, Object> fields) {
            this.fields = fields;
        }

        /**
         * Length in seconds.
         *
         * @return the {@code duration} field
         */
        public double getDuration() {
            return Json.numberOr0(fields, "duration");
        }

        /**
         * Samples per second.
         *
         * @return the {@code sample_rate} field
         */
        public int getSampleRate() {
            return Json.integerOr0(fields, "sample_rate");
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
