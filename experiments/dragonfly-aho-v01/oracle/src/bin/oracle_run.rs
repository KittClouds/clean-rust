//! DA-01 runner. Writes three receipts under `../receipts/`:
//! - DRAGONFLY-ORACLE-VERIFICATION-RECEIPTS-V01.json (fixtures, seeded suite, daachorse references)
//! - DRAGONFLY-OFFSET-CONTROLS-V01.json (source-span controls on UTF-8 sources)
//! - DRAGONFLY-ORACLE-SENSITIVITY-V01.json (controlled faults against the comparator)

use std::path::PathBuf;

use dragonfly_oracle::fixtures;
use dragonfly_oracle::{
    canonicalize, daachorse_04_leftmost, daachorse_04_overlapping, daachorse_50_leftmost,
    digest_cases, first_difference, leftmost_longest, leftmost_shortest, overlapping, random_case,
    span_control, validate, Case, Occ, OracleBuildError, Pattern, Rng,
};
use serde_json::{json, Value};

const SUITE_CASES: u64 = 10_000;
const SENSITIVITY_CASES: u64 = 2_000;

fn receipts_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("receipts")
}

fn write_json(name: &str, value: &Value) {
    let path = receipts_dir().join(name);
    let text = serde_json::to_string_pretty(value).expect("serialize receipt");
    std::fs::write(&path, text + "\n").unwrap_or_else(|e| panic!("write {}: {e}", path.display()));
    println!("wrote {}", path.display());
}

fn refusal_matches(expect: &str, result: &Result<(), OracleBuildError>) -> bool {
    matches!(
        (expect, result),
        ("empty", Err(OracleBuildError::EmptyPattern { .. }))
            | ("duplicate", Err(OracleBuildError::DuplicatePattern { .. }))
    )
}

/// Compares the oracle against daachorse 0.4.1 for one inventory and haystack.
/// Returns (leftmost_agrees, overlapping_agrees, detail).
fn compare_04(patterns: &[Pattern], text: &[u8]) -> (bool, bool, Option<String>) {
    if patterns.is_empty() {
        return (
            true,
            true,
            Some(
                "empty inventory: no daachorse matcher built; both sides return no matches".into(),
            ),
        );
    }
    let expected_leftmost = leftmost_longest(patterns, text);
    let expected_overlap = overlapping(patterns, text);
    let leftmost = match daachorse_04_leftmost(patterns, text) {
        Ok(v) => v,
        Err(e) => return (false, false, Some(e)),
    };
    let overlap = match daachorse_04_overlapping(patterns, text) {
        Ok(v) => v,
        Err(e) => return (false, false, Some(e)),
    };
    let l_ok = first_difference(&expected_leftmost, &leftmost).is_none();
    let o_ok = first_difference(&expected_overlap, &overlap).is_none();
    let detail = if l_ok && o_ok {
        None
    } else {
        Some(format!(
            "leftmost: {:?} | overlapping: {:?}",
            first_difference(&expected_leftmost, &leftmost),
            first_difference(&expected_overlap, &overlap)
        ))
    };
    (l_ok, o_ok, detail)
}

