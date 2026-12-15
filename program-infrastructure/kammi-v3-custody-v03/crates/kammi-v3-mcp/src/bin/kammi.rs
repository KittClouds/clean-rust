//! Shared local Library command and MCP entry point.
//!
//! The command never reads a bearer token. It delegates through the credential-free local-pipe
//! adapter, which is admitted by the daemon using the Windows account and observed process chain.

use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use std::fs;
use std::io::{self, BufRead, BufReader, BufWriter, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};
use std::time::{Duration, Instant};
use uuid::Uuid;

const DEFAULT_PIPE: &str = r"\\.\pipe\kammi-v3-local-research";
const MAX_MANIFEST_BYTES: u64 = 1_048_576;

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct ArtifactSpec {
    path: String,
    artifact_class: String,
    media_type: String,
    #[serde(default)]
    label: Option<String>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct Manifest {
    campaign: String,
    run_slug: String,
    title: String,
    summary: String,
    status: String,
    #[serde(default = "empty_json_object")]
    config_sha256: Value,
    #[serde(default = "empty_json_object")]
    source_sha256: Value,
    #[serde(default)]
    provenance: Value,
    review: Value,
    #[serde(default)]
    tags: Vec<String>,
    #[serde(default)]
    retry_of: Option<String>,
    #[serde(default)]
    artifacts: Vec<ArtifactSpec>,
    #[serde(default)]
    started_ms: Option<u64>,
    #[serde(default)]
    finished_ms: Option<u64>,
    #[serde(default)]
    registered_by: Option<Value>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct RequestAttempt {
    request_id: String,
    started_ms: u64,
    #[serde(default)]
    retry_of: Option<String>,
    #[serde(default)]
    run_key: Option<String>,
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct RequestSidecar {
    schema: String,
    attempts: Vec<RequestAttempt>,
}

struct SidecarLock {
    path: PathBuf,
}

impl SidecarLock {
    fn acquire(sidecar: &Path) -> Result<Self, String> {
        let mut lock_name = sidecar.as_os_str().to_os_string();
        lock_name.push(".lock");
        let path = PathBuf::from(lock_name);
        let deadline = Instant::now() + Duration::from_secs(30);
        loop {
            match fs::OpenOptions::new()
                .write(true)
                .create_new(true)
                .open(&path)
            {
                Ok(mut file) => {
                    if let Err(error) =
                        writeln!(file, "{}", std::process::id()).and_then(|_| file.sync_all())
                    {
                        drop(file);
                        let _ = fs::remove_file(&path);
                        return Err(format!("cannot persist request lock: {error}"));
                    }
                    return Ok(Self { path });
                }
                Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {
                    let stale = fs::metadata(&path)
                        .and_then(|metadata| metadata.modified())
                        .ok()
                        .and_then(|modified| modified.elapsed().ok())
                        .is_some_and(|age| age > Duration::from_secs(300));
                    if stale {
                        let _ = fs::remove_file(&path);
                    } else if Instant::now() >= deadline {
                        return Err(format!(
                            "timed out waiting for request sidecar lock {}; retry shortly",
                            path.display()
                        ));
                    } else {
                        std::thread::sleep(Duration::from_millis(10));
                    }
                }
                Err(error) => return Err(format!("cannot create request sidecar lock: {error}")),
            }
        }
    }
}

impl Drop for SidecarLock {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.path);
    }
}

struct LocalMcp {
    child: Child,
    input: Option<BufWriter<ChildStdin>>,
    output: BufReader<ChildStdout>,
    next_id: u64,
}

impl LocalMcp {
    fn connect(pipe: &str) -> Result<Self, String> {
        let adapter = adapter_path()?;
        let mut child = Command::new(&adapter)
            .arg("--pipe")
            .arg(pipe)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::inherit())
            .spawn()
            .map_err(|error| format!("could not start {}: {error}", adapter.display()))?;
        let input = child
            .stdin
            .take()
            .ok_or_else(|| "local adapter stdin was unavailable".to_string())?;
        let output = child
            .stdout
            .take()
            .ok_or_else(|| "local adapter stdout was unavailable".to_string())?;
        let mut client = Self {
            child,
            input: Some(BufWriter::new(input)),
            output: BufReader::new(output),
            next_id: 1,
        };
        let initialize = client.request(json!({
            "jsonrpc": "2.0",
            "id": client.next_id,
            "method": "initialize",
            "params": {
                "protocolVersion": "2024-11-05",
                "capabilities": {},
                "clientInfo": {"name": "kammi-cli", "version": env!("CARGO_PKG_VERSION")}
            }
        }))?;
        if initialize.get("error").is_some() {
            return Err(rpc_error(&initialize));
        }
        client.next_id += 1;
        client.notify(json!({"jsonrpc":"2.0","method":"notifications/initialized"}))?;
        Ok(client)
    }

    fn notify(&mut self, request: Value) -> Result<(), String> {
        let input = self
            .input
            .as_mut()
            .ok_or_else(|| "local adapter is closed".to_string())?;
        serde_json::to_writer(&mut *input, &request).map_err(|error| error.to_string())?;
        input.write_all(b"\n").map_err(|error| error.to_string())?;
        input.flush().map_err(|error| error.to_string())
    }

    fn request(&mut self, request: Value) -> Result<Value, String> {
        self.notify(request)?;
        let mut line = String::new();
        self.output
            .read_line(&mut line)
            .map_err(|error| format!("local adapter read failed: {error}"))?;
        if line.is_empty() {
            let status = self.child.try_wait().ok().flatten();
            return Err(format!(
                "local adapter closed without a response ({status:?})"
            ));
        }
        serde_json::from_str(&line)
            .map_err(|error| format!("local adapter returned invalid JSON-RPC: {error}"))
    }

    fn call(&mut self, name: &str, arguments: Value) -> Result<Value, String> {
        let id = self.next_id;
        self.next_id += 1;
        let response = self.request(json!({
            "jsonrpc":"2.0",
            "id":id,
            "method":"tools/call",
            "params":{"name":name,"arguments":arguments}
        }))?;
        if response.get("error").is_some() {
            return Err(rpc_error(&response));
        }
        let result = response
            .get("result")
            .ok_or_else(|| format!("{name} returned no result"))?;
        if result.get("isError").and_then(Value::as_bool) == Some(true) {
            return Err(result
                .pointer("/content/0/text")
                .and_then(Value::as_str)
                .unwrap_or("local Library tool failed")
                .to_string());
        }
        result
            .get("structuredContent")
            .cloned()
            .ok_or_else(|| format!("{name} returned no structured content: {response}"))
    }
}

