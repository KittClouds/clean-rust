use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::time::Instant;

use genesis_inspect::{run_inspection_with_request_bytes, InspectorRequest, PermissionMode};
use serde::Serialize;

const MAX_RECEIPT_BYTES: usize = 1024 * 1024;
const REQUEST_LIMIT: usize = 64 * 1024;
type ArgumentFailure = (&'static str, &'static str, Option<PathBuf>);
type ParsedArguments = Result<(PathBuf, Option<PathBuf>, PermissionMode), ArgumentFailure>;

#[derive(Serialize)]
struct FailureReceipt<'a> {
    schema: &'static str,
    request_id: Option<&'a str>,
    disposition: &'static str,
    failed_stage: &'a str,
    reason: &'a str,
    elapsed_ms: u64,
}

struct BoundedWriter {
    bytes: Vec<u8>,
    maximum: usize,
}

impl BoundedWriter {
    fn new(maximum: usize) -> Self {
        Self {
            bytes: Vec::with_capacity(maximum.min(64 * 1024)),
            maximum,
        }
    }
}

impl Write for BoundedWriter {
    fn write(&mut self, input: &[u8]) -> io::Result<usize> {
        self.bytes
            .len()
            .checked_add(input.len())
            .filter(|end| *end <= self.maximum)
            .ok_or_else(|| io::Error::new(io::ErrorKind::WriteZero, "receipt limit"))?;
        self.bytes
            .try_reserve(input.len())
            .map_err(|_| io::Error::new(io::ErrorKind::OutOfMemory, "receipt allocation"))?;
        self.bytes.extend_from_slice(input);
        Ok(input.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

fn main() {
    let started = Instant::now();
    let args = std::env::args().skip(1).collect::<Vec<_>>();
    if args.is_empty() || args.iter().any(|arg| arg == "--help" || arg == "-h") {
        print_help();
        return;
    }
    if args.len() == 1 && args[0] == "--version" {
        println!("genesis-inspect {}", env!("CARGO_PKG_VERSION"));
        return;
    }

    let parsed = parse_args(&args);
    let (request_path, receipt_path, permission) = match parsed {
        Ok(value) => value,
        Err((stage, reason, output)) => {
            let receipt = failure(None, stage, reason, started);
            finish_default(
                &receipt,
                output.as_deref(),
                if reason == "unsupported_operation" {
                    3
                } else {
                    2
                },
            );
        }
    };
    let bytes = match read_request(&request_path) {
        Ok(bytes) => bytes,
        Err(reason) => {
            let receipt = failure(None, "request", reason, started);
            finish_default(&receipt, receipt_path.as_deref(), 2);
        }
    };
    let request_file_bytes = bytes.len();
    let request = match InspectorRequest::parse(&bytes) {
        Ok(request) => request,
        Err(error) => {
            let receipt = failure(None, "request", request_error_code(error), started);
            finish_default(
                &receipt,
                receipt_path.as_deref(),
                if error == genesis_inspect::RequestError::UnsupportedOperation {
                    3
                } else {
                    2
                },
            );
        }
    };
    drop(bytes);
    let limit = request.limits().max_receipt_bytes;
    match run_inspection_with_request_bytes(&request, permission, request_file_bytes) {
        Ok(result) => {
            let exit = match result.deterministic.disposition {
                "completed" | "valid_empty" => 0,
                "refused_access" => 4,
                "incomplete" | "completed_with_unresolved_correspondence" => 5,
                _ => 6,
            };
            finish_with_limit(&result, receipt_path.as_deref(), exit, limit);
        }
        Err(error) => {
            let code = match error.stage {
                "input" => 2,
                "unsupported" => 3,
                "permission" => 4,
                "execution" => 5,
                _ => 6,
            };
            let receipt = failure(Some(&request.request_id), error.stage, error.code, started);
            finish_with_limit(&receipt, receipt_path.as_deref(), code, limit);
        }
    }
}

fn parse_args(args: &[String]) -> ParsedArguments {
    if args.first().map(String::as_str) != Some("inspect") {
        return Err(("command", "unsupported_operation", receipt_argument(args)));
    }
    let mut request = None;
    let mut receipt = None;
    let mut permission = PermissionMode::NotRequested;
    let mut permission_flag_seen = false;
    let mut index = 1;
    while index < args.len() {
        match args[index].as_str() {
            "--request" if index + 1 < args.len() => {
                request = Some(PathBuf::from(&args[index + 1]));
                index += 2;
            }
            "--receipt" if index + 1 < args.len() => {
                receipt = Some(PathBuf::from(&args[index + 1]));
                index += 2;
            }
            "--allow-source-bytes" => {
                if permission_flag_seen {
                    return Err((
                        "arguments",
                        "conflicting_or_repeated_permission_flag",
                        receipt,
                    ));
                }
                permission_flag_seen = true;
                permission = PermissionMode::ExplicitLocalFixtureRead;
                index += 1;
            }
            "--deny-source-bytes" => {
                if permission_flag_seen {
                    return Err((
                        "arguments",
                        "conflicting_or_repeated_permission_flag",
                        receipt,
                    ));
                }
                permission_flag_seen = true;
                permission = PermissionMode::Denied;
                index += 1;
            }
            _ => return Err(("arguments", "invalid_command_arguments", receipt)),
        }
    }
    let request = request.ok_or(("arguments", "request_path_required", receipt.clone()))?;
    Ok((request, receipt, permission))
}

fn receipt_argument(args: &[String]) -> Option<PathBuf> {
    args.windows(2)
        .find(|pair| pair[0] == "--receipt")
        .map(|pair| PathBuf::from(&pair[1]))
}

fn read_request(path: &Path) -> Result<Vec<u8>, &'static str> {
    use std::io::Read;
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../requests/ge03i-a002");
    let root = root
        .canonicalize()
        .map_err(|_| "request_root_unavailable")?;
    let path = path.canonicalize().map_err(|_| "request_path_invalid")?;
    if !path.starts_with(&root) {
        return Err("request_path_outside_configured_root");
    }
    let file = fs::File::open(path).map_err(|_| "request_unavailable")?;
    let mut bytes = Vec::with_capacity(REQUEST_LIMIT);
    file.take(REQUEST_LIMIT as u64 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| "request_unavailable")?;
    if bytes.len() > REQUEST_LIMIT {
        return Err("request_size_limit");
    }
    Ok(bytes)
}

fn failure<'a>(
    request_id: Option<&'a str>,
    stage: &'a str,
    reason: &'a str,
    started: Instant,
) -> FailureReceipt<'a> {
    FailureReceipt {
        schema: "genesis.inspect.receipt/v1",
        request_id,
        disposition: if reason.contains("unsupported") {
            "unsupported"
        } else if reason.contains("permission") || reason.contains("access") {
            "refused_access"
        } else if stage == "execution" {
            "incomplete"
        } else {
            "invalid_request_or_internal_failure"
        },
        failed_stage: stage,
        reason,
        elapsed_ms: started.elapsed().as_millis() as u64,
    }
}

