//! Job-object ceiling tests. The gateway applies the ceiling itself before any store
//! is opened; `--job-self-test` prints the receipt that proves the ceiling is in force.

use std::process::Command;

use serde_json::Value;

const GATEWAY: &str = env!("CARGO_BIN_EXE_bc1-03-numerical-gateway");
const HISTORICAL_LIMIT_BYTES: u64 = 256 * 1024 * 1024;

#[test]
fn the_gateway_enforces_the_256_mib_ceiling_on_itself_and_proves_it_with_a_commit_probe() {
    let output = Command::new(GATEWAY)
        .arg("--job-self-test")
        .output()
        .expect("run job self-test");
    assert!(
        output.status.success(),
        "stderr: {}",
        String::from_utf8_lossy(&output.stderr)
    );
    let receipt: Value = serde_json::from_slice(&output.stdout).expect("receipt JSON");
    assert_eq!(receipt["receipt"], "BC1-03-NUMERICAL-GATEWAY-JOB-SELF-TEST");
    assert_eq!(receipt["job_memory_limit_bytes"], HISTORICAL_LIMIT_BYTES);
    assert_eq!(receipt["limit_read_back_bytes"], HISTORICAL_LIMIT_BYTES);
    assert_eq!(receipt["process_in_job"], true);
    assert_eq!(receipt["small_commit_succeeded"], true);
    assert_eq!(receipt["over_limit_commit_refused"], true);
    assert!(receipt["over_limit_commit_bytes"].as_u64().unwrap_or(0) > HISTORICAL_LIMIT_BYTES);
    assert_ne!(
        receipt["over_limit_win32_error"], 0,
        "a refused commit reports a Win32 error"
    );
}
