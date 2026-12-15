//! DA-03 treatment parity.
//!
//! R1 and four R2 dense-prefix variants (including cut-mid-level prefixes) are checked against:
//! 1. the independent oracle, on every behavioural fixture and on 10,000 seeded random inventories;
//! 2. at scale, the production kernel (`dragonfly-aho`, R2 since commit e67264ae) and the pinned
//!    Daachorse 0.4.1 reference, on W0 to W5 texts of 1 MiB
//!    over inventories of 1,000 and 25,000 patterns, and on W0 and W2 at 200,000 patterns.
//!
//! Writes `../receipts/DRAGONFLY-DA03-TREATMENT-PARITY-V01.json` and exits non-zero on any mismatch.

use std::path::PathBuf;

use dragonfly_aho::{Automaton, Budget, Control, Limits, Pattern as KPattern, Scratch as KScratch};
use dragonfly_da03_treatments::packed::{build, Dense, Match, Packed};
use dragonfly_da03_treatments::workload::{inventory, workload_text, Workload};
use dragonfly_oracle::{
    daachorse_04_leftmost, daachorse_04_overlapping, fixtures, leftmost_longest, overlapping,
    random_case, validate, Occ, Pattern as OPattern,
};
use serde_json::json;

const SEED: u64 = 20261206;
const TEXT_BYTES: usize = 1 << 20;

const VARIANTS: [(&str, Dense); 5] = [
    ("R1-packed", Dense::None),
    (
        "R2-dense-depth2-cap16384",
        Dense::Depth {
            max_depth: 2,
            cap_states: 16384,
        },
    ),
    (
        "R2-dense-depth3-cap5",
        Dense::Depth {
            max_depth: 3,
            cap_states: 5,
        },
    ),
    (
        "R2-dense-depth1-cap3",
        Dense::Depth {
            max_depth: 1,
            cap_states: 3,
        },
    ),
    (
        "R2-dense-root-only",
        Dense::Depth {
            max_depth: 0,
            cap_states: 1,
        },
    ),
];

type Tuple = (u32, u32, u32);

fn tup(m: Match) -> Tuple {
    (m.start, m.end, m.id)
}

fn occ_tuples(v: &[Occ]) -> Vec<Tuple> {
    v.iter()
        .map(|o| (o.start as u32, o.end as u32, o.id))
        .collect()
}

fn packed_run(p: &Packed, text: &[u8], leftmost: bool) -> Vec<Tuple> {
    let mut out = Vec::new();
    if leftmost {
        p.leftmost_longest(text, |m| out.push(tup(m)));
    } else {
        p.overlapping(text, |m| out.push(tup(m)));
    }
    out
}

#[derive(Default)]
struct Tally {
    checks: u64,
    mismatches: u64,
    skipped: u64,
    reference_not_applicable: u64,
    first: Vec<String>,
}

impl Tally {
    fn check(&mut self, label: &str, expected: &[Tuple], observed: &[Tuple]) {
        self.checks += 1;
        if expected != observed {
            self.mismatches += 1;
            if self.first.len() < 16 {
                self.first.push(format!(
                    "{label}: expected {} matches, observed {}",
                    expected.len(),
                    observed.len()
                ));
            }
        }
    }

    fn fail(&mut self, label: String) {
        self.checks += 1;
        self.mismatches += 1;
        if self.first.len() < 16 {
            self.first.push(label);
        }
    }

    fn json(&self) -> serde_json::Value {
        json!({
            "checks": self.checks,
            "mismatches": self.mismatches,
            "skipped_invalid_inventories": self.skipped,
            "reference_not_applicable_empty_inventory": self.reference_not_applicable,
            "first_mismatches": self.first,
        })
    }
}

/// Small inventories: every variant against the independent oracle and Daachorse 0.4.1.
fn check_small(t: &mut Tally, label: &str, patterns: &[OPattern], text: &[u8]) {
    if validate(patterns).is_err() {
        t.skipped += 1;
        return;
    }
    let refs: Vec<(&[u8], u32)> = patterns
        .iter()
        .map(|p| (p.bytes.as_slice(), p.id))
        .collect();
    let exp_lm = occ_tuples(&leftmost_longest(patterns, text));
    let exp_ov = occ_tuples(&overlapping(patterns, text));
    for (name, dense) in VARIANTS {
        let p = build(&refs, dense).expect("valid inventory builds");
        t.check(
            &format!("{label} {name} leftmost"),
            &exp_lm,
            &packed_run(&p, text, true),
        );
        t.check(
            &format!("{label} {name} overlapping"),
            &exp_ov,
            &packed_run(&p, text, false),
        );
    }
    if patterns.is_empty() {
        // Daachorse 0.4.1 refuses an empty inventory (`patvals.len() >= 1`). The oracle is the only
        // reference here, and the oracle and the treatments agree on the empty result.
        t.reference_not_applicable += 1;
        return;
    }
    match daachorse_04_leftmost(patterns, text) {
        Ok(v) => t.check(
            &format!("{label} daachorse-0.4.1 leftmost (reference self-check)"),
            &exp_lm,
            &occ_tuples(&v),
        ),
        Err(e) => t.fail(format!("{label}: {e}")),
    }
    match daachorse_04_overlapping(patterns, text) {
        Ok(v) => t.check(
            &format!("{label} daachorse-0.4.1 overlapping (reference self-check)"),
            &exp_ov,
            &occ_tuples(&v),
        ),
        Err(e) => t.fail(format!("{label}: {e}")),
    }
}

