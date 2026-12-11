//! One measurement cell: a policy, a workload, a base size and a seed.
//!
//! Two passes replay the same pre-generated trace:
//! - `timing`: no oracle and no per-operation stats calls. Records per-operation latency.
//! - `verify`: a `BTreeSet` oracle checks every result, and counts deterministic work proxies.
//!
//! The passes are separate processes at the driver level, so the timing pass is not slowed by
//! verification and its peak working set is not inflated by the oracle.

use crate::json::{arr, obj, opt, s};
use crate::keys::key_bytes;
use crate::trace::{generate, Trace, Workload, OP_CONTAINS, OP_INSERT, OP_REMOVE};
use incremental_fst::fst::SetBuilder;
use incremental_fst::pulse::{PulseCounters, PulseStats};
use incremental_fst::{FstChangeType, FstConfigOptions, FstMetricsSnapshot, IncrementalFstSet};
use std::collections::BTreeSet;
use std::hint::black_box;
use std::time::Instant;

pub const CAMPAIGN: &str = "LEXICON-CHRYSALIS-PULSE-V01";

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Adds {
    Fixed(usize),
    Proportional {
        num: usize,
        den: usize,
        min: usize,
        max: usize,
    },
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Compaction {
    pub min_bytes: usize,
    pub dead_num: usize,
    pub dead_den: usize,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Policy {
    pub id: String,
    pub adds: Adds,
    pub dels: f32,
    /// `None` means the production rule (4096 bytes, strictly more than half dead).
    pub compaction: Option<Compaction>,
}

impl Policy {
    /// The screening policies from `PULSE-EXECUTION-MANIFEST-V01.json`.
    pub fn named(id: &str) -> Option<Policy> {
        let adds = match id {
            "P0" => Adds::Fixed(10_000),
            "P1" => Adds::Fixed(2_500),
            "P2" => Adds::Fixed(20_000),
            "P3" => Adds::Proportional {
                num: 3,
                den: 40,
                min: 2_500,
                max: 20_000,
            },
            _ => return None,
        };
        Some(Policy {
            id: id.to_string(),
            adds,
            dels: 0.30,
            compaction: None,
        })
    }

    pub fn options(&self) -> FstConfigOptions {
        let mut options = FstConfigOptions::default();
        match self.adds {
            Adds::Fixed(count) => options.rebuild_threshold_adds_count = Some(count),
            Adds::Proportional { num, den, min, max } => {
                options = options.with_pulse_proportional_adds(num, den, min, max);
            }
        }
        options.rebuild_threshold_dels_ratio = Some(self.dels);
        if let Some(c) = self.compaction {
            options = options.with_pulse_compaction(c.min_bytes, c.dead_num, c.dead_den);
        }
        options
    }

    pub fn json(&self) -> String {
        let adds = match self.adds {
            Adds::Fixed(count) => obj(&[("kind", s("fixed")), ("count", count.to_string())]),
            Adds::Proportional { num, den, min, max } => obj(&[
                ("kind", s("proportional")),
                ("num", num.to_string()),
                ("den", den.to_string()),
                ("min", min.to_string()),
                ("max", max.to_string()),
            ]),
        };
        let compaction = match self.compaction {
            None => s("production"),
            Some(c) => obj(&[
                ("min_bytes", c.min_bytes.to_string()),
                ("dead_num", c.dead_num.to_string()),
                ("dead_den", c.dead_den.to_string()),
            ]),
        };
        obj(&[
            ("id", s(&self.id)),
            ("adds", adds),
            ("dels_ratio", format!("{}", self.dels)),
            ("compaction", compaction),
        ])
    }
}

/// Builds an FST from keys in any order. Sorts and deduplicates first.
pub fn fst_from_keys(mut keys: Vec<Vec<u8>>) -> Vec<u8> {
    keys.sort();
    keys.dedup();
    let mut builder = SetBuilder::memory();
    for key in &keys {
        builder.insert(key).expect("sorted unique keys");
    }
    builder.into_inner().expect("in-memory fst build")
}

pub struct Prepared {
    pub trace: Trace,
    pub universe: Vec<Vec<u8>>,
    pub base_fst: Vec<u8>,
}

pub fn prepare(workload: Workload, base: u64, seed: u64) -> Prepared {
    let trace = generate(workload, base, seed);
    let universe: Vec<Vec<u8>> = (0..trace.universe()).map(|i| key_bytes(seed, i)).collect();
    let base_fst = fst_from_keys(universe[..base as usize].to_vec());
    Prepared {
        trace,
        universe,
        base_fst,
    }
}

fn err<E: std::fmt::Debug>(error: E) -> String {
    format!("{error:?}")
}

fn build_set(policy: &Policy, prep: &Prepared) -> Result<IncrementalFstSet, String> {
    IncrementalFstSet::from_data(Some(prep.base_fst.clone()), Some(policy.options())).map_err(err)
}

pub fn metrics_json(m: &FstMetricsSnapshot) -> String {
    obj(&[
        ("num_rebuilds", m.num_rebuilds.to_string()),
        (
            "persisted_keys_at_rebuild_sum",
            m.persisted_keys_at_rebuild_sum.to_string(),
        ),
        (
            "add_buffer_items_at_rebuild_sum",
            m.add_buffer_items_at_rebuild_sum.to_string(),
        ),
        (
            "del_buffer_items_at_rebuild_sum",
            m.del_buffer_items_at_rebuild_sum.to_string(),
        ),
        ("failed_rebuilds", m.failed_rebuilds.to_string()),
        ("logical_mutations", m.logical_mutations.to_string()),
        ("noop_mutations", m.noop_mutations.to_string()),
        ("cancelled_entries", m.cancelled_entries.to_string()),
        ("base_lookups", m.base_lookups.to_string()),
        ("compactions", m.compactions.to_string()),
        ("rebuild_duration_micros_sum", m.rebuild_duration_micros_sum.to_string()),
    ])
}

pub fn pulse_json(p: &PulseCounters) -> String {
    obj(&[
        ("rebuild_attempts", p.rebuild_attempts.to_string()),
        ("trigger_forced", p.trigger_forced.to_string()),
        ("trigger_adds", p.trigger_adds.to_string()),
        ("trigger_deletes", p.trigger_deletes.to_string()),
        ("trigger_overdue", p.trigger_overdue.to_string()),
        ("compactions", p.compactions.to_string()),
        ("compact_bytes_copied", p.compact_bytes_copied.to_string()),
        ("compact_bytes_reclaimed", p.compact_bytes_reclaimed.to_string()),
    ])
}

pub fn stats_json(st: &PulseStats) -> String {
    obj(&[
        ("persisted_keys", st.persisted_keys.to_string()),
        ("persisted_bytes", st.persisted_bytes.to_string()),
        ("buffer_live", st.buffer_live.to_string()),
        ("buffer_raw", st.buffer_raw.to_string()),
        ("arena_len", st.arena.len.to_string()),
        ("arena_referenced", st.arena.referenced.to_string()),
        ("arena_data_capacity", st.arena.data_capacity.to_string()),
        ("arena_span_count", st.arena.span_count.to_string()),
        ("arena_span_capacity", st.arena.span_capacity.to_string()),
        ("generation", st.generation.to_string()),
        ("revision", st.revision.to_string()),
        ("rebuild_overdue", st.rebuild_overdue.to_string()),
        ("buffer_touched", st.buffer_touched.to_string()),
    ])
}

/// Cross-checks the instrument's counters against the engine's own metrics. Every rebuild
/// attempt either completes or fails, and every compaction is counted in both places.
pub fn counters_consistent(m: &FstMetricsSnapshot, p: &PulseCounters) -> Result<(), String> {
    let attempts = m.num_rebuilds + m.failed_rebuilds;
    if p.rebuild_attempts != attempts {
        return Err(format!(
            "rebuild_attempts {} != num_rebuilds + failed_rebuilds {}",
            p.rebuild_attempts, attempts
        ));
    }
    if p.compactions != m.compactions {
        return Err(format!(
            "pulse compactions {} != metrics compactions {}",
            p.compactions, m.compactions
        ));
    }
    Ok(())
}

pub fn percentile(sorted: &[u64], q: f64) -> u64 {
    if sorted.is_empty() {
        return 0;
    }
    let rank = ((q * sorted.len() as f64).ceil() as usize).clamp(1, sorted.len());
    sorted[rank - 1]
}

pub struct TimingOutcome {
    pub total_ns: u128,
    pub p50_ns: u64,
    pub p99_ns: u64,
    pub p999_ns: u64,
    pub max_ns: u64,
    pub metrics: FstMetricsSnapshot,
    pub pulse: PulseCounters,
    pub stats: PulseStats,
    pub final_len: usize,
}

pub fn run_timing(policy: &Policy, prep: &Prepared) -> Result<TimingOutcome, String> {
    let set = build_set(policy, prep)?;
    let mut latencies: Vec<u64> = Vec::with_capacity(prep.trace.ops.len());
    let started = Instant::now();
    for op in &prep.trace.ops {
        let key = &prep.universe[op.index as usize];
        let t0 = Instant::now();
        match op.kind {
            OP_INSERT => {
                black_box(set.insert(key).map_err(err)?);
            }
            OP_REMOVE => {
                black_box(set.remove(key).map_err(err)?);
            }
            _ => {
                black_box(set.contains(key).map_err(err)?);
            }
        }
        latencies.push(t0.elapsed().as_nanos() as u64);
    }
    let total_ns = started.elapsed().as_nanos();
    let final_len = set.len().map_err(err)?;
    latencies.sort_unstable();
    Ok(TimingOutcome {
        total_ns,
        p50_ns: percentile(&latencies, 0.50),
        p99_ns: percentile(&latencies, 0.99),
        p999_ns: percentile(&latencies, 0.999),
        max_ns: latencies.last().copied().unwrap_or(0),
        metrics: set.get_metrics().map_err(err)?,
        pulse: set.pulse_counters(),
        stats: set.pulse_stats(),
        final_len,
    })
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Fault {
    None,
    /// Control only: the oracle forgets its first insert. The harness must report a mismatch.
    OracleSkipsFirstInsert,
}

pub struct VerifyOutcome {
    pub status: &'static str,
    pub detail: String,
    pub checkpoints: usize,
    /// One engine-state record per checkpoint, rendered as JSON.
    pub lifecycle: Vec<String>,
    /// Deterministic proxy for span-record movement: buffer records present before each applied
    /// mutation, summed. An insert into the sorted span vector moves on the order of this many
    /// records.
    pub span_moves: u128,
    pub metrics: FstMetricsSnapshot,
    pub pulse: PulseCounters,
    pub stats: PulseStats,
    pub final_len: usize,
}

fn full_check(set: &IncrementalFstSet, oracle: &BTreeSet<Vec<u8>>) -> Result<Option<String>, String> {
    let live = set.len().map_err(err)?;
    if live != oracle.len() {
        return Ok(Some(format!("len {live} != oracle {}", oracle.len())));
    }
    let got: Vec<Vec<u8>> = set.stream().map_err(err)?.collect();
    let want: Vec<Vec<u8>> = oracle.iter().cloned().collect();
    if got != want {
        return Ok(Some("stream differs from oracle".to_string()));
    }
    Ok(None)
}

/// Engine state after `ops_done` operations, taken at a verified checkpoint.
fn checkpoint_record(ops_done: usize, set: &IncrementalFstSet) -> String {
    let metrics = set.get_metrics().expect("metrics snapshot");
    obj(&[
        ("ops_done", ops_done.to_string()),
        ("metrics", metrics_json(&metrics)),
        ("pulse", pulse_json(&set.pulse_counters())),
        ("stats", stats_json(&set.pulse_stats())),
    ])
}

pub fn run_verify(policy: &Policy, prep: &Prepared, fault: Fault) -> Result<VerifyOutcome, String> {
    let set = build_set(policy, prep)?;
    let mut oracle: BTreeSet<Vec<u8>> = prep.universe[..prep.trace.base as usize]
        .iter()
        .cloned()
        .collect();
    let ops = &prep.trace.ops;
    let every = (ops.len() / 10).max(1);
    let mut skip_oracle_insert = fault == Fault::OracleSkipsFirstInsert;
    let mut span_moves: u128 = 0;
    let mut checkpoints = 0usize;
    let mut lifecycle: Vec<String> = Vec::new();
    let mut status: &'static str = "ok";
    let mut detail = String::new();

    'ops: for (step, op) in ops.iter().enumerate() {
        let key = &prep.universe[op.index as usize];
        let present = oracle.contains(key);
        match op.kind {
            OP_INSERT => {
                if !present {
                    span_moves += set.pulse_stats().buffer_raw as u128;
                }
                let change = set.insert(key).map_err(err)?.change_type;
                let ok = if present {
                    change == FstChangeType::NoChange
                } else {
                    change != FstChangeType::NoChange
                };
                if !ok {
                    status = "mismatch";
                    detail = format!("step {step}: insert returned {change:?}, oracle present={present}");
                    break 'ops;
                }
                if !present {
                    if skip_oracle_insert {
                        skip_oracle_insert = false;
                    } else {
                        oracle.insert(key.clone());
                    }
                }
            }
            OP_REMOVE => {
                if present {
                    span_moves += set.pulse_stats().buffer_raw as u128;
                }
                let change = set.remove(key).map_err(err)?.change_type;
                let ok = if present {
                    change != FstChangeType::NoChange
                } else {
                    change == FstChangeType::NoChange
                };
                if !ok {
                    status = "mismatch";
                    detail = format!("step {step}: remove returned {change:?}, oracle present={present}");
                    break 'ops;
                }
                if present {
                    oracle.remove(key);
                }
            }
            _ => {
                let got = set.contains(key).map_err(err)?;
                if got != present {
                    status = "mismatch";
                    detail = format!("step {step}: contains={got}, oracle present={present}");
                    break 'ops;
                }
            }
        }
        if (step + 1) % every == 0 {
            checkpoints += 1;
            if let Some(msg) = full_check(&set, &oracle)? {
                status = "mismatch";
                detail = format!("step {step}: {msg}");
                break 'ops;
            }
            lifecycle.push(checkpoint_record(step + 1, &set));
        }
    }
    if status == "ok" {
        checkpoints += 1;
        if let Some(msg) = full_check(&set, &oracle)? {
            status = "mismatch";
            detail = format!("final: {msg}");
        }
    }
    let metrics = set.get_metrics().map_err(err)?;
    let pulse = set.pulse_counters();
    if status == "ok" {
        if let Err(msg) = counters_consistent(&metrics, &pulse) {
            status = "counter_inconsistent";
            detail = msg;
        }
    }
    Ok(VerifyOutcome {
        status,
        detail,
        checkpoints,
        lifecycle,
        span_moves,
        metrics,
        pulse,
        stats: set.pulse_stats(),
        final_len: set.len().map_err(err)?,
    })
}

/// Renders one cell record as a JSON line. Both passes use the same header fields.
pub fn timing_record(policy: &Policy, prep: &Prepared, out: &TimingOutcome) -> String {
    let t = &prep.trace;
    obj(&[
        ("campaign", s(CAMPAIGN)),
        ("container", s("set")),
        ("pass", s("timing")),
        ("status", s("ok")),
        ("policy", policy.json()),
        ("workload", s(t.workload.name())),
        ("base", t.base.to_string()),
        ("seed", t.seed.to_string()),
        ("ops", t.ops.len().to_string()),
        ("trace_sha256", s(&t.sha256())),
        ("final_len", out.final_len.to_string()),
        ("latency_ns", obj(&[
            ("p50", out.p50_ns.to_string()),
            ("p99", out.p99_ns.to_string()),
            ("p999", out.p999_ns.to_string()),
            ("max", out.max_ns.to_string()),
        ])),
        ("total_ns", out.total_ns.to_string()),
        ("metrics", metrics_json(&out.metrics)),
        ("pulse", pulse_json(&out.pulse)),
        ("stats", stats_json(&out.stats)),
    ])
}

pub fn verify_record(policy: &Policy, prep: &Prepared, out: &VerifyOutcome, fault: Fault) -> String {
    let t = &prep.trace;
    let rebuild_keys_merged = out.metrics.persisted_keys_at_rebuild_sum
        + out.metrics.add_buffer_items_at_rebuild_sum
        + out.metrics.del_buffer_items_at_rebuild_sum;
    obj(&[
        ("campaign", s(CAMPAIGN)),
        ("container", s("set")),
        ("pass", s("verify")),
        ("fault", s(match fault {
            Fault::None => "none",
            Fault::OracleSkipsFirstInsert => "oracle_skips_first_insert",
        })),
        ("status", s(out.status)),
        ("detail", s(&out.detail)),
        ("policy", policy.json()),
        ("workload", s(t.workload.name())),
        ("base", t.base.to_string()),
        ("seed", t.seed.to_string()),
        ("ops", t.ops.len().to_string()),
        ("trace_sha256", s(&t.sha256())),
        ("checkpoints", out.checkpoints.to_string()),
        ("final_len", out.final_len.to_string()),
        ("proxies", obj(&[
            ("span_moves", out.span_moves.to_string()),
            ("rebuild_keys_merged", rebuild_keys_merged.to_string()),
            ("rebuilds", out.metrics.num_rebuilds.to_string()),
            ("base_lookups", out.metrics.base_lookups.to_string()),
            ("noop_mutations", out.metrics.noop_mutations.to_string()),
            ("cancelled_entries", out.metrics.cancelled_entries.to_string()),
            ("compactions", out.metrics.compactions.to_string()),
            ("max_buffer_raw_hint", opt(Some(out.stats.buffer_raw))),
        ])),
        ("metrics", metrics_json(&out.metrics)),
        ("pulse", pulse_json(&out.pulse)),
        ("stats", stats_json(&out.stats)),
    ])
}

pub fn records_array(items: &[String]) -> String {
    arr(items)
}
