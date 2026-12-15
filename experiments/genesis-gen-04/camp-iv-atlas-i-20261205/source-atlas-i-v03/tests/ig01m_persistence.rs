use sha2::{Digest, Sha256};
use gen_engine::ig01m_output::{
    verify_population, ExpectedPopulation, Observation, PopulationWriter,
};
use serde_json::Value;
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::process::Command;

fn sha256(bytes: &[u8]) -> [u8; 32] {
    Sha256::digest(bytes).into()
}

fn expected(attempt: &str, count: u64) -> ExpectedPopulation {
    ExpectedPopulation {
        attempt_id: attempt.to_owned(),
        workload_id: "synthetic-population".to_owned(),
        source_sha256: "a".repeat(64),
        observation_count: count,
    }
}

fn observation(binding: &ExpectedPopulation, sequence: u64) -> Observation {
    Observation {
        attempt_id: binding.attempt_id.clone(),
        workload_id: binding.workload_id.clone(),
        source_sha256: binding.source_sha256.clone(),
        sequence,
        payload: serde_json::json!({"known_value": sequence * 7 + 3}),
    }
}

fn write_valid(path: &Path, binding: &ExpectedPopulation) {
    let mut writer = PopulationWriter::create(path, binding.clone()).unwrap();
    for sequence in 0..binding.observation_count {
        writer.append(&observation(binding, sequence)).unwrap();
    }
    writer.finish().unwrap();
}

fn rows(path: &Path) -> Vec<Value> {
    fs::read(path)
        .unwrap()
        .split(|byte| *byte == b'\n')
        .filter(|line| !line.is_empty())
        .map(|line| serde_json::from_slice(line).unwrap())
        .collect()
}

fn rewrite_rows(path: &Path, values: &[Value]) {
    let mut file = File::create(path).unwrap();
    for value in values {
        serde_json::to_writer(&mut file, value).unwrap();
        file.write_all(b"\n").unwrap();
    }
    file.flush().unwrap();
    file.sync_all().unwrap();
}

fn reject_mutation(temp: &Path, label: &str, mutate: impl FnOnce(&mut Vec<Value>)) {
    let binding = expected(&format!("mutation-{label}"), 2);
    let path = temp.join(format!("{label}.jsonl"));
    write_valid(&path, &binding);
    let mut records = rows(&path);
    mutate(&mut records);
    rewrite_rows(&path, &records);
    assert!(verify_population(&path, &binding).is_err(), "{label} mutation was accepted");
}

#[test]
fn ig01m_output_write_flush_reopen_and_exact_record_readback() {
    let root = tempfile::tempdir().unwrap();
    let path = root.path().join("events.jsonl");
    let expected = b"{\"event_seq\":0,\"kind\":\"lookup\",\"status\":\"hit\"}\n{\"event_seq\":1,\"kind\":\"lookup\",\"status\":\"miss\"}\n";
    let mut file = OpenOptions::new().write(true).create_new(true).open(&path).unwrap();
    file.write_all(expected).unwrap();
    file.flush().unwrap();
    file.sync_all().unwrap();
    drop(file);

    let mut reopened = File::open(&path).unwrap();
    let mut observed = Vec::new();
    reopened.read_to_end(&mut observed).unwrap();
    assert_eq!(observed, expected);
    let records = observed.split(|b| *b == b'\n').filter(|row| !row.is_empty()).collect::<Vec<_>>();
    assert_eq!(records.len(), 2);
    assert_eq!(serde_json::from_slice::<serde_json::Value>(records[0]).unwrap()["event_seq"], 0);
    assert_eq!(serde_json::from_slice::<serde_json::Value>(records[1]).unwrap()["event_seq"], 1);
    assert_eq!(sha256(&observed), sha256(expected));
}

#[test]
fn ig01m_source_binding_accepts_exact_identity_and_rejects_mismatch() {
    // Independent published SHA-256 test vector for the ASCII bytes "abc".
    let expected = [
        0xba, 0x78, 0x16, 0xbf, 0x8f, 0x01, 0xcf, 0xea,
        0x41, 0x41, 0x40, 0xde, 0x5d, 0xae, 0x22, 0x23,
        0xb0, 0x03, 0x61, 0xa3, 0x96, 0x17, 0x7a, 0x9c,
        0xb4, 0x10, 0xff, 0x61, 0xf2, 0x00, 0x15, 0xad,
    ];
    let source = b"abc";
    let mismatched_source = b"abd";
    assert_eq!(sha256(source), expected);
    assert_ne!(sha256(mismatched_source), expected, "source/version mismatch fails closed");
}