fn run_fixtures() -> (Value, usize, usize) {
    let mut rows = Vec::new();
    let mut failures = 0usize;
    let mut comparisons = 0usize;
    let all = fixtures::all();
    let mut fixture_bytes: Vec<u8> = Vec::new();
    for fx in &all {
        for pattern in &fx.patterns {
            fixture_bytes.extend_from_slice(&pattern.bytes);
            fixture_bytes.extend_from_slice(&pattern.id.to_le_bytes());
        }
        for text in &fx.texts {
            fixture_bytes.extend_from_slice(text);
        }
        if let Some(expect) = fx.expect_refusal {
            let verdict = validate(&fx.patterns);
            let ok = refusal_matches(expect, &verdict);
            if !ok {
                failures += 1;
            }
            rows.push(json!({
                "family": fx.family, "name": fx.name, "kind": "refusal",
                "expected": expect, "oracle_result": format!("{verdict:?}"), "pass": ok
            }));
            continue;
        }
        if let Err(e) = validate(&fx.patterns) {
            failures += 1;
            rows.push(json!({"family": fx.family, "name": fx.name, "kind": "unexpected-refusal", "error": format!("{e:?}"), "pass": false}));
            continue;
        }
        let mut texts_report = Vec::new();
        let mut fixture_pass = true;
        for text in &fx.texts {
            let (l_ok, o_ok, detail) = compare_04(&fx.patterns, text);
            comparisons += 2;
            if !l_ok {
                failures += 1;
                fixture_pass = false;
            }
            if !o_ok {
                failures += 1;
                fixture_pass = false;
            }
            texts_report.push(json!({
                "text_bytes": text.len(),
                "oracle_leftmost": leftmost_longest(&fx.patterns, text).len(),
                "oracle_overlapping": overlapping(&fx.patterns, text).len(),
                "daachorse04_leftmost_agrees": l_ok,
                "daachorse04_overlapping_agrees": o_ok,
                "detail": detail,
            }));
        }
        rows.push(json!({
            "family": fx.family, "name": fx.name, "kind": "behaviour",
            "patterns": fx.patterns.len(), "texts": fx.texts.len(),
            "pass": fixture_pass, "texts_report": texts_report,
        }));
    }
    let digest = blake3::hash(&fixture_bytes).to_hex().to_string();
    let value = json!({"fixture_count": all.len(), "fixture_digest_blake3": digest, "rows": rows});
    (value, failures, comparisons)
}

fn run_suite() -> (Value, usize, usize, usize) {
    let mut cases: Vec<Case> = Vec::with_capacity(SUITE_CASES as usize);
    for seed in 1..=SUITE_CASES {
        cases.push(random_case(seed));
    }
    let digest = digest_cases(&cases);
    let mut mismatches = 0usize;
    let mut leftmost_total_matches = 0usize;
    let mut overlap_total = 0usize;
    let mut v50_disagreements = 0usize;
    let mut first_failures: Vec<Value> = Vec::new();
    let mut by_alphabet = std::collections::BTreeMap::<&str, usize>::new();
    for case in &cases {
        *by_alphabet.entry(case.alphabet_name).or_default() += 1;
        let (l_ok, o_ok, detail) = compare_04(&case.patterns, &case.text);
        if !l_ok || !o_ok {
            mismatches += 1;
            if first_failures.len() < 5 {
                first_failures.push(json!({"seed": case.seed, "detail": detail}));
            }
        }
        leftmost_total_matches += leftmost_longest(&case.patterns, &case.text).len();
        overlap_total += overlapping(&case.patterns, &case.text).len();
        if !case.patterns.is_empty() {
            let expected = leftmost_longest(&case.patterns, &case.text);
            match daachorse_50_leftmost(&case.patterns, &case.text) {
                Ok(observed) => {
                    if first_difference(&expected, &observed).is_some() {
                        v50_disagreements += 1;
                    }
                }
                Err(_) => v50_disagreements += 1,
            }
        }
    }
    let value = json!({
        "cases": cases.len(),
        "seed_range": [1, SUITE_CASES],
        "case_digest_blake3": digest,
        "alphabets": by_alphabet,
        "oracle_leftmost_matches_total": leftmost_total_matches,
        "oracle_overlapping_occurrences_total": overlap_total,
        "daachorse04_mismatch_cases": mismatches,
        "daachorse050_disagreement_cases_informative": v50_disagreements,
        "first_failures": first_failures,
    });
    (value, mismatches, cases.len(), v50_disagreements)
}

const OFFSET_PALETTE: &[&str] = &[
    "Ana", "Bob", "  ", " ", ",", ".", "-", "’", "—", "·", "É", "日", "本", "\t", "smith's", "A.B",
    "x_y", "/", "#", "&", "1", "ß", "\u{00A0}", "end", "is", "x", "\n",
];

