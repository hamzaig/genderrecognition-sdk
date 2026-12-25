package com.genderrecognition;

import java.util.Map;

/** Result of {@link GenderRecognition#audioQuality(FileInput)}. */
public final class AudioQualityResult extends ApiResult {
    private final Speech speech;
    private final Noise noise;
    private final Volume volume;
    private final Clipping clipping;
    private final Audio audio;

    AudioQualityResult(Map<String, Object> fields) {
        super(fields);
        this.speech = new Speech(Json.map(fields.get("speech")));
        this.noise = new Noise(Json.map(fields.get("noise")));
        this.volume = new Volume(Json.map(fields.get("volume")));
        this.clipping = new Clipping(Json.map(fields.get("clipping")));
        this.audio = new Audio(Json.map(fields.get("audio")));
    }

    /**
     * Overall perceptual quality.
     *
     * @return 0 to 100, or {@code null} when no speech is detected
     */
    public Double getQualityScore() {
        return Json.number(fields, "quality_score");
    }

    /**
     * Bucket for the quality score.
     *
     * @return {@code excellent}, {@code good}, {@code fair} or {@code poor}, or {@code null} when there is no score
     */
    public String getQualityLabel() {
        return Json.string(fields, "quality_label");
    }

    /**
     * Predicted mean opinion score (higher is better).
     *
     * @return 1 to 5, or {@code null} when no speech is detected
     */
    public Double getMosScore() {
        return Json.number(fields, "mos_score");
    }

    /**
     * Speech found in the recording.
     *
     * @return the {@code speech} object
     */
    public Speech getSpeech() {
        return speech;
    }

    /**
     * Background noise.
     *
     * @return the {@code noise} object
     */
    public Noise getNoise() {
        return noise;
    }

    /**
     * Loudness.
     *
     * @return the {@code volume} object
     */
    public Volume getVolume() {
        return volume;
    }

    /**
     * Clipping.
     *
     * @return the {@code clipping} object
     */
    public Clipping getClipping() {
        return clipping;
    }

    /**
     * Facts about the file.
     *
     * @return the {@code audio} object
     */
    public Audio getAudio() {
        return audio;
    }

    /** Speech found in the recording. */
    public static final class Speech {
        private final Map<String, Object> fields;

        Speech(Map<String, Object> fields) {
            this.fields = fields;
        }

        /**
         * Whether speech was detected.
         *
         * @return the {@code detected} field
         */
        public boolean isDetected() {
            return Json.bool(fields, "detected");
        }

        /**
         * Seconds of speech.
         *
         * @return the {@code duration} field
         */
        public double getDuration() {
            return Json.numberOr0(fields, "duration");
        }

        /**
         * The percentage of the file that is speech.
         *
         * @return 0 to 100, or {@code null}
         */
        public Double getRatio() {
            return Json.number(fields, "ratio");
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

    /** Background noise. The values are {@code null} when it cannot be measured. */
    public static final class Noise {
        private final Map<String, Object> fields;

        Noise(Map<String, Object> fields) {
            this.fields = fields;
        }

        /**
         * The noise level.
         *
         * @return {@code low}, {@code medium} or {@code high}, or {@code null}
         */
        public String getLevel() {
            return Json.string(fields, "level");
        }

        /**
         * Signal-to-noise ratio in decibels.
         *
         * @return the {@code snr_db} field, or {@code null}
         */
        public Double getSnrDb() {
            return Json.number(fields, "snr_db");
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

    /** Loudness. */
    public static final class Volume {
        private final Map<String, Object> fields;

        Volume(Map<String, Object> fields) {
            this.fields = fields;
        }

        /**
         * Whether the recording is too quiet.
         *
         * @return the {@code too_quiet} field
         */
        public boolean isTooQuiet() {
            return Json.bool(fields, "too_quiet");
        }

        /**
         * Loudness in dBFS; 0 is the loudest possible level.
         *
         * @return the {@code rms_dbfs} field
         */
        public double getRmsDbfs() {
            return Json.numberOr0(fields, "rms_dbfs");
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

    /** Clipping. */
    public static final class Clipping {
        private final Map<String, Object> fields;

        Clipping(Map<String, Object> fields) {
            this.fields = fields;
        }

        /**
         * Whether clipping was detected.
         *
         * @return the {@code detected} field
         */
        public boolean isDetected() {
            return Json.bool(fields, "detected");
        }

        /**
         * The share of clipped samples.
         *
         * @return the {@code ratio} field, or {@code null}
         */
        public Double getRatio() {
            return Json.number(fields, "ratio");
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

    /** Facts about the file. */
    public static final class Audio {
        private final Map<String, Object> fields;

        Audio(Map<String, Object> fields) {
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
         * Number of channels.
         *
         * @return the {@code channels} field
         */
        public int getChannels() {
            return Json.integerOr0(fields, "channels");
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