impl Drop for LocalMcp {
    fn drop(&mut self) {
        self.input.take();
        let _ = self.child.wait();
    }
}

fn rpc_error(response: &Value) -> String {
    response
        .pointer("/error/message")
        .and_then(Value::as_str)
        .unwrap_or("local Library RPC failed")
        .to_string()
}

fn adapter_path() -> Result<PathBuf, String> {
    let executable = std::env::current_exe().map_err(|error| error.to_string())?;
    let mut adapter = executable.clone();
    let name = if cfg!(windows) {
        "kammi-local-mcp.exe"
    } else {
        "kammi-local-mcp"
    };
    adapter.set_file_name(name);
    if !adapter.is_file() {
        return Err(format!(
            "{} is missing beside {}; build/install both binaries together",
            adapter.display(),
            executable.display()
        ));
    }
    Ok(adapter)
}

fn main() {
    if let Err(error) = run() {
        eprintln!("kammi: {error}");
        std::process::exit(2);
    }
}

fn run() -> Result<(), String> {
    let mut args = std::env::args().skip(1);
    if args.next().as_deref() != Some("library") {
        return Err(usage());
    }
    let Some(command) = args.next() else {
        return Err(usage());
    };
    let rest = args.collect::<Vec<_>>();
    let pipe = option_value(&rest, "--pipe").unwrap_or(DEFAULT_PIPE);
    match command.as_str() {
        "mcp" => run_mcp_stdio(pipe),
        "whoami" => {
            let mut client = LocalMcp::connect(pipe)?;
            print_json(&client.call("connector_whoami", json!({}))?)
        }
        "doctor" => {
            let mut client = LocalMcp::connect(pipe)?;
            let identity = client.call("connector_whoami", json!({}))?;
            let graph = client.call("graph_stats", json!({}))?;
            print_json(&json!({
                "status": "ready",
                "local_connection": true,
                "research_record_read": true,
                "research_write": true,
                "artifact_hashing": "server_side_allowlisted_metadata_only",
                "identity": identity,
                "library": graph
            }))
        }
        "search" => {
            let query = positional(&rest).ok_or_else(usage)?;
            let limit = option_value(&rest, "--limit")
                .map(|value| {
                    value
                        .parse::<u64>()
                        .map_err(|_| "--limit must be an integer".to_string())
                })
                .transpose()?
                .unwrap_or(20);
            if !(1..=500).contains(&limit) {
                return Err("--limit must be between 1 and 500".into());
            }
            let mut client = LocalMcp::connect(pipe)?;
            let result = client.call(
                "graph_search_nodes",
                json!({"namespace":"research","query":query,"active_only":false,"limit":limit}),
            )?;
            print_json(&json!({
                "search_scope": "research_record_metadata_only",
                "full_text_artifact_search": false,
                "result": result
            }))
        }
        "receipt" => {
            let key = positional(&rest).ok_or_else(usage)?;
            let mut client = LocalMcp::connect(pipe)?;
            print_json(&client.call("research_get_owned_run", json!({"run_key":key}))?)
        }
        "register" => register(&rest, pipe),
        _ => Err(usage()),
    }
}

