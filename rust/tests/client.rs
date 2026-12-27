mod support;

use genderrecognition::{Client, Error, FileInput, VoiceModel, VERSION};
use serde_json::{json, Value};
use std::path::PathBuf;
use std::time::{Duration, Instant};
use support::{wav_bytes, MockApi, Reply, JPEG, PNG};

const KEY: &str = "test-key-123";
const CSV: &[u8] = b"firstName,lastName\nAlex,Valen\n";

fn name_ok() -> Value {
    json!({ "success": true, "name": "Alex Valen", "gender": "Unisex", "confidence": 85, "remainingRequests": 2999 })
}

fn quota() -> Value {
    json!({
        "error": {
            "code": "RATE_LIMIT_EXCEEDED",
            "message": "You have exceeded your free tier limit of 300 requests.",
            "detailedMessage": "Insufficient remaining requests. Required: 1, Available: 0",
            "details": { "limit": 300, "used": 300, "reset_date": "2026-07-01T00:00:00.000Z" },
            "suggested_action": "Please upgrade to a premium plan to continue using the API."
        }
    })
}

fn client(api: &MockApi) -> Client {
    Client::builder()
        .api_key(KEY)
        .base_url(&api.base_url)
        .build()
        .unwrap()
}

async fn ok_api() -> MockApi {
    MockApi::start(|_, _| Reply::json(json!({ "success": true }))).await
}

fn temp_file(name: &str, bytes: &[u8]) -> PathBuf {
    let unique = format!(
        "gvr-sdk-{}-{:?}-{name}",
        std::process::id(),
        std::thread::current().id()
    )
    .replace(['(', ')'], "");
    let dir = std::env::temp_dir().join(unique);
    std::fs::create_dir_all(&dir).unwrap();
    let path = dir.join(name);
    std::fs::write(&path, bytes).unwrap();
    path
}

fn names_and_types(api: &MockApi) -> Vec<(String, String)> {
    api.requests()
        .iter()
        .map(|request| {
            let part = request.part("file");
            (part.file_name.unwrap(), part.content_type.unwrap())
        })
        .collect()
}

fn pairs(list: &[(&str, &str)]) -> Vec<(String, String)> {
    list.iter()
        .map(|(name, kind)| (name.to_string(), kind.to_string()))
        .collect()
}

// The only test that touches the environment variable; every other test passes a key.
#[test]
fn the_client_needs_an_api_key_from_an_option_or_the_environment() {
    std::env::remove_var("GENDERRECOGNITION_API_KEY");
    let error = Client::from_env().unwrap_err();
    assert!(matches!(error, Error::MissingApiKey));
    assert!(error.to_string().contains("GENDERRECOGNITION_API_KEY"));
    assert!(error.status().is_none());
    assert!(matches!(
        Client::new("   ").unwrap_err(),
        Error::MissingApiKey
    ));
    std::env::set_var("GENDERRECOGNITION_API_KEY", "from-env");
    assert!(Client::from_env().is_ok());
    std::env::remove_var("GENDERRECOGNITION_API_KEY");
}

#[test]
fn bad_client_options_are_refused() {
    let builder = || Client::builder().api_key(KEY);
    assert!(matches!(
        builder().timeout(Duration::ZERO).build().unwrap_err(),
        Error::InvalidArgument(_)
    ));
    assert!(matches!(
        builder().base_url("ftp://example.com").build().unwrap_err(),
        Error::InvalidArgument(_)
    ));
    assert!(matches!(
        builder().header("bad name", "x").build().unwrap_err(),
        Error::InvalidArgument(_)
    ));
    assert!(matches!(
        Client::new("bad\nkey").unwrap_err(),
        Error::InvalidArgument(_)
    ));
    assert!(builder().base_url("").build().is_ok());
    assert!(
        !format!("{:?}", Client::new(KEY).unwrap()).contains(KEY),
        "Debug output hides the key"
    );
}

#[tokio::test]
async fn name_endpoints_post_json_with_the_key_and_return_typed_results() {
    let api = MockApi::start(|_, _| Reply::json(name_ok())).await;
    let gvr = client(&api);
    let paths = [
        "/v1/voice-gender-recognition/api/name",
        "/v1/voice-gender-recognition/api/age",
        "/v1/voice-gender-recognition/api/ethnicity",
        "/v1/voice-gender-recognition/api/language",
    ];
    let gender = gvr.gender_by_name(" Alex ", Some("Valen")).await.unwrap();
    assert!(gender.success);
    assert_eq!(
        (
            gender.name.as_str(),
            gender.gender.as_str(),
            gender.confidence,
            gender.remaining_requests
        ),
        ("Alex Valen", "Unisex", 85.0, Some(2999))
    );
    let age = gvr.age_by_name(" Alex ", "Valen").await.unwrap();
    assert_eq!((age.name.as_str(), age.confidence), ("Alex Valen", 85.0));
    assert_eq!(
        age.extra["gender"], "Unisex",
        "fields the type does not know are kept"
    );
    assert_eq!(
        gvr.ethnicity_by_name(" Alex ", "Valen")
            .await
            .unwrap()
            .ethnicity,
        None
    );
    assert_eq!(
        gvr.language_by_name(" Alex ", "Valen")
            .await
            .unwrap()
            .remaining_requests,
        Some(2999)
    );
    let requests = api.requests();
    assert_eq!(requests.len(), 4);
    for (request, path) in requests.iter().zip(paths) {
        assert_eq!(request.method, "POST");
        assert_eq!(request.path, path);
        assert_eq!(request.header("apikey"), KEY);
        assert_eq!(request.header("content-type"), "application/json");
        assert_eq!(request.header("accept"), "application/json");
        assert_eq!(
            request.header("user-agent"),
            format!("genderrecognition-rust/{VERSION}")
        );
        assert_eq!(
            request.json(),
            json!({ "firstName": "Alex", "lastName": "Valen" })
        );
    }
}

