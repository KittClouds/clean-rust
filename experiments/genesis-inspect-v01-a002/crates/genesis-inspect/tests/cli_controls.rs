use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::thread;
use std::time::{Duration, Instant};

use genesis_inspect::{run_inspection, InspectorRequest, PermissionMode};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

static NEXT_REQUEST: AtomicU64 = AtomicU64::new(0);

struct TempRequest(PathBuf);

impl Drop for TempRequest {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.0);
    }
}

struct TempFixture(PathBuf, String);

impl Drop for TempFixture {
    fn drop(&mut self) {
        let Ok(root) = fixture_parent().canonicalize() else {
            return;
        };
        let Ok(path) = self.0.canonicalize() else {
            return;
        };
        if path.starts_with(&root) && path != root {
            let _ = fs::remove_dir_all(path);
        }
    }
}

fn request_root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../requests/ge03i-a002")
}

fn receipt_root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../receipts/ge03i-a002")
}

fn fixture_parent() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../fixtures")
}

fn temp_fixture() -> TempFixture {
    let serial = NEXT_REQUEST.fetch_add(1, Ordering::Relaxed);
    let nonce = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .expect("system clock after Unix epoch")
        .as_nanos();
    let id = format!("ge03i-controls/{}-{nonce}-{serial}", std::process::id());
    let path = fixture_parent().join(&id);
    fs::create_dir_all(&path).expect("unique isolated fixture directory creation");
    TempFixture(path, id)
}

fn copy_dir(source: &Path, destination: &Path) {
    fs::create_dir_all(destination).expect("fixture copy directory creation");
    for entry in fs::read_dir(source).expect("fixture directory read") {
        let entry = entry.expect("fixture entry");
        let source_path = entry.path();
        let destination_path = destination.join(entry.file_name());
        if source_path.is_dir() {
            copy_dir(&source_path, &destination_path);
        } else {
            fs::copy(source_path, destination_path).expect("fixture file copy");
        }
    }
}

fn sha256(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    digest.iter().map(|byte| format!("{byte:02x}")).collect()
}

fn file_inventory(directory: &Path, root: &Path, rows: &mut Vec<(String, u64, String, String)>) {
    for entry in fs::read_dir(directory).unwrap() {
        let path = entry.unwrap().path();
        if path.is_dir() {
            file_inventory(&path, root, rows);
        } else {
            let metadata = fs::metadata(&path).unwrap();
            let modified = metadata.modified().unwrap();
            let modified = modified
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap_or_default()
                .as_nanos()
                .to_string();
            rows.push((
                path.strip_prefix(root)
                    .unwrap()
                    .to_string_lossy()
                    .into_owned(),
                metadata.len(),
                modified,
                sha256(&fs::read(&path).unwrap()),
            ));
        }
    }
    rows.sort_by(|left, right| left.0.cmp(&right.0));
}

fn base_request(name: &str) -> Value {
    serde_json::from_slice(
        &fs::read(request_root().join(name)).expect("pinned request is readable"),
    )
    .expect("pinned request is valid JSON")
}

fn temp_request(value: &Value) -> TempRequest {
    let bytes = serde_json::to_vec(value).expect("request serialization");
    temp_raw_request(&bytes)
}

fn temp_raw_request(bytes: &[u8]) -> TempRequest {
    let serial = NEXT_REQUEST.fetch_add(1, Ordering::Relaxed);
    let nonce = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .expect("system clock after Unix epoch")
        .as_nanos();
    let path = request_root().join(format!("test-{}-{nonce}-{serial}.json", std::process::id()));
    let mut file = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&path)
        .expect("unique temporary request creation");
    std::io::Write::write_all(&mut file, bytes).expect("temporary request write");
    TempRequest(path)
}

fn cli(request: &Path, flags: &[&str]) -> Output {
    let mut command = Command::new(env!("CARGO_BIN_EXE_genesis-inspect"));
    command
        .arg("inspect")
        .arg("--request")
        .arg(request)
        .args(flags);
    output_with_deadline(command)
}

