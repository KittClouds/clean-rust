use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::Path;
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

const MAX_LOG_BYTES: u64 = 128 * 1024 * 1024;
const MAX_LINE_BYTES: usize = 8 * 1024;
const GENESIS: &str = "0000000000000000000000000000000000000000000000000000000000000000";

#[derive(Serialize, Deserialize)]
struct AuditLine {
    sequence: u64,
    timestamp_ms: u128,
    client_id: String,
    operation: String,
    outcome: String,
    previous_sha256: String,
    entry_sha256: String,
}

#[derive(Serialize)]
struct HashInput<'a> {
    sequence: u64,
    timestamp_ms: u128,
    client_id: &'a str,
    operation: &'a str,
    outcome: &'a str,
    previous_sha256: &'a str,
}

struct AuditState {
    file: File,
    next_sequence: u64,
    previous_sha256: String,
    bytes: u64,
    failed: bool,
}

pub struct AuditLog {
    state: Mutex<AuditState>,
}

impl AuditLog {
    pub fn open(path: &Path) -> Result<Self, String> {
        if path.as_os_str().is_empty() {
            return Err("audit log path must not be empty".into());
        }
        if let Ok(metadata) = fs::symlink_metadata(path) {
            if metadata.file_type().is_symlink() || !metadata.is_file() {
                return Err("audit log must be a regular file, not a link or directory".into());
            }
            if metadata.len() > MAX_LOG_BYTES {
                return Err(
                    "audit log exceeds the 128 MiB limit; archive it under custody first".into(),
                );
            }
        }

        let (next_sequence, previous_sha256, bytes) = verify_existing(path)?;
        let file = OpenOptions::new()
            .create(true)
            .append(true)
            .open(path)
            .map_err(|e| format!("open protected audit log: {e}"))?;
        Ok(Self {
            state: Mutex::new(AuditState {
                file,
                next_sequence,
                previous_sha256,
                bytes,
                failed: false,
            }),
        })
    }

    /// Records only caller identity, operation name, outcome, and a hash-chain link.
    /// Query arguments, artifact contents, bearer tokens, and response bodies are excluded.
    pub fn record(&self, client_id: &str, operation: &str, outcome: &str) -> Result<(), String> {
        if !safe_field(client_id, 128) || !safe_field(operation, 96) || !safe_field(outcome, 48) {
            return Err("audit field is malformed or exceeds its limit".into());
        }
        let mut state = self
            .state
            .lock()
            .map_err(|_| "audit log lock is unavailable".to_string())?;
        if state.failed {
            return Err("audit log is in a failed state; refusing further operations".into());
        }
        if state.bytes >= MAX_LOG_BYTES {
            state.failed = true;
            return Err("audit log reached its 128 MiB limit".into());
        }

        let timestamp_ms = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|_| "system clock predates Unix epoch".to_string())?
            .as_millis();
        let hash_input = HashInput {
            sequence: state.next_sequence,
            timestamp_ms,
            client_id,
            operation,
            outcome,
            previous_sha256: &state.previous_sha256,
        };
        let canonical = serde_json::to_vec(&hash_input)
            .map_err(|_| "failed to encode audit hash input".to_string())?;
        let entry_sha256 = hex_lower(&Sha256::digest(canonical));
        let line = AuditLine {
            sequence: state.next_sequence,
            timestamp_ms,
            client_id: client_id.to_string(),
            operation: operation.to_string(),
            outcome: outcome.to_string(),
            previous_sha256: state.previous_sha256.clone(),
            entry_sha256: entry_sha256.clone(),
        };
        let mut encoded =
            serde_json::to_vec(&line).map_err(|_| "failed to encode audit entry".to_string())?;
        encoded.push(b'\n');
        if encoded.len() > MAX_LINE_BYTES || state.bytes + encoded.len() as u64 > MAX_LOG_BYTES {
            state.failed = true;
            return Err("audit log capacity reached".into());
        }
        if state.file.write_all(&encoded).is_err() || state.file.sync_data().is_err() {
            state.failed = true;
            return Err("audit log write failed; refusing the operation".into());
        }
        state.bytes += encoded.len() as u64;
        state.next_sequence += 1;
        state.previous_sha256 = entry_sha256;
        Ok(())
    }
}