fn run_mcp_stdio(pipe: &str) -> Result<(), String> {
    let adapter = adapter_path()?;
    let status = Command::new(adapter)
        .arg("--pipe")
        .arg(pipe)
        .stdin(Stdio::inherit())
        .stdout(Stdio::inherit())
        .stderr(Stdio::inherit())
        .status()
        .map_err(|error| format!("could not start local MCP adapter: {error}"))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("local MCP adapter exited with {status}"))
    }
}

fn register(args: &[String], pipe: &str) -> Result<(), String> {
    let manifest_path = option_value(args, "--manifest")
        .ok_or_else(|| "register requires --manifest <path>".to_string())?;
    let manifest_path = PathBuf::from(manifest_path);
    let metadata = fs::metadata(&manifest_path)
        .map_err(|error| format!("cannot inspect manifest: {error}"))?;
    if metadata.len() > MAX_MANIFEST_BYTES {
        return Err("manifest exceeds the 1 MiB limit".into());
    }
    let bytes =
        fs::read(&manifest_path).map_err(|error| format!("cannot read manifest: {error}"))?;
    let mut manifest: Manifest = serde_json::from_slice(&bytes)
        .map_err(|error| format!("invalid manifest JSON: {error}"))?;
    validate_manifest(&manifest)?;

    let sidecar_path = sidecar_path(&manifest_path);
    let sidecar_lock = SidecarLock::acquire(&sidecar_path)?;
    let mut sidecar = read_sidecar(&sidecar_path)?;
    let retry_arg = option_value(args, "--retry-of").or(manifest.retry_of.as_deref());
    let start_new = args.iter().any(|arg| arg == "--new-attempt") || retry_arg.is_some();
    let attempt = if start_new || sidecar.attempts.is_empty() {
        let retry_of = retry_arg.map(str::to_string).or_else(|| {
            sidecar
                .attempts
                .last()
                .and_then(|previous| previous.run_key.clone())
        });
        let attempt = RequestAttempt {
            request_id: format!("local-{}", Uuid::new_v4().simple()),
            started_ms: now_ms(),
            retry_of,
            run_key: None,
        };
        sidecar.attempts.push(attempt.clone());
        write_sidecar(&sidecar_path, &sidecar)?;
        attempt
    } else {
        sidecar.attempts.last().cloned().expect("nonempty sidecar")
    };
    drop(sidecar_lock);

    let mut client = LocalMcp::connect(pipe)?;
    let identity = client.call("connector_whoami", json!({}))?;
    let mut hashed = Vec::with_capacity(manifest.artifacts.len());
    for artifact in &manifest.artifacts {
        let path = canonical_file(&manifest_path, &artifact.path)?;
        let report = client.call("research_hash_artifact", json!({"path":path}))?;
        hashed.push((artifact, report));
    }

    let desired_status = manifest.status.clone();
    let initial_status = match desired_status.as_str() {
        "succeeded" | "failed" | "null" | "aborted" => "planned",
        value => value,
    };
    let mut provenance = match std::mem::take(&mut manifest.provenance) {
        Value::Null => Map::new(),
        Value::Object(object) => object,
        _ => return Err("manifest provenance must be an object".into()),
    };
    if provenance.contains_key("registered_by") {
        return Err("registered_by is reserved and stamped by the local Library daemon".into());
    }
    if provenance.contains_key("submission_artifacts")
        || provenance.contains_key("submission_intended_status")
    {
        return Err("submission_artifacts and submission_intended_status are reserved".into());
    }
    provenance.insert("submission_intended_status".into(), json!(desired_status));
    provenance.insert(
        "submission_artifacts".into(),
        Value::Array(
            hashed
                .iter()
                .map(|(spec, report)| {
                    json!({
                        "canonical_path": report.get("canonical_path"),
                        "sha256": report.get("sha256"),
                        "bytes": report.get("bytes"),
                        "artifact_class": spec.artifact_class,
                        "media_type": spec.media_type,
                        "label": spec.label
                    })
                })
                .collect(),
        ),
    );
    let mut run_input = json!({
        "campaign": manifest.campaign,
        "run_slug": manifest.run_slug,
        "title": manifest.title,
        "summary": manifest.summary,
        "status": initial_status,
        "config_sha256": manifest.config_sha256,
        "source_sha256": manifest.source_sha256,
        "started_ms": attempt.started_ms,
        "provenance": Value::Object(provenance),
        "review": manifest.review,
        "tags": manifest.tags,
        "request_id": attempt.request_id,
        "retry_of": attempt.retry_of
    });
    // Do not let caller-provided times, identity or body data leak into server-owned fields.
    if let Some(object) = run_input.as_object_mut() {
        object.remove("finished_ms");
    }
    let registered = client.call("research_register_run", run_input)?;
    let run_key = registered
        .pointer("/run/key")
        .and_then(Value::as_str)
        .ok_or_else(|| "server registration returned no run key".to_string())?
        .to_string();
    let sidecar_lock = SidecarLock::acquire(&sidecar_path)?;
    let mut sidecar = read_sidecar(&sidecar_path)?;
    let Some(saved) = sidecar
        .attempts
        .iter_mut()
        .find(|saved| saved.request_id == attempt.request_id)
    else {
        return Err("request sidecar no longer contains the submitted request id".into());
    };
    saved.run_key = Some(run_key.clone());
    write_sidecar(&sidecar_path, &sidecar)?;
    drop(sidecar_lock);

    let mut artifact_receipts = Vec::with_capacity(hashed.len());
    for (spec, report) in hashed {
        let canonical_path = report
            .get("canonical_path")
            .and_then(Value::as_str)
            .ok_or_else(|| "hash service returned no canonical path".to_string())?;
        let registered_artifact = client.call(
            "research_register_artifact",
            json!({
                "run_key":run_key,
                "path":canonical_path,
                "artifact_class":spec.artifact_class,
                "media_type":spec.media_type,
                "retention_class":"metadata_only",
                "label":spec.label
            }),
        )?;
        if registered_artifact.get("sha256") != report.get("sha256")
            || registered_artifact.get("bytes") != report.get("bytes")
        {
            return Err(format!(
                "artifact changed during registration ({}); run remains nonterminal and can be retried",
                canonical_path
            ));
        }
        artifact_receipts.push(registered_artifact);
    }

    let before_status = client.call("research_get_owned_run", json!({"run_key":run_key}))?;
    let current_status = before_status
        .pointer("/run/metadata/status")
        .and_then(Value::as_str)
        .ok_or_else(|| "run readback did not include a status".to_string())?;
    let final_receipt = if is_terminal(&desired_status) && current_status != desired_status {
        client.call(
            "research_set_run_status",
            json!({"run_key":run_key,"status":desired_status,"summary":manifest.summary}),
        )?
    } else if current_status == desired_status || !is_terminal(&desired_status) {
        registered.clone()
    } else {
        return Err(format!(
            "run is already terminal as {current_status}, but the manifest requests {desired_status}"
        ));
    };
    let readback = client.call("research_get_owned_run", json!({"run_key":run_key}))?;
    let report = json!({
        "authenticated_identity": identity,
        "run_key": run_key,
        "request_id": attempt.request_id,
        "attempt_receipt": registered.get("write_receipt"),
        "artifact_receipts": artifact_receipts.iter().map(|item| item.get("write_receipt")).collect::<Vec<_>>(),
        "final_status_receipt": final_receipt.get("write_receipt"),
        "readback": readback,
        "durable": final_receipt.pointer("/write_receipt/durable").and_then(Value::as_bool) == Some(true)
    });
    print_json(&report)
}

