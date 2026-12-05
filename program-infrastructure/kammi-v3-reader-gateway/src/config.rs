use serde::Deserialize;
use std::collections::{HashMap, HashSet};
use std::net::SocketAddr;
use std::path::{Path, PathBuf};
use zeroize::Zeroizing;

pub const DEFAULT_MAX_CONCURRENT_REQUESTS: usize = 16;
pub const MAX_CONCURRENT_REQUESTS_CAP: usize = 256;
pub const DEFAULT_RATE_LIMIT_PER_MINUTE: u32 = 120;
pub const MAX_RATE_LIMIT_PER_MINUTE: u32 = 60_000;
pub const DEFAULT_RATE_LIMIT_BURST: u32 = 30;
pub const MAX_RATE_LIMIT_BURST: u32 = 1_000;
pub const MAX_CLIENT_RECORD_KEYS: usize = 8;
pub const CHATGPT_DESKTOP_CLIENT_ID: &str = "chatgpt-desktop-reader";
pub type ClientRecordScopes = HashMap<String, Vec<String>>;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RequestLimits {
    pub max_concurrent_requests: usize,
    pub rate_limit_per_minute: u32,
    pub rate_limit_burst: u32,
}

impl Default for RequestLimits {
    fn default() -> Self {
        Self {
            max_concurrent_requests: DEFAULT_MAX_CONCURRENT_REQUESTS,
            rate_limit_per_minute: DEFAULT_RATE_LIMIT_PER_MINUTE,
            rate_limit_burst: DEFAULT_RATE_LIMIT_BURST,
        }
    }
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct GatewayConfig {
    pub bind: String,
    pub kammid_addr: String,
    pub kammid_reader_token_file: PathBuf,
    pub audit_log_file: PathBuf,
    pub clients: Vec<ClientConfig>,
    #[serde(default)]
    pub client_record_scopes: ClientRecordScopes,
    #[serde(default)]
    pub v3_only: bool,
    #[serde(default = "default_max_concurrent_requests")]
    pub max_concurrent_requests: usize,
    #[serde(default = "default_rate_limit_per_minute")]
    pub rate_limit_per_minute: u32,
    #[serde(default = "default_rate_limit_burst")]
    pub rate_limit_burst: u32,
    #[serde(default)]
    pub v1_reader: Option<V1ReaderConfig>,
}

fn default_max_concurrent_requests() -> usize {
    DEFAULT_MAX_CONCURRENT_REQUESTS
}

fn default_rate_limit_per_minute() -> u32 {
    DEFAULT_RATE_LIMIT_PER_MINUTE
}

fn default_rate_limit_burst() -> u32 {
    DEFAULT_RATE_LIMIT_BURST
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ClientConfig {
    pub client_id: String,
    /// SHA-256 of a uniformly random, at least 32-byte bearer token.
    pub token_sha256: String,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct V1ReaderConfig {
    pub addr: String,
    pub actor_id: String,
    pub token_file: PathBuf,
    /// Exact vault IDs this gateway may read. Wildcards are not accepted.
    pub allowed_vault_ids: Vec<String>,
    #[serde(default = "default_artifact_bytes")]
    pub max_artifact_bytes: usize,
}

pub const MAX_ARTIFACT_BYTES: usize = 1024 * 1024;

fn default_artifact_bytes() -> usize {
    256 * 1024
}

impl GatewayConfig {
    pub fn load(path: &Path) -> Result<Self, String> {
        let bytes = std::fs::read(path).map_err(|e| format!("read config: {e}"))?;
        let config: Self =
            serde_json::from_slice(&bytes).map_err(|e| format!("parse config: {e}"))?;
        config.validate()?;
        Ok(config)
    }

    pub fn request_limits(&self) -> RequestLimits {
        RequestLimits {
            max_concurrent_requests: self.max_concurrent_requests,
            rate_limit_per_minute: self.rate_limit_per_minute,
            rate_limit_burst: self.rate_limit_burst,
        }
    }

    pub fn validate(&self) -> Result<(), String> {
        if !(1..=MAX_CONCURRENT_REQUESTS_CAP).contains(&self.max_concurrent_requests) {
            return Err(format!(
                "max_concurrent_requests must be in 1..={MAX_CONCURRENT_REQUESTS_CAP}"
            ));
        }
        if !(1..=MAX_RATE_LIMIT_PER_MINUTE).contains(&self.rate_limit_per_minute) {
            return Err(format!(
                "rate_limit_per_minute must be in 1..={MAX_RATE_LIMIT_PER_MINUTE}"
            ));
        }
        if !(1..=MAX_RATE_LIMIT_BURST).contains(&self.rate_limit_burst) {
            return Err(format!(
                "rate_limit_burst must be in 1..={MAX_RATE_LIMIT_BURST}"
            ));
        }
        if self.v3_only && self.v1_reader.is_some() {
            return Err("v3_only mode forbids configuring v1_reader".into());
        }
        if !self.audit_log_file.is_absolute() {
            return Err("audit_log_file must be an absolute protected path".into());
        }
        if !self.kammid_reader_token_file.is_absolute() {
            return Err("kammid_reader_token_file must be an absolute protected path".into());
        }
        let bind: SocketAddr = self
            .bind
            .parse()
            .map_err(|e| format!("invalid bind: {e}"))?;
        if !bind.ip().is_loopback() {
            return Err("gateway bind must be loopback; expose it only through a qualified connector tunnel".into());
        }
        let upstream: SocketAddr = self
            .kammid_addr
            .parse()
            .map_err(|e| format!("invalid kammid_addr: {e}"))?;
        if !upstream.ip().is_loopback() {
            return Err("kammid_addr must be a loopback socket".into());
        }
        if self.clients.is_empty() {
            return Err("at least one authenticated external client is required".into());
        }
        let mut ids = HashSet::new();
        let mut credential_hashes = HashSet::new();
        for client in &self.clients {
            if !safe_identifier(&client.client_id) || !ids.insert(client.client_id.as_str()) {
                return Err("client IDs must be nonempty and unique".into());
            }
            parse_sha256(&client.token_sha256)?;
            if !credential_hashes.insert(client.token_sha256.to_ascii_lowercase()) {
                return Err("each external client must use a distinct credential".into());
            }
        }
        validate_client_record_scopes(&self.clients, &self.client_record_scopes)?;
        if let Some(v1) = &self.v1_reader {
            if !v1.token_file.is_absolute() {
                return Err("V1 token_file must be an absolute protected path".into());
            }
            let addr: SocketAddr = v1
                .addr
                .parse()
                .map_err(|e| format!("invalid V1 addr: {e}"))?;
            if !addr.ip().is_loopback() {
                return Err("V1 Library addr must be a loopback socket".into());
            }
            if !safe_identifier(&v1.actor_id) {
                return Err(
                    "V1 actor_id must contain only ASCII letters, digits, '.', '_' or '-'".into(),
                );
            }
            if v1.allowed_vault_ids.is_empty() {
                return Err("V1 reader requires at least one exact vault allowlist entry".into());
            }
            let mut vaults = HashSet::new();
            for id in &v1.allowed_vault_ids {
                if !safe_identifier(id) || !vaults.insert(id.as_str()) {
                    return Err("vault IDs must be safe, exact, and unique".into());
                }
            }
            if !(1..=MAX_ARTIFACT_BYTES).contains(&v1.max_artifact_bytes) {
                return Err(format!(
                    "max_artifact_bytes must be in 1..={MAX_ARTIFACT_BYTES}"
                ));
            }
        }
        Ok(())
    }
}

pub(crate) fn validate_client_record_scopes(
    clients: &[ClientConfig],
    scopes: &ClientRecordScopes,
) -> Result<(), String> {
    if clients
        .iter()
        .any(|client| client.client_id == CHATGPT_DESKTOP_CLIENT_ID)
        && !scopes.contains_key(CHATGPT_DESKTOP_CLIENT_ID)
    {
        return Err("the ChatGPT desktop Reader requires an exact record scope".into());
    }
    for (id, keys) in scopes {
        if !clients.iter().any(|client| client.client_id == *id) {
            return Err("record scope refers to an unknown client".into());
        }
        let mut unique = HashSet::with_capacity(keys.len());
        if !(1..=MAX_CLIENT_RECORD_KEYS).contains(&keys.len())
            || keys.iter().any(|key| {
                key.is_empty()
                    || key.len() > 256
                    || !key.bytes().all(|b| {
                        b.is_ascii_alphanumeric() || matches!(b, b':' | b'.' | b'_' | b'-' | b'/')
                    })
                    || !unique.insert(key.as_str())
            })
        {
            return Err("record scope requires one to eight distinct exact record keys".into());
        }
    }
    Ok(())
}

pub fn load_secret(path: &Path) -> Result<Zeroizing<String>, String> {
    let mut bytes =
        std::fs::read(path).map_err(|e| format!("read protected credential file: {e}"))?;
    while bytes.last().is_some_and(|b| matches!(b, b'\r' | b'\n')) {
        bytes.pop();
    }
    let token = Zeroizing::new(
        String::from_utf8(bytes).map_err(|_| "credential file is not UTF-8".to_string())?,
    );
    if token.is_empty() || token.len() > 4096 || token.bytes().any(|b| b.is_ascii_control()) {
        return Err("credential file must contain one nonempty token line".into());
    }
    Ok(token)
}

pub fn parse_sha256(raw: &str) -> Result<[u8; 32], String> {
    let value = raw.strip_prefix("sha256:").unwrap_or(raw);
    if value.len() != 64 || !value.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err("expected a 64-character SHA-256 hex digest".into());
    }
    let mut out = [0u8; 32];
    for (i, pair) in value.as_bytes().chunks_exact(2).enumerate() {
        let hex = std::str::from_utf8(pair).map_err(|_| "invalid SHA-256 hex".to_string())?;
        out[i] = u8::from_str_radix(hex, 16).map_err(|_| "invalid SHA-256 hex".to_string())?;
    }
    Ok(out)
}

fn safe_identifier(value: &str) -> bool {
    !value.is_empty()
        && value.len() <= 160
        && value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'-'))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn base() -> GatewayConfig {
        GatewayConfig {
            bind: "127.0.0.1:4194".into(),
            kammid_addr: "127.0.0.1:4193".into(),
            kammid_reader_token_file: std::env::temp_dir().join("kammid-reader-token.txt"),
            audit_log_file: std::env::temp_dir().join("reader-audit.jsonl"),
            client_record_scopes: ClientRecordScopes::new(),
            clients: vec![ClientConfig {
                client_id: "test-client".into(),
                token_sha256: "00".repeat(32),
            }],
            v3_only: false,
            max_concurrent_requests: DEFAULT_MAX_CONCURRENT_REQUESTS,
            rate_limit_per_minute: DEFAULT_RATE_LIMIT_PER_MINUTE,
            rate_limit_burst: DEFAULT_RATE_LIMIT_BURST,
            v1_reader: None,
        }
    }