fn verify_existing(path: &Path) -> Result<(u64, String, u64), String> {
    let file = match File::open(path) {
        Ok(file) => file,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            return Ok((1, GENESIS.to_string(), 0));
        }
        Err(error) => return Err(format!("read existing audit log: {error}")),
    };
    let mut bytes = Vec::new();
    file.take(MAX_LOG_BYTES + 1)
        .read_to_end(&mut bytes)
        .map_err(|e| format!("read existing audit log: {e}"))?;
    if bytes.len() as u64 > MAX_LOG_BYTES {
        return Err("audit log exceeds the 128 MiB limit".into());
    }
    if !bytes.is_empty() && !bytes.ends_with(b"\n") {
        return Err("audit log has an incomplete final record".into());
    }
    let mut expected_sequence = 1u64;
    let mut previous = GENESIS.to_string();
    let content = bytes
        .get(..bytes.len().saturating_sub(1))
        .unwrap_or_default();
    if !bytes.is_empty() {
        for raw_line in content.split(|b| *b == b'\n') {
            if raw_line.len() > MAX_LINE_BYTES {
                return Err("audit log contains an oversized record".into());
            }
            let line: AuditLine = serde_json::from_slice(raw_line)
                .map_err(|_| "audit log contains malformed JSON".to_string())?;
            if line.sequence != expected_sequence || line.previous_sha256 != previous {
                return Err("audit log sequence or previous-hash chain is invalid".into());
            }
            let input = HashInput {
                sequence: line.sequence,
                timestamp_ms: line.timestamp_ms,
                client_id: &line.client_id,
                operation: &line.operation,
                outcome: &line.outcome,
                previous_sha256: &line.previous_sha256,
            };
            let canonical = serde_json::to_vec(&input)
                .map_err(|_| "failed to verify audit hash input".to_string())?;
            let actual = hex_lower(&Sha256::digest(canonical));
            if actual != line.entry_sha256 {
                return Err("audit log entry hash is invalid".into());
            }
            previous = line.entry_sha256;
            expected_sequence = expected_sequence
                .checked_add(1)
                .ok_or_else(|| "audit log sequence overflow".to_string())?;
        }
    }
    Ok((expected_sequence, previous, bytes.len() as u64))
}

fn safe_field(value: &str, max: usize) -> bool {
    !value.is_empty()
        && value.len() <= max
        && value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"._:/-".contains(&b))
}

fn hex_lower(bytes: &[u8]) -> String {
    let mut output = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        use std::fmt::Write;
        let _ = write!(output, "{byte:02x}");
    }
    output
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn appends_and_reopens_hash_chained_log_without_query_content() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("reader-audit.jsonl");
        {
            let log = AuditLog::open(&path).unwrap();
            log.record("chatgpt", "search_library", "success").unwrap();
        }
        let log = AuditLog::open(&path).unwrap();
        log.record("gemini", "read_artifact", "denied").unwrap();
        let contents = fs::read_to_string(&path).unwrap();
        assert_eq!(contents.lines().count(), 2);
        assert!(!contents.contains("secret query"));
        assert!(contents.contains("chatgpt"));
        verify_existing(&path).unwrap();
    }

    #[test]
    fn refuses_modified_records_and_incomplete_tail() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("reader-audit.jsonl");
        let log = AuditLog::open(&path).unwrap();
        log.record("chatgpt", "search_library", "success").unwrap();
        drop(log);
        let original = fs::read_to_string(&path).unwrap();
        fs::write(&path, original.replace("success", "denied")).unwrap();
        assert!(AuditLog::open(&path).is_err());
        fs::write(&path, "{\"partial\":true}").unwrap();
        assert!(AuditLog::open(&path).is_err());
    }
}