fn validate_manifest(manifest: &Manifest) -> Result<(), String> {
    if manifest.registered_by.is_some() {
        return Err("registered_by is reserved and stamped by the local Library daemon".into());
    }
    if !matches!(
        manifest.status.as_str(),
        "planned" | "running" | "succeeded" | "failed" | "null" | "aborted"
    ) {
        return Err("status must be planned, running, succeeded, failed, null, or aborted".into());
    }
    if manifest.started_ms.is_some() || manifest.finished_ms.is_some() {
        return Err(
            "started_ms and finished_ms are assigned by this command; omit them from the manifest"
                .into(),
        );
    }
    if manifest.artifacts.len() > 256 {
        return Err("manifest has more than 256 artifact entries".into());
    }
    if (!manifest.config_sha256.is_object() && !manifest.config_sha256.is_null())
        || (!manifest.source_sha256.is_object() && !manifest.source_sha256.is_null())
    {
        return Err("config_sha256 and source_sha256 must be objects".into());
    }
    if !manifest.provenance.is_null() && !manifest.provenance.is_object() {
        return Err("provenance must be an object".into());
    }
    if !manifest.review.is_object() {
        return Err("review must be an object with a kind".into());
    }
    Ok(())
}

fn canonical_file(manifest_path: &Path, raw: &str) -> Result<String, String> {
    let path = Path::new(raw);
    let joined = if path.is_absolute() {
        path.to_path_buf()
    } else {
        manifest_path
            .parent()
            .unwrap_or_else(|| Path::new("."))
            .join(path)
    };
    let canonical = joined.canonicalize().map_err(|error| {
        format!(
            "cannot resolve artifact path '{}': {error}",
            joined.display()
        )
    })?;
    if !canonical.is_file() {
        return Err(format!(
            "artifact is not a regular file: {}",
            canonical.display()
        ));
    }
    Ok(canonical.display().to_string())
}