#[tokio::test]
async fn account_sends_a_get_without_a_body_and_returns_the_credits_left() {
    let api =
        MockApi::start(|_, _| Reply::json(json!({ "success": true, "remainingRequests": 135 })))
            .await;
    let result = client(&api).account().await.unwrap();
    assert!(result.success);
    assert_eq!(result.remaining_requests, Some(135));
    assert_eq!(api.count(), 1);
    let request = api.last();
    assert_eq!(request.method, "GET");
    assert_eq!(request.path, "/v1/account");
    assert_eq!(request.header("apikey"), KEY);
    assert_eq!(request.header("accept"), "application/json");
    assert_eq!(
        request.header("user-agent"),
        format!("genderrecognition-rust/{VERSION}")
    );
    assert!(!request.headers.contains_key("content-type"));
    assert!(request.body.is_empty());
}

#[tokio::test]
async fn account_with_a_bad_key_is_an_authentication_error() {
    let api = MockApi::start(|_, _| {
        Reply::json(json!({ "error": "Invalid API key", "code": "INVALID_API_KEY" })).status(401)
    })
    .await;
    let error = client(&api).account().await.unwrap_err();
    assert!(matches!(error, Error::Authentication(_)), "{error:?}");
    assert_eq!(error.status(), Some(401));
    assert_eq!(error.to_string(), "Invalid API key");
    assert_eq!(
        error.api().and_then(|e| e.code.as_deref()),
        Some("INVALID_API_KEY")
    );
    assert_eq!(api.count(), 1);
}

#[tokio::test]
async fn names_are_checked_before_any_request_is_sent() {
    let api = ok_api().await;
    let gvr = client(&api);
    for error in [
        gvr.age_by_name("Alex", " ").await.unwrap_err(),
        gvr.ethnicity_by_name("Alex", "").await.unwrap_err(),
        gvr.language_by_name("Alex", "").await.unwrap_err(),
    ] {
        assert!(
            matches!(&error, Error::InvalidArgument(message) if message.contains("last_name is required")),
            "{error:?}"
        );
    }
    assert!(matches!(
        gvr.gender_by_name("", Some("Valen")).await.unwrap_err(),
        Error::InvalidArgument(_)
    ));
    assert_eq!(api.count(), 0);
}

#[tokio::test]
async fn gender_by_name_works_with_a_first_name_alone() {
    let api = MockApi::start(|_, _| Reply::json(name_ok())).await;
    let gvr = client(&api);
    gvr.gender_by_name(" Maria ", None).await.unwrap();
    gvr.gender_by_name("Maria", Some("  ")).await.unwrap();
    for request in api.requests() {
        assert_eq!(request.json(), json!({ "firstName": "Maria" }));
    }
}

#[tokio::test]
async fn the_voice_model_picks_the_endpoint() {
    let api = MockApi::start(|_, _| {
        Reply::json(json!({ "success": true, "gender": "female", "confidence": 92 }))
    })
    .await;
    let gvr = client(&api);
    let result = gvr
        .gender_by_voice(wav_bytes(), VoiceModel::default())
        .await
        .unwrap();
    assert_eq!(
        (result.gender.as_str(), result.confidence),
        ("female", Some(92.0))
    );
    gvr.gender_by_voice(wav_bytes(), VoiceModel::V2)
        .await
        .unwrap();
    gvr.gender_by_voice(wav_bytes(), VoiceModel::V3)
        .await
        .unwrap();
    let paths: Vec<String> = api
        .requests()
        .into_iter()
        .map(|request| request.path)
        .collect();
    assert_eq!(
        paths,
        [
            "/v1/voice-gender-recognition/api",
            "/v1/voice-gender-recognition/api/v2",
            "/v1/voice-gender-recognition/api/v3"
        ]
    );
    for request in api.requests() {
        assert_eq!(request.part("file").data, wav_bytes());
    }
}