fn output_with_deadline(mut command: Command) -> Output {
    let mut child = command
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("Inspector process starts");
    let mut stdout = child.stdout.take().unwrap();
    let mut stderr = child.stderr.take().unwrap();
    let stdout_reader = thread::spawn(move || {
        let mut bytes = Vec::new();
        stdout.read_to_end(&mut bytes).unwrap();
        bytes
    });
    let stderr_reader = thread::spawn(move || {
        let mut bytes = Vec::new();
        stderr.read_to_end(&mut bytes).unwrap();
        bytes
    });
    let started = Instant::now();
    let mut timed_out = false;
    let status = loop {
        if let Some(status) = child.try_wait().unwrap() {
            break status;
        }
        if started.elapsed() >= Duration::from_secs(10) {
            timed_out = true;
            child.kill().expect("timed-out Inspector termination");
            break child.wait().expect("timed-out Inspector exit");
        }
        thread::sleep(Duration::from_millis(20));
    };
    let stdout = stdout_reader.join().expect("stdout drain");
    let stderr = stderr_reader.join().expect("stderr drain");
    assert!(!timed_out, "Inspector exceeded the hard 10-second deadline");
    Output {
        status,
        stdout,
        stderr,
    }
}

fn cli_value(output: &Output) -> Value {
    serde_json::from_slice(&output.stdout).unwrap_or_else(|error| {
        panic!(
            "stdout must be a machine-readable receipt; error={error}; stderr={}",
            String::from_utf8_lossy(&output.stderr)
        )
    })
}

fn run_mutated(value: Value, flags: &[&str]) -> (Output, Value) {
    let path = temp_request(&value);
    let output = cli(&path.0, flags);
    let receipt = cli_value(&output);
    (output, receipt)
}

fn expect_input_failure(value: Value, expected_reason: &str) {
    let (output, receipt) = run_mutated(value, &[]);
    assert_eq!(output.status.code(), Some(2));
    assert!(matches!(
        receipt["failed_stage"].as_str(),
        Some("request" | "input")
    ));
    assert_eq!(receipt["reason"], expected_reason);
}

#[test]
fn cli_matches_direct_api_for_both_graph_providers_and_explicit_source_read() {
    let mut results = Vec::new();
    for name in ["inspect-doc6-transient.json", "inspect-doc6-sidecar.json"] {
        let value = base_request(name);
        let bytes = serde_json::to_vec(&value).unwrap();
        let request = InspectorRequest::parse(&bytes).unwrap();
        let direct = run_inspection(&request, PermissionMode::ExplicitLocalFixtureRead).unwrap();
        let path = temp_request(&value);
        let output = cli(&path.0, &["--allow-source-bytes"]);
        let cli = cli_value(&output);
        assert_eq!(
            output.status.code(),
            Some(0),
            "CLI receipt stage={} reason={} disposition={} stderr={}",
            cli["failed_stage"].as_str().unwrap_or("none"),
            cli["reason"].as_str().unwrap_or("none"),
            cli["deterministic"]["disposition"].as_str().unwrap_or("none"),
            String::from_utf8_lossy(&output.stderr)
        );
        assert_eq!(
            cli["execution"]["input_file_breakdown"]["request"],
            fs::metadata(&path.0).unwrap().len()
        );
        assert_eq!(
            cli["execution"]["input_file_measurement_scope"],
            "unique_file_lengths_not_cumulative_io"
        );
        let direct = serde_json::to_value(direct).unwrap();
        assert_eq!(cli["deterministic"], direct["deterministic"]);
        assert_eq!(
            cli["deterministic"]["reverse_resolution"]["status"],
            "resolved"
        );
        assert_eq!(
            cli["deterministic"]["reverse_resolution"]["source_slice"]
                .as_str()
                .unwrap()
                .len(),
            (cli["deterministic"]["reverse_resolution"]["end_byte"]
                .as_u64()
                .unwrap()
                - cli["deterministic"]["reverse_resolution"]["start_byte"]
                    .as_u64()
                    .unwrap()) as usize
        );
        assert!(
            cli["deterministic"]["graph"]["visits"]
                .as_array()
                .unwrap()
                .len()
                > 1
        );
        assert_eq!(
            cli["deterministic"]["independent_topology_oracle"]["status"],
            "exact_match"
        );
        results.push(cli["deterministic"]["graph"].clone());
    }
    assert_eq!(results[0]["status"], results[1]["status"]);
    assert_eq!(results[0]["edges_examined"], results[1]["edges_examined"]);
    assert_eq!(
        results[0]["states_discovered"],
        results[1]["states_discovered"]
    );
    assert_eq!(results[0]["visits"], results[1]["visits"]);
}

