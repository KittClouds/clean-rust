use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::Path;
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

const MAX_LOG_BYTES: u64 = 128 * 1024 * 1024;
const MAX_LINE_BYTES: usize = 16 * 1024;
const GENESIS: &str = "0000000000000000000000000000000000000000000000000000000000000000";

#[derive(Serialize, Deserialize)]
struct AuditLine {
    sequence: u64,
    timestamp_ms: u128,
    client_id: String,
    operation: String,
    outcome: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    run_key: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    content_sha256: Option<String>,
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
    run_key: &'a Option<String>,
    content_sha256: &'a Option<String>,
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
                return Err("audit log exceeds its 128 MiB limit".into());
            }
        }
        let (next_sequence, previous_sha256, bytes) = verify_existing(path)?;
        let file = open_append(path)?;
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

    /// Never records argument text, submitted JSON, bearer tokens, or tool response bodies.
    pub fn record(
        &self,
        client_id: &str,
        operation: &str,
        outcome: &str,
        run_key: Option<&str>,
        content_sha256: Option<&str>,
    ) -> Result<(), String> {
        if !safe_field(client_id, 96)
            || !safe_field(operation, 96)
            || !safe_field(outcome, 48)
            || run_key.is_some_and(|value| !safe_field(value, 256))
            || content_sha256.is_some_and(|value| !valid_sha256(value))
        {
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
        let run_key = run_key.map(str::to_string);
        let content_sha256 = content_sha256.map(str::to_ascii_lowercase);
        let hash_input = HashInput {
            sequence: state.next_sequence,
            timestamp_ms,
            client_id,
            operation,
            outcome,
            run_key: &run_key,
            content_sha256: &content_sha256,
            previous_sha256: &state.previous_sha256,
        };
        let entry_sha256 = hex_lower(&Sha256::digest(
            serde_json::to_vec(&hash_input)
                .map_err(|_| "failed to encode audit hash input".to_string())?,
        ));
        let line = AuditLine {
            sequence: state.next_sequence,
            timestamp_ms,
            client_id: client_id.into(),
            operation: operation.into(),
            outcome: outcome.into(),
            run_key,
            content_sha256,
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
            return Err("audit log append failed; operation result is uncertain".into());
        }
        state.bytes += encoded.len() as u64;
        state.next_sequence += 1;
        state.previous_sha256 = entry_sha256;
        Ok(())
    }
}

#[cfg(windows)]
fn open_append(path: &Path) -> Result<File, String> {
    use std::os::windows::fs::OpenOptionsExt;
    // FILE_APPEND_DATA | SYNCHRONIZE: permits append without FILE_WRITE_DATA or attribute writes.
    OpenOptions::new()
        .create(true)
        .append(true)
        .access_mode(0x0010_0004)
        // Readers may inspect the audit chain, but only one process can append it.
        .share_mode(0x0000_0001)
        .open(path)
        .map_err(|error| format!("open append-only audit log: {error}"))
}

#[cfg(not(windows))]
fn open_append(path: &Path) -> Result<File, String> {
    OpenOptions::new()
        .create(true)
        .append(true)
        .open(path)
        .map_err(|error| format!("open append-only audit log: {error}"))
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
        .map_err(|error| format!("read existing audit log: {error}"))?;
    if bytes.len() as u64 > MAX_LOG_BYTES {
        return Err("audit log exceeds its 128 MiB limit".into());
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
        for raw_line in content.split(|byte| *byte == b'\n') {
            if raw_line.len() > MAX_LINE_BYTES {
                return Err("audit log contains an oversized record".into());
            }
            let line: AuditLine = serde_json::from_slice(raw_line)
                .map_err(|_| "audit log contains malformed JSON".to_string())?;
            if line.sequence != expected_sequence || line.previous_sha256 != previous {
                return Err("audit log sequence or hash chain is invalid".into());
            }
            let input = HashInput {
                sequence: line.sequence,
                timestamp_ms: line.timestamp_ms,
                client_id: &line.client_id,
                operation: &line.operation,
                outcome: &line.outcome,
                run_key: &line.run_key,
                content_sha256: &line.content_sha256,
                previous_sha256: &line.previous_sha256,
            };
            let actual = hex_lower(&Sha256::digest(
                serde_json::to_vec(&input)
                    .map_err(|_| "failed to verify audit hash input".to_string())?,
            ));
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
            .all(|byte| byte.is_ascii_alphanumeric() || b"._:/-".contains(&byte))
}

fn valid_sha256(value: &str) -> bool {
    value.len() == 64 && value.bytes().all(|byte| byte.is_ascii_hexdigit())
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
    fn appends_and_reopens_chain_without_submitted_content() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("writer-audit.jsonl");
        let body_hash = "a".repeat(64);
        {
            let log = AuditLog::open(&path).unwrap();
            log.record(
                "synthetic-client",
                "register_submitted_artifact",
                "success",
                Some("research:run:chatgpt-research:synthetic:a001"),
                Some(&body_hash),
            )
            .unwrap();
        }
        let log = AuditLog::open(&path).unwrap();
        log.record("synthetic-client", "read_run", "success", None, None)
            .unwrap();
        let contents = fs::read_to_string(&path).unwrap();
        assert_eq!(contents.lines().count(), 2);
        assert!(contents.contains(&body_hash));
        assert!(!contents.contains("private body"));
        verify_existing(&path).unwrap();
    }

    #[test]
    fn refuses_tampered_or_incomplete_audit_history() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("writer-audit.jsonl");
        let log = AuditLog::open(&path).unwrap();
        log.record("client", "tool", "success", None, None).unwrap();
        drop(log);
        let original = fs::read_to_string(&path).unwrap();
        fs::write(&path, original.replace("success", "denied")).unwrap();
        assert!(AuditLog::open(&path).is_err());
        fs::write(&path, "{\"partial\":true}").unwrap();
        assert!(AuditLog::open(&path).is_err());
    }

    #[cfg(windows)]
    #[test]
    fn refuses_a_second_process_writer() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("writer-audit.jsonl");
        let _first = AuditLog::open(&path).unwrap();
        assert!(AuditLog::open(&path).is_err());
    }
}
