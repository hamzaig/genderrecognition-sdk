use serde_json::{Map, Value};
use std::fmt;

/// What the API sent with an HTTP error status.
#[derive(Debug, Clone)]
#[non_exhaustive]
pub struct ApiError {
    /// HTTP status code.
    pub status: u16,
    /// The API's message, or `Request failed with HTTP <status>` when it sent none.
    pub message: String,
    /// Machine-readable code when the API sends one, for example `RATE_LIMIT_EXCEEDED`.
    pub code: Option<String>,
    /// Extra explanation when the API sends one, for example the required and available credits.
    pub detailed_message: Option<String>,
    /// Structured details when the API sends them, for example `limit`, `used` and `reset_date`.
    pub details: Option<Map<String, Value>>,
    /// What the API suggests doing next, when it says.
    pub suggested_action: Option<String>,
    /// The response body: parsed JSON, or a JSON string holding the raw text when it is not JSON.
    pub body: Value,
    /// The response headers, with lower-case names.
    pub headers: Vec<(String, String)>,
}

impl ApiError {
    /// The first response header with this name, whatever its case.
    pub fn header(&self, name: &str) -> Option<&str> {
        self.headers
            .iter()
            .find(|(key, _)| key.eq_ignore_ascii_case(name))
            .map(|(_, value)| value.as_str())
    }
}

/// Every error this crate returns.
#[derive(Debug)]
#[non_exhaustive]
pub enum Error {
    /// No API key was given and `GENDERRECOGNITION_API_KEY` is not set.
    MissingApiKey,
    /// A wrong argument (a missing name, a web URL as a file, a bad option). No request was sent.
    InvalidArgument(String),
    /// A file could not be read.
    Io(std::io::Error),
    /// HTTP 400 and other 4xx: the request was not valid (missing name, unsupported file type).
    BadRequest(Box<ApiError>),
    /// HTTP 401: no API key or an invalid key. An older 404 "Invalid API key" answer is treated the same.
    Authentication(Box<ApiError>),
    /// Not enough credits left on the key (HTTP 402, or 400 with `RATE_LIMIT_EXCEEDED`).
    QuotaExceeded(Box<ApiError>),
    /// HTTP 404: usually a wrong base URL.
    NotFound(Box<ApiError>),
    /// HTTP 429: too many requests in a short time.
    RateLimit(Box<ApiError>),
    /// HTTP 5xx: the API could not process the request.
    Server(Box<ApiError>),
    /// Another unexpected answer: a redirect, or a success response that is not the expected JSON.
    Api(Box<ApiError>),
    /// The API could not be reached (DNS, refused or reset connection).
    Connection {
        /// What went wrong.
        message: String,
        /// The underlying error, when there is one.
        source: Option<Box<dyn std::error::Error + Send + Sync>>,
    },
    /// No complete answer within the timeout.
    Timeout {
        /// What went wrong.
        message: String,
    },
}

const MISSING_KEY: &str = "Missing API key. Pass one to the client or set the GENDERRECOGNITION_API_KEY environment variable. Get a free key at https://www.genderrecognition.com/key";

impl Error {
    /// The API's answer, for the errors that come from an HTTP response.
    pub fn api(&self) -> Option<&ApiError> {
        match self {
            Error::BadRequest(e)
            | Error::Authentication(e)
            | Error::QuotaExceeded(e)
            | Error::NotFound(e)
            | Error::RateLimit(e)
            | Error::Server(e)
            | Error::Api(e) => Some(e),
            _ => None,
        }
    }

    /// The HTTP status, for the errors that come from an HTTP response.
    pub fn status(&self) -> Option<u16> {
        self.api().map(|e| e.status)
    }

    /// The API's machine-readable error code, when it sent one.
    pub fn code(&self) -> Option<&str> {
        self.api().and_then(|e| e.code.as_deref())
    }

    /// True for [`Error::Connection`] and [`Error::Timeout`]: the request got no answer.
    pub fn is_connection(&self) -> bool {
        matches!(self, Error::Connection { .. } | Error::Timeout { .. })
    }