    #[test]
    fn rejects_non_loopback_gateway_and_backend() {
        let mut c = base();
        c.bind = "0.0.0.0:4194".into();
        assert!(c.validate().unwrap_err().contains("gateway bind"));
        let mut c = base();
        c.kammid_addr = "192.0.2.4:4193".into();
        assert!(c.validate().unwrap_err().contains("kammid_addr"));
    }

    #[test]
    fn v1_requires_exact_vault_allowlist_and_safe_actor() {
        let mut c = base();
        c.v1_reader = Some(V1ReaderConfig {
            addr: "127.0.0.1:8765".into(),
            actor_id: "reader-1".into(),
            token_file: std::env::temp_dir().join("v1-reader-token.txt"),
            allowed_vault_ids: vec!["*".into()],
            max_artifact_bytes: 1024,
        });
        assert!(c.validate().unwrap_err().contains("safe, exact"));
    }

    #[test]
    fn requires_absolute_secret_and_audit_paths_and_distinct_client_tokens() {
        let mut c = base();
        c.audit_log_file = "relative-audit.jsonl".into();
        assert!(c
            .validate()
            .unwrap_err()
            .contains("absolute protected path"));

        let mut c = base();
        c.kammid_reader_token_file = "relative-token.txt".into();
        assert!(c
            .validate()
            .unwrap_err()
            .contains("absolute protected path"));

        let mut c = base();
        c.clients.push(ClientConfig {
            client_id: "second-client".into(),
            token_sha256: c.clients[0].token_sha256.clone(),
        });
        assert!(c.validate().unwrap_err().contains("distinct credential"));
    }

