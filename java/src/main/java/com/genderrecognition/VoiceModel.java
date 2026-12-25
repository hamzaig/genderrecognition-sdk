package com.genderrecognition;

/** The model for {@link GenderRecognition#genderByVoice(FileInput, VoiceModel, RequestOptions) genderByVoice}. */
public enum VoiceModel {
    /** The default model. Uses 5 credits. */
    V1("v1"),
    /** Whole-clip analysis. Answers {@code unknown} when there is no clear speech. Uses 5 credits. */
    V2("v2"),
    /** Speaker-aware analysis for calls and interviews. Uses 10 credits. */
    V3("v3");

    private final String value;

    VoiceModel(String value) {
        this.value = value;
    }

    /**
     * The name the API uses.
     *
     * @return {@code v1}, {@code v2} or {@code v3}
     */
    public String value() {
        return value;
    }
}