fn offset_sources(rng: &mut Rng) -> Vec<String> {
    let mut sources = vec![
        "a,b".to_string(),
        "  x  ".to_string(),
        "Ünïcode café".to_string(),
        "x\u{00B7}y".to_string(),
        "smith’s — house".to_string(),
        "A\u{00A0}B\u{2003}C".to_string(),
        "日本語 end.".to_string(),
        "-leading and trailing-".to_string(),
    ];
    for _ in 0..400 {
        let parts = 1 + rng.below(12) as usize;
        let mut s = String::new();
        for _ in 0..parts {
            s.push_str(OFFSET_PALETTE[rng.below(OFFSET_PALETTE.len() as u64) as usize]);
        }
        sources.push(s);
    }
    sources
}

fn run_offset_controls() -> (Value, usize, usize) {
    let mut rng = Rng::new(0xC0FF_EE00);
    let sources = offset_sources(&mut rng);
    let mut checks = 0usize;
    let mut failures = 0usize;
    let mut patterns_tested = 0usize;
    let mut failed_examples = Vec::new();
    let mut valid_utf8_checks = 0usize;
    let mut valid_utf8_failures = 0usize;
    let mut valid_alignment_failures = 0usize;
    let mut byte_aligned_checks = 0usize;
    let mut byte_aligned_failures = 0usize;
    let mut unsupported_mid_character = 0usize;
    for src in &sources {
        let canon = canonicalize(src);
        if canon.text.is_empty() {
            continue;
        }
        // Canonical-form patterns: random substrings that neither start nor end with a space.
        let mut patterns: Vec<Pattern> = Vec::new();
        for _ in 0..6 {
            let len = 1 + rng.below(6) as usize;
            if canon.text.len() < len {
                continue;
            }
            let at = rng.below((canon.text.len() - len + 1) as u64) as usize;
            let slice = &canon.text[at..at + len];
            if slice.first() == Some(&b' ') || slice.last() == Some(&b' ') {
                continue;
            }
            if patterns.iter().any(|p| p.bytes == slice) {
                continue;
            }
            let id = patterns.len() as u32 + 1;
            patterns.push(Pattern {
                bytes: slice.to_vec(),
                id,
            });
        }
        if patterns.is_empty() {
            continue;
        }
        patterns_tested += patterns.len();
        for occ in leftmost_longest(&patterns, &canon.text) {
            let bytes = &patterns
                .iter()
                .find(|p| p.id == occ.id)
                .expect("pattern for occurrence")
                .bytes;
            let valid_utf8 = std::str::from_utf8(bytes).is_ok();
            let len = canon.text.len();
            // A canonical position is a character start unless it is a UTF-8 continuation byte.
            let is_char_start = |b: usize| b == len || (canon.text[b] & 0xC0) != 0x80;
            let aligned = is_char_start(occ.start) && is_char_start(occ.end);
            if valid_utf8 && !aligned {
                // Admitted patterns are valid UTF-8 strings. A valid pattern cannot start or end
                // inside a character, so this would be a genuine defect.
                failures += 1;
                valid_alignment_failures += 1;
                checks += 1;
                continue;
            }
            if !aligned {
                // Byte-level slice that begins or ends inside a multi-byte character. The
                // source span is undefined, so the contract refuses it. Not a span check.
                unsupported_mid_character += 1;
                continue;
            }
            checks += 1;
            if valid_utf8 {
                valid_utf8_checks += 1;
            } else {
                byte_aligned_checks += 1;
            }
            let ok = span_control(src, &canon, occ.start, occ.end);
            if !ok {
                failures += 1;
                if valid_utf8 {
                    valid_utf8_failures += 1;
                } else {
                    byte_aligned_failures += 1;
                }
                if failed_examples.len() < 5 {
                    failed_examples
                        .push(json!({"source": src, "start": occ.start, "end": occ.end}));
                }
            }
        }
    }
    let value = json!({
        "sources": sources.len(),
        "patterns_tested": patterns_tested,
        "span_checks": checks,
        "span_failures": failures,
        "valid_utf8_pattern_span_checks": valid_utf8_checks,
        "valid_utf8_pattern_span_failures": valid_utf8_failures,
        "valid_utf8_pattern_alignment_failures": valid_alignment_failures,
        "byte_slice_aligned_checks": byte_aligned_checks,
        "byte_slice_aligned_failures": byte_aligned_failures,
        "byte_slice_unsupported_mid_character": unsupported_mid_character,
        "failed_examples": failed_examples,
        "control": "For every leftmost-longest match whose canonical boundaries are character starts: canonicalize(src[offsets[s]..offsets[e]]) must equal canonical[s..e]. A byte-level match with a boundary inside a character has no defined source span and is classified unsupported (directive section 19: reject, do not fabricate).",
    });
    (value, checks, failures)
}

