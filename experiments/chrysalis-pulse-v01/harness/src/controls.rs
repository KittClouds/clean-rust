//! Instrument controls (PU-01). Each control states what it expects and what it observed, so a
//! control that passes for the wrong reason is visible in the receipt.

use crate::cell::{counters_consistent, fst_from_keys, prepare, run_timing, run_verify, Fault, Policy};
use crate::json::{arr, obj, s};
use crate::trace::{generate, Workload};
use incremental_fst::pulse::fail_next_rebuilds;
use incremental_fst::{FstChangeType, FstConfigOptions, IncrementalFstSet};

struct Check {
    id: &'static str,
    expected: String,
    observed: String,
    pass: bool,
}

impl Check {
    fn json(&self) -> String {
        obj(&[
            ("id", s(self.id)),
            ("expected", s(&self.expected)),
            ("observed", s(&self.observed)),
            ("pass", self.pass.to_string()),
        ])
    }
}

fn err<E: std::fmt::Debug>(error: E) -> String {
    format!("{error:?}")
}

/// Exactly 16 bytes: a one-letter prefix and 15 decimal digits.
fn key16(prefix: char, i: u64) -> Vec<u8> {
    format!("{prefix}{i:015}").into_bytes()
}

fn adds_boundary() -> Result<Vec<Check>, String> {
    let set = IncrementalFstSet::from_data(None, Some(FstConfigOptions::default())).map_err(err)?;
    for i in 0..9_999 {
        set.insert(key16('a', i)).map_err(err)?;
    }
    let lo = set.pulse_counters();
    set.insert(key16('a', 9_999)).map_err(err)?;
    let hi = set.pulse_counters();
    Ok(vec![
        Check {
            id: "C-ADD-LO",
            expected: "0 rebuild attempts after 9999 inserts (adds threshold 10000)".into(),
            observed: format!("attempts={}", lo.rebuild_attempts),
            pass: lo.rebuild_attempts == 0,
        },
        Check {
            id: "C-ADD-HI",
            expected: "1 attempt, trigger=adds, after the 10000th insert".into(),
            observed: format!(
                "attempts={} adds={} deletes={}",
                hi.rebuild_attempts, hi.trigger_adds, hi.trigger_deletes
            ),
            pass: hi.rebuild_attempts == 1 && hi.trigger_adds == 1 && hi.trigger_deletes == 0,
        },
    ])
}

fn deletes_boundary() -> Result<Vec<Check>, String> {
    let base: Vec<Vec<u8>> = (0..10_000).map(|i| key16('k', i)).collect();
    let set = IncrementalFstSet::from_data(Some(fst_from_keys(base)), Some(FstConfigOptions::default()))
        .map_err(err)?;
    for i in 0..2_999 {
        set.remove(&key16('k', i)).map_err(err)?;
    }
    let lo = set.pulse_counters();
    set.remove(&key16('k', 2_999)).map_err(err)?;
    let hi = set.pulse_counters();
    Ok(vec![
        Check {
            id: "C-DEL-LO",
            expected: "0 rebuild attempts after 2999 removals of a 10000-key base (ratio 0.2999 < 0.3)".into(),
            observed: format!("attempts={}", lo.rebuild_attempts),
            pass: lo.rebuild_attempts == 0,
        },
        Check {
            id: "C-DEL-HI",
            expected: "1 attempt, trigger=deletes, after the 3000th removal (ratio 0.3)".into(),
            observed: format!(
                "attempts={} adds={} deletes={}",
                hi.rebuild_attempts, hi.trigger_adds, hi.trigger_deletes
            ),
            pass: hi.rebuild_attempts == 1 && hi.trigger_deletes == 1 && hi.trigger_adds == 0,
        },
    ])
}

fn compaction_boundary() -> Result<Vec<Check>, String> {
    let set = IncrementalFstSet::from_data(None, Some(FstConfigOptions::default())).map_err(err)?;
    for i in 0..256 {
        set.insert(key16('c', i)).map_err(err)?;
    }
    let setup_len = set.pulse_stats().arena.len;
    for i in 0..128 {
        set.remove(&key16('c', i)).map_err(err)?;
    }
    let lo_len = set.pulse_stats().arena.len;
    let lo_compactions = set.pulse_counters().compactions;
    set.remove(&key16('c', 128)).map_err(err)?;
    let hi_stats = set.pulse_stats();
    let hi_compactions = set.pulse_counters().compactions;
    Ok(vec![
        Check {
            id: "C-CMP-SETUP",
            expected: "arena of 256 x 16-byte keys = 4096 bytes".into(),
            observed: format!("arena_len={setup_len}"),
            pass: setup_len == 4096,
        },
        Check {
            id: "C-CMP-LO",
            expected: "128 cancellations (2048 dead, not strictly more than half): no compaction".into(),
            observed: format!("compactions={lo_compactions} arena_len={lo_len}"),
            pass: lo_compactions == 0 && lo_len == 4096,
        },
        Check {
            id: "C-CMP-HI",
            expected: "129th cancellation (2064 dead of 4096): one compaction to 127 x 16 = 2032 bytes".into(),
            observed: format!("compactions={hi_compactions} arena_len={}", hi_stats.arena.len),
            pass: hi_compactions == 1 && hi_stats.arena.len == 2032,
        },
    ])
}

