use crate::core::{send, Answer, Body, Core};
use crate::error::{plain_api_error, Error};
use crate::files::{to_upload, FileInput, Kind};
use crate::types::*;
use reqwest::header::{HeaderMap, HeaderName, HeaderValue};
use serde::de::DeserializeOwned;
use serde_json::{json, Value};
use std::fmt;
use std::sync::Arc;
use std::time::Duration;

/// The API address used when none is set.
pub const DEFAULT_BASE_URL: &str = "https://api.genderrecognition.com";
/// Environment variable read when no API key is given.
pub const API_KEY_ENV: &str = "GENDERRECOGNITION_API_KEY";

const DEFAULT_TIMEOUT: Duration = Duration::from_secs(300);
const DEFAULT_MAX_RETRIES: u32 = 2;

/// Client for the GenderRecognition.com API.
///
/// ```no_run
/// # async fn run() -> Result<(), genderrecognition::Error> {
/// use genderrecognition::Client;
///
/// let gvr = Client::from_env()?; // reads GENDERRECOGNITION_API_KEY
/// let result = gvr.gender_by_name("Alex", Some("Morgan")).await?;
/// # Ok(())
/// # }
/// ```
///
/// Results are model estimates, not facts about a person. Cloning a client is
/// cheap, and clones share one connection pool. Dropping the future of a call
/// cancels it.
#[derive(Clone)]
pub struct Client {
    core: Arc<Core>,
    timeout: Option<Duration>,
    max_retries: Option<u32>,
}

impl fmt::Debug for Client {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        // The key is left out on purpose.
        f.debug_struct("Client")
            .field("base_url", &self.core.base_url)
            .finish_non_exhaustive()
    }
}

/// Settings for a [`Client`]. Start with [`Client::builder`].
#[derive(Clone, Default)]
pub struct ClientBuilder {
    api_key: Option<String>,
    base_url: Option<String>,
    timeout: Option<Duration>,
    max_retries: Option<u32>,
    headers: Vec<(String, String)>,
}

impl fmt::Debug for ClientBuilder {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("ClientBuilder")
            .field("base_url", &self.base_url)
            .finish_non_exhaustive()
    }
}

impl ClientBuilder {
    /// Your API key. Defaults to the `GENDERRECOGNITION_API_KEY` environment variable.
    pub fn api_key(mut self, api_key: impl Into<String>) -> Self {
        self.api_key = Some(api_key.into());
        self
    }

    /// The API address. Defaults to `https://api.genderrecognition.com`.
    pub fn base_url(mut self, base_url: impl Into<String>) -> Self {
        self.base_url = Some(base_url.into());
        self
    }

    /// Time to wait for each attempt. Default 300 seconds (5 minutes).
    pub fn timeout(mut self, timeout: Duration) -> Self {
        self.timeout = Some(timeout);
        self
    }

    /// Retries after a connection error or HTTP 408, 429, 500, 502, 503, 504. Default 2.
    /// `process_csv` does not retry unless asked with [`Client::with_max_retries`].
    pub fn max_retries(mut self, max_retries: u32) -> Self {
        self.max_retries = Some(max_retries);
        self
    }

    /// An extra header sent with every request. It may replace `Accept` and
    /// `User-Agent`, but never the key or the content type.
    pub fn header(mut self, name: impl Into<String>, value: impl Into<String>) -> Self {
        self.headers.push((name.into(), value.into()));
        self
    }

    /// Builds the client. Fails when there is no API key or a setting is not valid.
    pub fn build(self) -> Result<Client, Error> {
        let api_key = self
            .api_key
            .or_else(|| std::env::var(API_KEY_ENV).ok())
            .unwrap_or_default();
        let api_key = api_key.trim();
        if api_key.is_empty() {
            return Err(Error::MissingApiKey);
        }
        let mut api_key = HeaderValue::from_str(api_key).map_err(|_| {
            Error::InvalidArgument(
                "The API key has characters that cannot be sent in a header.".into(),
            )
        })?;
        api_key.set_sensitive(true);

        let base_url = self
            .base_url
            .as_deref()
            .map(str::trim)
            .filter(|url| !url.is_empty())
            .unwrap_or(DEFAULT_BASE_URL);
        let base_url = base_url.trim_end_matches('/').to_owned();
        if !is_http_url(&base_url, false) {
            return Err(Error::InvalidArgument(
                "base_url must be an http or https URL.".into(),
            ));
        }
        let timeout = self.timeout.unwrap_or(DEFAULT_TIMEOUT);
        if timeout.is_zero() {
            return Err(Error::InvalidArgument("timeout must be above zero.".into()));
        }
        let mut headers = HeaderMap::new();
        for (name, value) in &self.headers {
            let key = HeaderName::from_bytes(name.as_bytes()).map_err(|_| {
                Error::InvalidArgument(format!("{name} is not a valid header name."))
            })?;
            let value = HeaderValue::from_str(value).map_err(|_| {
                Error::InvalidArgument(format!(
                    "The value of the {name} header cannot be sent in a header."
                ))
            })?;
            headers.insert(key, value);
        }
        // Redirects are not followed: a redirected POST would lose its body.
        let http = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .map_err(|error| Error::Connection {
                message: format!("The HTTP client could not be set up: {error}"),
                source: Some(Box::new(error)),
            })?;
        Ok(Client {
            core: Arc::new(Core {
                api_key,
                base_url,
                timeout,
                max_retries: self.max_retries.unwrap_or(DEFAULT_MAX_RETRIES),
                headers,
                http,
            }),
            timeout: None,
            max_retries: None,
        })
    }
}

