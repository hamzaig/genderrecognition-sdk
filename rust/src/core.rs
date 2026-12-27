use crate::error::{error_from_response, plain_api_error, Error};
use crate::files::Upload;
use reqwest::header::{HeaderMap, HeaderValue, ACCEPT, CONTENT_TYPE, USER_AGENT};
use reqwest::multipart::{Form, Part};
use serde_json::Value;
use std::hash::{BuildHasher, Hasher};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

pub(crate) struct Core {
    pub api_key: HeaderValue,
    pub base_url: String,
    pub timeout: Duration,
    pub max_retries: u32,
    pub headers: HeaderMap,
    pub http: reqwest::Client,
}

pub(crate) enum Body {
    /// No body: the request is a GET.
    Empty,
    Json(Value),
    Form {
        files: Vec<(&'static str, Upload)>,
        fields: Vec<(&'static str, &'static str)>,
    },
}

pub(crate) struct Answer {
    pub status: u16,
    pub headers: Vec<(String, String)>,
    pub text: String,
}

// Statuses that can pass by themselves. The API refunds the credits of a failed
// request, so a retry normally costs nothing extra; it is charged twice only
// when the first attempt finished on the server after the connection broke.
const RETRY_STATUSES: [u16; 6] = [408, 429, 500, 502, 503, 504];

/// Sends one API request, retrying where that can help.
pub(crate) async fn send(
    core: &Core,
    path: &str,
    body: &Body,
    timeout: Duration,
    max_retries: u32,
    csv_text: bool,
) -> Result<Answer, Error> {
    if timeout.is_zero() {
        return Err(Error::InvalidArgument("timeout must be above zero.".into()));
    }
    // Extra headers may replace Accept and User-Agent, but never the key or the content type.
    let mut headers = HeaderMap::new();
    headers.insert(
        ACCEPT,
        HeaderValue::from_static(if csv_text {
            "text/csv, application/json"
        } else {
            "application/json"
        }),
    );
    headers.insert(
        USER_AGENT,
        HeaderValue::from_static(concat!(
            "genderrecognition-rust/",
            env!("CARGO_PKG_VERSION")
        )),
    );
    for (name, value) in &core.headers {
        headers.insert(name, value.clone());
    }
    headers.insert("apikey", core.api_key.clone());
    headers.remove(CONTENT_TYPE); // the multipart body brings its own, with the boundary
    if matches!(body, Body::Json(_)) {
        headers.insert(CONTENT_TYPE, HeaderValue::from_static("application/json"));
    }
    let url = format!("{}{}", core.base_url, path);

    let mut attempt: u32 = 0;
    loop {
        let request = match body {
            Body::Empty => core.http.get(&url),
            Body::Json(json) => core.http.post(&url).body(json.to_string()),
            Body::Form { files, fields } => core.http.post(&url).multipart(form(files, fields)?),
        };
        let request = request.headers(headers.clone());
        let outcome = tokio::time::timeout(timeout, async {
            let response = request.send().await?;
            let status = response.status().as_u16();
            let headers = response
                .headers()
                .iter()
                .map(|(name, value)| {
                    (
                        name.as_str().to_owned(),
                        String::from_utf8_lossy(value.as_bytes()).into_owned(),
                    )
                })
                .collect::<Vec<_>>();
            let text = response.text().await?;
            Ok::<_, reqwest::Error>(Answer {
                status,
                headers,
                text,
            })
        })
        .await;

        let answer = match outcome {
            Err(_) => {
                return Err(Error::Timeout {
                    message: format!("No response within {} ms.", timeout.as_millis()),
                })
            }
            Ok(Err(error)) if error.is_timeout() => {
                return Err(Error::Timeout {
                    message: format!("No response: {}", describe(&error)),
                })
            }
            Ok(Err(error)) if error.is_builder() => {
                return Err(Error::InvalidArgument(format!(
                    "The request could not be built: {}",
                    describe(&error)
                )))
            }
            Ok(Err(error)) => {
                if attempt < max_retries {
                    tokio::time::sleep(backoff(attempt)).await;
                    attempt += 1;
                    continue;
                }
                return Err(Error::Connection {
                    message: format!("Could not reach {}: {}", core.base_url, describe(&error)),
                    source: Some(Box::new(error)),
                });
            }
            Ok(Ok(answer)) => answer,
        };

        if (200..300).contains(&answer.status) {
            return Ok(answer);
        }
        if (300..400).contains(&answer.status) {
            // Redirects are not followed: a redirected POST would lose its body.
            let location = header(&answer.headers, "location")
                .unwrap_or("another address")
                .to_owned();
            return Err(plain_api_error(
                answer.status,
                format!("The API redirected to {location}. Check the base URL."),
                Value::String(answer.text),
                answer.headers,
            ));
        }
        if attempt < max_retries && RETRY_STATUSES.contains(&answer.status) {
            tokio::time::sleep(retry_delay(
                header(&answer.headers, "retry-after"),
                attempt,
                SystemTime::now(),
            ))
            .await;
            attempt += 1;
            continue;
        }
        let body = serde_json::from_str(&answer.text).unwrap_or(Value::String(answer.text));
        return Err(error_from_response(answer.status, body, answer.headers));
    }
}

fn header<'a>(headers: &'a [(String, String)], name: &str) -> Option<&'a str> {
    headers
        .iter()
        .find(|(key, _)| key.eq_ignore_ascii_case(name))
        .map(|(_, value)| value.as_str())
}

