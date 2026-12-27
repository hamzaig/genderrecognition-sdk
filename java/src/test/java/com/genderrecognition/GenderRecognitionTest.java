package com.genderrecognition;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.genderrecognition.FakeApi.Part;
import com.genderrecognition.FakeApi.Reply;
import com.genderrecognition.FakeApi.Request;
import java.io.ByteArrayInputStream;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.time.ZonedDateTime;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.function.Function;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class GenderRecognitionTest {
    private static final byte[] WAV = FakeApi.wavBytes();
    private static final byte[] CSV = "firstName,lastName\nAlex,Morgan\n".getBytes(StandardCharsets.UTF_8);

    /** Records the waits between retries, so the tests do not really wait. */
    private static List<Long> recordSleeps(GenderRecognition client) {
        List<Long> sleeps = new ArrayList<>();
        client.transport.sleeper = sleeps::add;
        return sleeps;
    }

    @Test
    void versionMatchesThePom() throws Exception {
        String pom = Files.readString(Path.of("pom.xml"));
        assertTrue(pom.contains("<artifactId>genderrecognition</artifactId>\n  <version>" + GenderRecognition.VERSION + "</version>"));
        assertEquals("genderrecognition-java/" + GenderRecognition.VERSION, Transport.USER_AGENT);
    }

    @Test
    void theClientNeedsAnApiKeyFromTheBuilderOrTheEnvironment() throws Exception {
        GenderRecognition.Builder missing = GenderRecognition.builder();
        missing.environment = name -> null;
        GenderRecognitionException error = assertThrows(GenderRecognitionException.class, missing::build);
        assertTrue(error.getMessage().contains("GENDERRECOGNITION_API_KEY"));
        assertFalse(error instanceof ApiException);

        GenderRecognition.Builder blank = GenderRecognition.builder().apiKey("   ");
        assertThrows(GenderRecognitionException.class, blank::build);

        try (FakeApi api = new FakeApi()) {
            GenderRecognition.Builder fromEnv = GenderRecognition.builder().baseUrl(api.baseUrl);
            Function<String, String> env = name -> name.equals("GENDERRECOGNITION_API_KEY") ? " env-key " : null;
            fromEnv.environment = env;
            fromEnv.build().genderByName("Alex");
            assertEquals("env-key", api.last().header("apiKey"));

            GenderRecognition.Builder both = GenderRecognition.builder().baseUrl(api.baseUrl).apiKey("given-key");
            both.environment = env;
            both.build().genderByName("Alex");
            assertEquals("given-key", api.last().header("apiKey"));
        }
    }

    @Test
    void badClientOptionsAreRefused() {
        assertThrows(IllegalArgumentException.class, () -> GenderRecognition.builder().timeout(Duration.ZERO));
        assertThrows(IllegalArgumentException.class, () -> GenderRecognition.builder().timeout(Duration.ofSeconds(-1)));
        assertThrows(IllegalArgumentException.class, () -> GenderRecognition.builder().timeout(null));
        assertThrows(IllegalArgumentException.class, () -> GenderRecognition.builder().timeout(Duration.ofDays(30)));
        assertThrows(IllegalArgumentException.class, () -> GenderRecognition.builder().maxRetries(-1));
        assertThrows(IllegalArgumentException.class, () -> GenderRecognition.builder().apiKey("k").baseUrl("ftp://example.com").build());
        assertThrows(IllegalArgumentException.class, () -> GenderRecognition.builder().apiKey("k").baseUrl("example.com").build());
        assertThrows(IllegalArgumentException.class, () -> GenderRecognition.builder().apiKey("bad\nkey").build());
        assertThrows(IllegalArgumentException.class, () -> GenderRecognition.builder().apiKey("k").header("Host", "example.com").build());
        assertThrows(IllegalArgumentException.class, () -> RequestOptions.builder().timeout(Duration.ZERO));
        assertThrows(IllegalArgumentException.class, () -> RequestOptions.builder().maxRetries(-2));
    }

    @Test
    void nameEndpointsPostJsonWithTheKeyAndReturnTypedResults() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> {
            switch (request.path) {
                case "/v1/voice-gender-recognition/api/name":
                    return Reply.json("{\"success\":true,\"name\":\"Alex Morgan\",\"gender\":\"Unisex\",\"confidence\":85,\"remainingRequests\":2999,\"newField\":{\"a\":[1,2]}}");
                case "/v1/voice-gender-recognition/api/age":
                    return Reply.json("{\"success\":true,\"name\":\"Alex Morgan\",\"age\":34,\"confidence\":61.5}");
                case "/v1/voice-gender-recognition/api/ethnicity":
                    return Reply.json("{\"success\":true,\"name\":\"Alex Morgan\",\"ethnicity\":null,\"confidence\":0,\"message\":\"No estimate\"}");
                default:
                    return Reply.json("{\"success\":true,\"name\":\"Alex Morgan\",\"language\":\"English\",\"confidence\":90}");
            }
        })) {
            GenderRecognition gvr = api.client();

            GenderByNameResult gender = gvr.genderByName(" Alex ", " Morgan ");
            Request request = api.last();
            assertEquals("POST", request.method);
            assertEquals("/v1/voice-gender-recognition/api/name", request.path);
            assertEquals("test-key", request.header("apiKey"));
            assertEquals("application/json", request.header("Content-Type"));
            assertEquals("application/json", request.header("Accept"));
            assertEquals("genderrecognition-java/1.1.0", request.header("User-Agent"));
            assertEquals("{\"firstName\":\"Alex\",\"lastName\":\"Morgan\"}", request.text());
            assertTrue(gender.isSuccess());
            assertEquals("Alex Morgan", gender.getName());
            assertEquals("Unisex", gender.getGender());
            assertEquals(85.0, gender.getConfidence());
            assertEquals(2999, gender.getRemainingRequests());
            assertNull(gender.getMessage());
            // Fields the library does not know are kept.
            assertEquals(Map.of("a", List.of(1, 2)), gender.get("newField"));
            assertTrue(gender.toMap().containsKey("newField"));
            assertThrows(UnsupportedOperationException.class, () -> gender.toMap().put("x", 1));

            AgeByNameResult age = gvr.ageByName("Alex", "Morgan");
            assertEquals("/v1/voice-gender-recognition/api/age", api.last().path);
            assertEquals(34.0, age.getAge());
            assertEquals(61.5, age.getConfidence());
            assertNull(age.getRemainingRequests());

            EthnicityByNameResult ethnicity = gvr.ethnicityByName("Alex", "Morgan");
            assertEquals("/v1/voice-gender-recognition/api/ethnicity", api.last().path);
            assertNull(ethnicity.getEthnicity());
            assertEquals(0.0, ethnicity.getConfidence());
            assertEquals("No estimate", ethnicity.getMessage());

            LanguageByNameResult language = gvr.languageByName("Alex", "Morgan");
            assertEquals("/v1/voice-gender-recognition/api/language", api.last().path);
            assertEquals("English", language.getLanguage());
            assertEquals("{\"firstName\":\"Alex\",\"lastName\":\"Morgan\"}", api.last().text());
        }
    }

    @Test
    void accountSendsAGetWithTheKeyAndNoBodyAndReturnsTheCreditsLeft() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> Reply.json("{\"success\":true,\"remainingRequests\":135}"))) {
            AccountResult account = api.client().account();
            assertTrue(account.isSuccess());
            assertEquals(135, account.getRemainingRequests());
            Request request = api.last();
            assertEquals("GET", request.method);
            assertEquals("/v1/account", request.path);
            assertEquals("test-key", request.header("apiKey"));
            assertEquals("genderrecognition-java/1.1.0", request.header("User-Agent"));
            assertNull(request.header("Content-Type"));
            assertEquals(0, request.body.length);
        }
    }

    @Test
    void accountWithAnInvalidKeyThrowsTheAuthenticationException() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> Reply.json(401, "{\"error\":\"Invalid API key\",\"code\":\"INVALID_API_KEY\"}"))) {
            GenderRecognition gvr = api.client();
            AuthenticationException error = assertThrows(AuthenticationException.class, () -> gvr.account());
            assertEquals(401, error.getStatus());
            assertEquals("Invalid API key", error.getMessage());
            assertEquals("INVALID_API_KEY", error.getCode());
            assertEquals(1, api.requests.size());
        }
    }

    @Test
    void namesAreCheckedBeforeAnyRequestIsSent() throws Exception {
        try (FakeApi api = new FakeApi()) {
            GenderRecognition gvr = api.client();
            assertThrows(IllegalArgumentException.class, () -> gvr.genderByName(null));
            assertThrows(IllegalArgumentException.class, () -> gvr.genderByName("  ", "Morgan"));
            assertThrows(IllegalArgumentException.class, () -> gvr.ageByName("Alex", null));
            assertThrows(IllegalArgumentException.class, () -> gvr.ethnicityByName("Alex", " "));
            assertThrows(IllegalArgumentException.class, () -> gvr.languageByName("", "Morgan"));
            assertEquals(0, api.requests.size());
        }
    }

    @Test
    void genderByNameWorksWithAFirstNameAlone() throws Exception {
        try (FakeApi api = new FakeApi()) {
            GenderRecognition gvr = api.client();
            gvr.genderByName("Maria");
            assertEquals("{\"firstName\":\"Maria\"}", api.last().text());
            gvr.genderByName("Maria", "  ");
            assertEquals("{\"firstName\":\"Maria\"}", api.last().text());
        }
    }

    @Test
    void theVoiceModelPicksTheEndpoint() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> Reply.json("{\"success\":true,\"gender\":\"female\",\"confidence\":97.2}"))) {
            GenderRecognition gvr = api.client();
            GenderByVoiceResult result = gvr.genderByVoice(WAV, "call.wav");
            assertEquals("/v1/voice-gender-recognition/api", api.last().path);
            assertEquals("female", result.getGender());
            assertEquals(97.2, result.getConfidence());
            gvr.genderByVoice(WAV, "call.wav", VoiceModel.V1);
            assertEquals("/v1/voice-gender-recognition/api", api.last().path);
            gvr.genderByVoice(WAV, "call.wav", VoiceModel.V2);
            assertEquals("/v1/voice-gender-recognition/api/v2", api.last().path);
            gvr.genderByVoice(new ByteArrayInputStream(WAV), "call.wav", VoiceModel.V3);
            assertEquals("/v1/voice-gender-recognition/api/v3", api.last().path);
            gvr.genderByVoice(FileInput.of(WAV, "call.wav"), null, null);
            assertEquals("/v1/voice-gender-recognition/api", api.last().path);
            Part part = api.last().parts().get(0);
            assertEquals("file", part.name);
            assertEquals("call.wav", part.filename);
            assertEquals("audio/wav", part.contentType);
            assertTrue(FakeApi.same(WAV, part.data));
        }
    }

    private interface Call {
        void run(GenderRecognition gvr);
    }

    private static void checkUpload(FakeApi api, String path, String filename, String type, byte[] data, Call call) {
        call.run(api.client());
        Request request = api.last();
        assertEquals("POST", request.method);
        assertEquals(path, request.path);
        assertEquals("test-key", request.header("apiKey"));
        assertEquals("application/json", request.header("Accept"));
        assertTrue(request.header("Content-Type").startsWith("multipart/form-data; boundary="));
        List<Part> parts = request.parts();
        assertEquals(1, parts.size());
        assertEquals("file", parts.get(0).name);
        assertEquals(filename, parts.get(0).filename);
        assertEquals(type, parts.get(0).contentType);
        assertTrue(FakeApi.same(data, parts.get(0).data));
    }

    @Test
    void everyFileEndpointUploadsToItsDocumentedPathAndField() throws Exception {
        try (FakeApi api = new FakeApi()) {
            checkUpload(api, "/v1/voice-age/api", "a.mp3", "audio/mpeg", WAV, gvr -> gvr.voiceAge(WAV, "a.mp3"));
            checkUpload(api, "/v1/deep-voice-fake/api", "a.wav", "audio/wav", WAV, gvr -> gvr.deepfakeVoiceDetection(WAV, "a.wav"));
            checkUpload(api, "/v1/speech-emotion/api", "a.flac", "audio/flac", WAV, gvr -> gvr.speechEmotion(WAV, "a.flac"));
            checkUpload(api, "/v1/audio/quality/api", "a.ogg", "audio/ogg", WAV, gvr -> gvr.audioQuality(WAV, "a.ogg"));
            checkUpload(api, "/v1/image-gender/api", "p.png", "image/png", FakeApi.PNG, gvr -> gvr.genderByImage(FakeApi.PNG, "p.png"));
            checkUpload(api, "/v1/image-gender/api/age", "p.JPG", "image/jpeg", FakeApi.JPEG, gvr -> gvr.ageByImage(FakeApi.JPEG, "p.JPG"));
            checkUpload(api, "/v1/voice-gender-recognition/api/csv/validate", "names.csv", "text/csv", CSV, gvr -> gvr.validateCsv(CSV, "names.csv"));
            checkUpload(api, "/v1/voice-gender-recognition/api/csv", "names.csv", "text/csv", CSV, gvr -> gvr.processCsv(CSV, "names.csv"));
            checkUpload(api, "/v1/voice-gender-recognition/api/v2", "a.wav", "audio/wav", WAV, gvr -> gvr.genderByVoice(WAV, "a.wav", VoiceModel.V2));
        }
    }

    @Test
    void aLocalPathIsReadAndKeepsItsName(@TempDir Path folder) throws Exception {
        Path file = folder.resolve("interview one.wav");
        Files.write(file, WAV);
        try (FakeApi api = new FakeApi()) {
            checkUpload(api, "/v1/voice-age/api", "interview one.wav", "audio/wav", WAV, gvr -> gvr.voiceAge(file));
            checkUpload(api, "/v1/voice-gender-recognition/api/v3", "interview one.wav", "audio/wav", WAV, gvr -> gvr.genderByVoice(file, VoiceModel.V3));
            checkUpload(api, "/v1/voice-age/api", "other.mp3", "audio/mpeg", WAV, gvr -> gvr.voiceAge(FileInput.of(file).withFilename("other.mp3")));
            int before = api.requests.size();
            assertThrows(UncheckedIOException.class, () -> api.client().voiceAge(folder.resolve("missing.wav")));
            assertEquals(before, api.requests.size());
        }
    }

    @Test
    void bytesGetAFileNameAndTypeFromTheirFirstBytes() throws Exception {
        try (FakeApi api = new FakeApi()) {
            checkUpload(api, "/v1/voice-age/api", "audio.wav", "audio/wav", WAV, gvr -> gvr.voiceAge(WAV, null));
            checkUpload(api, "/v1/image-gender/api", "image.png", "image/png", FakeApi.PNG, gvr -> gvr.genderByImage(FakeApi.PNG, null));
            checkUpload(api, "/v1/image-gender/api/age", "image.jpg", "image/jpeg", FakeApi.JPEG, gvr -> gvr.ageByImage(FakeApi.JPEG, " "));
            checkUpload(api, "/v1/voice-gender-recognition/api/csv/validate", "names.csv", "text/csv", CSV, gvr -> gvr.validateCsv(CSV, null));
            byte[] unknown = {1, 2, 3, 4, 5};
            checkUpload(api, "/v1/voice-age/api", "audio", "application/octet-stream", unknown, gvr -> gvr.voiceAge(unknown, null));
        }
        assertEquals("audio/flac", Uploads.sniff("fLaC....".getBytes(StandardCharsets.US_ASCII), Uploads.Kind.AUDIO));
        assertEquals("audio/ogg", Uploads.sniff("OggS....".getBytes(StandardCharsets.US_ASCII), Uploads.Kind.AUDIO));
        assertEquals("audio/mpeg", Uploads.sniff("ID3.....".getBytes(StandardCharsets.US_ASCII), Uploads.Kind.AUDIO));
        assertEquals("image/gif", Uploads.sniff("GIF89a..".getBytes(StandardCharsets.US_ASCII), Uploads.Kind.IMAGE));
        assertEquals("image/webp", Uploads.sniff("RIFF....WEBPVP8 ".getBytes(StandardCharsets.US_ASCII), Uploads.Kind.IMAGE));
        assertEquals("audio/mp4", Uploads.sniff("....ftypM4A ".getBytes(StandardCharsets.US_ASCII), Uploads.Kind.AUDIO));
        assertNull(Uploads.sniff("....ftypM4A ".getBytes(StandardCharsets.US_ASCII), Uploads.Kind.IMAGE));
        assertEquals("image/bmp", Uploads.sniff("BM......".getBytes(StandardCharsets.US_ASCII), Uploads.Kind.IMAGE));
        assertNull(Uploads.sniff("BM......".getBytes(StandardCharsets.US_ASCII), Uploads.Kind.AUDIO));
        assertNull(Uploads.sniff(new byte[] {1, 2}, Uploads.Kind.AUDIO));
    }

    @Test
    void streamsAndExplicitNamesAndTypes() throws Exception {
        try (FakeApi api = new FakeApi()) {
            checkUpload(api, "/v1/voice-age/api", "s.wav", "audio/wav", WAV, gvr -> gvr.voiceAge(new ByteArrayInputStream(WAV), "s.wav"));
            checkUpload(api, "/v1/voice-age/api", "audio.wav", "audio/wav", WAV, gvr -> gvr.voiceAge(new ByteArrayInputStream(WAV), null));
            checkUpload(api, "/v1/deep-voice-fake/api", "upload.webm", "audio/webm", WAV,
                    gvr -> gvr.deepfakeVoiceDetection(FileInput.of(WAV, "ignored.wav").withFilename("upload.webm")));
            checkUpload(api, "/v1/image-gender/api", "photo.jpg", "image/jpeg", FakeApi.PNG,
                    gvr -> gvr.genderByImage(FileInput.of(new ByteArrayInputStream(FakeApi.PNG), "photo").withContentType("image/jpeg")));
            checkUpload(api, "/v1/voice-age/api", "na\u00efve %22take%22.wav", "audio/wav", WAV, gvr -> gvr.voiceAge(WAV, "na\u00efve \"take\".wav"));
        }
        assertThrows(IllegalArgumentException.class, () -> FileInput.of(WAV, "a.wav").withContentType("audio/wav\r\nX: y"));
    }

    @Test
    void theNameSentAlwaysEndsInAnExtensionTheApiAccepts() throws Exception {
        try (FakeApi api = new FakeApi()) {
            checkUpload(api, "/v1/voice-age/api", "voice.wav", "audio/wav", WAV, gvr -> gvr.voiceAge(WAV, "voice"));
            checkUpload(api, "/v1/voice-age/api", "voice.wave.wav", "audio/wav", WAV, gvr -> gvr.voiceAge(WAV, "voice.wave"));
            checkUpload(api, "/v1/voice-age/api", "voice.oga.ogg", "audio/ogg", WAV, gvr -> gvr.voiceAge(WAV, "voice.oga"));
            checkUpload(api, "/v1/voice-age/api", "voice.wv", "audio/wav", WAV, gvr -> gvr.voiceAge(WAV, "voice.wv"));
            checkUpload(api, "/v1/image-gender/api", "photo.txt.png", "image/png", FakeApi.PNG, gvr -> gvr.genderByImage(FakeApi.PNG, "photo.txt"));
            checkUpload(api, "/v1/voice-gender-recognition/api/csv/validate", "names.txt.csv", "text/csv", CSV, gvr -> gvr.validateCsv(CSV, "names.txt"));
        }
    }

    @Test
    void webUrlsAndFileContentsAreNotReadAsPaths() throws Exception {
        try (FakeApi api = new FakeApi()) {
            GenderRecognition gvr = api.client();
            IllegalArgumentException url = assertThrows(IllegalArgumentException.class, () -> gvr.genderByImage(Path.of("https://example.com/photo.jpg")));
            assertTrue(url.getMessage().contains("genderByVoiceUrl"));
            IllegalArgumentException contents = assertThrows(IllegalArgumentException.class, () -> gvr.validateCsv(Path.of("firstName,lastName\nAlex,Valen\n")));
            assertTrue(contents.getMessage().contains("file contents"));
            assertThrows(IllegalArgumentException.class, () -> gvr.voiceAge((FileInput) null));
            assertEquals(0, api.requests.size());
        }
    }

    @Test
    void genderByVoiceUrlSendsTheUrlAsJson() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> Reply.json("{\"success\":true,\"gender\":\"male\",\"info\":\"slow\"}"))) {
            GenderRecognition gvr = api.client();
            GenderByVoiceResult result = gvr.genderByVoiceUrl(" https://example.com/a.wav ");
            assertEquals("/v1/voice-gender-recognition/api/url", api.last().path);
            assertEquals("application/json", api.last().header("Content-Type"));
            assertEquals("{\"url\":\"https://example.com/a.wav\"}", api.last().text());
            assertEquals("male", result.getGender());
            assertNull(result.getConfidence());
            assertEquals("slow", result.getInfo());
            assertThrows(IllegalArgumentException.class, () -> gvr.genderByVoiceUrl("ftp://example.com/a.wav"));
            assertThrows(IllegalArgumentException.class, () -> gvr.genderByVoiceUrl("https://example.com/a b.wav"));
            assertThrows(IllegalArgumentException.class, () -> gvr.genderByVoiceUrl(null));
            assertEquals(1, api.requests.size());
        }
    }

    @Test
    void speakerVerificationSendsReferenceAndCandidateFiles() throws Exception {
        String json = "{\"success\":true,\"same_speaker\":true,\"similarity\":91.4,\"threshold\":70,"
                + "\"reference_audio\":{\"duration\":3.2,\"sample_rate\":16000},\"candidate_audio\":{\"duration\":2.5,\"sample_rate\":8000,\"extra\":1}}";
        try (FakeApi api = new FakeApi((request, count) -> Reply.json(json))) {
            byte[] other = "OggS-candidate".getBytes(StandardCharsets.US_ASCII);
            SpeakerVerificationResult result = api.client().speakerVerification(FileInput.of(WAV, "enrolled.wav"), FileInput.of(other, null));
            assertEquals("/v1/speaker-verification/api", api.last().path);
            List<Part> parts = api.last().parts();
            assertEquals(2, parts.size());
            assertEquals("reference", parts.get(0).name);
            assertEquals("enrolled.wav", parts.get(0).filename);
            assertTrue(FakeApi.same(WAV, parts.get(0).data));
            assertEquals("candidate", parts.get(1).name);
            assertEquals("audio.ogg", parts.get(1).filename);
            assertEquals("audio/ogg", parts.get(1).contentType);
            assertTrue(FakeApi.same(other, parts.get(1).data));
            assertTrue(result.isSameSpeaker());
            assertEquals(91.4, result.getSimilarity());
            assertEquals(70.0, result.getThreshold());
            assertEquals(3.2, result.getReferenceAudio().getDuration());
            assertEquals(8000, result.getCandidateAudio().getSampleRate());
            assertEquals(1, result.getCandidateAudio().toMap().get("extra"));
        }
    }

    @Test
    void voiceAndImageResultsAreTyped() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> {
            switch (request.path) {
                case "/v1/voice-age/api":
                    return Reply.json("{\"success\":true,\"estimated_age_years\":31.5,\"confidence\":72,\"probabilities\":{\"male\":80,\"female\":15.5,\"child\":4.5}}");
                case "/v1/deep-voice-fake/api":
                    return Reply.json("{\"success\":true,\"prediction\":\"fake\",\"confidence\":88,\"probabilities\":{\"real\":12,\"fake\":88}}");
                case "/v1/speech-emotion/api":
                    return Reply.json("{\"success\":true,\"predicted_emotion\":\"happy\",\"confidence\":64,\"expressions\":{\"happy\":64,\"sad\":3}}");
                case "/v1/audio/quality/api":
                    return Reply.json("{\"success\":true,\"quality_score\":null,\"quality_label\":null,\"mos_score\":3.4,"
                            + "\"speech\":{\"detected\":true,\"duration\":4.5,\"ratio\":90},\"noise\":{\"level\":\"low\",\"snr_db\":null},"
                            + "\"volume\":{\"too_quiet\":false,\"rms_dbfs\":-21.5},\"clipping\":{\"detected\":false,\"ratio\":0},"
                            + "\"audio\":{\"duration\":5,\"sample_rate\":44100,\"channels\":2}}");
                case "/v1/image-gender/api":
                    return Reply.json("{\"success\":true,\"detections\":[{\"category\":\"face\",\"gender\":\"female\",\"probability\":93.1,\"box\":[1,2,3,4]}]}");
                default:
                    return Reply.json("{\"success\":true,\"detections\":[{\"age\":28,\"probability\":90},{\"age\":41.5,\"probability\":77}]}");
            }
        })) {
            GenderRecognition gvr = api.client();
            VoiceAgeResult age = gvr.voiceAge(WAV, "a.wav");
            assertEquals(31.5, age.getEstimatedAgeYears());
            assertEquals(72.0, age.getConfidence());
            assertEquals(15.5, age.getProbabilities().get("female"));

            DeepfakeVoiceResult fake = gvr.deepfakeVoiceDetection(WAV, "a.wav");
            assertEquals("fake", fake.getPrediction());
            assertEquals(88.0, fake.getConfidence());
            assertEquals(12.0, fake.getProbabilities().get("real"));

            SpeechEmotionResult emotion = gvr.speechEmotion(WAV, "a.wav");
            assertEquals("happy", emotion.getPredictedEmotion());
            assertEquals(3.0, emotion.getExpressions().get("sad"));

            AudioQualityResult quality = gvr.audioQuality(WAV, "a.wav");
            assertNull(quality.getQualityScore());
            assertNull(quality.getQualityLabel());
            assertEquals(3.4, quality.getMosScore());
            assertTrue(quality.getSpeech().isDetected());
            assertEquals(90.0, quality.getSpeech().getRatio());
            assertEquals("low", quality.getNoise().getLevel());
            assertNull(quality.getNoise().getSnrDb());
            assertFalse(quality.getVolume().isTooQuiet());
            assertEquals(-21.5, quality.getVolume().getRmsDbfs());
            assertFalse(quality.getClipping().isDetected());
            assertEquals(44100, quality.getAudio().getSampleRate());
            assertEquals(2, quality.getAudio().getChannels());

            GenderByImageResult faces = gvr.genderByImage(FakeApi.PNG, "p.png");
            assertEquals(1, faces.getDetections().size());
            assertEquals("face", faces.getDetections().get(0).getCategory());
            assertEquals("female", faces.getDetections().get(0).getGender());
            assertEquals(93.1, faces.getDetections().get(0).getProbability());
            assertEquals(List.of(1, 2, 3, 4), faces.getDetections().get(0).toMap().get("box"));

            AgeByImageResult ages = gvr.ageByImage(FakeApi.PNG, "p.png");
            assertEquals(2, ages.getDetections().size());
            assertEquals(41.5, ages.getDetections().get(1).getAge());
            assertEquals(77.0, ages.getDetections().get(1).getProbability());
        }
    }

    @Test
    void csvValidationAndProcessingAsJsonAndAsCsvText() throws Exception {
        String csvText = "firstName,lastName,gender\nAlex,Morgan,Unisex\n";
        try (FakeApi api = new FakeApi((request, count) -> {
            if (request.path.endsWith("/csv/validate")) {
                return Reply.json("{\"success\":true,\"csvInfo\":{\"rowCount\":1,\"headers\":[\"firstName\",\"lastName\"],"
                        + "\"sampleData\":[{\"firstName\":\"Alex\",\"lastName\":\"Morgan\"}]},\"userInfo\":{\"remainingRequests\":250,\"canProcess\":true}}");
            }
            if (request.text().contains("name=\"responseFormat\"")) {
                Reply reply = Reply.text(200, csvText);
                reply.contentType = "text/csv";
                return reply;
            }
            return Reply.json("{\"success\":true,\"data\":[{\"first_name\":\"Alex\",\"last_name\":\"Morgan\",\"city\":\"Leeds\",\"gender\":\"Unisex\","
                    + "\"genderProbability\":85,\"age\":34,\"ageProbability\":60,\"ethnicity\":null,\"ethnicityProbability\":null,"
                    + "\"language\":\"English\",\"languageProbability\":90},{\"firstName\":\"\",\"error\":\"Missing name\",\"gender\":null}],"
                    + "\"summary\":{\"totalRows\":2,\"processedRows\":1,\"remainingRequests\":248}}");
        })) {
            GenderRecognition gvr = api.client();

            CsvValidationResult check = gvr.validateCsv(CSV, "names.csv");
            assertEquals(1, check.getCsvInfo().getRowCount());
            assertEquals(List.of("firstName", "lastName"), check.getCsvInfo().getHeaders());
            assertEquals("Morgan", check.getCsvInfo().getSampleData().get(0).get("lastName"));
            assertEquals(250, check.getUserInfo().getRemainingRequests());
            assertTrue(check.getUserInfo().isCanProcess());

            CsvProcessResult result = gvr.processCsv(CSV, "names.csv");
            assertEquals("/v1/voice-gender-recognition/api/csv", api.last().path);
            assertEquals("application/json", api.last().header("Accept"));
            assertEquals(1, api.last().parts().size());
            assertEquals(2, result.getData().size());
            CsvProcessResult.Row row = result.getData().get(0);
            assertEquals("Alex", row.getFirstName());
            assertEquals("Morgan", row.getLastName());
            assertEquals("Leeds", row.get("city"));
            assertEquals("Unisex", row.getGender());
            assertEquals(85.0, row.getGenderProbability());
            assertEquals(34.0, row.getAge());
            assertNull(row.getEthnicity());
            assertNull(row.getEthnicityProbability());
            assertEquals("English", row.getLanguage());
            assertEquals(90.0, row.getLanguageProbability());
            assertNull(row.getError());
            assertEquals("Missing name", result.getData().get(1).getError());
            assertNull(result.getData().get(1).getGender());
            assertEquals(2, result.getSummary().getTotalRows());
            assertEquals(1, result.getSummary().getProcessedRows());
            assertEquals(248, result.getSummary().getRemainingRequests());

            String text = gvr.processCsvAsText(CSV, "names.csv");
            assertEquals(csvText, text);
            assertEquals("/v1/voice-gender-recognition/api/csv", api.last().path);
            assertEquals("text/csv, application/json", api.last().header("Accept"));
            List<Part> parts = api.last().parts();
            assertEquals(2, parts.size());
            assertEquals("file", parts.get(0).name);
            assertEquals("names.csv", parts.get(0).filename);
            assertEquals("text/csv", parts.get(0).contentType);
            assertEquals("responseFormat", parts.get(1).name);
            assertNull(parts.get(1).filename);
            assertEquals("csv", parts.get(1).text());
        }
    }

    private static ApiException failure(int status, String body, boolean json) throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> json ? Reply.json(status, body) : Reply.text(status, body))) {
            GenderRecognition gvr = GenderRecognition.builder().apiKey("test-key").baseUrl(api.baseUrl).maxRetries(0).build();
            return assertThrows(ApiException.class, () -> gvr.genderByName("Alex", "Morgan"));
        }
    }

    @Test
    void httpErrorsBecomeTypedExceptionsWithTheApisDetails() throws Exception {
        ApiException error = failure(401, "{\"error\":\"API key is required\"}", true);
        assertEquals(AuthenticationException.class, error.getClass());
        assertEquals(401, error.getStatus());
        assertEquals("API key is required", error.getMessage());
        assertEquals(Map.of("error", "API key is required"), error.getBody());
        assertNull(error.getCode());
        assertEquals("application/json", error.getHeaders().get("content-type").get(0));

        error = failure(404, "{\"error\":\"Invalid API key\"}", true);
        assertEquals(AuthenticationException.class, error.getClass());
        assertEquals(404, error.getStatus());

        error = failure(404, "<html>Not found</html>", false);
        assertEquals(NotFoundException.class, error.getClass());
        assertEquals("Request failed with HTTP 404", error.getMessage());
        assertEquals("<html>Not found</html>", error.getBody());

        error = failure(402, "{\"error\":{\"code\":\"QUOTA_EXCEEDED\",\"message\":\"Not enough credits\",\"detailedMessage\":\"Required 5, available 2\","
                + "\"details\":{\"limit\":300,\"used\":298},\"suggested_action\":\"Upgrade your plan\"}}", true);
        assertEquals(QuotaExceededException.class, error.getClass());
        assertEquals("Not enough credits", error.getMessage());
        assertEquals("QUOTA_EXCEEDED", error.getCode());
        assertEquals("Required 5, available 2", error.getDetailedMessage());
        assertEquals(Map.of("limit", 300, "used", 298), error.getDetails());
        assertEquals("Upgrade your plan", error.getSuggestedAction());

        error = failure(400, "{\"error\":{\"code\":\"RATE_LIMIT_EXCEEDED\"}}", true);
        assertEquals(QuotaExceededException.class, error.getClass());
        assertEquals(400, error.getStatus());
        assertEquals("RATE_LIMIT_EXCEEDED", error.getMessage());

        error = failure(400, "{\"error\":\"Insufficient remaining requests\"}", true);
        assertEquals(QuotaExceededException.class, error.getClass());

        error = failure(400, "{\"error\":\"First name is required\"}", true);
        assertEquals(BadRequestException.class, error.getClass());
        assertEquals("First name is required", error.getMessage());

        error = failure(422, "{\"message\":\"Unsupported file\"}", true);
        assertEquals(BadRequestException.class, error.getClass());
        assertEquals("Unsupported file", error.getMessage());

        // A 403 from a proxy is not reported as a key problem.
        error = failure(403, "Forbidden", false);
        assertEquals(BadRequestException.class, error.getClass());
        assertEquals("Request failed with HTTP 403: Forbidden", error.getMessage());

        error = failure(429, "{\"error\":\"Too many requests\"}", true);
        assertEquals(RateLimitException.class, error.getClass());

        error = failure(500, "{\"error\":\"Processing failed\"}", true);
        assertEquals(InternalServerException.class, error.getClass());
        assertEquals(500, error.getStatus());

        error = failure(503, "", false);
        assertEquals(InternalServerException.class, error.getClass());
        assertEquals("Request failed with HTTP 503", error.getMessage());

        assertInstanceOf(GenderRecognitionException.class, error);
        assertInstanceOf(RuntimeException.class, error);
    }

    @Test
    void retries503And429HonouringRetryAfterThenSucceeds() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> {
            if (count == 1) return Reply.json(503, "{\"error\":\"Busy\"}");
            if (count == 2) return Reply.json(429, "{\"error\":\"Slow down\"}").header("Retry-After", "2");
            return Reply.json("{\"success\":true,\"gender\":\"Female\",\"confidence\":99}");
        })) {
            GenderRecognition gvr = api.client();
            List<Long> sleeps = recordSleeps(gvr);
            GenderByNameResult result = gvr.genderByName("Maria");
            assertEquals("Female", result.getGender());
            assertEquals(3, api.requests.size());
            assertEquals(2, sleeps.size());
            assertTrue(sleeps.get(0) >= 375 && sleeps.get(0) <= 625, "first backoff was " + sleeps.get(0));
            assertEquals(2000L, sleeps.get(1));
            assertEquals(api.requests.get(0).text(), api.requests.get(2).text());
        }
    }

    @Test
    void theWaitRuleBetweenRetries() {
        for (int i = 0; i < 50; i += 1) {
            assertTrue(Transport.backoff(0) >= 375 && Transport.backoff(0) <= 625);
            assertTrue(Transport.backoff(1) >= 750 && Transport.backoff(1) <= 1250);
            assertTrue(Transport.backoff(3) >= 3000 && Transport.backoff(3) <= 5000);
            assertTrue(Transport.backoff(10) >= 6000 && Transport.backoff(10) <= 10000);
        }
        assertEquals(0L, Transport.retryDelay(Optional.of("0"), 0));
        assertEquals(1500L, Transport.retryDelay(Optional.of("1.5"), 0));
        assertEquals(60000L, Transport.retryDelay(Optional.of("3600"), 0));
        long fallback = Transport.retryDelay(Optional.of("-5"), 0);
        assertTrue(fallback >= 375 && fallback <= 625);
        fallback = Transport.retryDelay(Optional.of("soon"), 0);
        assertTrue(fallback >= 375 && fallback <= 625);
        fallback = Transport.retryDelay(Optional.empty(), 1);
        assertTrue(fallback >= 750 && fallback <= 1250);
        String date = DateTimeFormatter.RFC_1123_DATE_TIME.format(ZonedDateTime.now().plusSeconds(10));
        long fromDate = Transport.retryDelay(Optional.of(date), 0);
        assertTrue(fromDate > 7000 && fromDate <= 10000, "delay from a date was " + fromDate);
        String past = DateTimeFormatter.RFC_1123_DATE_TIME.format(ZonedDateTime.now().minusSeconds(100));
        fallback = Transport.retryDelay(Optional.of(past), 0);
        assertTrue(fallback >= 375 && fallback <= 625);
    }

    @Test
    void noRetryForA400AndMaxRetries0TurnsRetriesOff() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> Reply.json(400, "{\"error\":\"Bad\"}"))) {
            GenderRecognition gvr = api.client();
            List<Long> sleeps = recordSleeps(gvr);
            assertThrows(BadRequestException.class, () -> gvr.genderByName("Alex"));
            assertEquals(1, api.requests.size());
            assertTrue(sleeps.isEmpty());
        }
        try (FakeApi api = new FakeApi((request, count) -> Reply.json(503, "{\"error\":\"Busy\"}"))) {
            GenderRecognition none = GenderRecognition.builder().apiKey("k").baseUrl(api.baseUrl).maxRetries(0).build();
            assertThrows(InternalServerException.class, () -> none.genderByName("Alex"));
            assertEquals(1, api.requests.size());

            // The per-call setting replaces the client's.
            GenderRecognition gvr = api.client();
            recordSleeps(gvr);
            assertThrows(InternalServerException.class, () -> gvr.genderByName("Alex", null, RequestOptions.builder().maxRetries(0).build()));
            assertEquals(2, api.requests.size());
            assertThrows(InternalServerException.class, () -> gvr.genderByName("Alex", null, RequestOptions.builder().maxRetries(3).build()));
            assertEquals(6, api.requests.size());
            assertThrows(InternalServerException.class, () -> gvr.genderByName("Alex"));
            assertEquals(9, api.requests.size());
        }
    }

    @Test
    void aDroppedConnectionIsRetriedThenReportedAsAConnectionError() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> count == 1 ? Reply.dropped() : Reply.json("{\"success\":true}"))) {
            GenderRecognition gvr = api.client();
            List<Long> sleeps = recordSleeps(gvr);
            assertTrue(gvr.genderByName("Alex").isSuccess());
            assertEquals(2, api.requests.size());
            assertEquals(1, sleeps.size());
        }
        try (FakeApi api = new FakeApi((request, count) -> Reply.dropped())) {
            GenderRecognition gvr = api.client();
            List<Long> sleeps = recordSleeps(gvr);
            ApiConnectionException error = assertThrows(ApiConnectionException.class, () -> gvr.genderByName("Alex"));
            assertFalse(error instanceof ApiTimeoutException);
            assertTrue(error.getMessage().startsWith("Could not reach " + api.baseUrl));
            assertTrue(error.getCause() instanceof java.io.IOException);
            assertEquals(3, api.requests.size());
            assertEquals(2, sleeps.size());
        }
        // Nothing listens on this address.
        String closed;
        try (FakeApi api = new FakeApi()) {
            closed = api.baseUrl;
        }
        GenderRecognition gvr = GenderRecognition.builder().apiKey("k").baseUrl(closed).maxRetries(1).build();
        List<Long> sleeps = recordSleeps(gvr);
        assertThrows(ApiConnectionException.class, () -> gvr.genderByName("Alex"));
        assertEquals(1, sleeps.size());
    }

    @Test
    void aSlowAnswerTimesOutWithoutARetry() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> Reply.json("{\"success\":true}").after(3000))) {
            GenderRecognition gvr = GenderRecognition.builder().apiKey("k").baseUrl(api.baseUrl).timeout(Duration.ofMillis(200)).build();
            List<Long> sleeps = recordSleeps(gvr);
            long start = System.nanoTime();
            ApiTimeoutException error = assertThrows(ApiTimeoutException.class, () -> gvr.genderByName("Alex"));
            long elapsed = (System.nanoTime() - start) / 1_000_000;
            assertEquals("No response within 200 ms.", error.getMessage());
            assertInstanceOf(ApiConnectionException.class, error);
            assertTrue(elapsed < 2500, "took " + elapsed + " ms");
            assertEquals(1, api.requests.size());
            assertTrue(sleeps.isEmpty());

            // The per-call timeout replaces the client's.
            GenderRecognition patient = api.client();
            error = assertThrows(ApiTimeoutException.class,
                    () -> patient.voiceAge(FileInput.of(WAV, "a.wav"), RequestOptions.builder().timeout(Duration.ofMillis(150)).build()));
            assertEquals("No response within 150 ms.", error.getMessage());
        }
    }

    @Test
    void anInterruptedThreadStopsTheCall() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> Reply.json("{\"success\":true}").after(1000))) {
            GenderRecognition gvr = api.client();
            Thread.currentThread().interrupt();
            try {
                GenderRecognitionException error = assertThrows(GenderRecognitionException.class, () -> gvr.genderByName("Alex"));
                assertFalse(error instanceof ApiConnectionException);
                assertTrue(Thread.currentThread().isInterrupted());
            } finally {
                Thread.interrupted();
            }
        }
    }

    @Test
    void aSuccessResponseThatIsNotJsonIsAnApiExceptionAndAnEmptyOneIsEmpty() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> count == 1 ? Reply.text(200, "<html>hello</html>") : Reply.text(200, ""))) {
            GenderRecognition gvr = api.client();
            ApiException error = assertThrows(ApiException.class, () -> gvr.genderByName("Alex"));
            assertEquals(ApiException.class, error.getClass());
            assertEquals(200, error.getStatus());
            assertEquals("<html>hello</html>", error.getBody());
            GenderByNameResult empty = gvr.genderByName("Alex");
            assertFalse(empty.isSuccess());
            assertNull(empty.getGender());
            assertTrue(empty.toMap().isEmpty());
        }
    }

    @Test
    void extraHeadersAreSentButNeverReplaceTheKeyAndBaseUrlMayEndWithASlash() throws Exception {
        try (FakeApi api = new FakeApi()) {
            GenderRecognition gvr = GenderRecognition.builder()
                    .apiKey("real-key")
                    .baseUrl(api.baseUrl + "//")
                    .header("X-Trace", "abc")
                    .headers(Map.of("APIKEY", "other-key", "user-agent", "my-app/2.0", "content-type", "text/plain"))
                    .build();
            gvr.genderByName("Alex");
            Request request = api.last();
            assertEquals("/v1/voice-gender-recognition/api/name", request.path);
            assertEquals("abc", request.header("X-Trace"));
            assertEquals(List.of("real-key"), request.headers.get("apiKey"));
            assertEquals("my-app/2.0", request.header("User-Agent"));
            assertEquals(List.of("application/json"), request.headers.get("Content-Type"));
            gvr.voiceAge(WAV, "a.wav");
            assertTrue(api.last().header("Content-Type").startsWith("multipart/form-data; boundary="));
        }
    }

    @Test
    void redirectsAreNotFollowed() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> Reply.text(302, "").header("Location", "https://example.com/elsewhere"))) {
            GenderRecognition gvr = api.client();
            ApiException error = assertThrows(ApiException.class, () -> gvr.genderByName("Alex"));
            assertEquals(ApiException.class, error.getClass());
            assertEquals(302, error.getStatus());
            assertTrue(error.getMessage().contains("https://example.com/elsewhere"));
            assertTrue(error.getMessage().contains("baseUrl"));
            assertEquals(1, api.requests.size());
        }
    }

    @Test
    void processCsvDoesNotRetryUnlessAsked() throws Exception {
        try (FakeApi api = new FakeApi((request, count) -> Reply.json(503, "{\"error\":\"Busy\"}"))) {
            GenderRecognition gvr = api.client();
            List<Long> sleeps = recordSleeps(gvr);
            assertThrows(InternalServerException.class, () -> gvr.processCsv(CSV, "names.csv"));
            assertEquals(1, api.requests.size());
            assertThrows(InternalServerException.class, () -> gvr.processCsvAsText(CSV, "names.csv"));
            assertEquals(2, api.requests.size());
            assertThrows(InternalServerException.class,
                    () -> gvr.processCsv(FileInput.of(CSV, "names.csv"), RequestOptions.builder().timeout(Duration.ofSeconds(30)).build()));
            assertEquals(3, api.requests.size());
            assertTrue(sleeps.isEmpty());
            assertThrows(InternalServerException.class,
                    () -> gvr.processCsv(FileInput.of(CSV, "names.csv"), RequestOptions.builder().maxRetries(1).build()));
            assertEquals(5, api.requests.size());
            // validateCsv retries like the other calls.
            assertThrows(InternalServerException.class, () -> gvr.validateCsv(CSV, "names.csv"));
            assertEquals(8, api.requests.size());
        }
    }
}
