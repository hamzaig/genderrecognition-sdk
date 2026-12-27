package com.genderrecognition;

import java.io.InputStream;
import java.net.http.HttpClient;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.function.Function;
import java.util.regex.Pattern;

/**
 * Client for the GenderRecognition.com API.
 *
 * <pre>{@code
 * GenderRecognition gvr = GenderRecognition.builder().build(); // reads GENDERRECOGNITION_API_KEY
 * GenderByNameResult result = gvr.genderByName("Alex", "Morgan");
 * }</pre>
 *
 * <p>Results are model estimates, not facts about a person. Every call uses your key's credits: a
 * name call uses 1 and a voice or image call uses 5, unless the method says otherwise.
 *
 * <p>A client is immutable and safe to share between threads. Calls block until the API answers.
 * To cancel a call, interrupt its thread.
 */
public final class GenderRecognition {
    /** The version of this library. */
    public static final String VERSION = "1.1.0";
    /** The API address used when none is given. */
    public static final String DEFAULT_BASE_URL = "https://api.genderrecognition.com";
    /** Environment variable read when no API key is given. */
    public static final String API_KEY_ENV = "GENDERRECOGNITION_API_KEY";

    private static final Pattern BASE_URL = Pattern.compile("^https?://[^/\\s]+.*", Pattern.CASE_INSENSITIVE);
    private static final Pattern WEB_URL = Pattern.compile("^https?://\\S+$", Pattern.CASE_INSENSITIVE);

    final Transport transport;