fn sidecar_path(manifest: &Path) -> PathBuf {
    let name = manifest
        .file_name()
        .map(|name| name.to_string_lossy().to_string())
        .unwrap_or_else(|| "run".into());
    manifest.with_file_name(format!("{name}.kammi-request.json"))
}

fn read_sidecar(path: &Path) -> Result<RequestSidecar, String> {
    if !path.exists() {
        return Ok(RequestSidecar {
            schema: "kammi.local-request-sidecar/1".into(),
            attempts: Vec::new(),
        });
    }
    let metadata = fs::metadata(path).map_err(|error| error.to_string())?;
    if metadata.len() > MAX_MANIFEST_BYTES {
        return Err("request sidecar exceeds the 1 MiB limit".into());
    }
    let data = fs::read(path).map_err(|error| error.to_string())?;
    let parsed: RequestSidecar = serde_json::from_slice(&data)
        .map_err(|error| format!("invalid request sidecar: {error}"))?;
    if parsed.schema != "kammi.local-request-sidecar/1" {
        return Err("unsupported request sidecar version".into());
    }
    Ok(parsed)
}

fn write_sidecar(path: &Path, sidecar: &RequestSidecar) -> Result<(), String> {
    let mut temporary = path.to_path_buf();
    temporary.set_extension(format!("kammi-tmp-{}", Uuid::new_v4().simple()));
    let bytes = serde_json::to_vec_pretty(sidecar).map_err(|error| error.to_string())?;
    let write_result = (|| {
        let mut file = fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&temporary)
            .map_err(|error| error.to_string())?;
        file.write_all(&bytes).map_err(|error| error.to_string())?;
        file.sync_all().map_err(|error| error.to_string())?;
        drop(file);
        fs::rename(&temporary, path).map_err(|error| error.to_string())
    })();
    if write_result.is_err() {
        let _ = fs::remove_file(&temporary);
    }
    write_result
}

fn option_value<'a>(args: &'a [String], name: &str) -> Option<&'a str> {
    args.windows(2)
        .find(|pair| pair[0] == name)
        .map(|pair| pair[1].as_str())
}

