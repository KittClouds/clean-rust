//! DA-02 parity run against the production kernel (no fault features).
//! Writes the semantic parity receipt and the construction-invariant receipt to `../receipts/`.

use std::path::PathBuf;

use dragonfly_aho::Scratch;
use dragonfly_da02_harness::{
    check_empty_inventory, counters_json, run_fixtures, run_suite, Counters, SUITE_CASES,
};
use serde_json::json;

fn receipts_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("receipts")
}

fn main() {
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

    let parity = json!({
        "schema": "dragonfly-semantic-parity-receipts/v01",
        "directive": "DRAGONFLY-I-DA-01-V01",
        "phase": "DA-02",
        "kernel": "dragonfly-aho 0.1.0 (rust/dragonfly/crates/dragonfly-aho), production build, no fault features",
        "reference": "dragonfly-oracle (experiments/dragonfly-aho-v01/oracle), independent of the kernel",
        "toolchain": "rustc 1.96.0",
        "fixture_rows": fixture_rows,
        "empty_inventory_ok": empty_ok,
        "suite_seeds": [1, SUITE_CASES],
        "counters": counters_json(&counters),
        "failures_total": failures,
        "pass": failures == 0,
    });
    let invariants = json!({
        "schema": "dragonfly-construction-invariants/v01",
        "phase": "DA-02",
        "checked_by": "Automaton::verify_structure against the original inventory",
        "invariants": [
            "root valid; root failure and dictionary links are root and none",
            "every transition destination is in range; each state has one parent (tree)",
            "edge labels strictly increasing within a state (deterministic transitions)",
            "depth equals the length of the state's reconstructed prefix string (prefix-path correspondence)",
            "failure link equals the longest proper suffix that is a trie state; it is strictly shallower",
            "dictionary link equals the longest proper suffix that is terminal (output link)",
            "terminal identifier equals the identifier of the pattern whose bytes equal the state string",
            "state count below the checked index width (NONE excluded)"
        ],
        "structure_checks": counters.structure_checks,
        "structure_failures": counters.structure_failures,
        "pass": counters.structure_failures == 0 && counters.structure_checks > 0,
    });
    let dir = receipts_dir();
    std::fs::write(
        dir.join("DRAGONFLY-SEMANTIC-PARITY-RECEIPTS-V01.json"),
        serde_json::to_string_pretty(&parity).unwrap() + "\n",
    )
    .expect("write parity");
    std::fs::write(
        dir.join("DRAGONFLY-CONSTRUCTION-INVARIANTS-V01.json"),
        serde_json::to_string_pretty(&invariants).unwrap() + "\n",
    )
    .expect("write invariants");
    println!(
        "parity: automata={} overlapping_scans={} leftmost_scans={} stream_mismatches={} structure_checks={} structure_failures={} refusal_failures={} budget_checks={} budget_failures={} cancel_checks={} cancel_failures={} empty_ok={} pass={}",
        counters.automata_built,
        counters.scans_overlapping,
        counters.scans_leftmost,
        counters.stream_mismatches,
        counters.structure_checks,
        counters.structure_failures,
        counters.refusal_failures,
        counters.budget_checks,
        counters.budget_failures,
        counters.cancel_checks,
        counters.cancel_failures,
        empty_ok,
        failures == 0
    );
    if failures != 0 {
        for m in &counters.first_mismatch {
            eprintln!("{m}");
        }
        std::process::exit(1);
    }
}