#[test]
fn permission_is_rechecked_before_source_bytes_are_returned() {
    let value = base_request("inspect-doc6-transient.json");
    let path = temp_request(&value);
    let denied = cli(&path.0, &["--deny-source-bytes"]);
    assert_eq!(denied.status.code(), Some(4));
    let denied = cli_value(&denied);
    assert_eq!(denied["deterministic"]["disposition"], "refused_access");
    assert_eq!(
        denied["deterministic"]["reverse_resolution"]["status"],
        "refused"
    );
    assert!(denied["deterministic"]["reverse_resolution"]
        .get("source_slice")
        .is_none());

    let mut no_request = value;
    no_request["include_source_bytes"] = json!(false);
    let path = temp_request(&no_request);
    let output = cli(&path.0, &["--allow-source-bytes"]);
    assert_eq!(output.status.code(), Some(0));
    let receipt = cli_value(&output);
    assert_eq!(
        receipt["deterministic"]["reverse_resolution"]["status"],
        "not_requested"
    );
    assert!(receipt["deterministic"]["reverse_resolution"]
        .get("source_slice")
        .is_none());
}

#[test]
fn distinct_documents_with_identical_content_keep_distinct_graph_identity() {
    let mut value = base_request("inspect-doc6-transient.json");
    value["request_id"] = json!("ge03i-a002-doc7-identical-content");
    value["source"]["doc_id"] = json!(7);
    value["graph"]["pgg2_sha256"] =
        json!("f139136b07f99c36c6a39c045b566d375c2af13474e03482e091691d4482ff89");
    value["graph"]["generation_blake3"] =
        json!("a49c01da80349475c6d11172ba75afd26e77127d8f3b3a111bb60ed2f7b70c1f");
    value["graph"]["node_mapping_sha256"] =
        json!("78b1f2577b69bc23f5fb2799faa170faae3850c1e0785fb66f2b9b644837833b");
    value["structural"]["artifact_sha256"] =
        json!("d2491d1f57872165af2d9d974536dd5d03af46ff215da8311144bb7170d1fcc4");
    let path = temp_request(&value);
    let output = cli(&path.0, &["--allow-source-bytes"]);
    assert_eq!(output.status.code(), Some(0));
    let receipt = cli_value(&output);
    assert_eq!(
        receipt["deterministic"]["source_identity"]["document_id"],
        7
    );
    assert_eq!(
        receipt["deterministic"]["source_identity"]["content_blake3"],
        base_request("inspect-doc6-transient.json")["source"]["content_blake3"]
    );
    assert_ne!(
        receipt["deterministic"]["source_identity"]["pgg2_sha256"],
        base_request("inspect-doc6-transient.json")["graph"]["pgg2_sha256"]
    );
}

#[test]
fn selected_document_outside_the_native_top_k_is_incomplete_not_empty() {
    let mut observed_outside_selection = false;
    for document_id in [6_u64, 7_u64] {
        let mut value = base_request("inspect-doc6-transient.json");
        value["retrieval"]["candidate_limit"] = json!(1);
        value["include_source_bytes"] = json!(false);
        if document_id == 7 {
            value["request_id"] = json!("ge03i-a002-top-k-doc7");
            value["source"]["doc_id"] = json!(7);
            value["graph"]["pgg2_sha256"] =
                json!("f139136b07f99c36c6a39c045b566d375c2af13474e03482e091691d4482ff89");
            value["graph"]["generation_blake3"] =
                json!("a49c01da80349475c6d11172ba75afd26e77127d8f3b3a111bb60ed2f7b70c1f");
            value["graph"]["node_mapping_sha256"] =
                json!("78b1f2577b69bc23f5fb2799faa170faae3850c1e0785fb66f2b9b644837833b");
            value["structural"]["artifact_sha256"] =
                json!("d2491d1f57872165af2d9d974536dd5d03af46ff215da8311144bb7170d1fcc4");
        }
        let (output, receipt) = run_mutated(value, &[]);
        let deterministic = &receipt["deterministic"];
        assert_eq!(deterministic["retrieval_hit_count"], 1);
        let selected = &deterministic["source_identity"]["document_id"];
        let selected_is_in_hits = deterministic["hits"]
            .as_array()
            .unwrap()
            .iter()
            .any(|hit| hit.get("document_id") == Some(selected));
        if selected_is_in_hits {
            assert_eq!(output.status.code(), Some(0));
            assert_eq!(deterministic["correspondence"]["status"], "resolved");
        } else {
            observed_outside_selection = true;
            assert_eq!(output.status.code(), Some(5));
            assert_eq!(deterministic["disposition"], "incomplete");
            assert_eq!(deterministic["correspondence"]["status"], "unresolved");
            assert_eq!(
                deterministic["correspondence"]["reason"],
                "selected_source_not_in_native_results"
            );
            assert_eq!(deterministic["graph"], Value::Null);
        }
    }
    assert!(observed_outside_selection);
}