impl Client {
    /// A client with this API key and the default settings.
    pub fn new(api_key: impl Into<String>) -> Result<Self, Error> {
        Self::builder().api_key(api_key).build()
    }

    /// A client that reads its key from the `GENDERRECOGNITION_API_KEY` environment variable.
    pub fn from_env() -> Result<Self, Error> {
        Self::builder().build()
    }

    /// Starts a client with other settings: base URL, timeout, retries, extra headers.
    pub fn builder() -> ClientBuilder {
        ClientBuilder::default()
    }

    /// A copy of this client that waits this long for each attempt. Use it for one call:
    /// `gvr.with_timeout(Duration::from_secs(120)).voice_age("long-call.wav").await`.
    pub fn with_timeout(&self, timeout: Duration) -> Self {
        Self {
            timeout: Some(timeout),
            ..self.clone()
        }
    }

    /// A copy of this client with another retry count, for every call including `process_csv`.
    pub fn with_max_retries(&self, max_retries: u32) -> Self {
        Self {
            max_retries: Some(max_retries),
            ..self.clone()
        }
    }

    // Account --------------------------------------------------------------------

    /// Checks your API key and returns the credits left. Uses no credits.
    pub async fn account(&self) -> Result<AccountResult, Error> {
        parse(
            send(
                &self.core,
                "/v1/account",
                &Body::Empty,
                self.timeout.unwrap_or(self.core.timeout),
                self.retries(),
                false,
            )
            .await?,
        )
    }

    // Names --------------------------------------------------------------------

    /// Gender most often associated with a name. `last_name` is optional here (the other
    /// name calls need it). A name cannot tell a person's gender identity. 1 credit.
    pub async fn gender_by_name(
        &self,
        first_name: &str,
        last_name: Option<&str>,
    ) -> Result<GenderByNameResult, Error> {
        self.json(
            "/v1/voice-gender-recognition/api/name",
            name_body(first_name, last_name, false)?,
        )
        .await
    }

    /// Typical age associated with a first and last name: a rough statistical estimate,
    /// not a person's age. 1 credit.
    pub async fn age_by_name(
        &self,
        first_name: &str,
        last_name: &str,
    ) -> Result<AgeByNameResult, Error> {
        self.json(
            "/v1/voice-gender-recognition/api/age",
            name_body(first_name, Some(last_name), true)?,
        )
        .await
    }

    /// Ethnic-origin association of a name. Statistical only: never use it to classify
    /// or treat a person. 1 credit.
    pub async fn ethnicity_by_name(
        &self,
        first_name: &str,
        last_name: &str,
    ) -> Result<EthnicityByNameResult, Error> {
        self.json(
            "/v1/voice-gender-recognition/api/ethnicity",
            name_body(first_name, Some(last_name), true)?,
        )
        .await
    }

    /// Language most associated with a first and last name. 1 credit.
    pub async fn language_by_name(
        &self,
        first_name: &str,
        last_name: &str,
    ) -> Result<LanguageByNameResult, Error> {
        self.json(
            "/v1/voice-gender-recognition/api/language",
            name_body(first_name, Some(last_name), true)?,
        )
        .await
    }

    // Voice ----------------------------------------------------------------------