#[tokio::test]
async fn every_file_endpoint_uploads_to_its_documented_path_and_field() {
    let api = ok_api().await;
    let gvr = client(&api);
    let check = |path: &str| {
        let request = api.last();
        assert_eq!(request.method, "POST");
        assert_eq!(request.path, path);
        assert_eq!(request.header("apikey"), KEY);
        assert_eq!(request.header("accept"), "application/json");
        assert!(
            request
                .header("content-type")
                .starts_with("multipart/form-data; boundary="),
            "{path}"
        );
        let form = request.form();
        assert_eq!(form.len(), 1, "{path} sends one part");
        assert_eq!(form[0].name, "file");
        assert!(!form[0].data.is_empty());
    };
    assert!(gvr.voice_age(wav_bytes()).await.unwrap().success);
    check("/v1/voice-age/api");
    gvr.deepfake_voice_detection(wav_bytes()).await.unwrap();
    check("/v1/deep-voice-fake/api");
    gvr.speech_emotion(wav_bytes()).await.unwrap();
    check("/v1/speech-emotion/api");
    gvr.audio_quality(wav_bytes()).await.unwrap();
    check("/v1/audio/quality/api");
    gvr.gender_by_image(PNG).await.unwrap();
    check("/v1/image-gender/api");
    gvr.age_by_image(JPEG).await.unwrap();
    check("/v1/image-gender/api/age");
    gvr.validate_csv(CSV).await.unwrap();
    check("/v1/voice-gender-recognition/api/csv/validate");
    gvr.process_csv(CSV).await.unwrap();
    check("/v1/voice-gender-recognition/api/csv");
    assert_eq!(api.count(), 8);
}

#[tokio::test]
async fn a_local_path_is_read_and_keeps_its_name() {
    let api = ok_api().await;
    let gvr = client(&api);
    let path = temp_file("call.wav", &wav_bytes());
    gvr.voice_age(path.as_path()).await.unwrap();
    gvr.voice_age(path.to_str().unwrap()).await.unwrap();
    gvr.voice_age(FileInput::path(&path)).await.unwrap();
    gvr.voice_age(
        FileInput::reader(std::fs::File::open(&path).unwrap())
            .unwrap()
            .file_name("call.wav"),
    )
    .await
    .unwrap();
    assert_eq!(api.count(), 4);
    for request in api.requests() {
        let part = request.part("file");
        assert_eq!(part.file_name.as_deref(), Some("call.wav"));
        assert_eq!(part.content_type.as_deref(), Some("audio/wav"));
        assert_eq!(part.data.len(), 52);
    }
    let error = gvr
        .voice_age(std::env::temp_dir().join("no-such-file-gvr.wav"))
        .await
        .unwrap_err();
    assert!(
        matches!(&error, Error::Io(io) if io.kind() == std::io::ErrorKind::NotFound),
        "{error:?}"
    );
    assert_eq!(api.count(), 4);
}

#[tokio::test]
async fn bytes_get_a_file_name_and_type_from_their_first_bytes() {
    let api = ok_api().await;
    let gvr = client(&api);
    gvr.voice_age(wav_bytes()).await.unwrap();
    gvr.gender_by_image(PNG).await.unwrap();
    gvr.age_by_image(JPEG.to_vec()).await.unwrap();
    gvr.voice_age(&b"not audio"[..]).await.unwrap();
    gvr.validate_csv(&b"first_name,last_name\nMina,Orlani\n"[..])
        .await
        .unwrap();
    gvr.voice_age(FileInput::bytes(wav_bytes()).file_name("recording"))
        .await
        .unwrap();
    gvr.voice_age(FileInput::bytes(wav_bytes()).content_type("audio/ogg"))
        .await
        .unwrap();
    gvr.voice_age(FileInput::bytes(wav_bytes()).file_name("take 2.flac"))
        .await
        .unwrap();
    let expected = [
        ("audio.wav", "audio/wav"),
        ("image.png", "image/png"),
        ("image.jpg", "image/jpeg"),
        ("audio", "application/octet-stream"),
        ("names.csv", "text/csv"),
        ("recording.wav", "audio/wav"),
        ("audio.ogg", "audio/ogg"),
        ("take 2.flac", "audio/flac"),
    ];
    assert_eq!(names_and_types(&api), pairs(&expected));
}