fn rebuild_failure() -> Result<Vec<Check>, String> {
    fail_next_rebuilds(0);
    let set = IncrementalFstSet::from_data(None, Some(FstConfigOptions::default())).map_err(err)?;
    for i in 0..9_999 {
        set.insert(key16('a', i)).map_err(err)?;
    }
    let victim = key16('a', 9_999);
    fail_next_rebuilds(2);
    let first = set.insert(&victim);
    let len_after_first = set.len().map_err(err)?;
    let contains_after_first = set.contains(&victim).map_err(err)?;
    let second = set.insert(&victim);
    let len_after_second = set.len().map_err(err)?;
    fail_next_rebuilds(0);
    let third = set.insert(&victim);
    let metrics = set.get_metrics().map_err(err)?;
    let pulse = set.pulse_counters();
    let len_final = set.len().map_err(err)?;
    let contains_final = set.contains(&victim).map_err(err)?;
    let third_is_rebuilt = matches!(&third, Ok(r) if r.change_type == FstChangeType::FstRebuilt);
    Ok(vec![
        Check {
            id: "C-FAIL-1",
            expected: "first injected failure: insert is Err, state rolled back (len 9999, key absent)".into(),
            observed: format!(
                "first_is_err={} len={} contains={}",
                first.is_err(),
                len_after_first,
                contains_after_first
            ),
            pass: first.is_err() && len_after_first == 9_999 && !contains_after_first,
        },
        Check {
            id: "C-FAIL-2",
            expected: "second write also fails while the rebuild is overdue (fail-closed)".into(),
            observed: format!("second_is_err={} len={}", second.is_err(), len_after_second),
            pass: second.is_err() && len_after_second == 9_999,
        },
        Check {
            id: "C-FAIL-RECOVER",
            expected: "third write succeeds with a rebuild; counters record 3 attempts, 2 failures, 1 rebuild".into(),
            observed: format!(
                "third_rebuilt={} len={} contains={} attempts={} failed={} rebuilds={}",
                third_is_rebuilt,
                len_final,
                contains_final,
                pulse.rebuild_attempts,
                metrics.failed_rebuilds,
                metrics.num_rebuilds
            ),
            pass: third_is_rebuilt
                && len_final == 10_000
                && contains_final
                && pulse.rebuild_attempts == 3
                && metrics.failed_rebuilds == 2
                && metrics.num_rebuilds == 1,
        },
    ])
}

fn proportional_boundary() -> Result<Vec<Check>, String> {
    let mut checks = Vec::new();
    for base in [50_000u64, 200_000u64] {
        let threshold = (base * 3 / 40).clamp(2_500, 20_000) as usize;
        let keys: Vec<Vec<u8>> = (0..base).map(|i| key16('k', i)).collect();
        let policy = Policy::named("P3").expect("P3 defined");
        let set = IncrementalFstSet::from_data(Some(fst_from_keys(keys)), Some(policy.options())).map_err(err)?;
        for j in 0..(threshold as u64 - 1) {
            set.insert(key16('m', j)).map_err(err)?;
        }
        let lo = set.pulse_counters();
        set.insert(key16('m', threshold as u64 - 1)).map_err(err)?;
        let hi = set.pulse_counters();
        let lo_id: &'static str = if base == 50_000 { "C-P3-LO-50000" } else { "C-P3-LO-200000" };
        let hi_id: &'static str = if base == 50_000 { "C-P3-HI-50000" } else { "C-P3-HI-200000" };
        checks.push(Check {
            id: lo_id,
            expected: format!("0 attempts after {} inserts (proportional threshold {threshold})", threshold - 1),
            observed: format!("attempts={}", lo.rebuild_attempts),
            pass: lo.rebuild_attempts == 0,
        });
        checks.push(Check {
            id: hi_id,
            expected: format!("1 attempt, trigger=adds, at insert {threshold}"),
            observed: format!("attempts={} adds={}", hi.rebuild_attempts, hi.trigger_adds),
            pass: hi.rebuild_attempts == 1 && hi.trigger_adds == 1,
        });
    }
    Ok(checks)
}