#[derive(Clone, Copy, Debug)]
enum Fault {
    DropMatch,
    ShiftEndPlusOne,
    ShiftStartMinusOne,
    WrongIdentifier,
    DropSuffixOutput,
    ShortestInsteadOfLongest,
    StaleRemovedPattern,
}

impl Fault {
    fn name(self) -> &'static str {
        match self {
            Fault::DropMatch => "missing-terminal-output",
            Fault::ShiftEndPlusOne => "incorrect-exclusive-end",
            Fault::ShiftStartMinusOne => "incorrect-match-start",
            Fault::WrongIdentifier => "incorrect-identifier",
            Fault::DropSuffixOutput => "missing-suffix-output",
            Fault::ShortestInsteadOfLongest => "incorrect-overlap-arbitration",
            Fault::StaleRemovedPattern => "incorrect-deletion-suppression",
        }
    }
}

/// Returns the observed stream a faulty treatment would produce, or `None` when the fault
/// cannot be applied to this case.
fn faulty_stream(
    fault: Fault,
    case: &Case,
    expected_leftmost: &[Occ],
) -> Option<(Vec<Occ>, Vec<Occ>)> {
    let ov = overlapping(&case.patterns, &case.text);
    match fault {
        Fault::DropMatch => {
            if expected_leftmost.is_empty() {
                return None;
            }
            let mut observed = expected_leftmost.to_vec();
            observed.remove(0);
            Some((expected_leftmost.to_vec(), observed))
        }
        Fault::ShiftEndPlusOne => {
            if expected_leftmost.is_empty() {
                return None;
            }
            let mut observed = expected_leftmost.to_vec();
            observed[0].end += 1;
            Some((expected_leftmost.to_vec(), observed))
        }
        Fault::ShiftStartMinusOne => {
            let first = expected_leftmost.first()?;
            if first.start == 0 {
                return None;
            }
            let mut observed = expected_leftmost.to_vec();
            observed[0].start -= 1;
            Some((expected_leftmost.to_vec(), observed))
        }
        Fault::WrongIdentifier => {
            if expected_leftmost.is_empty() {
                return None;
            }
            let mut observed = expected_leftmost.to_vec();
            observed[0].id = observed[0].id.wrapping_add(1);
            Some((expected_leftmost.to_vec(), observed))
        }
        Fault::DropSuffixOutput => {
            // Drop one occurrence that shares its end with a longer occurrence (a suffix output).
            let idx = (0..ov.len()).find(|&i| {
                ov.iter()
                    .enumerate()
                    .any(|(j, o)| j != i && o.end == ov[i].end && o.start < ov[i].start)
            })?;
            let mut observed = ov.clone();
            observed.remove(idx);
            Some((ov, observed))
        }
        Fault::ShortestInsteadOfLongest => {
            let observed = leftmost_shortest(&case.patterns, &case.text);
            if observed == expected_leftmost {
                None
            } else {
                Some((expected_leftmost.to_vec(), observed))
            }
        }
        Fault::StaleRemovedPattern => {
            if case.patterns.len() < 2 {
                return None;
            }
            let without_last: Vec<Pattern> = case.patterns[..case.patterns.len() - 1].to_vec();
            let expected = leftmost_longest(&without_last, &case.text);
            let observed = expected_leftmost.to_vec();
            if observed == expected {
                None
            } else {
                Some((expected, observed))
            }
        }
    }
}

