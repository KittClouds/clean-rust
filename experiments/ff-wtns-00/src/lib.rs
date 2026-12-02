mod contextual;
mod extract;
mod markdown;
mod resolve;
mod scoped;

pub use contextual::{ContextualResult, compare_contextual};
pub use markdown::{MarkdownResult, compare_markdown};
pub use scoped::question::{QuestionRequest, QuestionResult, compare_question};
pub use scoped::{ScopedRequest, ScopedResult, compare_scoped};

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    error::Error,
    fs,
    path::{Path, PathBuf},
};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Request {
    subject: String,
    as_of: Option<String>,
    before: Source,
    after: Source,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Source {
    source_id: String,
    version_id: String,
    path: PathBuf,
    sha256: String,
    #[serde(default)]
    status: Status,
    authority: Option<String>,
    effective_from: Option<String>,
    effective_until: Option<String>,
}

#[derive(Clone, Copy, Deserialize, Serialize, PartialEq, Eq, Default)]
#[serde(rename_all = "snake_case")]
enum Status {
    Operative,
    Proposal,
    #[default]
    Unknown,
}

#[derive(Clone, Copy, Serialize, Debug, PartialEq, Eq)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum Outcome {
    SupportedChange,
    NoSupportedChange,
    Conflict,
    InsufficientEvidence,
    AuthorityUnresolved,
}

#[derive(Serialize)]
pub struct Evidence {
    source_id: String,
    version_id: String,
    source_sha256: String,
    byte_start: usize,
    byte_end: usize,
    span_sha256: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    snippet: Option<String>,
}

#[derive(Serialize)]
pub struct Claim {
    value: String,
    evidence: Evidence,
}

#[derive(Serialize)]
pub struct CurrentState {
    value: String,
    authority: String,
    effective_from: Option<String>,
    source_id: String,
    version_id: String,
}

#[derive(Serialize)]
pub struct Transition {
    from: String,
    to: String,
    effective: String,
    evidence: Evidence,
}

#[derive(Serialize)]
pub struct ResultRecord {
    schema: &'static str,
    subject: String,
    as_of: Option<String>,
    sources: [SourceReceipt; 2],
    pub outcome: Outcome,
    prior_claims: Vec<Claim>,
    replacement_claims: Vec<Claim>,
    factual_transition: Option<Transition>,
    authority_transition: Option<Transition>,
    wording_changed: Option<bool>,
    factual_change: Option<bool>,
    authority_change: Option<bool>,
    current_state: Option<CurrentState>,
    missing_obligations: Vec<&'static str>,
    conflicts: Vec<&'static str>,
    unresolved_authority: Vec<&'static str>,
    unread_spans: Vec<Evidence>,
}

#[derive(Serialize)]
struct SourceReceipt {
    source_id: String,
    version_id: String,
    sha256: String,
    status: Status,
    authority: Option<String>,
    effective_from: Option<String>,
    effective_until: Option<String>,
}

impl From<&Source> for SourceReceipt {
    fn from(source: &Source) -> Self {
        Self {
            source_id: source.source_id.clone(),
            version_id: source.version_id.clone(),
            sha256: source.sha256.clone(),
            status: source.status,
            authority: source.authority.clone(),
            effective_from: source.effective_from.clone(),
            effective_until: source.effective_until.clone(),
        }
    }
}

fn sha256(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

fn checked_date(date: &str) -> bool {
    let b = date.as_bytes();
    if b.len() != 10 || b[4] != b'-' || b[7] != b'-' {
        return false;
    }
    let number = |digits: &[u8]| {
        digits.iter().try_fold(0u32, |n, &d| {
            d.is_ascii_digit().then(|| n * 10 + u32::from(d - b'0'))
        })
    };
    let (Some(y), Some(m), Some(d)) = (number(&b[..4]), number(&b[5..7]), number(&b[8..])) else {
        return false;
    };
    let days = match m {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 if y % 400 == 0 || y % 4 == 0 && y % 100 != 0 => 29,
        2 => 28,
        _ => 0,
    };
    y > 0 && d > 0 && d <= days
}

fn valid_atom(s: &str) -> bool {
    !s.is_empty()
        && s.trim() == s
        && s.chars().next().is_some_and(char::is_alphanumeric)
        && s.chars()
            .all(|c| c.is_alphanumeric() || " -_./".contains(c))
        && !s.contains("  ")
}

fn verify(source: &Source, base: &Path) -> Result<String, Box<dyn Error>> {
    if source.source_id.trim().is_empty()
        || source.version_id.trim().is_empty()
        || source.authority.as_deref().is_some_and(|s| !valid_atom(s))
        || source
            .effective_from
            .as_deref()
            .is_some_and(|d| !checked_date(d))
        || source
            .effective_until
            .as_deref()
            .is_some_and(|d| !checked_date(d))
        || matches!((&source.effective_from, &source.effective_until), (Some(a), Some(b)) if a >= b)
    {
        return Err("invalid source identity, authority, or effective interval".into());
    }
    let bytes = fs::read(base.join(&source.path))?;
    if sha256(&bytes) != source.sha256 {
        return Err(format!(
            "SHA-256 mismatch for {} @ {}",
            source.source_id, source.version_id
        )
        .into());
    }
    Ok(String::from_utf8(bytes)?)
}

/// Evaluate the declared subject over two content-addressed UTF-8 records.
/// A pin or decoding error prevents issuance of any result.
pub fn compare(request: Request, base: &Path) -> Result<ResultRecord, Box<dyn Error>> {
    let [before, after] = verified_pair(&request, base)?;
    Ok(resolve::resolve(&request, &before, &after))
}

fn verified_pair(request: &Request, base: &Path) -> Result<[String; 2], Box<dyn Error>> {
    if !valid_atom(&request.subject) || request.as_of.as_deref().is_some_and(|d| !checked_date(d)) {
        return Err("invalid subject or as_of date".into());
    }
    if request.before.source_id == request.after.source_id
        && request.before.version_id == request.after.version_id
        && (request.before.sha256 != request.after.sha256
            || request.before.status != request.after.status
            || request.before.authority != request.after.authority
            || request.before.effective_from != request.after.effective_from
            || request.before.effective_until != request.after.effective_until)
    {
        return Err("one source/version identity has conflicting pins or metadata".into());
    }
    Ok([
        verify(&request.before, base)?,
        verify(&request.after, base)?,
    ])
}