    private GenderRecognition(Builder builder) {
        String apiKey = builder.apiKey != null ? builder.apiKey : builder.environment.apply(API_KEY_ENV);
        apiKey = apiKey == null ? "" : apiKey.trim();
        if (apiKey.isEmpty()) {
            throw new GenderRecognitionException("Missing API key. Call apiKey(...) on the builder or set the " + API_KEY_ENV
                    + " environment variable. Get a free key at https://www.genderrecognition.com/key");
        }
        String baseUrl = builder.baseUrl == null || builder.baseUrl.trim().isEmpty() ? DEFAULT_BASE_URL : builder.baseUrl.trim();
        baseUrl = baseUrl.replaceAll("/+$", "");
        if (!BASE_URL.matcher(baseUrl).matches()) throw new IllegalArgumentException("baseUrl must be an http or https URL.");
        HttpClient http = builder.httpClient != null
                ? builder.httpClient
                // Redirects are not followed: a redirected POST would be resent as a GET without its body.
                : HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).followRedirects(HttpClient.Redirect.NEVER).build();
        this.transport = new Transport(apiKey, baseUrl, builder.timeout, builder.maxRetries, http,
                Collections.unmodifiableMap(new LinkedHashMap<>(builder.headers)));
    }

    /**
     * Starts a client.
     *
     * @return a new builder
     */
    public static Builder builder() {
        return new Builder();
    }

    /** Builds a {@link GenderRecognition} client. */
    public static final class Builder {
        private String apiKey;
        private String baseUrl;
        private Duration timeout = Duration.ofMinutes(5);
        private int maxRetries = 2;
        private HttpClient httpClient;
        private final Map<String, String> headers = new LinkedHashMap<>();
        Function<String, String> environment = System::getenv;

        private Builder() {}

        /**
         * Your API key. Defaults to the {@code GENDERRECOGNITION_API_KEY} environment variable.
         *
         * @param apiKey the key
         * @return this builder
         */
        public Builder apiKey(String apiKey) {
            this.apiKey = apiKey;
            return this;
        }

        /**
         * The API address. Defaults to {@code https://api.genderrecognition.com}.
         *
         * @param baseUrl an http or https URL
         * @return this builder
         */
        public Builder baseUrl(String baseUrl) {
            this.baseUrl = baseUrl;
            return this;
        }

        /**
         * How long to wait for each attempt. The default is 5 minutes.
         *
         * @param timeout more than zero
         * @return this builder
         */
        public Builder timeout(Duration timeout) {
            this.timeout = Transport.checkTimeout(timeout);
            return this;
        }

        /**
         * Retries after a connection error or HTTP 408, 429, 500, 502, 503 or 504. The default is 2.
         * {@code processCsv} does not retry unless asked per call.
         *
         * @param maxRetries 0 or more
         * @return this builder
         */
        public Builder maxRetries(int maxRetries) {
            this.maxRetries = Transport.checkRetries(maxRetries);
            return this;
        }

        /**
         * An {@link HttpClient} to use instead of the library's own, for example for a proxy. The
         * library's own client does not follow redirects; keep that setting on yours.
         *
         * @param httpClient the client
         * @return this builder
         */
        public Builder httpClient(HttpClient httpClient) {
            this.httpClient = httpClient;
            return this;
        }

        /**
         * An extra header sent with every request. It may replace {@code Accept} and
         * {@code User-Agent}, but never the key or the content type.
         *
         * @param name the header name
         * @param value the header value
         * @return this builder
         */
        public Builder header(String name, String value) {
            this.headers.put(Objects.requireNonNull(name, "name"), Objects.requireNonNull(value, "value"));
            return this;
        }

        /**
         * Extra headers sent with every request.
         *
         * @param headers header names and values
         * @return this builder
         * @see #header(String, String)
         */
        public Builder headers(Map<String, String> headers) {
            headers.forEach(this::header);
            return this;
        }

        /**
         * Builds the client.
         *
         * @return the client
         * @throws GenderRecognitionException when there is no API key
         * @throws IllegalArgumentException when a setting cannot be used
         */
        public GenderRecognition build() {
            return new GenderRecognition(this);
        }
    }

    // Names --------------------------------------------------------------------

    /**
     * Gender most often associated with a first name alone. Uses 1 credit. A name cannot tell a
     * person's gender identity.
     *
     * @param firstName given name, for example "Alex"
     * @return the estimate
     */
    public GenderByNameResult genderByName(String firstName) {
        return genderByName(firstName, null, null);
    }

    /**
     * Gender most often associated with a name. Uses 1 credit. A name cannot tell a person's gender
     * identity.
     *
     * @param firstName given name, for example "Alex"
     * @param lastName family name, for example "Morgan"; optional here (the other name calls need it)
     * @return the estimate
     */
    public GenderByNameResult genderByName(String firstName, String lastName) {
        return genderByName(firstName, lastName, null);
    }

    /**
     * Gender most often associated with a name. Uses 1 credit.
     *
     * @param firstName given name
     * @param lastName family name, or {@code null}
     * @param options settings for this call, or {@code null}
     * @return the estimate
     */
    public GenderByNameResult genderByName(String firstName, String lastName, RequestOptions options) {
        return new GenderByNameResult(json("/v1/voice-gender-recognition/api/name", nameBody(firstName, lastName, false), options));
    }

    /**
     * Typical age associated with a first and last name: a rough statistical estimate, not a
     * person's age. Uses 1 credit.
     *
     * @param firstName given name
     * @param lastName family name
     * @return the estimate
     */
    public AgeByNameResult ageByName(String firstName, String lastName) {
        return ageByName(firstName, lastName, null);
    }

    /**
     * Typical age associated with a first and last name. Uses 1 credit.
     *
     * @param firstName given name
     * @param lastName family name
     * @param options settings for this call, or {@code null}
     * @return the estimate
     */
    public AgeByNameResult ageByName(String firstName, String lastName, RequestOptions options) {
        return new AgeByNameResult(json("/v1/voice-gender-recognition/api/age", nameBody(firstName, lastName, true), options));
    }

    /**
     * Ethnic-origin association of a name. Statistical only: never use it to classify or treat a
     * person. Uses 1 credit.
     *
     * @param firstName given name
     * @param lastName family name
     * @return the estimate
     */
    public EthnicityByNameResult ethnicityByName(String firstName, String lastName) {
        return ethnicityByName(firstName, lastName, null);
    }

    /**
     * Ethnic-origin association of a name. Uses 1 credit.
     *
     * @param firstName given name
     * @param lastName family name
     * @param options settings for this call, or {@code null}
     * @return the estimate
     */
    public EthnicityByNameResult ethnicityByName(String firstName, String lastName, RequestOptions options) {
        return new EthnicityByNameResult(json("/v1/voice-gender-recognition/api/ethnicity", nameBody(firstName, lastName, true), options));
    }

    /**
     * Language most associated with a first and last name. Uses 1 credit.
     *
     * @param firstName given name
     * @param lastName family name
     * @return the estimate
     */
    public LanguageByNameResult languageByName(String firstName, String lastName) {
        return languageByName(firstName, lastName, null);
    }

    /**
     * Language most associated with a first and last name. Uses 1 credit.
     *
     * @param firstName given name
     * @param lastName family name
     * @param options settings for this call, or {@code null}
     * @return the estimate
     */
    public LanguageByNameResult languageByName(String firstName, String lastName, RequestOptions options) {
        return new LanguageByNameResult(json("/v1/voice-gender-recognition/api/language", nameBody(firstName, lastName, true), options));
    }

    // Voice ----------------------------------------------------------------------

    /**
     * Voice gender from a recording, with the default model. Uses 5 credits.
     *
     * @param file a local audio file
     * @return the estimate
     */
    public GenderByVoiceResult genderByVoice(Path file) {
        return genderByVoice(FileInput.of(file), VoiceModel.V1, null);
    }

    /**
     * Voice gender from a recording. Uses 5 credits; {@link VoiceModel#V3} uses 10.
     *
     * @param file a local audio file
     * @param model the model
     * @return the estimate
     */
    public GenderByVoiceResult genderByVoice(Path file, VoiceModel model) {
        return genderByVoice(FileInput.of(file), model, null);
    }

    /**
     * Voice gender from a recording, with the default model. Uses 5 credits.
     *
     * @param data the audio file's bytes
     * @param filename the file name with its extension, for example {@code call.wav}
     * @return the estimate
     */
    public GenderByVoiceResult genderByVoice(byte[] data, String filename) {
        return genderByVoice(FileInput.of(data, filename), VoiceModel.V1, null);
    }

    /**
     * Voice gender from a recording. Uses 5 credits; {@link VoiceModel#V3} uses 10.
     *
     * @param data the audio file's bytes
     * @param filename the file name with its extension, for example {@code call.wav}
     * @param model the model
     * @return the estimate
     */
    public GenderByVoiceResult genderByVoice(byte[] data, String filename, VoiceModel model) {
        return genderByVoice(FileInput.of(data, filename), model, null);
    }

    /**
     * Voice gender from a recording, with the default model. Uses 5 credits.
     *
     * @param stream the audio file's bytes; read to the end, not closed
     * @param filename the file name with its extension, for example {@code call.wav}
     * @return the estimate
     */
    public GenderByVoiceResult genderByVoice(InputStream stream, String filename) {
        return genderByVoice(FileInput.of(stream, filename), VoiceModel.V1, null);
    }

    /**
     * Voice gender from a recording. Uses 5 credits; {@link VoiceModel#V3} uses 10.
     *
     * @param stream the audio file's bytes; read to the end, not closed
     * @param filename the file name with its extension, for example {@code call.wav}
     * @param model the model
     * @return the estimate
     */
    public GenderByVoiceResult genderByVoice(InputStream stream, String filename, VoiceModel model) {
        return genderByVoice(FileInput.of(stream, filename), model, null);
    }

    /**
     * Voice gender from a recording, with the default model. Uses 5 credits.
     *
     * @param file the audio file
     * @return the estimate
     */
    public GenderByVoiceResult genderByVoice(FileInput file) {
        return genderByVoice(file, VoiceModel.V1, null);
    }

    /**
     * Voice gender (female or male; v2 and v3 answer unknown when there is no clear speech) from a
     * recording. Uses 5 credits; {@link VoiceModel#V3} uses 10.
     *
     * @param file the audio file
     * @param model {@link VoiceModel#V1} (the default when {@code null}), {@link VoiceModel#V2}
     *     whole-clip analysis, or {@link VoiceModel#V3} speaker-aware analysis for calls
     * @param options settings for this call, or {@code null}
     * @return the estimate
     */
    public GenderByVoiceResult genderByVoice(FileInput file, VoiceModel model, RequestOptions options) {
        VoiceModel chosen = model == null ? VoiceModel.V1 : model;
        String path = chosen == VoiceModel.V1 ? "/v1/voice-gender-recognition/api" : "/v1/voice-gender-recognition/api/" + chosen.value();
        return new GenderByVoiceResult(single(path, file, Uploads.Kind.AUDIO, options));
    }

    /**
     * Voice gender (v1 model) from a public http(s) audio URL. The API downloads the file itself: up
     * to 10 MB, 3 redirects and 20 seconds. The result has a gender but no confidence. Uses 5 credits.
     *
     * @param url a public http or https address of an audio file
     * @return the estimate
     */
    public GenderByVoiceResult genderByVoiceUrl(String url) {
        return genderByVoiceUrl(url, null);
    }

    /**
     * Voice gender (v1 model) from a public http(s) audio URL. Uses 5 credits.
     *
     * @param url a public http or https address of an audio file
     * @param options settings for this call, or {@code null}
     * @return the estimate
     */
    public GenderByVoiceResult genderByVoiceUrl(String url, RequestOptions options) {
        String href = url == null ? "" : url.trim();
        if (!WEB_URL.matcher(href).matches()) throw new IllegalArgumentException("url must be an http or https URL.");
        return new GenderByVoiceResult(json("/v1/voice-gender-recognition/api/url", Map.of("url", href), options));
    }

    /**
     * Speaker's age in years from a recording, with female, male and child profile probabilities. Not an age verification. Uses 5 credits.
     *
     * @param file a local audio file
     * @return the result
     */
    public VoiceAgeResult voiceAge(Path file) {
        return voiceAge(FileInput.of(file), null);
    }

    /**
     * Speaker's age in years from a recording, with female, male and child profile probabilities. Not an age verification. Uses 5 credits.
     *
     * @param data the audio file's bytes
     * @param filename the file name with its extension
     * @return the result
     */
    public VoiceAgeResult voiceAge(byte[] data, String filename) {
        return voiceAge(FileInput.of(data, filename), null);
    }

    /**
     * Speaker's age in years from a recording, with female, male and child profile probabilities. Not an age verification. Uses 5 credits.
     *
     * @param stream the audio file's bytes; read to the end, not closed
     * @param filename the file name with its extension
     * @return the result
     */
    public VoiceAgeResult voiceAge(InputStream stream, String filename) {
        return voiceAge(FileInput.of(stream, filename), null);
    }

    /**
     * Speaker's age in years from a recording, with female, male and child profile probabilities. Not an age verification. Uses 5 credits.
     *
     * @param file the audio file
     * @return the result
     */
    public VoiceAgeResult voiceAge(FileInput file) {
        return voiceAge(file, null);
    }

    /**
     * Speaker's age in years from a recording, with female, male and child profile probabilities. Not an age verification. Uses 5 credits.
     *
     * @param file the audio file
     * @param options settings for this call, or {@code null}
     * @return the result
     */
    public VoiceAgeResult voiceAge(FileInput file, RequestOptions options) {
        return new VoiceAgeResult(single("/v1/voice-age/api", file, Uploads.Kind.AUDIO, options));
    }

    /**
     * Whether a recording is likely real or AI-generated or cloned, with probabilities. A signal, not proof. Uses 5 credits.
     *
     * @param file a local audio file
     * @return the result
     */
    public DeepfakeVoiceResult deepfakeVoiceDetection(Path file) {
        return deepfakeVoiceDetection(FileInput.of(file), null);
    }

    /**
     * Whether a recording is likely real or AI-generated or cloned, with probabilities. A signal, not proof. Uses 5 credits.
     *
     * @param data the audio file's bytes
     * @param filename the file name with its extension
     * @return the result
     */
    public DeepfakeVoiceResult deepfakeVoiceDetection(byte[] data, String filename) {
        return deepfakeVoiceDetection(FileInput.of(data, filename), null);
    }

    /**
     * Whether a recording is likely real or AI-generated or cloned, with probabilities. A signal, not proof. Uses 5 credits.
     *
     * @param stream the audio file's bytes; read to the end, not closed
     * @param filename the file name with its extension
     * @return the result
     */
    public DeepfakeVoiceResult deepfakeVoiceDetection(InputStream stream, String filename) {
        return deepfakeVoiceDetection(FileInput.of(stream, filename), null);
    }

    /**
     * Whether a recording is likely real or AI-generated or cloned, with probabilities. A signal, not proof. Uses 5 credits.
     *
     * @param file the audio file
     * @return the result
     */
    public DeepfakeVoiceResult deepfakeVoiceDetection(FileInput file) {
        return deepfakeVoiceDetection(file, null);
    }

    /**
     * Whether a recording is likely real or AI-generated or cloned, with probabilities. A signal, not proof. Uses 5 credits.
     *
     * @param file the audio file
     * @param options settings for this call, or {@code null}
     * @return the result
     */
    public DeepfakeVoiceResult deepfakeVoiceDetection(FileInput file, RequestOptions options) {
        return new DeepfakeVoiceResult(single("/v1/deep-voice-fake/api", file, Uploads.Kind.AUDIO, options));
    }

    /**
     * Emotion expressed in a speech recording, with a score per emotion. Uses 5 credits.
     *
     * @param file a local audio file
     * @return the result
     */
    public SpeechEmotionResult speechEmotion(Path file) {
        return speechEmotion(FileInput.of(file), null);
    }

    /**
     * Emotion expressed in a speech recording, with a score per emotion. Uses 5 credits.
     *
     * @param data the audio file's bytes
     * @param filename the file name with its extension
     * @return the result
     */
    public SpeechEmotionResult speechEmotion(byte[] data, String filename) {
        return speechEmotion(FileInput.of(data, filename), null);
    }

    /**
     * Emotion expressed in a speech recording, with a score per emotion. Uses 5 credits.
     *
     * @param stream the audio file's bytes; read to the end, not closed
     * @param filename the file name with its extension
     * @return the result
     */
    public SpeechEmotionResult speechEmotion(InputStream stream, String filename) {
        return speechEmotion(FileInput.of(stream, filename), null);
    }

    /**
     * Emotion expressed in a speech recording, with a score per emotion. Uses 5 credits.
     *
     * @param file the audio file
     * @return the result
     */
    public SpeechEmotionResult speechEmotion(FileInput file) {
        return speechEmotion(file, null);
    }

    /**
     * Emotion expressed in a speech recording, with a score per emotion. Uses 5 credits.
     *
     * @param file the audio file
     * @param options settings for this call, or {@code null}
     * @return the result
     */
    public SpeechEmotionResult speechEmotion(FileInput file, RequestOptions options) {
        return new SpeechEmotionResult(single("/v1/speech-emotion/api", file, Uploads.Kind.AUDIO, options));
    }

    /**
     * Technical quality of a recording: speech, noise, loudness, clipping and an overall score. Uses 5 credits.
     *
     * @param file a local audio file
     * @return the result
     */
    public AudioQualityResult audioQuality(Path file) {
        return audioQuality(FileInput.of(file), null);
    }

    /**
     * Technical quality of a recording: speech, noise, loudness, clipping and an overall score. Uses 5 credits.
     *
     * @param data the audio file's bytes
     * @param filename the file name with its extension
     * @return the result
     */
    public AudioQualityResult audioQuality(byte[] data, String filename) {
        return audioQuality(FileInput.of(data, filename), null);
    }

    /**
     * Technical quality of a recording: speech, noise, loudness, clipping and an overall score. Uses 5 credits.
     *
     * @param stream the audio file's bytes; read to the end, not closed
     * @param filename the file name with its extension
     * @return the result
     */
    public AudioQualityResult audioQuality(InputStream stream, String filename) {
        return audioQuality(FileInput.of(stream, filename), null);
    }

    /**
     * Technical quality of a recording: speech, noise, loudness, clipping and an overall score. Uses 5 credits.
     *
     * @param file the audio file
     * @return the result
     */
    public AudioQualityResult audioQuality(FileInput file) {
        return audioQuality(file, null);
    }

    /**
     * Technical quality of a recording: speech, noise, loudness, clipping and an overall score. Uses 5 credits.
     *
     * @param file the audio file
     * @param options settings for this call, or {@code null}
     * @return the result
     */
    public AudioQualityResult audioQuality(FileInput file, RequestOptions options) {
        return new AudioQualityResult(single("/v1/audio/quality/api", file, Uploads.Kind.AUDIO, options));
    }

    /**
     * Whether two recordings are the same speaker, with a similarity score. Uses 5 credits.
     *
     * @param reference a local audio file of the known speaker
     * @param candidate a local audio file to compare
     * @return the result
     */
    public SpeakerVerificationResult speakerVerification(Path reference, Path candidate) {
        return speakerVerification(FileInput.of(reference), FileInput.of(candidate), null);
    }

    /**
     * Whether two recordings are the same speaker, with a similarity score. Uses 5 credits.
     *
     * @param reference a recording of the known speaker
     * @param candidate the recording to compare
     * @return the result
     */
    public SpeakerVerificationResult speakerVerification(FileInput reference, FileInput candidate) {
        return speakerVerification(reference, candidate, null);
    }

    /**
     * Whether two recordings are the same speaker, with a similarity score. Uses 5 credits.
     *
     * @param reference a recording of the known speaker
     * @param candidate the recording to compare
     * @param options settings for this call, or {@code null}
     * @return the result
     */
    public SpeakerVerificationResult speakerVerification(FileInput reference, FileInput candidate, RequestOptions options) {
        List<Uploads.Upload> uploads = new ArrayList<>();
        uploads.add(Uploads.toUpload(reference, Uploads.Kind.AUDIO, "reference"));
        uploads.add(Uploads.toUpload(candidate, Uploads.Kind.AUDIO, "candidate"));
        Object result = transport.send("/v1/speaker-verification/api", Uploads.multipart(uploads, Map.of()), options, null, false);
        return new SpeakerVerificationResult(Json.map(result));
    }

    // Images ---------------------------------------------------------------------

    /**
     * Male or female label with a score for each face or body in a photo (JPEG, PNG, WebP, BMP, GIF). Uses 5 credits.
     *
     * @param file a local image file
     * @return the result
     */
    public GenderByImageResult genderByImage(Path file) {
        return genderByImage(FileInput.of(file), null);
    }

    /**
     * Male or female label with a score for each face or body in a photo (JPEG, PNG, WebP, BMP, GIF). Uses 5 credits.
     *
     * @param data the image file's bytes
     * @param filename the file name with its extension
     * @return the result
     */
    public GenderByImageResult genderByImage(byte[] data, String filename) {
        return genderByImage(FileInput.of(data, filename), null);
    }

    /**
     * Male or female label with a score for each face or body in a photo (JPEG, PNG, WebP, BMP, GIF). Uses 5 credits.
     *
     * @param stream the image file's bytes; read to the end, not closed
     * @param filename the file name with its extension
     * @return the result
     */
    public GenderByImageResult genderByImage(InputStream stream, String filename) {
        return genderByImage(FileInput.of(stream, filename), null);
    }

    /**
     * Male or female label with a score for each face or body in a photo (JPEG, PNG, WebP, BMP, GIF). Uses 5 credits.
     *
     * @param file the image file
     * @return the result
     */
    public GenderByImageResult genderByImage(FileInput file) {
        return genderByImage(file, null);
    }

    /**
     * Male or female label with a score for each face or body in a photo (JPEG, PNG, WebP, BMP, GIF). Uses 5 credits.
     *
     * @param file the image file
     * @param options settings for this call, or {@code null}
     * @return the result
     */
    public GenderByImageResult genderByImage(FileInput file, RequestOptions options) {
        return new GenderByImageResult(single("/v1/image-gender/api", file, Uploads.Kind.IMAGE, options));
    }

    /**
     * Apparent age in years of each face or person in a photo. Not an age verification. Uses 5 credits.
     *
     * @param file a local image file
     * @return the result
     */
    public AgeByImageResult ageByImage(Path file) {
        return ageByImage(FileInput.of(file), null);
    }

    /**
     * Apparent age in years of each face or person in a photo. Not an age verification. Uses 5 credits.
     *
     * @param data the image file's bytes
     * @param filename the file name with its extension
     * @return the result
     */
    public AgeByImageResult ageByImage(byte[] data, String filename) {
        return ageByImage(FileInput.of(data, filename), null);
    }

    /**
     * Apparent age in years of each face or person in a photo. Not an age verification. Uses 5 credits.
     *
     * @param stream the image file's bytes; read to the end, not closed
     * @param filename the file name with its extension
     * @return the result
     */
    public AgeByImageResult ageByImage(InputStream stream, String filename) {
        return ageByImage(FileInput.of(stream, filename), null);
    }

    /**
     * Apparent age in years of each face or person in a photo. Not an age verification. Uses 5 credits.
     *
     * @param file the image file
     * @return the result
     */
    public AgeByImageResult ageByImage(FileInput file) {
        return ageByImage(file, null);
    }

    /**
     * Apparent age in years of each face or person in a photo. Not an age verification. Uses 5 credits.
     *
     * @param file the image file
     * @param options settings for this call, or {@code null}
     * @return the result
     */
    public AgeByImageResult ageByImage(FileInput file, RequestOptions options) {
        return new AgeByImageResult(single("/v1/image-gender/api/age", file, Uploads.Kind.IMAGE, options));
    }

    // CSV ------------------------------------------------------------------------

    /**
     * Checks a CSV of names (columns firstName/first_name and lastName/last_name) and returns its row count and headers. Uses no credits. Throws {@link QuotaExceededException} when the key has fewer credits left than rows.
     *
     * @param file a local CSV file
     * @return the result
     */
    public CsvValidationResult validateCsv(Path file) {
        return validateCsv(FileInput.of(file), null);
    }

    /**
     * Checks a CSV of names (columns firstName/first_name and lastName/last_name) and returns its row count and headers. Uses no credits. Throws {@link QuotaExceededException} when the key has fewer credits left than rows.
     *
     * @param data the CSV file's bytes
     * @param filename the file name with its extension
     * @return the result
     */
    public CsvValidationResult validateCsv(byte[] data, String filename) {
        return validateCsv(FileInput.of(data, filename), null);
    }

    /**
     * Checks a CSV of names (columns firstName/first_name and lastName/last_name) and returns its row count and headers. Uses no credits. Throws {@link QuotaExceededException} when the key has fewer credits left than rows.
     *
     * @param stream the CSV file's bytes; read to the end, not closed
     * @param filename the file name with its extension
     * @return the result
     */
    public CsvValidationResult validateCsv(InputStream stream, String filename) {
        return validateCsv(FileInput.of(stream, filename), null);
    }

    /**
     * Checks a CSV of names (columns firstName/first_name and lastName/last_name) and returns its row count and headers. Uses no credits. Throws {@link QuotaExceededException} when the key has fewer credits left than rows.
     *
     * @param file the CSV file
     * @return the result
     */
    public CsvValidationResult validateCsv(FileInput file) {
        return validateCsv(file, null);
    }

    /**
     * Checks a CSV of names (columns firstName/first_name and lastName/last_name) and returns its row count and headers. Uses no credits. Throws {@link QuotaExceededException} when the key has fewer credits left than rows.
     *
     * @param file the CSV file
     * @param options settings for this call, or {@code null}
     * @return the result
     */
    public CsvValidationResult validateCsv(FileInput file, RequestOptions options) {
        return new CsvValidationResult(single("/v1/voice-gender-recognition/api/csv/validate", file, Uploads.Kind.CSV, options));
    }

    /**
     * Gender, age, ethnicity and language for every row of a CSV of names. Uses 1 credit per row; a file with more rows than the key has credits is refused.
     *
     * <p>Rows are processed one after another, so a large file takes a while: keep files small
     * enough to finish within the timeout. A retry would start the whole file again from the first
     * row, so this method does not retry unless the options set {@code maxRetries}.
     *
     * @param file a local CSV file
     * @return the result
     */
    public CsvProcessResult processCsv(Path file) {
        return processCsv(FileInput.of(file), null);
    }

    /**
     * Gender, age, ethnicity and language for every row of a CSV of names. Uses 1 credit per row; a file with more rows than the key has credits is refused.
     *
     * <p>Rows are processed one after another, so a large file takes a while: keep files small
     * enough to finish within the timeout. A retry would start the whole file again from the first
     * row, so this method does not retry unless the options set {@code maxRetries}.
     *
     * @param data the CSV file's bytes
     * @param filename the file name with its extension
     * @return the result
     */
    public CsvProcessResult processCsv(byte[] data, String filename) {
        return processCsv(FileInput.of(data, filename), null);
    }

    /**
     * Gender, age, ethnicity and language for every row of a CSV of names. Uses 1 credit per row; a file with more rows than the key has credits is refused.
     *
     * <p>Rows are processed one after another, so a large file takes a while: keep files small
     * enough to finish within the timeout. A retry would start the whole file again from the first
     * row, so this method does not retry unless the options set {@code maxRetries}.
     *
     * @param stream the CSV file's bytes; read to the end, not closed
     * @param filename the file name with its extension
     * @return the result
     */
    public CsvProcessResult processCsv(InputStream stream, String filename) {
        return processCsv(FileInput.of(stream, filename), null);
    }

    /**
     * Gender, age, ethnicity and language for every row of a CSV of names. Uses 1 credit per row; a file with more rows than the key has credits is refused.
     *
     * <p>Rows are processed one after another, so a large file takes a while: keep files small
     * enough to finish within the timeout. A retry would start the whole file again from the first
     * row, so this method does not retry unless the options set {@code maxRetries}.
     *
     * @param file the CSV file
     * @return the result
     */
    public CsvProcessResult processCsv(FileInput file) {
        return processCsv(file, null);
    }

    /**
     * Gender, age, ethnicity and language for every row of a CSV of names. Uses 1 credit per row; a file with more rows than the key has credits is refused.
     *
     * <p>Rows are processed one after another, so a large file takes a while: keep files small
     * enough to finish within the timeout. A retry would start the whole file again from the first
     * row, so this method does not retry unless the options set {@code maxRetries}.
     *
     * @param file the CSV file
     * @param options settings for this call, or {@code null}
     * @return the result
     */
    public CsvProcessResult processCsv(FileInput file, RequestOptions options) {
        return new CsvProcessResult(Json.map(csv(file, options, false)));
    }

    /**
     * Gender, age, ethnicity and language for every row of a CSV of names. Uses 1 credit per row; a file with more rows than the key has credits is refused.
     *
     * <p>Rows are processed one after another, so a large file takes a while: keep files small
     * enough to finish within the timeout. A retry would start the whole file again from the first
     * row, so this method does not retry unless the options set {@code maxRetries}.
     *
     * <p>This form returns the same result as CSV text.
     *
     * @param file a local CSV file
     * @return the result
     */
    public String processCsvAsText(Path file) {
        return processCsvAsText(FileInput.of(file), null);
    }

    /**
     * Gender, age, ethnicity and language for every row of a CSV of names. Uses 1 credit per row; a file with more rows than the key has credits is refused.
     *
     * <p>Rows are processed one after another, so a large file takes a while: keep files small
     * enough to finish within the timeout. A retry would start the whole file again from the first
     * row, so this method does not retry unless the options set {@code maxRetries}.
     *
     * <p>This form returns the same result as CSV text.
     *
     * @param data the CSV file's bytes
     * @param filename the file name with its extension
     * @return the result
     */
    public String processCsvAsText(byte[] data, String filename) {
        return processCsvAsText(FileInput.of(data, filename), null);
    }

    /**
     * Gender, age, ethnicity and language for every row of a CSV of names. Uses 1 credit per row; a file with more rows than the key has credits is refused.
     *
     * <p>Rows are processed one after another, so a large file takes a while: keep files small
     * enough to finish within the timeout. A retry would start the whole file again from the first
     * row, so this method does not retry unless the options set {@code maxRetries}.
     *
     * <p>This form returns the same result as CSV text.
     *
     * @param stream the CSV file's bytes; read to the end, not closed
     * @param filename the file name with its extension
     * @return the result
     */
    public String processCsvAsText(InputStream stream, String filename) {
        return processCsvAsText(FileInput.of(stream, filename), null);
    }

    /**
     * Gender, age, ethnicity and language for every row of a CSV of names. Uses 1 credit per row; a file with more rows than the key has credits is refused.
     *
     * <p>Rows are processed one after another, so a large file takes a while: keep files small
     * enough to finish within the timeout. A retry would start the whole file again from the first
     * row, so this method does not retry unless the options set {@code maxRetries}.
     *
     * <p>This form returns the same result as CSV text.
     *
     * @param file the CSV file
     * @return the result
     */
    public String processCsvAsText(FileInput file) {
        return processCsvAsText(file, null);
    }

    /**
     * Gender, age, ethnicity and language for every row of a CSV of names. Uses 1 credit per row; a file with more rows than the key has credits is refused.
     *
     * <p>Rows are processed one after another, so a large file takes a while: keep files small
     * enough to finish within the timeout. A retry would start the whole file again from the first
     * row, so this method does not retry unless the options set {@code maxRetries}.
     *
     * <p>This form returns the same result as CSV text.
     *
     * @param file the CSV file
     * @param options settings for this call, or {@code null}
     * @return the result
     */
    public String processCsvAsText(FileInput file, RequestOptions options) {
        return (String) csv(file, options, true);
    }

    // Account --------------------------------------------------------------------

    /**
     * Checks your API key and returns the credits left. Uses no credits.
     *
     * @return the credits left
     * @throws AuthenticationException when the key is not valid
     */
    public AccountResult account() {
        return account(null);
    }

    /**
     * Checks your API key and returns the credits left. Uses no credits.
     *
     * @param options settings for this call, or {@code null}
     * @return the credits left
     * @throws AuthenticationException when the key is not valid
     */
    public AccountResult account(RequestOptions options) {
        return new AccountResult(Json.map(transport.send("/v1/account", null, options, null, false)));
    }

    // Helpers --------------------------------------------------------------------

    private Map<String, Object> json(String path, Map<String, String> body, RequestOptions options) {
        byte[] bytes = Json.write(body).getBytes(java.nio.charset.StandardCharsets.UTF_8);
        return Json.map(transport.send(path, new Uploads.Body("application/json", bytes), options, null, false));
    }

    private Map<String, Object> single(String path, FileInput file, Uploads.Kind kind, RequestOptions options) {
        List<Uploads.Upload> uploads = List.of(Uploads.toUpload(file, kind, "file"));
        return Json.map(transport.send(path, Uploads.multipart(uploads, Map.of()), options, null, false));
    }

    private Object csv(FileInput file, RequestOptions options, boolean text) {
        List<Uploads.Upload> uploads = List.of(Uploads.toUpload(file, Uploads.Kind.CSV, "file"));
        Map<String, String> fields = text ? Map.of("responseFormat", "csv") : Map.of();
        return transport.send("/v1/voice-gender-recognition/api/csv", Uploads.multipart(uploads, fields), options, 0, text);
    }

    private static Map<String, String> nameBody(String firstName, String lastName, boolean needsLastName) {
        String first = firstName == null ? "" : firstName.trim();
        String last = lastName == null ? "" : lastName.trim();
        if (first.isEmpty()) throw new IllegalArgumentException("firstName is required.");
        Map<String, String> body = new LinkedHashMap<>();
        body.put("firstName", first);
        if (!last.isEmpty()) body.put("lastName", last);
        else if (needsLastName) throw new IllegalArgumentException("lastName is required: this call needs both names.");
        return body;
    }
}