#[tokio::test]
async fn the_name_sent_always_ends_in_an_extension_the_api_accepts() {
    let api = ok_api().await;
    let gvr = client(&api);
    let wav = wav_bytes();
    gvr.voice_age(FileInput::bytes(wav.clone()).file_name("voice.wave"))
        .await
        .unwrap();
    gvr.voice_age(FileInput::bytes(wav.clone()).file_name("upload.bin"))
        .await
        .unwrap();
    gvr.voice_age(FileInput::bytes(&b"OggS\0\0\0\0"[..]).file_name("clip.oga"))
        .await
        .unwrap();
    gvr.voice_age(temp_file("call.2024", &wav)).await.unwrap();
    gvr.voice_age(temp_file("video.MP4", b"\0\0\0\x20ftypisom"))
        .await
        .unwrap();
    gvr.voice_age(FileInput::path(temp_file("raw.dat", &wav)).file_name("renamed.wav"))
        .await
        .unwrap();
    gvr.gender_by_image(FileInput::bytes(JPEG).file_name("photo.jfif"))
        .await
        .unwrap();
    gvr.validate_csv(&b"ID3,lastName\nAlex,Valen\n"[..])
        .await
        .unwrap();
    gvr.validate_csv(FileInput::bytes(&b"firstName,lastName\n"[..]).file_name("people.txt"))
        .await
        .unwrap();
    gvr.voice_age(FileInput::bytes(wav).file_name("a\"b\r\n.wav"))
        .await
        .unwrap();
    let expected = [
        ("voice.wave.wav", "audio/wav"),
        ("upload.bin.wav", "audio/wav"),
        ("clip.oga.ogg", "audio/ogg"),
        ("call.2024.wav", "audio/wav"),
        ("video.MP4", "audio/mp4"),
        ("renamed.wav", "audio/wav"),
        ("photo.jfif.jpg", "image/jpeg"),
        ("names.csv", "text/csv"),
        ("people.txt.csv", "text/csv"),
        ("a%22b%0D%0A.wav", "audio/wav"),
    ];
    assert_eq!(names_and_types(&api), pairs(&expected));
}

#[tokio::test]
async fn web_urls_and_file_contents_are_not_read_as_paths() {
    let api = ok_api().await;
    let gvr = client(&api);
    let error = gvr
        .gender_by_image("https://example.com/photo.jpg")
        .await
        .unwrap_err();
    assert!(
        matches!(&error, Error::InvalidArgument(message) if message.contains("gender_by_voice_url")),
        "{error:?}"
    );
    let error = gvr
        .validate_csv("firstName,lastName\nAlex,Valen\n")
        .await
        .unwrap_err();
    assert!(
        matches!(&error, Error::InvalidArgument(message) if message.contains("file contents")),
        "{error:?}"
    );
    let error = gvr
        .voice_age(FileInput::bytes(wav_bytes()).content_type("not a type"))
        .await
        .unwrap_err();
    assert!(matches!(error, Error::InvalidArgument(_)));
    assert_eq!(api.count(), 0);
}

#[tokio::test]
async fn gender_by_voice_url_sends_the_url_as_json() {
    let api = MockApi::start(|_, _| {
        Reply::json(json!({ "success": true, "gender": "male", "remainingRequests": 2999 }))
    })
    .await;
    let gvr = client(&api);
    let result = gvr
        .gender_by_voice_url(" https://cdn.example.com/clip.mp3 ")
        .await
        .unwrap();
    assert_eq!((result.gender.as_str(), result.confidence), ("male", None));
    let request = api.last();
    assert_eq!(request.path, "/v1/voice-gender-recognition/api/url");
    assert_eq!(request.header("content-type"), "application/json");
    assert_eq!(
        request.json(),
        json!({ "url": "https://cdn.example.com/clip.mp3" })
    );
    for bad in [
        "ftp://example.com/a.wav",
        "",
        "https://",
        "https://example.com/a b.wav",
    ] {
        assert!(
            matches!(
                gvr.gender_by_voice_url(bad).await.unwrap_err(),
                Error::InvalidArgument(_)
            ),
            "{bad}"
        );
    }
    assert_eq!(api.count(), 1);
}

#[tokio::test]
async fn speaker_verification_sends_reference_and_candidate_files() {
    let reply = json!({
        "success": true, "same_speaker": true, "similarity": 87, "threshold": 70,
        "reference_audio": { "duration": 3.5, "sample_rate": 16000 },
        "candidate_audio": { "duration": 2.25, "sample_rate": 8000, "codec": "pcm" }
    });
    let api = MockApi::start(move |_, _| Reply::json(reply.clone())).await;
    let gvr = client(&api);
    let result = gvr
        .speaker_verification(
            wav_bytes(),
            FileInput::bytes(wav_bytes()).file_name("candidate.wav"),
        )
        .await
        .unwrap();
    assert!(result.same_speaker);
    assert_eq!((result.similarity, result.threshold), (87.0, 70.0));
    assert_eq!(
        (
            result.reference_audio.duration,
            result.candidate_audio.sample_rate
        ),
        (3.5, 8000.0)
    );
    assert_eq!(result.candidate_audio.extra["codec"], "pcm");
    let request = api.last();
    assert_eq!(request.path, "/v1/speaker-verification/api");
    let form = request.form();
    let fields: Vec<(&str, Option<&str>)> = form
        .iter()
        .map(|part| (part.name.as_str(), part.file_name.as_deref()))
        .collect();
    assert_eq!(
        fields,
        [
            ("reference", Some("audio.wav")),
            ("candidate", Some("candidate.wav"))
        ]
    );
}