fn run_sensitivity() -> (Value, bool) {
    let faults = [
        Fault::DropMatch,
        Fault::ShiftEndPlusOne,
        Fault::ShiftStartMinusOne,
        Fault::WrongIdentifier,
        Fault::DropSuffixOutput,
        Fault::ShortestInsteadOfLongest,
        Fault::StaleRemovedPattern,
    ];
    let mut results = Vec::new();
    let mut all_detected = true;
    for fault in faults {
        let mut applicable = 0usize;
        let mut detected = 0usize;
        let mut undetected_seeds = Vec::new();
        for seed in 1..=SENSITIVITY_CASES {
            let case = random_case(seed);
            let expected_leftmost = leftmost_longest(&case.patterns, &case.text);
            if let Some((expected, observed)) = faulty_stream(fault, &case, &expected_leftmost) {
                applicable += 1;
                if first_difference(&expected, &observed).is_some() {
                    detected += 1;
                } else if undetected_seeds.len() < 5 {
                    undetected_seeds.push(seed);
                }
            }
        }
        let pass = applicable > 0 && detected == applicable;
        if !pass {
            all_detected = false;
        }
        results.push(json!({
            "fault": fault.name(),
            "applicable_cases": applicable,
            "detected": detected,
            "undetected_seeds": undetected_seeds,
            "pass": pass,
        }));
    }
    (
        json!({"cases_scanned_per_fault": SENSITIVITY_CASES, "faults": results, "all_detected": all_detected,
        "note": "Stream-level faults applied to the oracle's own outputs. Kernel-level faults (failure links, output links, arbitration in the automaton) are exercised in DA-02."}),
        all_detected,
    )
}

fn main() {
    let (fixtures_report, fixture_failures, fixture_comparisons) = run_fixtures();
    let (suite_report, suite_mismatches, suite_cases, v50_disagreements) = run_suite();
    let verification = json!({
        "schema": "dragonfly-oracle-verification-receipts/v01",
        "directive": "DRAGONFLY-I-DA-01-V01",
        "oracle": "experiments/dragonfly-aho-v01/oracle (dragonfly-oracle 0.1.0; no shared code with the kernel)",
        "references": {
            "daachorse_alex_pin": "0.4.1 (LeftmostLongest leftmost_find_iter; Standard find_overlapping_iter)",
            "daachorse_additional": "5.1.0 (LeftmostLongest leftmost_find_iter; informative only)"
        },
        "toolchain": "rustc 1.96.0",
        "fixtures": fixtures_report,
        "suite": suite_report,
        "fixture_comparisons": fixture_comparisons,
        "fixture_failures": fixture_failures,
        "suite_mismatch_cases": suite_mismatches,
        "pass": fixture_failures == 0 && suite_mismatches == 0,
    });
    write_json(
        "DRAGONFLY-ORACLE-VERIFICATION-RECEIPTS-V01.json",
        &verification,
    );

    let (offset_report, span_checks, span_failures) = run_offset_controls();
    let offsets = json!({
        "schema": "dragonfly-offset-controls/v01",
        "result": offset_report,
        "span_checks": span_checks,
        "span_failures": span_failures,
        "pass": span_failures == 0 && span_checks > 0,
    });
    write_json("DRAGONFLY-OFFSET-CONTROLS-V01.json", &offsets);

    let (sensitivity, all_detected) = run_sensitivity();
    let sensitivity_receipt = json!({
        "schema": "dragonfly-oracle-sensitivity/v01",
        "result": sensitivity,
        "pass": all_detected,
    });
    write_json(
        "DRAGONFLY-ORACLE-SENSITIVITY-V01.json",
        &sensitivity_receipt,
    );

    println!(
        "fixture failures={fixture_failures} comparisons={fixture_comparisons} suite_cases={suite_cases} suite_mismatches={suite_mismatches} daachorse050_informative_disagreements={v50_disagreements} span_checks={span_checks} span_failures={span_failures} sensitivity_all_detected={all_detected}"
    );
}
