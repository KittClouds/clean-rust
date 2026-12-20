pub mod disposable_pipe;

use serde::{Deserialize, Serialize};
use serde_json::Value;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ComparableHit {
    pub canonical_symbol_id: String,
    pub path: String,
    pub start_byte: u64,
    pub end_byte: u64,
    pub score_bits: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ParityVerdict {
    pub exact_match: bool,
    pub failure_reason: Option<String>,
}

/// Strict Stage 11-06 parity comparator checking:
/// 1. Non-empty result requirement (when baseline is non-empty)
/// 2. Exact hit count and rank order
/// 3. Exact `canonical_symbol_id`
/// 4. Exact `(path, start_byte, end_byte)` witness span
/// 5. Exact score bit pattern (`f64::to_bits`)
pub fn compare_search_results_strict(
    baseline: &[ComparableHit],
    candidate: &[ComparableHit],
) -> ParityVerdict {
    if baseline.is_empty() && candidate.is_empty() {
        return ParityVerdict {
            exact_match: false,
            failure_reason: Some("empty_answer_rejected: comparator refuses vacuous empty parity".into()),
        };
    }
    if baseline.len() != candidate.len() {
        return ParityVerdict {
            exact_match: false,
            failure_reason: Some(format!(
                "length_mismatch: baseline={} candidate={}",
                baseline.len(),
                candidate.len()
            )),
        };
    }
    for (idx, (b, c)) in baseline.iter().zip(candidate.iter()).enumerate() {
        if b.canonical_symbol_id != c.canonical_symbol_id {
            return ParityVerdict {
                exact_match: false,
                failure_reason: Some(format!(
                    "symbol_id_or_rank_mismatch at rank {idx}: expected {} got {}",
                    b.canonical_symbol_id, c.canonical_symbol_id
                )),
            };
        }
        if b.path != c.path || b.start_byte != c.start_byte || b.end_byte != c.end_byte {
            return ParityVerdict {
                exact_match: false,
                failure_reason: Some(format!(
                    "stale_span_mismatch at rank {idx}: expected {}:{}..{} got {}:{}..{}",
                    b.path, b.start_byte, b.end_byte, c.path, c.start_byte, c.end_byte
                )),
            };
        }
        if b.score_bits != c.score_bits {
            return ParityVerdict {
                exact_match: false,
                failure_reason: Some(format!(
                    "score_bit_drift at rank {idx}: expected 0x{:016x} got 0x{:016x}",
                    b.score_bits, c.score_bits
                )),
            };
        }
    }
    ParityVerdict {
        exact_match: true,
        failure_reason: None,
    }
}

pub fn extract_comparable_hits(resp: &Value) -> Vec<ComparableHit> {
    resp["results"]
        .as_array()
        .map(|arr| {
            arr.iter()
                .map(|r| ComparableHit {
                    canonical_symbol_id: r["canonical_symbol_id"].as_str().unwrap_or("").to_owned(),
                    path: r["path"].as_str().unwrap_or("").to_owned(),
                    start_byte: r["start_byte"].as_u64().unwrap_or(0),
                    end_byte: r["end_byte"].as_u64().unwrap_or(0),
                    score_bits: r["score"].as_f64().unwrap_or(0.0).to_bits(),
                })
                .collect()
        })
        .unwrap_or_default()
}

/// Validates that the strict comparator catches all 5 required injected faults!
pub fn run_comparator_fault_injection(baseline: &[ComparableHit]) -> Value {
    let exact = compare_search_results_strict(baseline, baseline);

    // Fault 1: Deliberately wrong symbol ID
    let mut wrong_id = baseline.to_vec();
    if let Some(first) = wrong_id.first_mut() {
        first.canonical_symbol_id = "deadbeefcafebabe".into();
    }
    let f1 = compare_search_results_strict(baseline, &wrong_id);

    // Fault 2: Empty answer
    let f2 = compare_search_results_strict(baseline, &[]);
    let f2_vacuous = compare_search_results_strict(&[], &[]);

    // Fault 3: Reordered rank
    let mut reordered = baseline.to_vec();
    if reordered.len() >= 2 {
        reordered.swap(0, 1);
    } else if let Some(first) = reordered.first_mut() {
        first.canonical_symbol_id.push_str("_swapped");
    }
    let f3 = compare_search_results_strict(baseline, &reordered);

    // Fault 4: Altered score bit (1 ULP flip!)
    let mut altered_bit = baseline.to_vec();
    if let Some(first) = altered_bit.first_mut() {
        first.score_bits ^= 1;
    }
    let f4 = compare_search_results_strict(baseline, &altered_bit);

    // Fault 5: Stale byte span
    let mut stale_span = baseline.to_vec();
    if let Some(first) = stale_span.first_mut() {
        first.start_byte = first.start_byte.saturating_add(4);
    }
    let f5 = compare_search_results_strict(baseline, &stale_span);

    let all_caught = exact.exact_match
        && !f1.exact_match
        && !f2.exact_match
        && !f2_vacuous.exact_match
        && !f3.exact_match
        && !f4.exact_match
        && !f5.exact_match;

    serde_json::json!({
        "all_5_injected_faults_caught": all_caught,
        "clean_self_match": exact,
        "fault_1_wrong_id": f1,
        "fault_2_empty_answer": f2,
        "fault_2b_vacuous_empty": f2_vacuous,
        "fault_3_reordered_rank": f3,
        "fault_4_altered_score_bit": f4,
        "fault_5_stale_span": f5,
    })
}

pub fn percentile_ms(samples: &mut [f64], p: f64) -> f64 {
    if samples.is_empty() {
        return 0.0;
    }
    samples.sort_by(|a, b| a.total_cmp(b));
    let idx = ((samples.len() as f64 - 1.0) * p).round() as usize;
    samples[idx.min(samples.len() - 1)]
}
