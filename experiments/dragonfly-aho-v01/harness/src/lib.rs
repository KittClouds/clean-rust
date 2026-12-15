//! DA-02 harness: compares the Dragonfly kernel with the independent oracle.
//!
//! The kernel is built from the same inventory and scanned with the same haystack. Overlapping
//! and leftmost-longest streams must be identical in content and order. Each automaton is also
//! checked against the construction invariants (`Automaton::verify_structure`).

use dragonfly_aho::{
    Automaton, Budget, BuildError, Completion, Control, Limits, Match, Pattern, Scratch, StopReason,
};
use dragonfly_oracle::{
    fixtures, leftmost_longest, overlapping, random_case, validate, Occ, OracleBuildError,
    Pattern as OPattern,
};
use serde_json::{json, Value};

pub const SUITE_CASES: u64 = 10_000;

pub fn to_kernel(patterns: &[OPattern]) -> Vec<Pattern<'_>> {
    patterns
        .iter()
        .map(|p| Pattern {
            bytes: &p.bytes,
            id: p.id,
        })
        .collect()
}

fn occ_to_match(o: &Occ) -> Match {
    Match {
        start: o.start as u32,
        end: o.end as u32,
        id: o.id,
    }
}

pub fn compare(expected: &[Occ], observed: &[Match]) -> Option<String> {
    let exp: Vec<Match> = expected.iter().map(occ_to_match).collect();
    if exp == observed {
        return None;
    }
    for i in 0..exp.len().max(observed.len()) {
        if exp.get(i) != observed.get(i) {
            return Some(format!(
                "index {i}: expected {:?} observed {:?}",
                exp.get(i),
                observed.get(i)
            ));
        }
    }
    Some("length mismatch".to_string())
}

/// Counters for one run.
#[derive(Default, Debug)]
pub struct Counters {
    pub automata_built: u64,
    pub scans_overlapping: u64,
    pub scans_leftmost: u64,
    pub stream_mismatches: u64,
    pub structure_checks: u64,
    pub structure_failures: u64,
    pub refusal_checks: u64,
    pub refusal_failures: u64,
    pub budget_checks: u64,
    pub budget_failures: u64,
    pub cancel_checks: u64,
    pub cancel_failures: u64,
    pub total_leftmost_matches: u64,
    pub total_overlapping_matches: u64,
    pub first_mismatch: Vec<String>,
}

impl Counters {
    fn note(&mut self, msg: String) {
        if self.first_mismatch.len() < 8 {
            self.first_mismatch.push(msg);
        }
    }
}

/// Checks one inventory against one haystack. Returns nothing; updates counters.
pub fn check_case(
    c: &mut Counters,
    patterns: &[OPattern],
    text: &[u8],
    scratch: &mut Scratch,
    label: &str,
) {
    if let Err(e) = validate(patterns) {
        // Refusal inventories are checked separately; a valid oracle inventory must build.
        c.note(format!("{label}: oracle refused {e:?}"));
        return;
    }
    let kp = to_kernel(patterns);
    let automaton = match Automaton::build(&kp, Limits::ENVELOPE) {
        Ok(a) => a,
        Err(e) => {
            c.stream_mismatches += 1;
            c.note(format!("{label}: kernel refused a valid inventory: {e:?}"));
            return;
        }
    };
    c.automata_built += 1;

    c.structure_checks += 1;
    if let Err(e) = automaton.verify_structure(&kp) {
        c.structure_failures += 1;
        c.note(format!("{label}: structure: {e}"));
    }

    let exp_ov = overlapping(patterns, text);
    let obs_ov = automaton.collect_overlapping(text).expect("scan");
    c.scans_overlapping += 1;
    c.total_overlapping_matches += exp_ov.len() as u64;
    if let Some(d) = compare(&exp_ov, &obs_ov) {
        c.stream_mismatches += 1;
        c.note(format!("{label}: overlapping {d}"));
    }

    let exp_lm = leftmost_longest(patterns, text);
    let mut obs_lm = Vec::new();
    let report = automaton
        .leftmost_longest(text, scratch, Budget::UNLIMITED, |m| {
            obs_lm.push(m);
            Control::Continue
        })
        .expect("scan");
    c.scans_leftmost += 1;
    c.total_leftmost_matches += exp_lm.len() as u64;
    if report.completion != Completion::Complete {
        c.stream_mismatches += 1;
        c.note(format!(
            "{label}: leftmost reported incomplete without a budget"
        ));
    }
    if let Some(d) = compare(&exp_lm, &obs_lm) {
        c.stream_mismatches += 1;
        c.note(format!("{label}: leftmost {d}"));
    }

    // Budget: exactly the number of matches must complete; one fewer must stop, and say so.
    let total = exp_lm.len() as u64;
    if total > 0 {
        c.budget_checks += 1;
        let exact = automaton
            .leftmost_longest(text, scratch, Budget { max_matches: total }, |_| {
                Control::Continue
            })
            .expect("scan");
        let short = automaton
            .leftmost_longest(
                text,
                scratch,
                Budget {
                    max_matches: total - 1,
                },
                |_| Control::Continue,
            )
            .expect("scan");
        if exact.completion != Completion::Complete
            || short.completion != Completion::Incomplete(StopReason::MatchBudget)
            || short.matches != total - 1
        {
            c.budget_failures += 1;
            c.note(format!("{label}: budget semantics {exact:?} / {short:?}"));
        }
    }

    // Cancellation: stop after the first match when there is one.
    if total > 0 {
        c.cancel_checks += 1;
        let mut delivered = 0u64;
        let report = automaton
            .overlapping(text, Budget::UNLIMITED, |_| {
                delivered += 1;
                Control::Stop
            })
            .expect("scan");
        if report.completion != Completion::Incomplete(StopReason::Cancelled) || delivered != 1 {
            c.cancel_failures += 1;
            c.note(format!(
                "{label}: cancellation {report:?} delivered {delivered}"
            ));
        }
    }
}