fn oracle_fault() -> Result<Vec<Check>, String> {
    let policy = Policy::named("P0").expect("P0 defined");
    let prep = prepare(Workload::W0, 1_000, 1);
    let clean = run_verify(&policy, &prep, Fault::None)?;
    let faulty = run_verify(&policy, &prep, Fault::OracleSkipsFirstInsert)?;
    Ok(vec![
        Check {
            id: "C-ORACLE-CLEAN",
            expected: "status ok with an honest oracle".into(),
            observed: format!("status={}", clean.status),
            pass: clean.status == "ok",
        },
        Check {
            id: "C-ORACLE-FAULT",
            expected: "status mismatch when the oracle is deliberately wrong".into(),
            observed: format!("status={} detail={}", faulty.status, faulty.detail),
            pass: faulty.status == "mismatch",
        },
    ])
}

fn counter_tamper() -> Result<Vec<Check>, String> {
    let policy = Policy::named("P0").expect("P0 defined");
    let prep = prepare(Workload::W0, 50_000, 1);
    let out = run_verify(&policy, &prep, Fault::None)?;
    let clean = counters_consistent(&out.metrics, &out.pulse);
    let mut tampered_metrics = out.metrics;
    tampered_metrics.num_rebuilds += 1;
    let a = counters_consistent(&tampered_metrics, &out.pulse);
    let mut tampered_pulse = out.pulse;
    tampered_pulse.rebuild_attempts += 1;
    let b = counters_consistent(&out.metrics, &tampered_pulse);
    let mut tampered_compactions = out.pulse;
    tampered_compactions.compactions += 1;
    let c = counters_consistent(&out.metrics, &tampered_compactions);
    Ok(vec![
        Check {
            id: "C-COUNTER-CLEAN",
            expected: "counters consistent on an honest run with rebuilds".into(),
            observed: format!("rebuilds={} consistent={}", out.metrics.num_rebuilds, clean.is_ok()),
            pass: clean.is_ok() && out.metrics.num_rebuilds > 0,
        },
        Check {
            id: "C-COUNTER-TAMPER",
            expected: "each tampered counter is detected".into(),
            observed: format!("rebuild_metric_detected={} attempt_detected={} compaction_detected={}", a.is_err(), b.is_err(), c.is_err()),
            pass: a.is_err() && b.is_err() && c.is_err(),
        },
    ])
}

fn trace_identity() -> Vec<Check> {
    let original = generate(Workload::W1, 2_000, 7);
    let h1 = original.sha256();
    let h_again = generate(Workload::W1, 2_000, 7).sha256();
    let mut dropped = original.clone();
    dropped.ops.remove(0);
    let h_drop = dropped.sha256();
    vec![
        Check {
            id: "C-TRACE-REPEAT",
            expected: "regenerating the same trace gives the same fingerprint".into(),
            observed: format!("equal={}", h1 == h_again),
            pass: h1 == h_again,
        },
        Check {
            id: "C-TRACE-DROP",
            expected: "dropping one operation changes the fingerprint".into(),
            observed: format!("changed={}", h1 != h_drop),
            pass: h1 != h_drop,
        },
    ]
}

fn determinism() -> Result<Vec<Check>, String> {
    let policy = Policy::named("P0").expect("P0 defined");
    let prep = prepare(Workload::W2, 2_000, 1);
    let a = run_verify(&policy, &prep, Fault::None)?;
    let b = run_verify(&policy, &prep, Fault::None)?;
    let t = run_timing(&policy, &prep)?;
    let same_verify = a.span_moves == b.span_moves
        && a.metrics.num_rebuilds == b.metrics.num_rebuilds
        && a.metrics.logical_mutations == b.metrics.logical_mutations
        && a.metrics.base_lookups == b.metrics.base_lookups
        && a.metrics.cancelled_entries == b.metrics.cancelled_entries
        && a.metrics.noop_mutations == b.metrics.noop_mutations
        && a.final_len == b.final_len;
    let same_timing = t.metrics.num_rebuilds == a.metrics.num_rebuilds
        && t.metrics.logical_mutations == a.metrics.logical_mutations
        && t.metrics.base_lookups == a.metrics.base_lookups
        && t.metrics.cancelled_entries == a.metrics.cancelled_entries
        && t.metrics.noop_mutations == a.metrics.noop_mutations
        && t.metrics.compactions == a.metrics.compactions
        && t.final_len == a.final_len;
    Ok(vec![
        Check {
            id: "C-DET-REPLAY",
            expected: "two verify passes on the same trace give identical counters and proxies".into(),
            observed: format!("equal={same_verify} status={}/{}", a.status, b.status),
            pass: same_verify && a.status == "ok" && b.status == "ok",
        },
        Check {
            id: "C-DET-PASSES",
            expected: "timing pass counters equal verify pass counters (no oracle influence)".into(),
            observed: format!("equal={same_timing}"),
            pass: same_timing,
        },
    ])
}