#[test]
fn same_byte_range_paragraph_and_sentence_remain_typed() {
    let mut paragraph = base_request("inspect-doc6-transient.json");
    paragraph["retrieval"]["query"] = json!("exactly");
    paragraph["include_source_bytes"] = json!(false);
    let paragraph = temp_request(&paragraph);
    let paragraph_output = cli(&paragraph.0, &[]);
    assert_eq!(paragraph_output.status.code(), Some(0));
    let paragraph_result = cli_value(&paragraph_output);

    let mut sentence = base_request("inspect-doc6-transient.json");
    sentence["request_id"] = json!("ge03i-a002-same-range-sentence");
    sentence["retrieval"]["query"] = json!("exactly");
    sentence["region_kind"] = json!("sentence");
    sentence["include_source_bytes"] = json!(false);
    let sentence = temp_request(&sentence);
    let sentence_output = cli(&sentence.0, &[]);
    assert_eq!(sentence_output.status.code(), Some(0));
    let sentence_result = cli_value(&sentence_output);
    let paragraph = &paragraph_result["deterministic"]["correspondence"];
    let sentence = &sentence_result["deterministic"]["correspondence"];
    assert_eq!(paragraph["status"], "resolved");
    assert_eq!(sentence["status"], "resolved");
    assert_eq!(
        paragraph["region_start_byte"],
        sentence["region_start_byte"]
    );
    assert_eq!(paragraph["region_end_byte"], sentence["region_end_byte"]);
    assert_ne!(paragraph["region_id"], sentence["region_id"]);
}

#[test]
fn ambiguity_missing_mapping_empty_search_and_budget_cutoff_are_explicit() {
    let mut ambiguous = base_request("inspect-doc6-transient.json");
    ambiguous["retrieval"]["query"] = json!("Zorathium");
    ambiguous["region_kind"] = json!("chunk");
    ambiguous["source_anchor"] = json!({ "start_byte": 439, "end_byte": 448 });
    let (output, receipt) = run_mutated(ambiguous, &["--allow-source-bytes"]);
    assert_eq!(output.status.code(), Some(5), "receipt={receipt:#}");
    assert_eq!(
        receipt["deterministic"]["correspondence"]["status"],
        "ambiguous"
    );
    assert_eq!(receipt["deterministic"]["disposition"], "incomplete");

    let mut missing = base_request("inspect-doc6-transient.json");
    missing["region_kind"] = json!("sentence");
    missing["region_id"] = json!(u64::MAX);
    let (_, receipt) = run_mutated(missing, &[]);
    assert_eq!(
        receipt["deterministic"]["correspondence"]["status"],
        "unresolved"
    );
    assert_eq!(receipt["deterministic"]["disposition"], "incomplete");

    let mut empty = base_request("inspect-doc6-transient.json");
    empty["retrieval"]["query"] = json!("never-present-ge03i-token");
    empty["include_source_bytes"] = json!(false);
    let (output, receipt) = run_mutated(empty, &[]);
    assert_eq!(output.status.code(), Some(0));
    assert_eq!(receipt["deterministic"]["disposition"], "valid_empty");
    assert_eq!(receipt["deterministic"]["retrieval_hit_count"], 0);

    let mut limited = base_request("inspect-doc6-transient.json");
    limited["graph"]["max_edges"] = json!(1);
    let (output, receipt) = run_mutated(limited, &["--allow-source-bytes"]);
    assert_eq!(output.status.code(), Some(5));
    assert!(receipt["deterministic"]["graph"]["status"]
        .as_str()
        .unwrap()
        .starts_with("incomplete:"));
    assert_eq!(receipt["deterministic"]["disposition"], "incomplete");
}