    /// Voice gender (female or male; v2 and v3 answer unknown when there is no clear
    /// speech) from a recording. 5 credits; [`VoiceModel::V3`] uses 10.
    pub async fn gender_by_voice(
        &self,
        file: impl Into<FileInput>,
        model: VoiceModel,
    ) -> Result<GenderByVoiceResult, Error> {
        let path = match model {
            VoiceModel::V1 => "/v1/voice-gender-recognition/api",
            VoiceModel::V2 => "/v1/voice-gender-recognition/api/v2",
            VoiceModel::V3 => "/v1/voice-gender-recognition/api/v3",
        };
        self.single(path, file.into(), Kind::Audio).await
    }

    /// Voice gender (v1 model) from a public http(s) audio URL. The API downloads the
    /// file itself: up to 10 MB, 3 redirects and 20 seconds. The result has `gender`
    /// but no `confidence`. 5 credits.
    pub async fn gender_by_voice_url(&self, url: &str) -> Result<GenderByVoiceResult, Error> {
        let url = url.trim();
        if !is_http_url(url, true) {
            return Err(Error::InvalidArgument(
                "url must be an http or https URL.".into(),
            ));
        }
        self.json(
            "/v1/voice-gender-recognition/api/url",
            json!({ "url": url }),
        )
        .await
    }

    /// Speaker's age in years from a recording, with female, male and child profile
    /// probabilities. Not an age verification. 5 credits.
    pub async fn voice_age(&self, file: impl Into<FileInput>) -> Result<VoiceAgeResult, Error> {
        self.single("/v1/voice-age/api", file.into(), Kind::Audio)
            .await
    }

    /// Whether a recording is likely real or AI-generated or cloned, with probabilities.
    /// A signal, not proof. 5 credits.
    pub async fn deepfake_voice_detection(
        &self,
        file: impl Into<FileInput>,
    ) -> Result<DeepfakeVoiceResult, Error> {
        self.single("/v1/deep-voice-fake/api", file.into(), Kind::Audio)
            .await
    }

    /// Emotion expressed in a speech recording, with a score per emotion. 5 credits.
    pub async fn speech_emotion(
        &self,
        file: impl Into<FileInput>,
    ) -> Result<SpeechEmotionResult, Error> {
        self.single("/v1/speech-emotion/api", file.into(), Kind::Audio)
            .await
    }

    /// Technical quality of a recording: speech, noise, loudness, clipping and an
    /// overall score. 5 credits.
    pub async fn audio_quality(
        &self,
        file: impl Into<FileInput>,
    ) -> Result<AudioQualityResult, Error> {
        self.single("/v1/audio/quality/api", file.into(), Kind::Audio)
            .await
    }

    /// Whether two recordings are the same speaker, with a similarity score. 5 credits.
    pub async fn speaker_verification(
        &self,
        reference: impl Into<FileInput>,
        candidate: impl Into<FileInput>,
    ) -> Result<SpeakerVerificationResult, Error> {
        let parts = vec![
            ("reference", reference.into(), Kind::Audio),
            ("candidate", candidate.into(), Kind::Audio),
        ];
        let answer = self
            .upload(
                "/v1/speaker-verification/api",
                parts,
                &[],
                false,
                self.retries(),
            )
            .await?;
        parse(answer)
    }

    // Images ---------------------------------------------------------------------

    /// Male or female label with a score for each face or body in a photo (JPEG, PNG,
    /// WebP, BMP, GIF). 5 credits.
    pub async fn gender_by_image(
        &self,
        file: impl Into<FileInput>,
    ) -> Result<GenderByImageResult, Error> {
        self.single("/v1/image-gender/api", file.into(), Kind::Image)
            .await
    }

    /// Apparent age in years of each face or person in a photo. Not an age
    /// verification. 5 credits.
    pub async fn age_by_image(
        &self,
        file: impl Into<FileInput>,
    ) -> Result<AgeByImageResult, Error> {
        self.single("/v1/image-gender/api/age", file.into(), Kind::Image)
            .await
    }

    // CSV ------------------------------------------------------------------------

    /// Checks a CSV of names (columns firstName/first_name and lastName/last_name) and
    /// returns its row count and headers. Uses no credits. Fails with
    /// [`Error::QuotaExceeded`] when the key has fewer credits left than rows.
    pub async fn validate_csv(
        &self,
        file: impl Into<FileInput>,
    ) -> Result<CsvValidationResult, Error> {
        self.single(
            "/v1/voice-gender-recognition/api/csv/validate",
            file.into(),
            Kind::Csv,
        )
        .await
    }

