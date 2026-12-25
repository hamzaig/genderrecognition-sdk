//! Official Rust client for the [GenderRecognition.com API](https://www.genderrecognition.com/docs).
//!
//! ```no_run
//! # async fn run() -> Result<(), genderrecognition::Error> {
//! use genderrecognition::Client;
//!
//! let gvr = Client::from_env()?; // reads GENDERRECOGNITION_API_KEY
//! let result = gvr.gender_by_name("Alex", Some("Morgan")).await?;
//! println!("{} {}", result.gender, result.confidence);
//! # Ok(())
//! # }
//! ```
//!
//! Results are model estimates, not facts about a person. Every call uses
//! credits from your key; see the README for the cost of each call.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

mod client;
mod core;
mod error;
mod files;
mod types;

pub use client::{Client, ClientBuilder, API_KEY_ENV, DEFAULT_BASE_URL};
pub use error::{ApiError, Error};
pub use files::FileInput;
pub use types::*;

/// The version of this crate.
pub const VERSION: &str = env!("CARGO_PKG_VERSION");

/// A `Result` with this crate's [`Error`].
pub type Result<T> = std::result::Result<T, Error>;