#[tokio::test]
async fn process_csv_returns_json_and_csv_text_on_request() {
    let csv_out = "firstName,lastName,gender\nAlex,Valen,Unisex\n";
    let api = MockApi::start(move |request, _| {
        if request.form().iter().any(|part| part.name == "responseFormat" && part.data == b"csv") {
            Reply::text(csv_out).header("content-type", "text/csv")
        } else {
            Reply::json(json!({
                "success": true,
                "data": [
                    { "firstName": "Alex", "lastName": "Valen", "gender": "Unisex", "genderProbability": 85, "age": 34, "ethnicity": null },
                    { "firstName": "", "lastName": "", "error": "Missing name", "gender": null }
                ],
                "summary": { "totalRows": 2, "processedRows": 1, "remainingRequests": 5 }
            }))
        }
    })
    .await;
    let gvr = client(&api);
    let result = gvr.process_csv(CSV).await.unwrap();
    assert_eq!(
        (
            result.summary.total_rows,
            result.summary.processed_rows,
            result.summary.remaining_requests
        ),
        (2, 1, 5)
    );
    let row = &result.data[0];
    assert_eq!(
        (
            row.gender.as_deref(),
            row.gender_probability,
            row.age,
            row.ethnicity.as_deref()
        ),
        (Some("Unisex"), Some(85.0), Some(34.0), None)
    );
    assert_eq!(row.columns["firstName"], "Alex");
    assert_eq!(result.data[1].error.as_deref(), Some("Missing name"));
    let text = gvr.process_csv_text(CSV).await.unwrap();
    assert_eq!(text, csv_out);
    let requests = api.requests();
    assert_eq!(requests[0].path, "/v1/voice-gender-recognition/api/csv");
    assert_eq!(requests[1].path, "/v1/voice-gender-recognition/api/csv");
    assert_eq!(
        requests[0].form().len(),
        1,
        "no responseFormat field for JSON"
    );
    assert_eq!(requests[0].header("accept"), "application/json");
    assert_eq!(requests[1].header("accept"), "text/csv, application/json");
    let part = requests[1].part("file");
    assert_eq!(
        (
            part.file_name.as_deref(),
            part.content_type.as_deref(),
            part.data.as_slice()
        ),
        (Some("names.csv"), Some("text/csv"), CSV)
    );
}

#[tokio::test]
async fn validate_csv_returns_the_file_and_credit_details() {
    let api = MockApi::start(|_, _| {
        Reply::json(json!({
            "success": true,
            "csvInfo": { "rowCount": 1, "headers": ["firstName", "lastName"], "sampleData": [{ "firstName": "Alex", "lastName": "Valen" }] },
            "userInfo": { "remainingRequests": 40, "canProcess": true }
        }))
    })
    .await;
    let result = client(&api).validate_csv(CSV).await.unwrap();
    assert_eq!(
        (
            result.csv_info.row_count,
            result.user_info.remaining_requests,
            result.user_info.can_process
        ),
        (1, 40, true)
    );
    assert_eq!(result.csv_info.headers, ["firstName", "lastName"]);
    assert_eq!(result.csv_info.sample_data[0]["lastName"], "Valen");
}

#[tokio::test]
async fn http_errors_become_typed_errors_with_the_api_details() {
    type Check = fn(&Error) -> bool;
    let cases: Vec<(u16, Value, Check, &str)> = vec![
        (
            401,
            json!({ "error": "API key is required" }),
            |e| matches!(e, Error::Authentication(_)),
            "API key is required",
        ),
        (
            404,
            json!({ "error": "Invalid API key" }),
            |e| matches!(e, Error::Authentication(_)),
            "Invalid API key",
        ),
        (
            404,
            json!({ "error": "Route not found" }),
            |e| matches!(e, Error::NotFound(_)),
            "Route not found",
        ),
        (
            400,
            quota(),
            |e| matches!(e, Error::QuotaExceeded(_)),
            "You have exceeded your free tier limit of 300 requests.",
        ),
        (
            400,
            json!({ "error": "Insufficient remaining requests" }),
            |e| matches!(e, Error::QuotaExceeded(_)),
            "Insufficient remaining requests",
        ),
        (
            402,
            json!({}),
            |e| matches!(e, Error::QuotaExceeded(_)),
            "Request failed with HTTP 402",
        ),
        (
            400,
            json!({ "error": "First name is required" }),
            |e| matches!(e, Error::BadRequest(_)),
            "First name is required",
        ),
        (
            400,
            json!({ "message": "Bad file" }),
            |e| matches!(e, Error::BadRequest(_)),
            "Bad file",
        ),
        (
            403,
            json!("Forbidden"),
            |e| matches!(e, Error::BadRequest(_)),
            "Request failed with HTTP 403: Forbidden",
        ),
        (
            415,
            json!("Unsupported"),
            |e| matches!(e, Error::BadRequest(_)),
            "Request failed with HTTP 415: Unsupported",
        ),
        (
            429,
            json!({ "error": "Too many requests from this IP, please try again after some time", "status": 429 }),
            |e| matches!(e, Error::RateLimit(_)),
            "Too many requests from this IP, please try again after some time",
        ),
        (
            500,
            json!({ "error": "Internal server error" }),
            |e| matches!(e, Error::Server(_)),
            "Internal server error",
        ),
        (
            502,
            json!("<html><body>Bad gateway</body></html>"),
            |e| matches!(e, Error::Server(_)),
            "Request failed with HTTP 502",
        ),
    ];
    for (status, body, is_expected, message) in cases {
        // A string stands for a body that is not JSON; it is sent as it is.
        let reply = match &body {
            Value::String(text) => Reply::text(text).status(status),
            other => Reply::json(other.clone()).status(status),
        };
        let api = MockApi::start(move |_, _| reply.clone()).await;
        let gvr = Client::builder()
            .api_key(KEY)
            .base_url(&api.base_url)
            .max_retries(0)
            .build()
            .unwrap();
        let error = gvr.gender_by_name("Alex", Some("Valen")).await.unwrap_err();
        assert!(is_expected(&error), "{status} gave {error:?}");
        assert_eq!(error.status(), Some(status));
        assert_eq!(error.to_string(), message);
        assert_eq!(error.api().unwrap().body, body);
        assert!(!error.is_connection());
        assert_eq!(api.count(), 1);
    }

    let api = MockApi::start(|_, _| Reply::json(quota()).status(400)).await;
    let error = client(&api).voice_age(wav_bytes()).await.unwrap_err();
    assert_eq!(error.code(), Some("RATE_LIMIT_EXCEEDED"));
    let details = error.api().unwrap();
    assert_eq!(
        details.detailed_message.as_deref(),
        Some("Insufficient remaining requests. Required: 1, Available: 0")
    );
    assert_eq!(details.details.as_ref().unwrap()["limit"], 300);
    assert_eq!(
        details.suggested_action.as_deref(),
        Some("Please upgrade to a premium plan to continue using the API.")
    );
    assert!(details
        .header("Content-Type")
        .unwrap()
        .starts_with("application/json"));
}

