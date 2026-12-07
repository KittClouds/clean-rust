//! DA-02 kernel sensitivity: runs the parity and invariant checks with one controlled fault
//! enabled in the kernel. Usage: `da02_fault <mode>` with mode 1..=7. A detected fault is a run
//! that reports at least one failure. Writes `../receipts/DRAGONFLY-KERNEL-FAULT-<mode>-V01.json`.

use std::path::PathBuf;

use dragonfly_aho::{set_fault_mode, Scratch};
use dragonfly_da02_harness::{
    check_empty_inventory, counters_json, run_fixtures, run_suite, Counters, SUITE_CASES,
};
use serde_json::json;

fn fault_name(mode: u8) -> &'static str {
    match mode {
        1 => "incorrect-failure-transition (all failure links to root)",
        2 => "missing-terminal-output",
        3 => "missing-suffix-output (dictionary chain suppressed)",
        4 => "incorrect-match-start (+1)",
        5 => "incorrect-exclusive-end (+1)",
        6 => "incorrect-identifier (+1)",
        7 => "incorrect-overlap-arbitration (shortest candidate in leftmost mode)",
        _ => "unknown",
    }
}

fn main() {
    let mode: u8 = std::env::args()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .expect("usage: da02_fault <1..=7>");
    assert!((1..=7).contains(&mode), "mode must be 1..=7");
    set_fault_mode(mode);

    let mut counters = Counters::default();
    let mut scratch = Scratch::new();
    let fixture_rows = run_fixtures(&mut counters, &mut scratch);
    let empty_ok = check_empty_inventory(&mut counters);
    run_suite(&mut counters, &mut scratch);

    let failures = counters.stream_mismatches
        + counters.structure_failures
        + counters.refusal_failures
        + counters.budget_failures
        + counters.cancel_failures;
    let receipt = json!({
        "schema": "dragonfly-kernel-fault/v01",
        "phase": "DA-02",
        "fault_mode": mode,
        "fault": fault_name(mode),
        "build": "dragonfly-aho with feature fault-injection (verification only)",
        "suite_seeds": [1, SUITE_CASES],
        "fixture_rows": fixture_rows,
        "empty_inventory_ok": empty_ok,
        "counters": counters_json(&counters),
        "failures_total": failures,
        "detected": failures > 0,
    });
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("receipts")
        .join(format!("DRAGONFLY-KERNEL-FAULT-{mode}-V01.json"));
    std::fs::write(
        &path,
        serde_json::to_string_pretty(&receipt).unwrap() + "\n",
    )
    .expect("write fault receipt");
    println!(
        "fault {mode} ({}): failures_total={failures} detected={}",
        fault_name(mode),
        failures > 0
    );
}