fn positional(args: &[String]) -> Option<&str> {
    let mut index = 0;
    while index < args.len() {
        if args[index] == "--pipe" || args[index] == "--limit" {
            index += 2;
        } else if args[index].starts_with('-') {
            index += 1;
        } else {
            return Some(args[index].as_str());
        }
    }
    None
}

fn now_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|duration| duration.as_millis().min(u64::MAX as u128) as u64)
        .unwrap_or_default()
}

fn empty_json_object() -> Value {
    Value::Object(Map::new())
}

fn is_terminal(status: &str) -> bool {
    matches!(status, "succeeded" | "failed" | "null" | "aborted")
}

fn print_json(value: &Value) -> Result<(), String> {
    let stdout = io::stdout();
    let mut writer = BufWriter::new(stdout.lock());
    serde_json::to_writer_pretty(&mut writer, value).map_err(|error| error.to_string())?;
    writer.write_all(b"\n").map_err(|error| error.to_string())?;
    writer.flush().map_err(|error| error.to_string())
}

fn usage() -> String {
    "usage: kammi library <mcp|doctor|whoami|search QUERY|receipt RUN_KEY|register --manifest FILE> [--pipe NAME] [--limit N] [--new-attempt] [--retry-of RUN_KEY]".into()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn terminal_outcomes_are_distinguished_from_open_attempts() {
        assert!(is_terminal("succeeded"));
        assert!(is_terminal("failed"));
        assert!(is_terminal("null"));
        assert!(is_terminal("aborted"));
        assert!(!is_terminal("planned"));
        assert!(!is_terminal("running"));
    }

    #[test]
    fn sidecar_records_are_appendable_and_stable() {
        let first = RequestAttempt {
            request_id: "local-12345678".into(),
            started_ms: 42,
            retry_of: None,
            run_key: Some("research:run:demo:first:a001".into()),
        };
        let mut sidecar = RequestSidecar {
            schema: "kammi.local-request-sidecar/1".into(),
            attempts: vec![first.clone()],
        };
        sidecar.attempts.push(RequestAttempt {
            request_id: "local-87654321".into(),
            started_ms: 43,
            retry_of: first.run_key.clone(),
            run_key: None,
        });
        let encoded = serde_json::to_vec(&sidecar).unwrap();
        let restored: RequestSidecar = serde_json::from_slice(&encoded).unwrap();
        assert_eq!(restored.attempts.len(), 2);
        assert_eq!(restored.attempts[0], first);
        assert_eq!(restored.attempts[1].retry_of, restored.attempts[0].run_key);
    }

    #[test]
    fn concurrent_sidecar_updates_do_not_overwrite_each_other() {
        let dir = tempfile::TempDir::new().unwrap();
        let path = dir.path().join("run.kammi-request.json");
        let barrier = std::sync::Arc::new(std::sync::Barrier::new(3));
        let mut workers = Vec::new();
        for index in 0..2 {
            let path = path.clone();
            let barrier = barrier.clone();
            workers.push(std::thread::spawn(move || {
                barrier.wait();
                let _lock = SidecarLock::acquire(&path).unwrap();
                let mut sidecar = read_sidecar(&path).unwrap();
                sidecar.attempts.push(RequestAttempt {
                    request_id: format!("local-thread-{index}"),
                    started_ms: index,
                    retry_of: None,
                    run_key: None,
                });
                write_sidecar(&path, &sidecar).unwrap();
            }));
        }
        barrier.wait();
        for worker in workers {
            worker.join().unwrap();
        }
        let sidecar = read_sidecar(&path).unwrap();
        assert_eq!(sidecar.attempts.len(), 2);
    }

    #[test]
    fn positional_lookup_skips_option_values() {
        let args = [
            "--pipe".to_string(),
            "local-pipe".to_string(),
            "phoenix qps".to_string(),
            "--limit".to_string(),
            "10".to_string(),
        ];
        assert_eq!(positional(&args), Some("phoenix qps"));
    }

    #[test]
    fn manifest_rejects_client_owned_attribution_and_timestamps() {
        let parsed: Manifest = serde_json::from_value(json!({
            "campaign":"demo",
            "run_slug":"test",
            "title":"test",
            "summary":"test",
            "status":"succeeded",
            "review":{"kind":"ai_only"},
            "registered_by":{"principal":"forged"}
        }))
        .unwrap();
        assert!(validate_manifest(&parsed).is_err());
    }
}