#[tokio::test]
async fn retries_503_and_429_honouring_retry_after_then_succeeds() {
    let api = MockApi::start(|_, count| match count {
        1 => Reply::json(json!({ "error": "busy" }))
            .status(503)
            .header("retry-after", "0"),
        2 => Reply::json(json!({ "error": "busy" }))
            .status(429)
            .header("retry-after", "0"),
        _ => Reply::json(name_ok()),
    })
    .await;
    let started = Instant::now();
    let result = client(&api)
        .gender_by_name("Alex", Some("Valen"))
        .await
        .unwrap();
    assert_eq!(result.gender, "Unisex");
    assert_eq!(api.count(), 3);
    assert!(
        started.elapsed() < Duration::from_millis(350),
        "Retry-After: 0 means no backoff wait"
    );

    // Retry-After: 1 is waited out, in place of the shorter backoff.
    let api = MockApi::start(|_, count| {
        if count == 1 {
            Reply::text("busy").status(503).header("retry-after", "1")
        } else {
            Reply::json(name_ok())
        }
    })
    .await;
    let started = Instant::now();
    client(&api)
        .gender_by_name("Alex", Some("Valen"))
        .await
        .unwrap();
    assert_eq!(api.count(), 2);
    assert!(
        started.elapsed() >= Duration::from_millis(1000),
        "waited {:?}",
        started.elapsed()
    );

    // Without the header the first wait is the backoff: 375 to 625 ms.
    let api = MockApi::start(|_, count| {
        if count == 1 {
            Reply::text("busy").status(500)
        } else {
            Reply::json(name_ok())
        }
    })
    .await;
    let started = Instant::now();
    client(&api)
        .gender_by_name("Alex", Some("Valen"))
        .await
        .unwrap();
    assert!(
        started.elapsed() >= Duration::from_millis(375)
            && started.elapsed() < Duration::from_millis(1000),
        "waited {:?}",
        started.elapsed()
    );
}

#[tokio::test]
async fn every_retry_status_is_retried_and_others_are_not() {
    for (status, requests) in [
        (408, 2),
        (429, 2),
        (500, 2),
        (502, 2),
        (503, 2),
        (504, 2),
        (400, 1),
        (401, 1),
        (404, 1),
        (501, 1),
    ] {
        let api = MockApi::start(move |_, _| {
            Reply::json(json!({ "error": "no" }))
                .status(status)
                .header("retry-after", "0")
        })
        .await;
        let gvr = client(&api).with_max_retries(1);
        assert_eq!(
            gvr.gender_by_name("Alex", Some("Valen"))
                .await
                .unwrap_err()
                .status(),
            Some(status)
        );
        assert_eq!(api.count(), requests, "HTTP {status}");
    }
}