fn finish_default<T: Serialize>(value: &T, path: Option<&Path>, exit_code: i32) -> ! {
    finish_with_limit(value, path, exit_code, MAX_RECEIPT_BYTES)
}

fn finish_with_limit<T: Serialize>(
    value: &T,
    path: Option<&Path>,
    exit_code: i32,
    limit: usize,
) -> ! {
    let mut writer = BoundedWriter::new(limit.min(MAX_RECEIPT_BYTES));
    if serde_json::to_writer(&mut writer, value).is_err() || writer.write_all(b"\n").is_err() {
        let fallback = FailureReceipt {
            schema: "genesis.inspect.receipt/v1",
            request_id: None,
            disposition: "incomplete",
            failed_stage: "receipt",
            reason: "receipt_size_limit_or_serialization_failure",
            elapsed_ms: 0,
        };
        let mut fallback_writer = BoundedWriter::new(4096);
        if serde_json::to_writer(&mut fallback_writer, &fallback).is_ok()
            && fallback_writer.write_all(b"\n").is_ok()
        {
            if let Some(path) = path {
                let _ = write_receipt(path, &fallback_writer.bytes);
            }
            let _ = io::stdout().lock().write_all(&fallback_writer.bytes);
        } else {
            eprintln!("receipt serialization failed or exceeded its configured limit");
        }
        std::process::exit(6);
    }
    if let Some(path) = path {
        if let Err(error) = write_receipt(path, &writer.bytes) {
            eprintln!("receipt write failed: {error}");
            std::process::exit(6);
        }
    }
    if io::stdout().lock().write_all(&writer.bytes).is_err() {
        std::process::exit(6);
    }
    std::process::exit(exit_code)
}