/// Fixture pass: parity for every text, plus refusal semantics for the refusal fixtures.
pub fn run_fixtures(c: &mut Counters, scratch: &mut Scratch) -> Vec<Value> {
    let mut rows = Vec::new();
    for fx in fixtures::all() {
        if let Some(expect) = fx.expect_refusal {
            c.refusal_checks += 1;
            let kp = to_kernel(&fx.patterns);
            let result = Automaton::build(&kp, Limits::ENVELOPE);
            let ok = match (expect, &result, validate(&fx.patterns)) {
                (
                    "empty",
                    Err(BuildError::EmptyPattern { index }),
                    Err(OracleBuildError::EmptyPattern { index: oi }),
                ) => *index == oi,
                (
                    "duplicate",
                    Err(BuildError::DuplicatePattern { index, first }),
                    Err(OracleBuildError::DuplicatePattern {
                        index: oi,
                        first: of,
                    }),
                ) => *index == oi && *first == of,
                _ => false,
            };
            if !ok {
                c.refusal_failures += 1;
                c.note(format!("refusal {}: kernel {:?}", fx.name, result));
            }
            rows.push(json!({"family": fx.family, "name": fx.name, "kind": "refusal", "pass": ok, "kernel": format!("{result:?}")}));
            continue;
        }
        let before =
            c.stream_mismatches + c.structure_failures + c.budget_failures + c.cancel_failures;
        for text in &fx.texts {
            check_case(c, &fx.patterns, text, scratch, fx.name);
        }
        let after =
            c.stream_mismatches + c.structure_failures + c.budget_failures + c.cancel_failures;
        rows.push(json!({"family": fx.family, "name": fx.name, "kind": "behaviour", "texts": fx.texts.len(), "pass": before == after}));
    }
    rows
}

/// Empty inventory: the kernel must build and return nothing for any input.
pub fn check_empty_inventory(c: &mut Counters) -> bool {
    let automaton = Automaton::build(&[], Limits::ENVELOPE).expect("empty inventory builds");
    let ok = automaton.collect_overlapping(b"text").unwrap().is_empty()
        && automaton.collect_leftmost(b"text").unwrap().is_empty();
    c.refusal_checks += 1;
    if !ok {
        c.refusal_failures += 1;
    }
    ok
}

/// Suite: seeded random cases, parity and construction invariants for each.
pub fn run_suite(c: &mut Counters, scratch: &mut Scratch) {
    for seed in 1..=SUITE_CASES {
        let case = random_case(seed);
        check_case(
            c,
            &case.patterns,
            &case.text,
            scratch,
            &format!("seed {seed}"),
        );
    }
}

/// Stable summary of a counter set, as JSON.
pub fn counters_json(c: &Counters) -> Value {
    json!({
        "automata_built": c.automata_built,
        "overlapping_scans": c.scans_overlapping,
        "leftmost_scans": c.scans_leftmost,
        "overlapping_occurrences_compared": c.total_overlapping_matches,
        "leftmost_matches_compared": c.total_leftmost_matches,
        "stream_mismatches": c.stream_mismatches,
        "structure_checks": c.structure_checks,
        "structure_failures": c.structure_failures,
        "refusal_checks": c.refusal_checks,
        "refusal_failures": c.refusal_failures,
        "budget_checks": c.budget_checks,
        "budget_failures": c.budget_failures,
        "cancellation_checks": c.cancel_checks,
        "cancellation_failures": c.cancel_failures,
        "first_mismatches": c.first_mismatch,
    })
}