    /// Gender, age, ethnicity and language for every row of a CSV of names. Uses one
    /// credit per row; a file with more rows than the key has credits is refused.
    ///
    /// Rows are processed one after another, so a large file takes a while: keep files
    /// small enough to finish within the timeout. A retry would start the whole file
    /// again from the first row, so this method does not retry unless the client was
    /// made with [`with_max_retries`](Self::with_max_retries).
    pub async fn process_csv(&self, file: impl Into<FileInput>) -> Result<CsvProcessResult, Error> {
        let parts = vec![("file", file.into(), Kind::Csv)];
        let answer = self
            .upload(
                "/v1/voice-gender-recognition/api/csv",
                parts,
                &[],
                false,
                self.max_retries.unwrap_or(0),
            )
            .await?;
        parse(answer)
    }

    /// The same as [`process_csv`](Self::process_csv), with the result as CSV text.
    pub async fn process_csv_text(&self, file: impl Into<FileInput>) -> Result<String, Error> {
        let parts = vec![("file", file.into(), Kind::Csv)];
        let fields = [("responseFormat", "csv")];
        let answer = self
            .upload(
                "/v1/voice-gender-recognition/api/csv",
                parts,
                &fields,
                true,
                self.max_retries.unwrap_or(0),
            )
            .await?;
        Ok(answer.text)
    }

    // Helpers --------------------------------------------------------------------

    fn retries(&self) -> u32 {
        self.max_retries.unwrap_or(self.core.max_retries)
    }

    async fn json<T: DeserializeOwned>(&self, path: &str, body: Value) -> Result<T, Error> {
        let timeout = self.timeout.unwrap_or(self.core.timeout);
        parse(
            send(
                &self.core,
                path,
                &Body::Json(body),
                timeout,
                self.retries(),
                false,
            )
            .await?,
        )
    }

    async fn single<T: DeserializeOwned>(
        &self,
        path: &str,
        file: FileInput,
        kind: Kind,
    ) -> Result<T, Error> {
        parse(
            self.upload(path, vec![("file", file, kind)], &[], false, self.retries())
                .await?,
        )
    }

    async fn upload(
        &self,
        path: &str,
        parts: Vec<(&'static str, FileInput, Kind)>,
        fields: &[(&'static str, &'static str)],
        csv_text: bool,
        max_retries: u32,
    ) -> Result<Answer, Error> {
        let mut files = Vec::with_capacity(parts.len());
        for (field, input, kind) in parts {
            files.push((field, to_upload(input, kind, field).await?));
        }
        let body = Body::Form {
            files,
            fields: fields.to_vec(),
        };
        send(
            &self.core,
            path,
            &body,
            self.timeout.unwrap_or(self.core.timeout),
            max_retries,
            csv_text,
        )
        .await
    }
}

fn parse<T: DeserializeOwned>(answer: Answer) -> Result<T, Error> {
    let text = if answer.text.trim().is_empty() {
        "{}"
    } else {
        answer.text.as_str()
    };
    let Ok(value) = serde_json::from_str::<Value>(text) else {
        return Err(plain_api_error(
            answer.status,
            "The API returned a response that is not JSON.".into(),
            Value::String(answer.text),
            answer.headers,
        ));
    };
    match T::deserialize(&value) {
        Ok(result) => Ok(result),
        Err(error) => Err(plain_api_error(
            answer.status,
            format!("The API returned JSON in a form this version does not expect: {error}"),
            value,
            answer.headers,
        )),
    }
}

fn name_body(
    first_name: &str,
    last_name: Option<&str>,
    needs_last_name: bool,
) -> Result<Value, Error> {
    let first_name = first_name.trim();
    let last_name = last_name.map(str::trim).unwrap_or_default();
    if first_name.is_empty() {
        return Err(Error::InvalidArgument("first_name is required.".into()));
    }
    if !last_name.is_empty() {
        return Ok(json!({ "firstName": first_name, "lastName": last_name }));
    }
    if needs_last_name {
        return Err(Error::InvalidArgument(
            "last_name is required: this call needs both names.".into(),
        ));
    }
    Ok(json!({ "firstName": first_name }))
}

// `whole`: nothing but the URL, with no white space. Otherwise only the start is checked.
fn is_http_url(text: &str, whole: bool) -> bool {
    let lower = text.to_ascii_lowercase();
    let Some(rest) = lower
        .strip_prefix("https://")
        .or_else(|| lower.strip_prefix("http://"))
    else {
        return false;
    };
    if whole {
        return !rest.is_empty() && !rest.chars().any(char::is_whitespace);
    }
    let host = rest.split('/').next().unwrap_or_default();
    !host.is_empty() && !host.chars().any(char::is_whitespace)
}