/// Exact versus `f32` classification of `tombstones / persisted_len >= 0.3`, the production
/// deletes test. Scans every `n` up to `n_max`, at the two integer counts adjacent to the
/// threshold.
fn f32_boundary(n_max: u64) -> String {
    let threshold = 0.3f32;
    let mut first: Option<(u64, u64, bool, bool)> = None;
    let mut count = 0u64;
    for n in 1..=n_max {
        // Largest t with t/n < 0.3, and smallest t with t/n >= 0.3.
        let below = (3 * n - 1) / 10;
        let at_or_above = (3 * n + 9) / 10;
        for t in [below, at_or_above] {
            let exact = 10 * t >= 3 * n;
            let f = (t as f32 / n as f32) >= threshold;
            if exact != f {
                count += 1;
                if first.is_none() {
                    first = Some((n, t, exact, f));
                }
            }
        }
    }
    let first_json = match first {
        Some((n, t, exact, f)) => obj(&[
            ("n", n.to_string()),
            ("t", t.to_string()),
            ("exact", exact.to_string()),
            ("f32", f.to_string()),
        ]),
        None => "null".to_string(),
    };
    obj(&[
        ("scanned_n_max", n_max.to_string()),
        ("mismatch_count", count.to_string()),
        ("first_mismatch", first_json),
    ])
}

/// The smallest `n` at which the exact and `f32` classifications disagree, if any `n <= n_max`.
fn f32_first_mismatch(n_max: u64) -> Option<u64> {
    let threshold = 0.3f32;
    for n in 1..=n_max {
        let below = (3 * n - 1) / 10;
        let at_or_above = (3 * n + 9) / 10;
        for t in [below, at_or_above] {
            let exact = 10 * t >= 3 * n;
            let f = (t as f32 / n as f32) >= threshold;
            if exact != f {
                return Some(n);
            }
        }
    }
    None
}

pub fn run_all() -> Result<String, String> {
    fail_next_rebuilds(0);
    let mut checks: Vec<Check> = Vec::new();
    checks.extend(adds_boundary()?);
    checks.extend(deletes_boundary()?);
    checks.extend(compaction_boundary()?);
    checks.extend(rebuild_failure()?);
    checks.extend(proportional_boundary()?);
    checks.extend(oracle_fault()?);
    checks.extend(counter_tamper()?);
    checks.extend(trace_identity());
    checks.extend(determinism()?);
    fail_next_rebuilds(0);

    // C-F32. The first run of this control used the expectation "first disagreement in
    // [3.3e7, 3.4e7]" and FAILED (observed 16,777,217). That expectation was wrong: the
    // boundary is the f32 integer-exactness limit 2^24. The expectation below is the corrected
    // one, recorded as a post-hoc correction in PULSE-TRIGGER-SEMANTICS-V01.md section 8.
    let f32_scan = f32_boundary(40_000_000);
    let f32_first_n = f32_first_mismatch(40_000_000);
    let limit: u64 = 1 << 24;
    let f32_pass = matches!(f32_first_n, Some(n) if n == limit + 1);
    checks.push(Check {
        id: "C-F32",
        expected: "no exact-vs-f32 disagreement below 2^24; first at n = 16,777,217 (corrected expectation)".into(),
        observed: format!("first_n={:?}", f32_first_n),
        pass: f32_pass,
    });

    let passed = checks.iter().filter(|c| c.pass).count();
    let total = checks.len();
    let items: Vec<String> = checks.iter().map(Check::json).collect();
    Ok(obj(&[
        ("campaign", s(crate::cell::CAMPAIGN)),
        ("controls_total", total.to_string()),
        ("controls_passed", passed.to_string()),
        ("controls", arr(&items)),
        ("f32_scan", f32_scan),
    ]))
}