#[test]
fn ig01m_executable_output_sink_writes_a_bound_complete_population() {
    let temp = tempfile::tempdir().unwrap();
    let report_path = temp.path().join("anatomy.json");
    let attempt = "a003-idx-anatomy-output-sink-control";
    let child = Command::new(env!("CARGO_BIN_EXE_idx_anatomy"))
        .args(["rare", "19", "8"])
        .arg(&report_path)
        .arg(attempt)
        .output()
        .expect("launch the actual diagnostic executable");
    assert!(child.status.success(), "{}", String::from_utf8_lossy(&child.stderr));

    let report_bytes = fs::read(&report_path).unwrap();
    let report: Value = serde_json::from_slice(&report_bytes).unwrap();
    assert_eq!(report["schema"], "genesis_idx_cold_01.anatomy/v2");
    let population_path = PathBuf::from(format!("{}.ig01m.jsonl", report_path.display()));
    let records = rows(&population_path);
    let binding = ExpectedPopulation {
        attempt_id: attempt.to_owned(),
        workload_id: records[0]["workload_id"].as_str().unwrap().to_owned(),
        source_sha256: records[0]["source_sha256"].as_str().unwrap().to_owned(),
        observation_count: 1,
    };
    let receipt = verify_population(&population_path, &binding).unwrap();
    assert_eq!(receipt.observation_count, 1);
    assert_eq!(records[1]["payload"]["report"], report);
    assert_eq!(
        records[1]["payload"]["report_sha256"],
        format!("{:x}", Sha256::digest(&report_bytes))
    );
}

#[test]
fn ig01m_population_writer_rejects_missing_observations_and_invalid_destinations() {
    let temp = tempfile::tempdir().unwrap();
    let binding = expected("missing-row-attempt", 2);
    let path = temp.path().join("missing.jsonl");
    let mut writer = PopulationWriter::create(&path, binding.clone()).unwrap();
    writer.append(&observation(&binding, 0)).unwrap();
    let partial = writer.partial_path().to_path_buf();
    assert!(writer.finish().unwrap_err().contains("incomplete population"));
    assert!(partial.exists(), "failed population must remain as partial evidence");
    assert!(verify_population(&partial, &binding).is_err());
    assert!(!path.exists(), "incomplete population must not be published as final");

    let invalid_parent = temp.path().join("does-not-exist").join("out.jsonl");
    assert!(PopulationWriter::create(invalid_parent, expected("bad-destination", 1)).is_err());
}

#[test]
fn ig01m_independent_verifier_rejects_population_defects() {
    let temp = tempfile::tempdir().unwrap();

    reject_mutation(temp.path(), "duplicate-sequence", |records| {
        records[2]["sequence"] = Value::from(0);
    });
    reject_mutation(temp.path(), "invalid-order", |records| {
        records.swap(1, 2);
    });
    reject_mutation(temp.path(), "wrong-attempt", |records| {
        records[1]["attempt_id"] = Value::from("another-attempt");
    });
    reject_mutation(temp.path(), "wrong-workload", |records| {
        records[1]["workload_id"] = Value::from("another-workload");
    });
    reject_mutation(temp.path(), "wrong-source", |records| {
        records[1]["source_sha256"] = Value::from("b".repeat(64));
    });
    reject_mutation(temp.path(), "bad-completion-count", |records| {
        records[3]["observation_count"] = Value::from(1);
    });

    let binding = expected("truncated-population", 2);
    let truncated_path = temp.path().join("truncated.jsonl");
    write_valid(&truncated_path, &binding);
    let mut bytes = fs::read(&truncated_path).unwrap();
    bytes.pop();
    fs::write(&truncated_path, bytes).unwrap();
    assert!(verify_population(&truncated_path, &binding).is_err());

    let malformed_path = temp.path().join("malformed.jsonl");
    write_valid(&malformed_path, &expected("malformed-population", 1));
    let mut malformed = fs::read(&malformed_path).unwrap();
    let first_newline = malformed.iter().position(|byte| *byte == b'\n').unwrap();
    malformed[first_newline + 2] = b'!';
    fs::write(&malformed_path, malformed).unwrap();
    assert!(verify_population(&malformed_path, &expected("malformed-population", 1)).is_err());

    let missing_marker_path = temp.path().join("missing-marker.jsonl");
    write_valid(&missing_marker_path, &expected("missing-marker", 1));
    let mut records = rows(&missing_marker_path);
    records.pop();
    rewrite_rows(&missing_marker_path, &records);
    assert!(verify_population(&missing_marker_path, &expected("missing-marker", 1)).is_err());
}

#[test]
fn ig01m_interrupted_child_preserves_unpublished_partial_observations() {
    if std::env::var_os("IG01M_TEST_CHILD_INTERRUPT").is_some() {
        let path = PathBuf::from(std::env::var_os("IG01M_TEST_OUTPUT").unwrap());
        let binding = expected("interrupted-child", 2);
        let mut writer = PopulationWriter::create(&path, binding.clone()).unwrap();
        writer.append(&observation(&binding, 0)).unwrap();
        // Deliberately bypass Drop/finish to model child termination after one durable row.
        std::process::exit(73);
    }

    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("interrupted.jsonl");
    let child = Command::new(std::env::current_exe().unwrap())
        .args([
            "--exact",
            "ig01m_interrupted_child_preserves_unpublished_partial_observations",
            "--nocapture",
        ])
        .env("IG01M_TEST_CHILD_INTERRUPT", "1")
        .env("IG01M_TEST_OUTPUT", &path)
        .output()
        .unwrap();
    assert_eq!(child.status.code(), Some(73));
    assert!(!path.exists(), "interrupted child must not publish a final file");
    let partial = PathBuf::from(format!("{}.partial", path.display()));
    assert!(partial.exists(), "partial evidence must survive child termination");
    assert!(verify_population(&partial, &expected("interrupted-child", 2)).is_err());
}