fn form(
    files: &[(&'static str, Upload)],
    fields: &[(&'static str, &'static str)],
) -> Result<Form, Error> {
    // The file name goes into a header as it is, so the characters that would end it are escaped here.
    let mut form = Form::new().percent_encode_noop();
    for (field, upload) in files {
        let name = upload
            .file_name
            .replace('"', "%22")
            .replace('\r', "%0D")
            .replace('\n', "%0A");
        let part = Part::bytes(upload.data.clone())
            .file_name(name)
            .mime_str(&upload.content_type)
            .map_err(|_| {
                Error::InvalidArgument(format!(
                    "{} is not a valid content type.",
                    upload.content_type
                ))
            })?;
        form = form.part(*field, part);
    }
    for (name, value) in fields {
        form = form.text(*name, *value);
    }
    Ok(form)
}

// The error's own text plus its deepest cause, which names the real reason (refused, reset, DNS).
fn describe(error: &reqwest::Error) -> String {
    let message = error.to_string();
    let mut cause: Option<&(dyn std::error::Error + 'static)> = std::error::Error::source(error);
    let mut last = None;
    while let Some(inner) = cause {
        last = Some(inner.to_string());
        cause = inner.source();
    }
    match last {
        Some(reason) if !reason.is_empty() && !message.contains(&reason) => {
            format!("{message} ({reason})")
        }
        _ => message,
    }
}

// A number from 0 up to (not including) 1. Only spreads retries out, so it need not be strong.
fn jitter() -> f64 {
    let hash = std::collections::hash_map::RandomState::new()
        .build_hasher()
        .finish();
    (hash >> 11) as f64 / (1u64 << 53) as f64
}

fn backoff(attempt: u32) -> Duration {
    let base = 500u64.saturating_mul(1u64 << attempt.min(10)).min(8000) as f64;
    Duration::from_secs_f64(base * (0.75 + jitter() * 0.5) / 1000.0)
}

pub(crate) fn retry_delay(retry_after: Option<&str>, attempt: u32, now: SystemTime) -> Duration {
    if let Some(value) = retry_after.map(str::trim).filter(|value| !value.is_empty()) {
        let seconds = match value.parse::<f64>() {
            Ok(seconds) => Some(seconds),
            Err(_) => http_date(value).map(|at| {
                at as f64
                    - now
                        .duration_since(UNIX_EPOCH)
                        .map_or(0.0, |d| d.as_secs_f64())
            }),
        };
        if let Some(seconds) = seconds.filter(|s| s.is_finite() && *s >= 0.0) {
            return Duration::from_secs_f64(seconds.min(60.0));
        }
    }
    backoff(attempt)
}

// Seconds since 1970 for an HTTP date such as "Wed, 21 Oct 2015 07:28:00 GMT".
fn http_date(value: &str) -> Option<i64> {
    let mut parts = value.split_whitespace();
    let (_weekday, day, month, year, time, zone) = (
        parts.next()?,
        parts.next()?,
        parts.next()?,
        parts.next()?,
        parts.next()?,
        parts.next()?,
    );
    if parts.next().is_some() || !(zone == "GMT" || zone == "UTC") {
        return None;
    }
    let day: i64 = day.parse().ok()?;
    let year: i64 = year.parse().ok()?;
    let month = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ]
    .iter()
    .position(|name| *name == month)? as i64
        + 1;
    let mut clock = time.split(':').map(|piece| piece.parse::<i64>().ok());
    let (hour, minute, second) = (clock.next()??, clock.next()??, clock.next()??);
    if clock.next().is_some()
        || !(1..=31).contains(&day)
        || !(0..24).contains(&hour)
        || !(0..60).contains(&minute)
        || !(0..=60).contains(&second)
    {
        return None;
    }
    // Days since 1970-01-01 in the Gregorian calendar.
    let y = if month <= 2 { year - 1 } else { year };
    let era = y.div_euclid(400);
    let year_of_era = y.rem_euclid(400);
    let day_of_year = (153 * ((month + 9) % 12) + 2) / 5 + day - 1;
    let day_of_era = year_of_era * 365 + year_of_era / 4 - year_of_era / 100 + day_of_year;
    let days = era * 146_097 + day_of_era - 719_468;
    Some(days * 86_400 + hour * 3600 + minute * 60 + second)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn http_dates_are_read() {
        assert_eq!(http_date("Thu, 01 Jan 1970 00:00:00 GMT"), Some(0));
        assert_eq!(
            http_date("Wed, 21 Oct 2015 07:28:00 GMT"),
            Some(1_445_412_480)
        );
        assert_eq!(
            http_date("Tue, 29 Feb 2000 12:00:00 GMT"),
            Some(951_825_600)
        );
        assert_eq!(http_date("soon"), None);
        assert_eq!(http_date("Wed, 21 Oct 2015 07:28:00 PST"), None);
    }

    #[test]
    fn retry_after_sets_the_wait_and_is_capped_at_a_minute() {
        let now = UNIX_EPOCH + Duration::from_secs(1_445_412_480);
        assert_eq!(retry_delay(Some("0"), 0, now), Duration::ZERO);
        assert_eq!(retry_delay(Some(" 2 "), 0, now), Duration::from_secs(2));
        assert_eq!(
            retry_delay(Some("1.5"), 0, now),
            Duration::from_millis(1500)
        );
        assert_eq!(retry_delay(Some("600"), 0, now), Duration::from_secs(60));
        assert_eq!(
            retry_delay(Some("Wed, 21 Oct 2015 07:28:10 GMT"), 0, now),
            Duration::from_secs(10)
        );
        assert_eq!(
            retry_delay(Some("Wed, 21 Oct 2015 09:28:00 GMT"), 0, now),
            Duration::from_secs(60)
        );
        // A date in the past, a negative number and nonsense fall back to the backoff.
        for value in [
            Some("Wed, 21 Oct 2015 07:00:00 GMT"),
            Some("-3"),
            Some("soon"),
            Some(""),
            None,
        ] {
            let wait = retry_delay(value, 0, now);
            assert!(
                wait >= Duration::from_millis(375) && wait <= Duration::from_millis(625),
                "{value:?} gave {wait:?}"
            );
        }
    }

    #[test]
    fn the_backoff_doubles_up_to_eight_seconds() {
        for (attempt, base) in [
            (0u32, 500.0),
            (1, 1000.0),
            (2, 2000.0),
            (3, 4000.0),
            (4, 8000.0),
            (9, 8000.0),
            (40, 8000.0),
        ] {
            for _ in 0..50 {
                let wait = backoff(attempt).as_secs_f64() * 1000.0;
                assert!(
                    wait >= base * 0.75 - 0.001 && wait <= base * 1.25 + 0.001,
                    "attempt {attempt} gave {wait}"
                );
            }
        }
    }
}