#[test]
fn identity_and_parent_binding_mismatches_fail_closed() {
    let cases = [
        (
            "source.namespace",
            json!(78362486981378u64),
            "source_namespace_mismatch",
        ),
        (
            "graph.namespace",
            json!(78362486981378u64),
            "graph_namespace_mismatch",
        ),
        ("source.revision", json!(2), "source_binding_mismatch"),
        (
            "source.content_blake3",
            json!("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
            "source_binding_mismatch",
        ),
        (
            "fixture_manifest_sha256",
            json!("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
            "fixture_parent_binding_mismatch",
        ),
        (
            "structural.artifact_sha256",
            json!("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
            "structural_digest_mismatch",
        ),
        (
            "graph.pgg2_sha256",
            json!("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
            "graph_generation_binding_mismatch",
        ),
        (
            "graph.generation_blake3",
            json!("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
            "graph_generation_binding_mismatch",
        ),
        (
            "graph.node_mapping_sha256",
            json!("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
            "graph_generation_binding_mismatch",
        ),
        (
            "graph.topology_revision",
            json!(2),
            "graph_generation_binding_mismatch",
        ),
    ];
    for (path, replacement, reason) in cases {
        let mut value = base_request("inspect-doc6-transient.json");
        let mut cursor = &mut value;
        let parts = path.split('.').collect::<Vec<_>>();
        for part in &parts[..parts.len() - 1] {
            cursor = &mut cursor[*part];
        }
        cursor[parts[parts.len() - 1]] = replacement;
        expect_input_failure(value, reason);
    }
    let mut wrong_sidecar = base_request("inspect-doc6-sidecar.json");
    wrong_sidecar["graph"]["sidecar_sha256"] =
        json!("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa");
    expect_input_failure(wrong_sidecar, "sidecar_pin_mismatch");
}

#[test]
fn invalid_ranges_limits_operations_and_paths_have_typed_failures() {
    let mut invalid_range = base_request("inspect-doc6-transient.json");
    invalid_range["source_anchor"] = json!({"start_byte": 0, "end_byte": 0});
    expect_input_failure(invalid_range, "source_anchor_range_invalid");

    let mut non_native_anchor = base_request("inspect-doc6-transient.json");
    non_native_anchor["source_anchor"] = json!({"start_byte": 1, "end_byte": 2});
    expect_input_failure(non_native_anchor, "source_anchor_not_native_replay");

    let mut over_source = base_request("inspect-doc6-transient.json");
    over_source["limits"]["max_source_bytes"] = json!(15_000);
    expect_input_failure(over_source, "source_byte_limit");

    let mut oversized_receipt = base_request("inspect-doc6-transient.json");
    oversized_receipt["limits"]["max_receipt_bytes"] = json!(1024);
    let (output, receipt) = run_mutated(oversized_receipt, &[]);
    assert_eq!(output.status.code(), Some(6));
    assert_eq!(receipt["failed_stage"], "receipt");
    assert!(output.stdout.len() <= 1024);

    let mut unsupported = base_request("inspect-doc6-transient.json");
    unsupported["operation"] = json!("search");
    let (output, receipt) = run_mutated(unsupported, &[]);
    assert_eq!(output.status.code(), Some(3));
    assert_eq!(receipt["disposition"], "unsupported");

    let path = temp_request(&base_request("inspect-doc6-transient.json"));
    let conflicting_permission_flags =
        cli(&path.0, &["--allow-source-bytes", "--deny-source-bytes"]);
    assert_eq!(conflicting_permission_flags.status.code(), Some(2));
    assert_eq!(
        cli_value(&conflicting_permission_flags)["reason"],
        "conflicting_or_repeated_permission_flag"
    );

    let mut authority = base_request("inspect-doc6-transient.json");
    authority["graph"]["authority_status"] = json!("available");
    let (output, receipt) = run_mutated(authority, &[]);
    assert_eq!(output.status.code(), Some(2));
    assert_eq!(receipt["reason"], "request_schema_invalid");

    let mut invalid_fixture_path = base_request("inspect-doc6-transient.json");
    invalid_fixture_path["fixture_id"] = json!("../paired-r04");
    expect_input_failure(invalid_fixture_path, "fixture_path_invalid");

    let outside_root = Path::new(env!("CARGO_MANIFEST_DIR")).join("Cargo.toml");
    let output = cli(&outside_root, &[]);
    assert_eq!(output.status.code(), Some(2));
    assert_eq!(
        cli_value(&output)["reason"],
        "request_path_outside_configured_root"
    );
}

#[test]
fn malformed_requests_produce_machine_readable_failure_receipts() {
    let path = temp_raw_request(b"{\"schema\":");
    let output = cli(&path.0, &[]);
    assert_eq!(output.status.code(), Some(2));
    assert_eq!(cli_value(&output)["reason"], "request_schema_invalid");
}

#[test]
fn malformed_manifest_and_corrupt_representation_are_rejected_by_the_cli() {
    let malformed = temp_fixture();
    let bytes = b"{\"schema\":\"broken\"";
    fs::write(malformed.0.join("GE03C-FIXTURE-MANIFEST.json"), bytes).unwrap();
    let mut request = base_request("inspect-doc6-transient.json");
    request["fixture_id"] = json!(malformed.1);
    request["fixture_manifest_sha256"] = json!(sha256(bytes));
    let (output, receipt) = run_mutated(request, &[]);
    assert_eq!(output.status.code(), Some(2));
    assert_eq!(receipt["reason"], "fixture_manifest_malformed");

    let corrupt = temp_fixture();
    copy_dir(&fixture_parent().join("ge03c/paired-r04"), &corrupt.0);
    let manifest: Value =
        serde_json::from_slice(&fs::read(corrupt.0.join("GE03C-FIXTURE-MANIFEST.json")).unwrap())
            .unwrap();
    let pgg2_name = Path::new(manifest["documents"][0]["pgg2_path"].as_str().unwrap())
        .file_name()
        .unwrap();
    let pgg2_path = corrupt.0.join("graph-6").join(pgg2_name);
    let mut corrupt_bytes = fs::read(&pgg2_path).unwrap();
    *corrupt_bytes.last_mut().unwrap() ^= 1;
    fs::write(&pgg2_path, corrupt_bytes).unwrap();
    let mut request = base_request("inspect-doc6-transient.json");
    request["fixture_id"] = json!(corrupt.1);
    let (output, receipt) = run_mutated(request, &[]);
    assert_eq!(output.status.code(), Some(2));
    assert_eq!(receipt["reason"], "pgg2_hash_mismatch");
}

#[test]
fn inspection_preserves_all_pinned_fixture_files_and_last_write_times() {
    let fixture = fixture_parent().join("ge03c/paired-r04");
    let mut before = Vec::new();
    file_inventory(&fixture, &fixture, &mut before);
    for name in ["inspect-doc6-transient.json", "inspect-doc6-sidecar.json"] {
        let request = request_root().join(name);
        let output = cli(&request, &[]);
        assert_eq!(output.status.code(), Some(4));
        let _ = cli_value(&output);
    }
    let mut after = Vec::new();
    file_inventory(&fixture, &fixture, &mut after);
    assert_eq!(before, after);
}

#[test]
fn completed_receipt_can_be_written_with_create_new_semantics() {
    let request = request_root().join("inspect-doc6-transient.json");
    let nonce = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .expect("system clock after Unix epoch")
        .as_nanos();
    let receipt = receipt_root().join(format!(
        "cli-create-new-{}-{nonce}.json",
        std::process::id()
    ));
    let mut command = Command::new(env!("CARGO_BIN_EXE_genesis-inspect"));
    command
        .args(["inspect", "--request"])
        .arg(&request)
        .args(["--receipt"])
        .arg(&receipt);
    let output = output_with_deadline(command);
    assert_eq!(output.status.code(), Some(4));
    let persisted: Value = serde_json::from_slice(&fs::read(&receipt).unwrap()).unwrap();
    assert_eq!(persisted, cli_value(&output));
    assert_eq!(
        persisted["deterministic"]["reverse_resolution"]["status"],
        "refused"
    );
    let mut command = Command::new(env!("CARGO_BIN_EXE_genesis-inspect"));
    command
        .args(["inspect", "--request"])
        .arg(&request)
        .args(["--receipt"])
        .arg(&receipt);
    let duplicate = output_with_deadline(command);
    assert_eq!(duplicate.status.code(), Some(6));
    assert_eq!(fs::read(&receipt).unwrap(), output.stdout);
}
