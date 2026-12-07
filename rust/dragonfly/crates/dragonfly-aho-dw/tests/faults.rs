//! DW-01 fault sensitivity (contract DW-00 section 12). Requires the `fault-injection` feature:
//! `cargo test -p dragonfly-aho-dw --features fault-injection --test faults`.
//!
//! Each injected defect must be detected by the independent reference, either as a complete-tuple
//! mismatch or as a refusal. Mode 0 must be clean on the same corpus.

#![cfg(feature = "fault-injection")]

mod common;

use common::*;
use dragonfly_aho_dw::{set_fault_mode, Automaton, Limits, Pattern};

#[derive(Default, Debug)]
struct Outcome {
    mismatches: usize,
    refusals: usize,
    panics: usize,
    cases: usize,
}

/// Runs one seeded corpus under `mode` and counts the cases the reference detects.
fn run(mode: u8) -> Outcome {
    set_fault_mode(mode);
    let mut rng = Rng(20261206);
    let mut out = Outcome::default();
    for _ in 0..600 {
        let count = 1 + rng.below(12);
        let inventory = random_inventory(&mut rng, b"abc", count, 6);
        let text_len = rng.below(120);
        let text = random_bytes(&mut rng, b"abc", text_len);
        out.cases += 1;

        let refs: Vec<Pattern<'_>> = inventory
            .iter()
            .map(|(bytes, id)| Pattern { bytes, id: *id })
            .collect();
        let built = std::panic::catch_unwind(|| Automaton::build(&refs, Limits::ENVELOPE));
        let automaton = match built {
            Err(_) => {
                out.panics += 1;
                continue;
            }
            Ok(Err(_)) => {
                out.refusals += 1;
                continue;
            }
            Ok(Ok(a)) => a,
        };
        let scanned = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            (
                kernel_overlapping(&automaton, &text),
                kernel_leftmost(&automaton, &text),
            )
        }));
        match scanned {
            Err(_) => out.panics += 1,
            Ok((overlapping, leftmost)) => {
                if overlapping != reference_overlapping(&inventory, &text)
                    || leftmost != reference_leftmost(&inventory, &text)
                {
                    out.mismatches += 1;
                }
            }
        }
    }
    set_fault_mode(0);
    out
}

#[test]
fn production_mode_is_clean_and_every_injected_fault_is_detected() {
    // The panic hook would print each caught panic. Silence it for the duration of the sweep.
    let previous = std::panic::take_hook();
    std::panic::set_hook(Box::new(|_| {}));
    let clean = run(0);
    let mut report = Vec::new();
    for mode in 1..=9u8 {
        report.push((mode, run(mode)));
    }
    std::panic::set_hook(previous);

    assert_eq!(
        clean.mismatches, 0,
        "production mode must match the reference"
    );
    assert_eq!(
        clean.refusals, 0,
        "production mode must not refuse this inventory"
    );
    assert_eq!(clean.panics, 0, "production mode must not panic");
    for (mode, outcome) in &report {
        let detected = outcome.mismatches + outcome.refusals + outcome.panics;
        println!(
            "fault {mode}: detected {detected} of {} cases (mismatch {}, refusal {}, panic {})",
            outcome.cases, outcome.mismatches, outcome.refusals, outcome.panics
        );
        assert!(detected > 0, "fault {mode} was not detected by any case");
    }
}