#[tokio::test]
async fn max_retries_sets_the_number_of_attempts() {
    let api = MockApi::start(|_, _| {
        Reply::json(json!({ "error": "busy" }))
            .status(503)
            .header("retry-after", "0")
    })
    .await;
    let gvr = client(&api);
    assert!(matches!(
        gvr.with_max_retries(0)
            .gender_by_name("Alex", Some("Valen"))
            .await
            .unwrap_err(),
        Error::Server(_)
    ));
    assert_eq!(api.count(), 1);
    assert!(matches!(
        gvr.with_max_retries(1)
            .gender_by_name("Alex", Some("Valen"))
            .await
            .unwrap_err(),
        Error::Server(_)
    ));
    assert_eq!(api.count(), 3);
    assert!(matches!(
        gvr.voice_age(wav_bytes()).await.unwrap_err(),
        Error::Server(_)
    ));
    assert_eq!(
        api.count(),
        6,
        "the default is 2 retries, and the file is sent again each time"
    );
    assert_eq!(api.last().part("file").data, wav_bytes());
}

#[tokio::test]
async fn process_csv_does_not_retry_unless_asked() {
    let api = MockApi::start(|_, _| {
        Reply::json(json!({ "error": "busy" }))
            .status(503)
            .header("retry-after", "0")
    })
    .await;
    let gvr = Client::builder()
        .api_key(KEY)
        .base_url(&api.base_url)
        .max_retries(2)
        .build()
        .unwrap();
    assert!(matches!(
        gvr.process_csv(CSV).await.unwrap_err(),
        Error::Server(_)
    ));
    assert_eq!(api.count(), 1);
    assert!(matches!(
        gvr.process_csv_text(CSV).await.unwrap_err(),
        Error::Server(_)
    ));
    assert_eq!(api.count(), 2);
    assert!(matches!(
        gvr.with_max_retries(1).process_csv(CSV).await.unwrap_err(),
        Error::Server(_)
    ));
    assert_eq!(api.count(), 4);
    assert!(matches!(
        gvr.validate_csv(CSV).await.unwrap_err(),
        Error::Server(_)
    ));
    assert_eq!(api.count(), 7);
}

#[tokio::test]
async fn a_dropped_connection_is_retried_then_reported_as_a_connection_error() {
    let api = MockApi::start(|_, count| {
        if count == 1 {
            Reply::dropped()
        } else {
            Reply::json(name_ok())
        }
    })
    .await;
    assert_eq!(
        client(&api)
            .gender_by_name("Alex", Some("Valen"))
            .await
            .unwrap()
            .gender,
        "Unisex"
    );
    assert_eq!(api.count(), 2);

    let api = MockApi::start(|_, _| Reply::dropped()).await;
    let error = client(&api)
        .with_max_retries(0)
        .gender_by_name("Alex", Some("Valen"))
        .await
        .unwrap_err();
    assert!(matches!(error, Error::Connection { .. }), "{error:?}");
    assert_eq!(api.count(), 1);

    // A port with nothing listening.
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let dead_url = format!("http://{}", listener.local_addr().unwrap());
    drop(listener);
    let gvr = Client::builder()
        .api_key(KEY)
        .base_url(&dead_url)
        .max_retries(0)
        .build()
        .unwrap();
    let error = gvr.gender_by_name("Alex", Some("Valen")).await.unwrap_err();
    assert!(matches!(error, Error::Connection { .. }), "{error:?}");
    assert!(error.is_connection() && !error.is_timeout() && error.status().is_none());
    assert!(
        error
            .to_string()
            .starts_with(&format!("Could not reach {dead_url}: ")),
        "{error}"
    );
    assert!(std::error::Error::source(&error).is_some());
    assert!(!error.to_string().contains(KEY));
}

#[tokio::test]
async fn a_slow_answer_times_out_without_a_retry() {
    let api =
        MockApi::start(|_, _| Reply::json(name_ok()).delay(Duration::from_millis(1500))).await;
    let gvr = client(&api);
    let started = Instant::now();
    let error = gvr
        .with_timeout(Duration::from_millis(150))
        .gender_by_name("Alex", Some("Valen"))
        .await
        .unwrap_err();
    assert!(matches!(error, Error::Timeout { .. }), "{error:?}");
    assert!(error.is_timeout() && error.is_connection());
    assert_eq!(error.to_string(), "No response within 150 ms.");
    assert!(started.elapsed() < Duration::from_millis(1000));
    assert_eq!(api.count(), 1);

    // The client's own timeout works the same way, for uploads too.
    let slow = Client::builder()
        .api_key(KEY)
        .base_url(&api.base_url)
        .timeout(Duration::from_millis(100))
        .build()
        .unwrap();
    assert!(matches!(
        slow.voice_age(wav_bytes()).await.unwrap_err(),
        Error::Timeout { .. }
    ));
    assert_eq!(api.count(), 2);
    assert!(matches!(
        gvr.with_timeout(Duration::ZERO)
            .gender_by_name("Alex", Some("Valen"))
            .await
            .unwrap_err(),
        Error::InvalidArgument(_)
    ));
    assert_eq!(api.count(), 2);
}