/// Large inventories: every variant against the production kernel and against Daachorse 0.4.1.
fn check_large(t: &mut Tally, label: &str, inv: &[Vec<u8>], text: &[u8]) {
    let kp: Vec<KPattern> = inv
        .iter()
        .enumerate()
        .map(|(i, s)| KPattern {
            bytes: s,
            id: i as u32 + 1,
        })
        .collect();
    let refs: Vec<(&[u8], u32)> = inv
        .iter()
        .enumerate()
        .map(|(i, s)| (s.as_slice(), i as u32 + 1))
        .collect();
    let opats: Vec<OPattern> = inv
        .iter()
        .enumerate()
        .map(|(i, s)| OPattern {
            bytes: s.clone(),
            id: i as u32 + 1,
        })
        .collect();

    let kernel = Automaton::build(&kp, Limits::ENVELOPE).expect("kernel builds the inventory");
    let mut ksc = KScratch::new();
    let mut k_lm: Vec<Tuple> = Vec::new();
    kernel
        .leftmost_longest(text, &mut ksc, Budget::UNLIMITED, |m| {
            k_lm.push((m.start, m.end, m.id));
            Control::Continue
        })
        .expect("kernel scan");
    let k_ov: Vec<Tuple> = kernel
        .collect_overlapping(text)
        .expect("kernel scan")
        .into_iter()
        .map(|m| (m.start, m.end, m.id))
        .collect();

    match daachorse_04_leftmost(&opats, text) {
        Ok(v) => t.check(
            &format!("{label} kernel vs daachorse-0.4.1 leftmost"),
            &occ_tuples(&v),
            &k_lm,
        ),
        Err(e) => t.fail(format!("{label}: {e}")),
    }
    match daachorse_04_overlapping(&opats, text) {
        Ok(v) => t.check(
            &format!("{label} kernel vs daachorse-0.4.1 overlapping"),
            &occ_tuples(&v),
            &k_ov,
        ),
        Err(e) => t.fail(format!("{label}: {e}")),
    }

    for (name, dense) in VARIANTS {
        let p = build(&refs, dense).expect("valid inventory builds");
        t.check(
            &format!("{label} {name} leftmost vs kernel"),
            &k_lm,
            &packed_run(&p, text, true),
        );
        t.check(
            &format!("{label} {name} overlapping vs kernel"),
            &k_ov,
            &packed_run(&p, text, false),
        );
    }
}

fn main() {
    let mut fixture_t = Tally::default();
    for fx in fixtures::all() {
        if fx.expect_refusal.is_some() {
            continue;
        }
        for (i, text) in fx.texts.iter().enumerate() {
            check_small(
                &mut fixture_t,
                &format!("fixture {} #{i}", fx.name),
                &fx.patterns,
                text,
            );
        }
    }

    let mut random_t = Tally::default();
    for seed in 1..=10_000u64 {
        let case = random_case(seed);
        check_small(
            &mut random_t,
            &format!("seed {seed}"),
            &case.patterns,
            &case.text,
        );
    }

    let mut large_t = Tally::default();
    let plan: Vec<(usize, Vec<Workload>)> = vec![
        (1_000, Workload::ALL.to_vec()),
        (25_000, Workload::ALL.to_vec()),
        (200_000, vec![Workload::W0, Workload::W2]),
    ];
    let mut large_rows = Vec::new();
    for (scale, workloads) in plan {
        for w in workloads {
            let inv = inventory(w.family(), scale, SEED);
            let text = workload_text(w, &inv, TEXT_BYTES, SEED);
            let label = format!("{} scale={scale}", w.label());
            let before = large_t.checks;
            check_large(&mut large_t, &label, &inv, &text);
            large_rows.push(json!({
                "workload": w.label(),
                "family": w.family().label(),
                "patterns": scale,
                "text_bytes": text.len(),
                "checks": large_t.checks - before,
            }));
        }
    }

    let pass = fixture_t.mismatches == 0
        && random_t.mismatches == 0
        && large_t.mismatches == 0
        && fixture_t.checks > 0
        && random_t.checks > 0
        && large_t.checks > 0;

    let receipt = json!({
        "schema": "dragonfly-da03-treatment-parity/v01",
        "directive": "DRAGONFLY-I-DA-01-V01",
        "phase": "DA-03",
        "treatments": VARIANTS.iter().map(|(n, _)| *n).collect::<Vec<_>>(),
        "fixtures": fixture_t.json(),
        "seeded_random_suite": { "seeds": [1, 10000], "tally": random_t.json() },
        "large_inventories": { "text_bytes": TEXT_BYTES, "rows": large_rows, "tally": large_t.json() },
        "references": {
            "small": "independent oracle (dragonfly-oracle), with Daachorse 0.4.1 self-checks",
            "large": "production kernel (dragonfly-aho, R2 since e67264ae) and pinned Daachorse 0.4.1",
            "daachorse_04": "=0.4.1",
        },
        "pass": pass,
    });
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("receipts")
        .join("DRAGONFLY-DA03-TREATMENT-PARITY-V01.json");
    std::fs::write(&path, serde_json::to_string_pretty(&receipt).unwrap() + "\n")
        .expect("write parity receipt");

    println!(
        "da03 parity: fixtures checks={} mismatches={} | seeds checks={} mismatches={} skipped={} | large checks={} mismatches={} | pass={}",
        fixture_t.checks,
        fixture_t.mismatches,
        random_t.checks,
        random_t.mismatches,
        random_t.skipped,
        large_t.checks,
        large_t.mismatches,
        pass
    );
    if !pass {
        for m in fixture_t
            .first
            .iter()
            .chain(random_t.first.iter())
            .chain(large_t.first.iter())
        {
            eprintln!("{m}");
        }
        std::process::exit(1);
    }
}
