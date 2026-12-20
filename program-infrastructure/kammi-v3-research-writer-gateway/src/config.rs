use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::collections::HashSet;
use std::net::SocketAddr;
use std::path::{Path, PathBuf};
use zeroize::{Zeroize, Zeroizing};

pub const WRITER_ACTOR: &str = "chatgpt-research";
pub const MAX_CLIENTS: usize = 8;
pub const MAX_SUBMITTED_JSON_BYTES: usize = 256 * 1024;

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct GatewayConfig {
    pub bind: String,
    pub kammid_addr: String,
    pub worker_actor: String,
    pub kammid_token_file: PathBuf,
    pub audit_log_file: PathBuf,
    pub clients: Vec<ClientConfig>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ClientConfig {
    pub client_id: String,
    /// SHA-256 of a uniformly random bearer credential (at least 32 random bytes).
    pub token_sha256: String,
}

impl GatewayConfig {
    pub fn load(path: &Path) -> Result<Self, String> {
        let bytes = std::fs::read(path).map_err(|e| format!("read gateway config: {e}"))?;
        let config: Self =
            serde_json::from_slice(&bytes).map_err(|e| format!("parse gateway config: {e}"))?;
        config.validate()?;
        Ok(config)
    }

    pub fn validate(&self) -> Result<(), String> {
        let bind = parse_loopback_addr(&self.bind, "bind")?;
        let upstream = parse_loopback_addr(&self.kammid_addr, "kammid_addr")?;
        let _ = (bind, upstream);
        if self.worker_actor != WRITER_ACTOR {
            return Err(format!("worker_actor must be exactly '{WRITER_ACTOR}'"));
        }
        if !self.kammid_token_file.is_absolute() || !self.audit_log_file.is_absolute() {
            return Err("token and audit paths must be absolute".into());
        }
        if self.clients.is_empty() || self.clients.len() > MAX_CLIENTS {
            return Err(format!("clients must contain 1..={MAX_CLIENTS} entries"));
        }
        let mut ids = HashSet::with_capacity(self.clients.len());
        let mut hashes = HashSet::with_capacity(self.clients.len());
        for client in &self.clients {
            if !safe_id(&client.client_id) || !ids.insert(client.client_id.as_str()) {
                return Err("client IDs must be unique safe identifiers".into());
            }
            let digest = parse_sha256(&client.token_sha256)?;
            if !hashes.insert(digest) {
                return Err("each client must have a distinct credential hash".into());
            }
        }
        Ok(())
    }
}

pub fn parse_loopback_addr(raw: &str, label: &str) -> Result<SocketAddr, String> {
    let addr: SocketAddr = raw.parse().map_err(|e| format!("invalid {label}: {e}"))?;
    if !addr.ip().is_loopback() {
        return Err(format!("{label} must be a loopback address"));
    }
    Ok(addr)
}

pub fn load_secret(path: &Path) -> Result<Zeroizing<String>, String> {
    let meta =
        std::fs::symlink_metadata(path).map_err(|e| format!("read protected token file: {e}"))?;
    if meta.file_type().is_symlink() || !meta.is_file() {
        return Err("protected token path must be a regular file, not a link".into());
    }
    let mut raw =
        Zeroizing::new(std::fs::read(path).map_err(|e| format!("read protected token file: {e}"))?);
    let token = std::str::from_utf8(&raw)
        .map_err(|_| "protected token file is not UTF-8".to_string())?
        .trim();
    if token.len() < 32 || token.len() > 4096 || token.bytes().any(|b| b.is_ascii_control()) {
        return Err("protected token file must contain one strong token line".into());
    }
    let output = Zeroizing::new(token.to_string());
    raw.zeroize();
    Ok(output)
}

pub fn authenticate<'a>(token: &str, clients: &'a [ClientConfig]) -> Option<&'a str> {
    let got: [u8; 32] = Sha256::digest(token.as_bytes()).into();
    clients.iter().find_map(|client| {
        let expected = parse_sha256(&client.token_sha256).ok()?;
        constant_time_equal(&got, &expected).then_some(client.client_id.as_str())
    })
}

pub fn parse_sha256(raw: &str) -> Result<[u8; 32], String> {
    let value = raw.strip_prefix("sha256:").unwrap_or(raw);
    if value.len() != 64 || !value.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err("token_sha256 must be 64 hexadecimal characters".into());
    }
    let mut output = [0u8; 32];
    for (index, pair) in value.as_bytes().chunks_exact(2).enumerate() {
        let text = std::str::from_utf8(pair).map_err(|_| "invalid sha256".to_string())?;
        output[index] = u8::from_str_radix(text, 16).map_err(|_| "invalid sha256".to_string())?;
    }
    Ok(output)
}

fn constant_time_equal(a: &[u8; 32], b: &[u8; 32]) -> bool {
    a.iter()
        .zip(b)
        .fold(0u8, |diff, (left, right)| diff | (left ^ right))
        == 0
}

fn safe_id(value: &str) -> bool {
    !value.is_empty()
        && value.len() <= 96
        && value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"._-".contains(&b))
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use sha2::Digest;

    fn config() -> GatewayConfig {
        let token = "synthetic-test-bearer-value-0123456789";
        let hash = format!("{:x}", Sha256::digest(token.as_bytes()));
        GatewayConfig {
            bind: "127.0.0.1:0".into(),
            kammid_addr: "127.0.0.1:4197".into(),
            worker_actor: WRITER_ACTOR.into(),
            kammid_token_file: std::env::temp_dir().join("synthetic-worker.token"),
            audit_log_file: std::env::temp_dir().join("synthetic-writer-audit.jsonl"),
            clients: vec![ClientConfig {
                client_id: "synthetic-client".into(),
                token_sha256: hash,
            }],
        }
    }

    #[test]
    fn config_is_loopback_scoped_and_actor_pinned() {
        let mut cfg = config();
        assert!(cfg.validate().is_ok());
        cfg.bind = "0.0.0.0:4195".into();
        assert!(cfg.validate().unwrap_err().contains("loopback"));
        cfg.bind = "127.0.0.1:4195".into();
        cfg.worker_actor = "worker-default".into();
        assert!(cfg.validate().unwrap_err().contains(WRITER_ACTOR));
    }

    #[test]
    fn client_token_hash_is_matched_without_storing_the_token() {
        let cfg = config();
        assert_eq!(
            authenticate("synthetic-test-bearer-value-0123456789", &cfg.clients),
            Some("synthetic-client")
        );
        assert_eq!(authenticate("wrong-token", &cfg.clients), None);
        let json =
            serde_json::to_string(&json!({"token_sha256": cfg.clients[0].token_sha256})).unwrap();
        assert!(!json.contains("synthetic-test-bearer-value"));
    }
}