fn write_receipt(path: &Path, bytes: &[u8]) -> io::Result<()> {
    let output_root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../receipts/ge03i-a002");
    let output_root = output_root.canonicalize()?;
    let parent = path
        .parent()
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "no parent"))?;
    let parent = parent.canonicalize()?;
    if !parent.starts_with(&output_root) {
        return Err(io::Error::new(
            io::ErrorKind::PermissionDenied,
            "receipt path outside output root",
        ));
    }
    let name = path
        .file_name()
        .filter(|name| !name.is_empty())
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "invalid receipt filename"))?;
    let final_path = parent.join(name);
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(final_path)?;
    file.write_all(bytes)?;
    file.sync_all()
}

fn request_error_code(error: genesis_inspect::RequestError) -> &'static str {
    match error {
        genesis_inspect::RequestError::Schema => "request_schema_invalid",
        genesis_inspect::RequestError::RequestSize => "request_size_limit",
        genesis_inspect::RequestError::RequestId => "request_identity_invalid",
        genesis_inspect::RequestError::InvalidFixturePath => "fixture_path_invalid",
        genesis_inspect::RequestError::InvalidAnchorRange => "source_anchor_range_invalid",
        genesis_inspect::RequestError::UnsupportedOperation => "unsupported_operation",
        genesis_inspect::RequestError::MissingIdentity => "required_identity_missing",
        genesis_inspect::RequestError::InvalidDigest => "digest_invalid",
        genesis_inspect::RequestError::InvalidRetrievalLimit => "retrieval_limit_invalid",
        genesis_inspect::RequestError::InvalidQuery => "query_invalid",
        genesis_inspect::RequestError::UnsupportedRegion => "region_kind_unsupported",
        genesis_inspect::RequestError::InvalidPermissionContext => "permission_context_invalid",
        genesis_inspect::RequestError::InvalidGraphLimit => "graph_limit_invalid",
        genesis_inspect::RequestError::ProviderPinMismatch => "provider_pin_mismatch",
        genesis_inspect::RequestError::SourceLimit => "source_limit_invalid",
        genesis_inspect::RequestError::ReceiptLimit => "receipt_limit_invalid",
    }
}

fn print_help() {
    println!(
        "genesis-inspect {}\n\nUSAGE:\n  genesis-inspect inspect --request <file> [--receipt <file>] [--allow-source-bytes | --deny-source-bytes]\n\nThe v0 executable is pinned to the local synthetic GE-03C R04 fixture. Request files must be under requests/ge03i-a002; optional receipts must be new files under receipts/ge03i-a002. Source text is omitted unless the request opts in and --allow-source-bytes is supplied. --deny-source-bytes injects the synthetic revoked-permission control.\n\nExit codes: 0 completed; 2 invalid request; 3 unsupported; 4 access refused; 5 incomplete/budget limited; 6 internal failure.\n",
        env!("CARGO_PKG_VERSION")
    );
}