    /// True for [`Error::Timeout`].
    pub fn is_timeout(&self) -> bool {
        matches!(self, Error::Timeout { .. })
    }
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Error::MissingApiKey => f.write_str(MISSING_KEY),
            Error::InvalidArgument(message) => f.write_str(message),
            Error::Io(error) => write!(f, "Could not read the file: {error}"),
            Error::Connection { message, .. } | Error::Timeout { message } => f.write_str(message),
            _ => f.write_str(self.api().map_or("", |e| e.message.as_str())),
        }
    }
}

impl std::error::Error for Error {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Error::Io(error) => Some(error),
            Error::Connection {
                source: Some(source),
                ..
            } => Some(source.as_ref()),
            _ => None,
        }
    }
}

impl From<std::io::Error> for Error {
    fn from(error: std::io::Error) -> Self {
        Error::Io(error)
    }
}

/// Picks the error variant and message for an HTTP error response.
pub(crate) fn error_from_response(
    status: u16,
    body: Value,
    headers: Vec<(String, String)>,
) -> Error {
    let mut error = describe(status, &body);
    error.body = body;
    error.headers = headers;
    let message = error.message.to_lowercase();
    let quota_code = error.code.as_deref() == Some("RATE_LIMIT_EXCEEDED");
    let error = Box::new(error);
    if status == 401 || (status == 404 && message.contains("invalid api key")) {
        Error::Authentication(error)
    } else if status == 402 || quota_code || message.contains("insufficient remaining requests") {
        Error::QuotaExceeded(error)
    } else if status == 429 {
        Error::RateLimit(error)
    } else if status == 404 {
        Error::NotFound(error)
    } else if status >= 500 {
        Error::Server(error)
    } else if status >= 400 {
        Error::BadRequest(error)
    } else {
        Error::Api(error)
    }
}

pub(crate) fn plain_api_error(
    status: u16,
    message: String,
    body: Value,
    headers: Vec<(String, String)>,
) -> Error {
    Error::Api(Box::new(ApiError {
        status,
        message,
        code: None,
        detailed_message: None,
        details: None,
        suggested_action: None,
        body,
        headers,
    }))
}

// The API sends either { "error": "text", "code": "..." } (the code is not always
// there) or
// { "error": { code, message, detailedMessage, details, suggested_action } }.
fn describe(status: u16, body: &Value) -> ApiError {
    let mut out = ApiError {
        status,
        message: format!("Request failed with HTTP {status}"),
        code: None,
        detailed_message: None,
        details: None,
        suggested_action: None,
        body: Value::Null,
        headers: Vec::new(),
    };
    let text = |value: Option<&Value>| value.and_then(Value::as_str).map(str::to_owned);
    match body {
        Value::Object(map) => {
            match map.get("error") {
                Some(Value::String(error)) if !error.trim().is_empty() => {
                    out.message = error.clone()
                }
                Some(Value::Object(detail)) => {
                    let code = text(detail.get("code"));
                    if let Some(message) = text(detail.get("message")).filter(|m| !m.is_empty()) {
                        out.message = message;
                    } else if let Some(code) = code.clone().filter(|c| !c.is_empty()) {
                        out.message = code;
                    }
                    out.code = code;
                    out.detailed_message = text(detail.get("detailedMessage"));
                    out.details = detail.get("details").and_then(Value::as_object).cloned();
                    out.suggested_action = text(detail.get("suggested_action"));
                }
                _ => {
                    if let Some(message) = text(map.get("message")).filter(|m| !m.trim().is_empty())
                    {
                        out.message = message;
                    }
                }
            }
            if out.code.is_none() {
                out.code = text(map.get("code"));
            }
        }
        Value::String(raw) => {
            let raw = raw.trim();
            if !raw.is_empty() && raw.chars().count() <= 300 && !raw.starts_with('<') {
                out.message = format!("{}: {raw}", out.message);
            }
        }
        _ => {}
    }
    out
}
