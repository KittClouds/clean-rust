//! Read-only client bridge from Kammi V3 into a running Phoenix Native desktop app
//! via Phoenix's existing `phoenix.agent-control/v1` Windows named-pipe endpoint.
//!
//! Strictly read-only: validates workspace paths, endpoint descriptors, live PID, response schema,
//! monotonic revisions, and adheres strictly to Phoenix Native's `PhxCommandV1` grammar while
//! rejecting all mutating `phx` commands (`phx block insert`, etc.) before opening the pipe.

use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::path::{Component, Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use thiserror::Error;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::time::timeout;
use uuid::Uuid;

pub const AGENT_CONTROL_SCHEMA_V1: &str = "phoenix.agent-control/v1";
pub const MAX_REQUEST_BYTES: usize = 1024 * 1024;
pub const MAX_INLINE_RESPONSE_BYTES: usize = 1024 * 1024;
const DESCRIPTOR_SUFFIX: &str = ".agent-control-v1.json";
const LOCAL_PIPE_PREFIX: &str = r"\\.\pipe\phoenix-native-agent-";
const MAX_TOKENS: usize = 64;
const PIPE_TIMEOUT: Duration = Duration::from_secs(5);

#[derive(Debug, Error)]
pub enum PhoenixBridgeError {
    #[error("phoenix bridge is not configured with a workspace path")]
    NotConfigured,
    #[error("malformed phoenix workspace path '{path}': {reason}")]
    MalformedWorkspacePath { path: String, reason: String },
    #[error("phoenix app is offline or descriptor not found at {0}")]
    Offline(String),
    #[error("invalid phoenix endpoint descriptor: {0}")]
    InvalidDescriptor(String),
    #[error("stale phoenix endpoint descriptor: process {process_id} is not running")]
    StaleDescriptor { process_id: u32 },
    #[error("stale phoenix revision on '{field}': expected >= {expected_min}, got {actual}")]
    StaleRevision {
        field: String,
        expected_min: u64,
        actual: u64,
    },
    #[error("read-only bridge violation: command '{0}' is forbidden on the read-only bridge")]
    ReadOnlyViolation(String),
    #[error("phoenix agent-control contract error: {0}")]
    ContractViolation(String),
    #[error("incompatible phoenix agent-control schema: {0}")]
    IncompatibleSchema(String),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("serialization error: {0}")]
    Serde(#[from] serde_json::Error),
    #[error("phoenix pipe call timed out")]
    Timeout,
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub struct EndpointDescriptorV1 {
    pub schema: String,
    pub pipe_name: String,
    pub process_id: u32,
    pub instance_id: String,
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub struct AgentControlRequestV1 {
    pub schema: String,
    pub command_id: String,
    pub command: String,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum AgentControlStatusV1 {
    Ok,
    Conflict,
    Denied,
    Busy,
    Error,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
pub struct AgentControlResponseV1 {
    pub schema: String,
    pub command_id: String,
    pub canonical_command: String,
    pub status: AgentControlStatusV1,
    pub sequence: u64,
    pub kernel_revision: u64,
    pub workspace_revision: u64,
    pub document_revision: Option<u64>,
    pub replayed: bool,
    pub payload: Value,
    pub error: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PhoenixStatusReport {
    pub configured: bool,
    pub online: bool,
    pub read_only_mode: bool,
    pub workspace_path: Option<String>,
    pub pipe_name: Option<String>,
    pub process_id: Option<u32>,
    pub observed_kernel_revision: u64,
    pub observed_workspace_revision: u64,
    pub response: Option<AgentControlResponseV1>,
    pub note: String,
}

/// Validates a workspace path before resolving `<workspace>.agent-control-v1.json`.
pub fn validate_workspace_path(path: &Path) -> Result<(), PhoenixBridgeError> {
    let raw = path.as_os_str().to_string_lossy();
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err(PhoenixBridgeError::MalformedWorkspacePath {
            path: raw.to_string(),
            reason: "workspace path is empty".into(),
        });
    }
    if raw
        .chars()
        .any(|c| c.is_control() || matches!(c, '<' | '>' | '"' | '|' | '?' | '*'))
    {
        return Err(PhoenixBridgeError::MalformedWorkspacePath {
            path: raw.to_string(),
            reason: "workspace path contains illegal or control characters".into(),
        });
    }
    if raw.starts_with(r"\\") && !raw.starts_with(r"\\?\") {
        return Err(PhoenixBridgeError::MalformedWorkspacePath {
            path: raw.to_string(),
            reason: "remote UNC workspace paths are forbidden".into(),
        });
    }
    for comp in path.components() {
        if matches!(comp, Component::ParentDir) {
            return Err(PhoenixBridgeError::MalformedWorkspacePath {
                path: raw.to_string(),
                reason: "parent directory traversal ('..') is forbidden".into(),
            });
        }
    }
    if path.file_name().is_none() {
        return Err(PhoenixBridgeError::MalformedWorkspacePath {
            path: raw.to_string(),
            reason: "workspace path must name a file or directory leaf".into(),
        });
    }
    Ok(())
}

/// Validates an `EndpointDescriptorV1` loaded from `.agent-control-v1.json`.
pub fn validate_descriptor(desc: &EndpointDescriptorV1) -> Result<(), PhoenixBridgeError> {
    if desc.schema != AGENT_CONTROL_SCHEMA_V1 {
        return Err(PhoenixBridgeError::IncompatibleSchema(desc.schema.clone()));
    }
    if !desc.pipe_name.starts_with(LOCAL_PIPE_PREFIX)
        || desc.pipe_name.len() <= LOCAL_PIPE_PREFIX.len()
        || desc.pipe_name.contains("..")
        || desc
            .pipe_name
            .chars()
            .any(|c| c.is_whitespace() || c.is_control())
    {
        return Err(PhoenixBridgeError::InvalidDescriptor(format!(
            "pipe_name '{}' must start with '{}'",
            desc.pipe_name, LOCAL_PIPE_PREFIX
        )));
    }
    if desc.instance_id.trim().is_empty()
        || desc.instance_id.len() > 64
        || !desc
            .instance_id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
    {
        return Err(PhoenixBridgeError::InvalidDescriptor(format!(
            "invalid instance_id '{}'",
            desc.instance_id
        )));
    }
    if desc.process_id == 0 || !process_is_alive(desc.process_id) {
        return Err(PhoenixBridgeError::StaleDescriptor {
            process_id: desc.process_id,
        });
    }
    Ok(())
}

#[cfg(windows)]
pub fn process_is_alive(process_id: u32) -> bool {
    const PROCESS_QUERY_LIMITED_INFORMATION: u32 = 0x1000;
    const STILL_ACTIVE_EXIT_CODE: u32 = 259;

    #[link(name = "kernel32")]
    extern "system" {
        fn OpenProcess(
            dwDesiredAccess: u32,
            bInheritHandle: i32,
            dwProcessId: u32,
        ) -> *mut core::ffi::c_void;
        fn GetExitCodeProcess(hProcess: *mut core::ffi::c_void, lpExitCode: *mut u32) -> i32;
        fn CloseHandle(hObject: *mut core::ffi::c_void) -> i32;
    }

    if process_id == 0 {
        return false;
    }
    unsafe {
        let handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, process_id);
        if handle.is_null() {
            return false;
        }
        let mut exit_code: u32 = 0;
        let ok =
            GetExitCodeProcess(handle, &mut exit_code) != 0 && exit_code == STILL_ACTIVE_EXIT_CODE;
        let _ = CloseHandle(handle);
        ok
    }
}

#[cfg(not(windows))]
pub fn process_is_alive(process_id: u32) -> bool {
    process_id == std::process::id()
}

/// Validates that a raw `phx` command is strictly in the read-only allowlist AND conforms
/// to Phoenix Native's `PhxCommandV1` parser grammar (`phoenix-agent-control/src/parser.rs`).
/// Returns the canonical command string.
pub fn validate_read_only_command(command: &str) -> Result<String, PhoenixBridgeError> {
    let trimmed = command.trim();
    if trimmed.is_empty() {
        return Err(PhoenixBridgeError::ContractViolation(
            "phx command is empty".into(),
        ));
    }
    if trimmed.contains(['\n', '\r', '\0']) {
        return Err(PhoenixBridgeError::ReadOnlyViolation(trimmed.to_string()));
    }

    let tokens = tokenize_phx(trimmed)?;
    if tokens.is_empty() {
        return Err(PhoenixBridgeError::ContractViolation(
            "phx command is empty".into(),
        ));
    }
    if !tokens[0].eq_ignore_ascii_case("phx") {
        return Err(PhoenixBridgeError::ContractViolation(
            "phx commands must start with 'phx'".into(),
        ));
    }
    let domain = tokens.get(1).map(String::as_str).unwrap_or("");
    let verb = tokens.get(2).map(String::as_str).unwrap_or("");
    let args = if tokens.len() >= 3 { &tokens[3..] } else { &[] };

    // Explicitly block all mutating verbs before grammar dispatch
    if matches!(
        (domain, verb),
        ("block", "insert")
            | ("block", "update" | "delete" | "rm" | "write" | "set")
            | (
                "note",
                "create" | "insert" | "update" | "delete" | "rm" | "write" | "set"
            )
            | (
                "workspace",
                "create" | "insert" | "update" | "delete" | "rm" | "write" | "set"
            )
            | ("app", "quit" | "exit" | "shutdown" | "restart" | "set")
    ) {
        return Err(PhoenixBridgeError::ReadOnlyViolation(trimmed.to_string()));
    }

    match (domain, verb) {
        ("app", "status") => {
            if !args.is_empty() {
                return Err(PhoenixBridgeError::ContractViolation(
                    "'phx app status' takes no arguments".into(),
                ));
            }
            Ok("phx app status".into())
        }
        ("workspace", "ls") => {
            if !args.is_empty() {
                return Err(PhoenixBridgeError::ContractViolation(
                    "'phx workspace ls' takes no arguments".into(),
                ));
            }
            Ok("phx workspace ls".into())
        }
        ("note", "stat") => {
            let entry_id = parse_optional_entry(args)?;
            Ok(format!("phx note stat{}", note_suffix(entry_id)))
        }
        ("note", "cat") => {
            let (entry_id, flags) = split_entry_and_flags(args)?;
            validate_flags(&flags, &["from", "to"])?;
            let from = optional_usize_flag(&flags, "from")?.unwrap_or(0);
            let to = optional_usize_flag(&flags, "to")?;
            if to.is_some_and(|v| v < from) {
                return Err(PhoenixBridgeError::ContractViolation(
                    "--to precedes --from".into(),
                ));
            }
            Ok(format!(
                "phx note cat{} --from {from}{}",
                note_suffix(entry_id),
                to.map_or_else(String::new, |v| format!(" --to {v}"))
            ))
        }
        ("block", "ls") => {
            let (entry_id, flags) = split_entry_and_flags(args)?;
            validate_flags(&flags, &["from", "limit"])?;
            let from = optional_usize_flag(&flags, "from")?.unwrap_or(0);
            let limit = optional_usize_flag(&flags, "limit")?.unwrap_or(128);
            if limit == 0 || limit > 256 {
                return Err(PhoenixBridgeError::ContractViolation(
                    "--limit must be between 1 and 256".into(),
                ));
            }
            Ok(format!(
                "phx block ls{} --from {from} --limit {limit}",
                note_suffix(entry_id)
            ))
        }
        ("events", "after") => {
            if args.len() != 1 {
                return Err(PhoenixBridgeError::ContractViolation(
                    "'phx events after <sequence>' requires exactly 1 u64 sequence argument".into(),
                ));
            }
            let seq = parse_u64(&args[0], "event sequence")?;
            Ok(format!("phx events after {seq}"))
        }
        _ => Err(PhoenixBridgeError::ReadOnlyViolation(trimmed.to_string())),
    }
}

fn tokenize_phx(raw: &str) -> Result<Vec<String>, PhoenixBridgeError> {
    let mut tokens = Vec::new();
    let mut current = String::new();
    let mut quote = None;
    let mut escaped = false;
    for ch in raw.trim().chars() {
        if escaped {
            current.push(ch);
            escaped = false;
            continue;
        }
        if quote.is_some() && ch == '\\' {
            escaped = true;
            continue;
        }
        if let Some(active) = quote {
            if ch == active {
                quote = None;
            } else {
                current.push(ch);
            }
            continue;
        }
        if matches!(ch, '\'' | '"') {
            quote = Some(ch);
        } else if ch.is_whitespace() {
            if !current.is_empty() {
                tokens.push(std::mem::take(&mut current));
            }
        } else if matches!(ch, '|' | ';' | '<' | '>' | '&' | '`') {
            return Err(PhoenixBridgeError::ReadOnlyViolation(format!(
                "shell operator '{ch}' is forbidden in '{raw}'"
            )));
        } else {
            current.push(ch);
        }
        if tokens.len() > MAX_TOKENS {
            return Err(PhoenixBridgeError::ContractViolation(
                "too many command arguments".into(),
            ));
        }
    }
    if quote.is_some() {
        return Err(PhoenixBridgeError::ContractViolation(
            "unterminated quoted argument".into(),
        ));
    }
    if !current.is_empty() {
        tokens.push(current);
    }
    if tokens.len() > MAX_TOKENS {
        return Err(PhoenixBridgeError::ContractViolation(
            "too many command arguments".into(),
        ));
    }
    Ok(tokens)
}

fn parse_optional_entry(args: &[String]) -> Result<Option<u64>, PhoenixBridgeError> {
    if args.len() > 1 || args.first().is_some_and(|v| v.starts_with("--")) {
        return Err(PhoenixBridgeError::ContractViolation(
            "unexpected note arguments".into(),
        ));
    }
    args.first().map(|v| parse_entry(v)).transpose()
}

type ParsedEntryAndFlags = (Option<u64>, Vec<(String, String)>);

fn split_entry_and_flags(args: &[String]) -> Result<ParsedEntryAndFlags, PhoenixBridgeError> {
    let mut index = 0;
    let entry_id = if args.first().is_some_and(|v| !v.starts_with("--")) {
        index = 1;
        Some(parse_entry(&args[0])?)
    } else {
        None
    };
    let mut flags = Vec::new();
    while index < args.len() {
        let name = args[index].strip_prefix("--").ok_or_else(|| {
            PhoenixBridgeError::ContractViolation(format!("unexpected argument {}", args[index]))
        })?;
        let value = args
            .get(index + 1)
            .ok_or_else(|| PhoenixBridgeError::ContractViolation("missing flag value".into()))?;
        if value.starts_with("--") {
            return Err(PhoenixBridgeError::ContractViolation(
                "missing flag value".into(),
            ));
        }
        flags.push((name.to_string(), value.clone()));
        index += 2;
    }
    Ok((entry_id, flags))
}

fn validate_flags(flags: &[(String, String)], allowed: &[&str]) -> Result<(), PhoenixBridgeError> {
    for (index, (name, _)) in flags.iter().enumerate() {
        if !allowed.contains(&name.as_str()) {
            return Err(PhoenixBridgeError::ContractViolation(format!(
                "unknown --{name}"
            )));
        }
        if flags[..index].iter().any(|(prior, _)| prior == name) {
            return Err(PhoenixBridgeError::ContractViolation(format!(
                "duplicate --{name}"
            )));
        }
    }
    Ok(())
}

fn optional_usize_flag(
    flags: &[(String, String)],
    name: &'static str,
) -> Result<Option<usize>, PhoenixBridgeError> {
    flags
        .iter()
        .find(|(candidate, _)| candidate == name)
        .map(|(_, value)| {
            value
                .parse::<usize>()
                .map_err(|_| PhoenixBridgeError::ContractViolation(format!("invalid --{name}")))
        })
        .transpose()
}

fn parse_entry(value: &str) -> Result<u64, PhoenixBridgeError> {
    let stripped = value.strip_prefix("note://").unwrap_or(value);
    if stripped.is_empty() || stripped.contains('/') {
        return Err(PhoenixBridgeError::ContractViolation(format!(
            "invalid note identity '{value}'"
        )));
    }
    parse_u64(stripped, "note identity")
}

fn parse_u64(value: &str, label: &str) -> Result<u64, PhoenixBridgeError> {
    value
        .parse::<u64>()
        .map_err(|_| PhoenixBridgeError::ContractViolation(format!("invalid {label}")))
}

fn note_suffix(entry_id: Option<u64>) -> String {
    entry_id.map_or_else(String::new, |v| format!(" note://{v}"))
}

pub fn endpoint_descriptor_path(workspace_path: &Path) -> PathBuf {
    let mut os = workspace_path.as_os_str().to_owned();
    os.push(DESCRIPTOR_SUFFIX);
    PathBuf::from(os)
}

#[derive(Default, Debug)]
struct ObservedRevisionState {
    instance_id: Option<String>,
    kernel_revision: u64,
    workspace_revision: u64,
}

#[derive(Clone, Debug)]
pub struct PhoenixBridgeClient {
    workspace_path: Option<PathBuf>,
    revisions: Arc<Mutex<ObservedRevisionState>>,
}

impl PhoenixBridgeClient {
    pub fn new(workspace_path: Option<PathBuf>) -> Self {
        Self {
            workspace_path,
            revisions: Arc::new(Mutex::new(ObservedRevisionState::default())),
        }
    }

    pub fn workspace_path(&self) -> Option<&Path> {
        self.workspace_path.as_deref()
    }

    pub fn read_and_validate_descriptor(&self) -> Result<EndpointDescriptorV1, PhoenixBridgeError> {
        let ws = self
            .workspace_path
            .as_deref()
            .ok_or(PhoenixBridgeError::NotConfigured)?;
        validate_workspace_path(ws)?;
        let desc_path = endpoint_descriptor_path(ws);
        let bytes = std::fs::read(&desc_path)
            .map_err(|_| PhoenixBridgeError::Offline(desc_path.display().to_string()))?;
        let desc: EndpointDescriptorV1 = serde_json::from_slice(&bytes)?;
        validate_descriptor(&desc)?;
        Ok(desc)
    }

    pub async fn execute_read_only(
        &self,
        command: &str,
    ) -> Result<AgentControlResponseV1, PhoenixBridgeError> {
        self.execute_read_only_with_min_revision(command, None, None)
            .await
    }

    pub async fn execute_read_only_with_min_revision(
        &self,
        command: &str,
        min_kernel_revision: Option<u64>,
        min_workspace_revision: Option<u64>,
    ) -> Result<AgentControlResponseV1, PhoenixBridgeError> {
        let canonical = validate_read_only_command(command)?;
        let desc = self.read_and_validate_descriptor()?;
        let req = AgentControlRequestV1 {
            schema: AGENT_CONTROL_SCHEMA_V1.to_string(),
            command_id: Uuid::new_v4().to_string(),
            command: canonical,
        };
        let resp = call_named_pipe(&desc.pipe_name, &req).await?;

        // Validate response envelope against Phoenix agent-control v1 contract
        if resp.schema != AGENT_CONTROL_SCHEMA_V1 {
            return Err(PhoenixBridgeError::IncompatibleSchema(resp.schema));
        }
        if resp.command_id != req.command_id {
            return Err(PhoenixBridgeError::ContractViolation(format!(
                "response command_id '{}' did not match request command_id '{}'",
                resp.command_id, req.command_id
            )));
        }
        if resp.status == AgentControlStatusV1::Conflict {
            return Err(PhoenixBridgeError::StaleRevision {
                field: "status:conflict".into(),
                expected_min: min_workspace_revision.unwrap_or(1),
                actual: resp.workspace_revision,
            });
        }

        // Enforce explicit revision floors and monotonic revision tracking per Phoenix instance
        let mut rev_state = self.revisions.lock().expect("revision lock");
        if rev_state.instance_id.as_deref() != Some(desc.instance_id.as_str()) {
            rev_state.instance_id = Some(desc.instance_id.clone());
            rev_state.kernel_revision = 0;
            rev_state.workspace_revision = 0;
        }

        let required_kernel = min_kernel_revision
            .unwrap_or(0)
            .max(rev_state.kernel_revision);
        if resp.kernel_revision < required_kernel {
            return Err(PhoenixBridgeError::StaleRevision {
                field: "kernel_revision".into(),
                expected_min: required_kernel,
                actual: resp.kernel_revision,
            });
        }

        let required_workspace = min_workspace_revision
            .unwrap_or(0)
            .max(rev_state.workspace_revision);
        if resp.workspace_revision < required_workspace {
            return Err(PhoenixBridgeError::StaleRevision {
                field: "workspace_revision".into(),
                expected_min: required_workspace,
                actual: resp.workspace_revision,
            });
        }

        rev_state.kernel_revision = rev_state.kernel_revision.max(resp.kernel_revision);
        rev_state.workspace_revision = rev_state.workspace_revision.max(resp.workspace_revision);
        drop(rev_state);

        Ok(resp)
    }

    pub async fn status(&self) -> PhoenixStatusReport {
        let (obs_k, obs_w) = {
            let st = self.revisions.lock().expect("revision lock");
            (st.kernel_revision, st.workspace_revision)
        };
        let Some(ws) = &self.workspace_path else {
            return PhoenixStatusReport {
                configured: false,
                online: false,
                read_only_mode: true,
                workspace_path: None,
                pipe_name: None,
                process_id: None,
                observed_kernel_revision: obs_k,
                observed_workspace_revision: obs_w,
                response: None,
                note: "Standalone mode: pass --phoenix-workspace <path> to kammid to enable live read-only Phoenix bridge.".into(),
            };
        };
        let desc = match self.read_and_validate_descriptor() {
            Ok(d) => d,
            Err(err) => {
                return PhoenixStatusReport {
                    configured: true,
                    online: false,
                    read_only_mode: true,
                    workspace_path: Some(ws.display().to_string()),
                    pipe_name: None,
                    process_id: None,
                    observed_kernel_revision: obs_k,
                    observed_workspace_revision: obs_w,
                    response: None,
                    note: format!("Phoenix Native offline or invalid descriptor: {err}"),
                };
            }
        };
        match self.execute_read_only("phx app status").await {
            Ok(resp) => PhoenixStatusReport {
                configured: true,
                online: resp.status == AgentControlStatusV1::Ok,
                read_only_mode: true,
                workspace_path: Some(ws.display().to_string()),
                pipe_name: Some(desc.pipe_name),
                process_id: Some(desc.process_id),
                observed_kernel_revision: resp.kernel_revision,
                observed_workspace_revision: resp.workspace_revision,
                response: Some(resp),
                note: "Connected to live Phoenix Native (read-only bridge active).".into(),
            },
            Err(err) => PhoenixStatusReport {
                configured: true,
                online: false,
                read_only_mode: true,
                workspace_path: Some(ws.display().to_string()),
                pipe_name: Some(desc.pipe_name),
                process_id: Some(desc.process_id),
                observed_kernel_revision: obs_k,
                observed_workspace_revision: obs_w,
                response: None,
                note: format!("Phoenix pipe unreachable or rejected: {err}"),
            },
        }
    }
}

#[cfg(windows)]
async fn call_named_pipe(
    pipe_name: &str,
    request: &AgentControlRequestV1,
) -> Result<AgentControlResponseV1, PhoenixBridgeError> {
    use tokio::net::windows::named_pipe::ClientOptions;

    let mut encoded = serde_json::to_vec(request)?;
    if encoded.len() > MAX_REQUEST_BYTES {
        return Err(PhoenixBridgeError::ContractViolation(format!(
            "request exceeds {MAX_REQUEST_BYTES} bytes"
        )));
    }
    encoded.push(b'\n');

    let deadline = tokio::time::Instant::now() + Duration::from_secs(2);
    let client = loop {
        match ClientOptions::new().open(pipe_name) {
            Ok(c) => break c,
            Err(e) if tokio::time::Instant::now() < deadline => {
                tokio::time::sleep(Duration::from_millis(10)).await;
                let _ = e;
            }
            Err(e) => return Err(PhoenixBridgeError::Io(e)),
        }
    };

    timeout(PIPE_TIMEOUT, async {
        let mut reader = BufReader::new(client);
        reader.get_mut().write_all(&encoded).await?;
        reader.get_mut().flush().await?;
        let mut line = String::new();
        reader.read_line(&mut line).await?;
        if line.len() > MAX_INLINE_RESPONSE_BYTES {
            return Err(PhoenixBridgeError::ContractViolation(
                "response exceeded inline budget".into(),
            ));
        }
        let resp: AgentControlResponseV1 = serde_json::from_str(line.trim())?;
        Ok::<_, PhoenixBridgeError>(resp)
    })
    .await
    .map_err(|_| PhoenixBridgeError::Timeout)?
}

#[cfg(not(windows))]
async fn call_named_pipe(
    pipe_name: &str,
    _request: &AgentControlRequestV1,
) -> Result<AgentControlResponseV1, PhoenixBridgeError> {
    Err(PhoenixBridgeError::Offline(format!(
        "named pipes unsupported on non-Windows host ({pipe_name})"
    )))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn allows_read_only_phx_commands_and_blocks_writes_and_malformed_flags() {
        assert_eq!(
            validate_read_only_command("phx app status").unwrap(),
            "phx app status"
        );
        assert_eq!(
            validate_read_only_command("phx workspace ls").unwrap(),
            "phx workspace ls"
        );
        assert_eq!(
            validate_read_only_command("phx note stat 4").unwrap(),
            "phx note stat note://4"
        );
        assert_eq!(
            validate_read_only_command("phx note cat note://4 --from 0 --to 100").unwrap(),
            "phx note cat note://4 --from 0 --to 100"
        );
        assert_eq!(
            validate_read_only_command("phx block ls 4 --from 0 --limit 32").unwrap(),
            "phx block ls note://4 --from 0 --limit 32"
        );
        assert_eq!(
            validate_read_only_command("phx events after 10").unwrap(),
            "phx events after 10"
        );

        // Write & shell-injection attempts must be denied
        assert!(matches!(
            validate_read_only_command(
                "phx block insert 4 --text hi --expected-document-rev 1 --idempotency-key k"
            ),
            Err(PhoenixBridgeError::ReadOnlyViolation(_))
        ));
        assert!(matches!(
            validate_read_only_command("phx app status && calc"),
            Err(PhoenixBridgeError::ReadOnlyViolation(_))
        ));
        assert!(matches!(
            validate_read_only_command("phx note cat note://7 < input.txt"),
            Err(PhoenixBridgeError::ReadOnlyViolation(_))
        ));

        // Contract grammar violations must be denied
        assert!(matches!(
            validate_read_only_command("phx block ls --limit 257"),
            Err(PhoenixBridgeError::ContractViolation(_))
        ));
        assert!(matches!(
            validate_read_only_command("phx note cat --from 10 --to 5"),
            Err(PhoenixBridgeError::ContractViolation(_))
        ));
    }

    #[test]
    fn validates_workspace_paths_and_rejects_stale_descriptors() {
        assert!(validate_workspace_path(Path::new(r"C:\workspaces\phoenix.json")).is_ok());
        assert!(matches!(
            validate_workspace_path(Path::new(r"..\escape\phoenix.json")),
            Err(PhoenixBridgeError::MalformedWorkspacePath { .. })
        ));
        assert!(matches!(
            validate_workspace_path(Path::new(r"\\remote-server\share\phoenix.json")),
            Err(PhoenixBridgeError::MalformedWorkspacePath { .. })
        ));

        let stale = EndpointDescriptorV1 {
            schema: AGENT_CONTROL_SCHEMA_V1.into(),
            pipe_name: r"\\.\pipe\phoenix-native-agent-1234567890abcdef-inst1".into(),
            process_id: u32::MAX,
            instance_id: "inst1".into(),
        };
        assert!(matches!(
            validate_descriptor(&stale),
            Err(PhoenixBridgeError::StaleDescriptor {
                process_id: u32::MAX
            })
        ));
    }

    #[tokio::test]
    async fn unconfigured_bridge_reports_standalone_offline_cleanly() {
        let client = PhoenixBridgeClient::new(None);
        let st = client.status().await;
        assert!(!st.configured);
        assert!(!st.online);
        assert!(st.read_only_mode);
    }
}