#[tokio::test]
async fn a_success_response_that_is_not_json_is_an_api_error_and_an_empty_one_is_empty() {
    let api = MockApi::start(|_, _| Reply::text("<html>ok</html>")).await;
    let error = client(&api)
        .gender_by_name("Alex", Some("Valen"))
        .await
        .unwrap_err();
    assert!(matches!(error, Error::Api(_)), "{error:?}");
    assert_eq!(error.status(), Some(200));
    assert_eq!(
        error.to_string(),
        "The API returned a response that is not JSON."
    );

    let api = MockApi::start(|_, _| Reply::text("")).await;
    let result = client(&api)
        .gender_by_name("Alex", Some("Valen"))
        .await
        .unwrap();
    assert_eq!(result, Default::default());

    let api =
        MockApi::start(|_, _| Reply::json(json!({ "success": true, "confidence": "high" }))).await;
    let error = client(&api)
        .gender_by_name("Alex", Some("Valen"))
        .await
        .unwrap_err();
    assert!(matches!(error, Error::Api(_)), "{error:?}");
    assert_eq!(error.api().unwrap().body["confidence"], "high");
}

#[tokio::test]
async fn unknown_fields_do_not_break_parsing() {
    let api = MockApi::start(|_, _| {
        Reply::json(json!({
            "success": true, "newTopLevel": { "a": 1 }, "quality_score": null, "quality_label": null, "mos_score": 4.2,
            "speech": { "detected": true, "duration": 1.5, "ratio": 80, "new": 1 },
            "noise": { "level": "low", "snr_db": null },
            "volume": { "too_quiet": false, "rms_dbfs": -20.5 },
            "clipping": { "detected": false, "ratio": 0 },
            "audio": { "duration": 2, "sample_rate": 16000, "channels": 1, "bit_depth": 16 },
            "detections": [{ "category": "face", "gender": "female", "probability": 97.5, "box": [1, 2, 3, 4] }]
        }))
    })
    .await;
    let gvr = client(&api);
    let quality = gvr.audio_quality(wav_bytes()).await.unwrap();
    assert_eq!(
        (
            quality.quality_score,
            quality.mos_score,
            quality.speech.ratio
        ),
        (None, Some(4.2), Some(80.0))
    );
    assert_eq!(
        (
            quality.noise.level.as_deref(),
            quality.volume.rms_dbfs,
            quality.audio.channels
        ),
        (Some("low"), -20.5, Some(1.0))
    );
    assert_eq!(quality.audio.extra["bit_depth"], 16);
    assert_eq!(quality.extra["newTopLevel"]["a"], 1);
    let image = gvr.gender_by_image(PNG).await.unwrap();
    assert_eq!(
        (
            image.detections[0].category.as_str(),
            image.detections[0].probability
        ),
        ("face", 97.5)
    );
    assert_eq!(image.detections[0].extra["box"][3], 4);
    assert!(gvr.age_by_image(PNG).await.unwrap().success);
    assert!(gvr
        .speech_emotion(wav_bytes())
        .await
        .unwrap()
        .expressions
        .is_empty());
    assert_eq!(
        gvr.deepfake_voice_detection(wav_bytes())
            .await
            .unwrap()
            .probabilities
            .fake,
        None
    );
    assert!(gvr
        .voice_age(wav_bytes())
        .await
        .unwrap()
        .probabilities
        .is_empty());
}

#[tokio::test]
async fn extra_headers_are_sent_but_never_replace_the_key_and_base_url_may_end_with_a_slash() {
    let api = MockApi::start(|_, _| Reply::json(name_ok())).await;
    let gvr = Client::builder()
        .api_key(KEY)
        .base_url(format!("{}/", api.base_url))
        .header("X-Trace", "abc")
        .header("APIKEY", "other")
        .header("content-type", "text/plain")
        .header("user-agent", "my-app/2")
        .build()
        .unwrap();
    gvr.gender_by_name("Alex", Some("Valen")).await.unwrap();
    gvr.voice_age(wav_bytes()).await.unwrap();
    let requests = api.requests();
    assert_eq!(requests[0].path, "/v1/voice-gender-recognition/api/name");
    for request in &requests {
        assert_eq!(request.header("apikey"), KEY);
        assert_eq!(request.header("x-trace"), "abc");
        assert_eq!(request.header("user-agent"), "my-app/2");
    }
    assert_eq!(requests[0].header("content-type"), "application/json");
    assert!(requests[1]
        .header("content-type")
        .starts_with("multipart/form-data; boundary="));
    assert_eq!(requests[1].part("file").data.len(), 52);
}

#[tokio::test]
async fn redirects_are_not_followed() {
    let api = MockApi::start(|_, _| {
        Reply::text("")
            .status(308)
            .header("location", "https://elsewhere.example/v1")
    })
    .await;
    let error = client(&api)
        .gender_by_name("Alex", Some("Valen"))
        .await
        .unwrap_err();
    assert!(matches!(error, Error::Api(_)), "{error:?}");
    assert_eq!(error.status(), Some(308));
    assert_eq!(
        error.to_string(),
        "The API redirected to https://elsewhere.example/v1. Check the base URL."
    );
    assert_eq!(api.count(), 1);
}