    #[test]
    fn parses_sha256_with_optional_prefix() {
        assert_eq!(
            parse_sha256(&"ab".repeat(32)).unwrap(),
            parse_sha256(&format!("sha256:{}", "AB".repeat(32))).unwrap()
        );
        assert!(parse_sha256("sha256:bad").is_err());
    }

    #[test]
    fn loads_secret_without_returning_file_newline() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("secret.txt");
        std::fs::write(&path, "secret-token\r\n").unwrap();
        assert_eq!(&*load_secret(&path).unwrap(), "secret-token");
    }

    #[test]
    fn v3_only_rejects_v1_reader_and_validates_request_limits() {
        let mut c = base();
        c.v3_only = true;
        c.v1_reader = Some(V1ReaderConfig {
            addr: "127.0.0.1:8765".into(),
            actor_id: "reader-1".into(),
            token_file: std::env::temp_dir().join("v1-reader-token.txt"),
            allowed_vault_ids: vec!["approved-vault".into()],
            max_artifact_bytes: 1024,
        });
        assert!(c.validate().unwrap_err().contains("v3_only"));

        let mut c = base();
        c.max_concurrent_requests = 0;
        assert!(c
            .validate()
            .unwrap_err()
            .contains("max_concurrent_requests"));

        let mut c = base();
        c.rate_limit_per_minute = 0;
        assert!(c.validate().unwrap_err().contains("rate_limit_per_minute"));

        let mut c = base();
        c.rate_limit_burst = 0;
        assert!(c.validate().unwrap_err().contains("rate_limit_burst"));
    }
}
