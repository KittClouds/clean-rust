//! GEN-V4-SCALE-O-SEL-1 timing and parity harness (derived from `s1c_timing`).
//!
//! Adds to the S1c harness:
//!   * counting pass: `inventory_fnv64` / `inventory_len` (complete ranked inventory through the
//!     accessor `v3_inventory_into`) and `certificate_fnv64` (competitive certificate, Debug form).
//!   * observation pass: `observation_us` times only the accessor `v3_inventory_into`, after an
//!     untimed acquisition; it is reported separately from acquisition time.
//! Build label is supplied by the environment variable `OSEL_BUILD_LABEL` (the driver sets it).
//! Usage and environment as `s1c_timing`.

//! GEN-V4-SCALE-S1c decomposition metrology harness (titled R23, S01, LONGPROSE and SCALE regimes).
//!
//! Input identity, corpora, queries, arms, capacities, scoring profile and delivery budget are those
//! of the S1b harness (`s1b_timing`). Differences from S1b:
//!   * One process is one repeat of `S1C_SWEEPS` sweeps (default 5) over the five arms. Process-level
//!     repeats are issued by the driver with rotated build order; `S1C_ROT` rotates the arm order
//!     within the process.
//!   * Build `s1c_timers` (C1) adds v3_build_pool sub-boundaries and per-group-class traversal time.
//!     The clock is read once per query group and at the v3_build_pool sub-boundaries, never per posting
//!     and never per minimum-df call.
//!   * Build `s1c_counters` (C2) records the eligibility and traversal decomposition counters in the
//!     counting pass. It adds no clock reads.
//!
//! Usage:
//!   s1c_timing r23 <out.json>
//!   s1c_timing s01 <out.json>
//!   s1c_timing longprose <out.json>
//!   s1c_timing scale <regime> <seed> <ndocs> <out.json>
//! Environment: S1C_REPEATS (default 1), S1C_SWEEPS (default 5), S1C_ROT (arm-order rotation, default 0).

use std::fs;
use std::hint::black_box;
use std::io::Read;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{bail, Context, Result};
use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff, V3Config,
};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

const ROOT: &str = r"C:\code land\clean-rust";
const R23_CORPUS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_CORPUS_V01.json";
const S01_CORPUS: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json";
const S01_QUERIES: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_queries.json";
const LP_SECTIONS: &str = r"experiments\genesis-gen-04\gen-engine\fob-v4\bench-dev\LONGPROSE_DEV_V01_SECTIONS.json";
const LP_SMOKE: &str = r"experiments\genesis-gen-04\gen-engine\fob-v4\bench-dev\LONGPROSE_DEV_V01_SMOKE_QUERIES.json";
const R23_QUESTIONS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\questions_v02\QUESTION_SET_R23_FROZEN.json";
const CANDIDATE_LIMIT: usize = 150;

fn sha256_file(path: &std::path::Path) -> Result<(u64, String)> {
    let mut file =
        fs::File::open(path).with_context(|| format!("open identity file {}", path.display()))?;
    let bytes = file.metadata()?.len();
    let mut hash = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hash.update(&buf[..n]);
    }
    Ok((bytes, format!("{:x}", hash.finalize())))
}

fn build_identity() -> Result<Value> {
    let executable = std::env::current_exe().context("resolve timing executable")?;
    let (executable_bytes, executable_sha256) = sha256_file(&executable)?;
    Ok(json!({
        "package": env!("CARGO_PKG_NAME"),
        "package_version": env!("CARGO_PKG_VERSION"),
        "executable_path": executable.to_string_lossy().into_owned(),
        "executable_bytes": executable_bytes,
        "executable_sha256": executable_sha256,
        "manifest_sha256": env!("PHOENIX_BUILD_MANIFEST_SHA256"),
        "lockfile_sha256": env!("PHOENIX_BUILD_LOCKFILE_SHA256"),
        "source_tree_sha256": env!("PHOENIX_BUILD_SOURCE_TREE_SHA256"),
        "source_file_count": env!("PHOENIX_BUILD_SOURCE_FILE_COUNT").parse::<usize>()?,
        "target_arch": std::env::consts::ARCH,
        "target_os": std::env::consts::OS,
        "debug_assertions": cfg!(debug_assertions),
    }))
}

fn env_usize(name: &str, default: usize) -> usize {
    std::env::var(name).ok().and_then(|v| v.parse().ok()).unwrap_or(default)
}
fn repeats() -> usize {
    env_usize("S1C_REPEATS", 1)
}
fn sweeps() -> usize {
    env_usize("S1C_SWEEPS", 5)
}
fn rot() -> usize {
    env_usize("S1C_ROT", 0)
}

const ARMS: [&str; 5] = ["A0_V3-A_K_R10", "A1_V3-AB_K_R24", "A2_exhaustive", "A3_competitive_k10", "A4_competitive_k24"];
/// S1b acquisition stages (mark intervals), unchanged labels.
const STAGES: [&str; 7] = [
    "prefix_parse_and_groups",
    "posting_traversal_and_winner_accumulation",
    "eligibility_and_candidate_construction",
    "structural_scoring_bound_and_competition",
    "acquisition_sort",
    "structural_finish_and_ordering",
    "flush_and_tail",
];
/// S1c eligibility parts; they partition the S1b eligibility stage exactly (identity checked per sample).
const ELIG_PARTS: [&str; 6] = [
    "elig_entry_gap",
    "elig_scan_incl_mindf_and_candidate_construction",
    "elig_pre_scoring_sort",
    "elig_inventory_and_prerank",
    "elig_cap_and_depth_truncation",
    "elig_post_pool_intent_and_revmax",
];
/// S1c traversal parts; the first four are group-class intervals, the last is the loop residual.
const TRAV_PARTS: [&str; 5] = [
    "trav_group_class_empty",
    "trav_group_class_singleton_nonadditive",
    "trav_group_class_multi_nonadditive",
    "trav_group_class_additive_present",
    "trav_loop_residual_unassigned",
];

// ---- generator (verbatim from fob-v4/fob0c_scale.rs, as in S1b) ----

struct Rng(u64);
impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E3779B97F4A7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
        z ^ (z >> 31)
    }
    fn unit(&mut self) -> f64 {
        (self.next() >> 11) as f64 / (1u64 << 53) as f64
    }
}

const VOCAB: usize = 50_000;

fn term(id: usize) -> String {
    let mut n = id;
    let mut s = String::from("t");
    let digits = b"0123456789abcdefghijklmnopqrstuvwxyz";
    let mut buf = Vec::new();
    loop {
        buf.push(digits[n % 36]);
        n /= 36;
        if n == 0 {
            break;
        }
    }
    buf.reverse();
    s.push_str(std::str::from_utf8(&buf).unwrap());
    s
}

fn sample_id(regime: &str, rng: &mut Rng) -> usize {
    let u = rng.unit();
    let v = VOCAB as f64;
    match regime {
        "ubiquitous" => (100f64.powf(u)) as usize,
        "moderate" => (100.0 * 50f64.powf(u)) as usize,
        "rare" => 5_000 + (u * (v - 5_000.0)) as usize,
        _ => (v.powf(u)) as usize,
    }
    .min(VOCAB - 1)
}

fn corpus(docs: usize, len: usize, regime: &str, burst: f64, id_rate: f64, seed: u64) -> (Vec<String>, usize) {
    let mut rng = Rng(seed);
    let mut out = Vec::with_capacity(docs);
    let mut ids_docs = 0usize;
    for d in 0..docs {
        let mut toks: Vec<String> = (0..len).map(|_| term(sample_id(regime, &mut rng))).collect();
        if rng.unit() < burst {
            let t = term(sample_id(regime, &mut rng));
            for _ in 0..4 {
                let p = (rng.next() as usize) % len;
                toks[p] = t.clone();
            }
        }
        if rng.unit() < id_rate {
            let p = (rng.next() as usize) % len;
            toks[p] = format!("c{}-{}", d % 997, (rng.next() % 90) + 10);
            ids_docs += 1;
        }
        out.push(toks.join(" "));
    }
    (out, ids_docs)
}

fn queries(corp: &[String], groups: usize, n: usize, seed: u64) -> Vec<String> {
    let mut rng = Rng(seed ^ 0xABCD_EF01);
    (0..n)
        .map(|_| {
            let d = (rng.next() as usize) % corp.len();
            let words: Vec<&str> = corp[d].split(' ').collect();
            (0..groups).map(|_| words[(rng.next() as usize) % words.len()].to_string()).collect::<Vec<_>>().join(" ")
        })
        .collect()
}

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

fn passage(id: u64, title: String, text: String) -> PassageRecord {
    PassageRecord {
        id,
        title,
        text,
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

/// One timed sample: acquisition, select, pack (microseconds) and the stage marks of the acquisition.
#[derive(Clone, Copy, Default)]
struct Sample {
    acq_us: f64,
    select_us: f64,
    pack_us: f64,
    e2e_us: f64,
    cand: usize,
    /// S1b acquisition marks (ns since query start; zero unless `s1_timers`).
    marks_ns: [u64; 8],
    /// S1c eligibility sub-boundaries (ns; zero unless `s1c_timers`).
    sub_ns: [u64; 5],
    /// S1c traversal time per group class (ns; zero unless `s1c_timers`).
    grp_ns: [u64; 4],
}

/// One query, one arm: returns the sample. Refusals return zeros with cand = 0.
fn sample(engine: &GenEngine, ws: &mut QueryWorkspace, text: &str) -> Sample {
    let mut off = TelemetryOff;
    let t0 = Instant::now();
    let scored = match engine.acquire_score(plan(text), ws, &mut off) {
        Ok(s) => s,
        Err(_) => return Sample::default(),
    };
    let cand = scored.candidate_count();
    let t1 = Instant::now();
    let selected = scored.select_menu(&mut off);
    let t2 = Instant::now();
    let out = selected.pack(&[], &[], &mut off);
    let n = out.packed_ids().len();
    let t3 = Instant::now();
    drop(out);
    black_box(n);
    #[cfg(feature = "s1_timers")]
    let marks_ns = ws.s1_marks();
    #[cfg(not(feature = "s1_timers"))]
    let marks_ns = [0u64; 8];
    #[cfg(feature = "s1c_timers")]
    let (sub_ns, grp_ns) = ws.s1c_marks();
    #[cfg(not(feature = "s1c_timers"))]
    let (sub_ns, grp_ns) = ([0u64; 5], [0u64; 4]);
    Sample {
        acq_us: (t1 - t0).as_secs_f64() * 1e6,
        select_us: (t2 - t1).as_secs_f64() * 1e6,
        pack_us: (t3 - t2).as_secs_f64() * 1e6,
        e2e_us: (t3 - t0).as_secs_f64() * 1e6,
        cand,
        marks_ns,
        sub_ns,
        grp_ns,
    }
}

/// Retrieval digest of one query: candidate snapshot (ids and score bits), packed ids, menu length.
fn digest_query(engine: &GenEngine, ws: &mut QueryWorkspace, text: &str) -> ((u64, u64, usize), usize) {
    let mut off = TelemetryOff;
    let scored = match engine.acquire_score(plan(text), ws, &mut off) {
        Ok(s) => s,
        Err(_) => return ((0, 0, 0), 0),
    };
    let cand = scored.candidate_count();
    let mut snap = Vec::new();
    scored.candidate_snapshot_into(&mut snap);
    let selected = scored.select_menu(&mut off);
    let out = selected.pack(&[], &[], &mut off);
    let packed = out.packed_ids().to_vec();
    drop(out);
    let menu_len = ws.selected_menu().len();
    let fnv = |bytes: &mut Vec<u8>| -> u64 {
        let mut h: u64 = 0xcbf29ce484222325;
        for b in bytes.iter() {
            h ^= u64::from(*b);
            h = h.wrapping_mul(0x100000001b3);
        }
        h
    };
    let mut sb = Vec::new();
    for (id, sc) in &snap {
        sb.extend_from_slice(&id.to_le_bytes());
        sb.extend_from_slice(&sc.to_bits().to_le_bytes());
    }
    let mut pb = Vec::new();
    for id in &packed {
        pb.extend_from_slice(&id.to_le_bytes());
    }
    ((fnv(&mut sb), fnv(&mut pb), menu_len), cand)
}

fn pct(sorted: &[f64], q: f64) -> f64 {
    if sorted.is_empty() {
        return f64::NAN;
    }
    sorted[((sorted.len() as f64 - 1.0) * q).round() as usize]
}

fn sorted(v: &[f64]) -> Vec<f64> {
    let mut s = v.to_vec();
    s.sort_by(|a, b| a.partial_cmp(b).unwrap());
    s
}

fn summ(v: &[f64]) -> Value {
    let s = sorted(v);
    json!({"n": s.len(), "p50_us": pct(&s, 0.5), "p95_us": pct(&s, 0.95), "p99_us": pct(&s, 0.99),
           "mean_us": s.iter().sum::<f64>() / s.len().max(1) as f64})
}

#[cfg(feature = "s1c_counters")]
fn s1c_json(c: &gen_engine::direct_runtime::S1cWorkCounters) -> Value {
    json!({
        "eligibility": {
            "touched_documents_examined": c.elig_touched,
            "below_floor_candidates": c.elig_below_floor,
            "zero_coverage_rejects": c.elig_zero_coverage,
            "mindf_calls": c.elig_mindf_calls,
            "mindf_winner_slots_examined": c.elig_mindf_slots_examined,
            "mindf_nonnone_slots": c.elig_mindf_nonnone_slots,
            "tier2_reject_mindf": c.elig_reject_mindf,
            "tier2_reject_visible": c.elig_reject_visible,
            "tier1_candidates": c.elig_tier1,
            "tier2_eligible": c.elig_tier2,
            "eligible_before_cap": c.elig_eligible_pre_cap,
            "acquired_after_cap": c.elig_acquired_post_cap,
            "scored_after_depth": c.elig_scored_post_depth,
            "inventory_records": c.elig_inventory_records,
            "inventory_bytes_logical": c.elig_inventory_bytes_logical,
        },
        "traversal": {
            "active_group_width": c.trav_active_width,
            "class_names": gen_engine::direct_runtime::S1C_CLASS_NAMES,
            "groups_by_class": c.trav_groups,
            "postings_by_class": c.trav_postings,
            "first_touch_by_class": c.trav_first_touch,
            "initial_assignments_by_class": c.trav_initial_assign,
            "replacements_by_class": c.trav_replacements,
            "rejected_competitors_by_class": c.trav_rejected_competitors,
            "literal_first_skips": c.trav_literal_first_skips,
            "winner_reset_bytes_logical": c.trav_winner_reset_bytes_logical,
            "other_doc_reset_bytes_logical": c.trav_other_reset_bytes_logical,
        },
    })
}

struct Arm<'a> {
    name: &'static str,
    engine: &'a GenEngine,
    k: Option<usize>,
    ws: QueryWorkspace,
}

fn run_timing(passages: &[PassageRecord], qs: &[String]) -> Result<Value> {
    // OSEL_ADMISSION=tiered selects the Tiered admission arms (V3-0 and V3-B profiles); default is the
    // Continuous arms (V3-A and V3-AB) of the S1c matrix.
    let tiered = std::env::var("OSEL_ADMISSION").map(|v| v == "tiered").unwrap_or(false);
    let (cfg_a0, cfg_ab) = if tiered { (V3Config::v3_0(), V3Config::v3_b()) } else { (V3Config::v3_a(), V3Config::v3_ab()) };
    // IDX-COLD-01: construction wall time per engine (no allocation accounting in this binary).
    let t_a0 = Instant::now();
    let e_a0 = GenEngine::build_v3(passages, true, cfg_a0).map_err(anyhow::Error::msg)?;
    let ms_a0 = t_a0.elapsed().as_secs_f64() * 1e3;
    let t_ab = Instant::now();
    let e_ab = GenEngine::build_v3(passages, true, cfg_ab).map_err(anyhow::Error::msg)?;
    let ms_ab = t_ab.elapsed().as_secs_f64() * 1e3;
    let mut full_cfg = if tiered { V3Config::v3_b() } else { V3Config::v3_ab() };
    full_cfg.structural_depth = usize::MAX;
    let t_full = Instant::now();
    let e_full = GenEngine::build_v3(passages, true, full_cfg).map_err(anyhow::Error::msg)?;
    let ms_full = t_full.elapsed().as_secs_f64() * 1e3;
    let construction_ms = json!({"a0": ms_a0, "ab": ms_ab, "full": ms_full});
    let mut arms = vec![
        Arm { name: ARMS[0], engine: &e_a0, k: None, ws: e_a0.workspace() },
        Arm { name: ARMS[1], engine: &e_ab, k: None, ws: e_ab.workspace() },
        Arm { name: ARMS[2], engine: &e_full, k: None, ws: e_full.workspace() },
        Arm { name: ARMS[3], engine: &e_full, k: Some(10), ws: e_full.workspace() },
        Arm { name: ARMS[4], engine: &e_full, k: Some(24), ws: e_full.workspace() },
    ];
    for arm in arms.iter_mut() {
        arm.ws.set_competitive_k(arm.k);
    }
    let n_arms = arms.len();
    // cold: first query on a freshly created workspace, timed before any warm-up
    let mut cold = vec![0.0f64; n_arms];
    for (i, arm) in arms.iter().enumerate() {
        let mut ws = arm.engine.workspace();
        ws.set_competitive_k(arm.k);
        let t = Instant::now();
        black_box(sample(arm.engine, &mut ws, &qs[0]));
        cold[i] = t.elapsed().as_secs_f64() * 1e6;
    }
    // warm-up
    for arm in arms.iter_mut() {
        for q in qs {
            black_box(sample(arm.engine, &mut arm.ws, q));
        }
    }
    // per-arm, per-repeat sample storage: [repeat][sweep * nq + query]
    let nq = qs.len();
    let mut store: Vec<Vec<Vec<Sample>>> = vec![Vec::new(); n_arms];
    let mut repeat_p50: Vec<Vec<f64>> = vec![Vec::new(); n_arms];
    for r in 0..repeats() {
        for j in 0..n_arms {
            let idx = (j + rot() + r) % n_arms;
            let arm = &mut arms[idx];
            let mut rep_acq = Vec::new();
            let mut rep_samples: Vec<Sample> = Vec::with_capacity(sweeps() * nq);
            for _ in 0..sweeps() {
                for q in qs {
                    let s = sample(arm.engine, &mut arm.ws, q);
                    rep_acq.push(s.acq_us);
                    rep_samples.push(s);
                }
            }
            repeat_p50[idx].push(pct(&sorted(&rep_acq), 0.5));
            store[idx].push(rep_samples);
        }
    }
    // counting pass: candidate identities, counts and (C2 build) decomposition counters, per query
    let mut counts: Vec<Vec<usize>> = Vec::new();
    let mut digests: Vec<Vec<Value>> = Vec::new();
    for arm in arms.iter_mut() {
        #[cfg(feature = "o1_shadow")]
        arm.ws.o1_reset();
        let mut row = Vec::new();
        let mut drow = Vec::new();
        for q in qs {
            #[cfg(feature = "s1_counters")]
            arm.ws.s1w_reset();
            #[cfg(feature = "s1c_counters")]
            arm.ws.s1c_reset();
            let (dig, cand) = digest_query(arm.engine, &mut arm.ws, q);
            let (inv_h, inv_n) = inventory_digest(arm.engine, &arm.ws);
            let cert_h = fnv_bytes(format!("{:?}", arm.ws.competitive_certificate()).as_bytes());
            row.push(cand);
            drow.push(json!({"snapshot_fnv64": dig.0, "packed_fnv64": dig.1, "menu_len": dig.2, "candidate_count": cand,
                "inventory_fnv64": inv_h, "inventory_len": inv_n, "certificate_fnv64": cert_h}));
            #[cfg(feature = "s1_counters")]
            {
                let c = arm.ws.s1w_counters();
                let v = arm.engine.v3_diagnostics(&arm.ws);
                drow.last_mut().unwrap().as_object_mut().unwrap().insert("counters".into(), json!({
                    "P_posting_visits": c.posting_visits, "T_touched_first": c.touched_first,
                    "H_occupied_slots": c.occupied_slots, "W_winner_updates": c.winner_updates,
                    "W_additive_accumulations": c.additive_accumulations, "W_max_replacements": c.max_replacements,
                    "W_initial_max_assignments": c.initial_max_assignments, "groups": c.groups,
                    "singleton_groups": c.singleton_groups, "singleton_posting_visits": c.singleton_posting_visits,
                    "E_eligible": v.eligible, "E_eligible_tier1": v.eligible_tier1, "E_eligible_tier2": v.eligible_tier2,
                    "T_touched_engine": v.touched, "A_admitted": v.admitted,
                    "R_structural_attempts": c.structural_attempts, "F_structural_excluded": c.structural_excluded,
                    "S_scored": cand,
                }));
            }
            #[cfg(feature = "s1c_counters")]
            {
                let c = arm.ws.s1c_counters();
                drow.last_mut().unwrap().as_object_mut().unwrap().insert("s1c".into(), s1c_json(&c));
            }
        }
        counts.push(row);
        digests.push(drow);
    }

    #[cfg(feature = "o1_shadow")]
    let o1_extra: Vec<Value> = arms.iter().map(|a| serde_json::to_value(a.ws.o1_shadow_stats()).unwrap()).collect();
    #[cfg(not(feature = "o1_shadow"))]
    let o1_extra: Vec<Value> = Vec::new();
    #[cfg(feature = "o1_counters")]
    let o1_cnt: Vec<Value> = arms.iter().map(|a| serde_json::to_value(a.ws.o1_counters()).unwrap()).collect();
    #[cfg(not(feature = "o1_counters"))]
    let o1_cnt: Vec<Value> = Vec::new();
    // O-SEL observation pass: time only the complete-inventory accessor, after an untimed acquisition.
    let mut obs_store: Vec<Vec<f64>> = vec![Vec::new(); n_arms];
    for r in 0..repeats() {
        for j in 0..n_arms {
            let idx = (j + rot() + r) % n_arms;
            let arm = &mut arms[idx];
            let mut buf: Vec<u64> = Vec::new();
            for _ in 0..sweeps() {
                for q in qs {
                    let mut off = TelemetryOff;
                    let _ = arm.engine.acquire_score(plan(q), &mut arm.ws, &mut off);
                    let t = Instant::now();
                    arm.engine.v3_inventory_into(&arm.ws, &mut buf);
                    obs_store[idx].push(t.elapsed().as_secs_f64() * 1e6);
                    black_box(buf.len());
                }
            }
        }
    }

    let marks_enabled = cfg!(feature = "s1_timers");
    let sub_enabled = cfg!(feature = "s1c_timers");
    let mut out_arms = Vec::new();
    for (i, arm) in arms.iter().enumerate() {
        let mut per_query = Vec::new();
        let mut all_acq = Vec::new();
        let mut all_e2e = Vec::new();
        let mut all_select = Vec::new();
        let mut all_pack = Vec::new();
        let mut stage_all: Vec<Vec<f64>> = vec![Vec::new(); STAGES.len()];
        let mut paired_share: Vec<Vec<f64>> = vec![Vec::new(); STAGES.len()];
        let mut unassigned_share: Vec<f64> = Vec::new();
        let mut elig_all: Vec<Vec<f64>> = vec![Vec::new(); ELIG_PARTS.len()];
        let mut elig_share: Vec<Vec<f64>> = vec![Vec::new(); ELIG_PARTS.len()];
        let mut trav_all: Vec<Vec<f64>> = vec![Vec::new(); TRAV_PARTS.len()];
        let mut trav_share: Vec<Vec<f64>> = vec![Vec::new(); TRAV_PARTS.len()];
        let mut elig_identity_mismatch: u64 = 0;
        let mut trav_negative_residual: u64 = 0;
        let mut samples_with_marks: u64 = 0;
        // per repeat (process repeat index) acquisition distributions, for repeat-level variability
        let mut by_repeat = Vec::new();
        for (r, rep) in store[i].iter().enumerate() {
            let rep_acq: Vec<f64> = rep.iter().map(|s| s.acq_us).collect();
            by_repeat.push(json!({"repeat_index": r, "rotation": rot(), "acquire": summ(&rep_acq)}));
        }
        for qi in 0..nq {
            let mut acq = Vec::new();
            let mut e2e = Vec::new();
            let mut sel = Vec::new();
            let mut pk = Vec::new();
            let mut stg: Vec<Vec<f64>> = vec![Vec::new(); STAGES.len()];
            let mut eg: Vec<Vec<f64>> = vec![Vec::new(); ELIG_PARTS.len()];
            let mut tg: Vec<Vec<f64>> = vec![Vec::new(); TRAV_PARTS.len()];
            for rep in &store[i] {
                for sweep in 0..sweeps() {
                    let s = rep[sweep * nq + qi];
                    acq.push(s.acq_us);
                    e2e.push(s.e2e_us);
                    sel.push(s.select_us);
                    pk.push(s.pack_us);
                    if marks_enabled && s.cand > 0 && s.acq_us > 0.0 {
                        samples_with_marks += 1;
                        let m = s.marks_ns;
                        // S1b stage intervals: [0 start (implicit)] 1 acc start, 2 acc end, 3 score start,
                        // 4 score end, 5 sort end, 6 finish end, 7 search end
                        let bounds = [0u64, m[1], m[2], m[3], m[4], m[5], m[6], m[7]];
                        let mut total_ns = 0f64;
                        for st in 0..STAGES.len() {
                            let d = bounds[st + 1].saturating_sub(bounds[st]) as f64 / 1000.0;
                            stg[st].push(d);
                            total_ns += d;
                            paired_share[st].push(d / s.acq_us);
                        }
                        unassigned_share.push((s.acq_us - total_ns) / s.acq_us);
                        if sub_enabled {
                            let c = s.sub_ns;
                            let g = s.grp_ns;
                            let stage2_ns = m[3].saturating_sub(m[2]);
                            let elig_ns = [
                                c[0].saturating_sub(m[2]),
                                c[1].saturating_sub(c[0]),
                                c[2].saturating_sub(c[1]),
                                c[3].saturating_sub(c[2]),
                                c[4].saturating_sub(c[3]),
                                m[3].saturating_sub(c[4]),
                            ];
                            if elig_ns.iter().sum::<u64>() != stage2_ns {
                                elig_identity_mismatch += 1;
                            }
                            let stage1_ns = m[2].saturating_sub(m[1]);
                            let gsum: u64 = g.iter().sum();
                            if gsum > stage1_ns {
                                trav_negative_residual += 1;
                            }
                            let trav_ns = [g[0], g[1], g[2], g[3], stage1_ns.saturating_sub(gsum)];
                            for (p, &ns) in elig_ns.iter().enumerate() {
                                let us = ns as f64 / 1000.0;
                                eg[p].push(us);
                                elig_share[p].push(us / s.acq_us);
                            }
                            for (p, &ns) in trav_ns.iter().enumerate() {
                                let us = ns as f64 / 1000.0;
                                tg[p].push(us);
                                trav_share[p].push(us / s.acq_us);
                            }
                        }
                    }
                }
            }
            all_acq.extend(acq.iter().copied());
            all_e2e.extend(e2e.iter().copied());
            all_select.extend(sel.iter().copied());
            all_pack.extend(pk.iter().copied());
            for st in 0..STAGES.len() {
                stage_all[st].extend(stg[st].iter().copied());
            }
            for p in 0..ELIG_PARTS.len() {
                elig_all[p].extend(eg[p].iter().copied());
            }
            for p in 0..TRAV_PARTS.len() {
                trav_all[p].extend(tg[p].iter().copied());
            }
            per_query.push(json!({
                "query_index": qi, "candidate_count": counts[i][qi],
                "acquire": summ(&acq), "end_to_end": summ(&e2e),
                "stages_p50_us": STAGES.iter().enumerate().map(|(st, name)| (name.to_string(), json!(pct(&sorted(&stg[st]), 0.5)))).collect::<serde_json::Map<_, _>>(),
                "eligibility_parts_p50_us": ELIG_PARTS.iter().enumerate().map(|(p, name)| (name.to_string(), json!(pct(&sorted(&eg[p]), 0.5)))).collect::<serde_json::Map<_, _>>(),
                "traversal_parts_p50_us": TRAV_PARTS.iter().enumerate().map(|(p, name)| (name.to_string(), json!(pct(&sorted(&tg[p]), 0.5)))).collect::<serde_json::Map<_, _>>(),
            }));
        }
        let stage_totals: Value = if marks_enabled {
            let mut m = serde_json::Map::new();
            for st in 0..STAGES.len() {
                m.insert(STAGES[st].to_string(), summ(&stage_all[st]));
                m.insert(format!("{}_paired_share_of_acquire", STAGES[st]), summ(&paired_share[st]));
            }
            m.insert("unassigned_paired_share_of_acquire".to_string(), summ(&unassigned_share));
            Value::Object(m)
        } else {
            Value::Null
        };
        let elig_totals: Value = if sub_enabled {
            let mut m = serde_json::Map::new();
            for p in 0..ELIG_PARTS.len() {
                m.insert(ELIG_PARTS[p].to_string(), summ(&elig_all[p]));
                m.insert(format!("{}_paired_share_of_acquire", ELIG_PARTS[p]), summ(&elig_share[p]));
            }
            m.insert("identity_mismatch_samples_vs_s1b_stage".to_string(), json!(elig_identity_mismatch));
            m.insert("samples_checked".to_string(), json!(samples_with_marks));
            Value::Object(m)
        } else {
            Value::Null
        };
        let trav_totals: Value = if sub_enabled {
            let mut m = serde_json::Map::new();
            for p in 0..TRAV_PARTS.len() {
                m.insert(TRAV_PARTS[p].to_string(), summ(&trav_all[p]));
                m.insert(format!("{}_paired_share_of_acquire", TRAV_PARTS[p]), summ(&trav_share[p]));
            }
            m.insert("negative_residual_samples".to_string(), json!(trav_negative_residual));
            Value::Object(m)
        } else {
            Value::Null
        };
        out_arms.push(json!({
            "arm": arm.name,
            "competitive_k": arm.k,
            "cold_first_query_us": cold[i],
            "acquire": summ(&all_acq),
            "end_to_end": summ(&all_e2e),
            "observation_us": summ(&obs_store[i]),
            "select_menu": summ(&all_select),
            "pack": summ(&all_pack),
            "acquire_repeat_p50_us": repeat_p50[i],
            "acquire_by_repeat": by_repeat,
            "candidate_count_per_query": counts[i],
            "candidate_count_sum": counts[i].iter().sum::<usize>(),
            "counting_pass_rows": digests[i],
            "stage_totals_us": stage_totals,
            "s1c_eligibility_parts_us": elig_totals,
            "s1c_traversal_parts_us": trav_totals,
            "per_query": per_query,
        }));
    }
    Ok(json!({"construction_ms": construction_ms, "repeats": repeats(), "sweeps_per_repeat": sweeps(), "queries": nq,
              "arm_rotation": rot(), "arm_order_in_process": (0..n_arms).map(|j| ARMS[(j + rot()) % n_arms]).collect::<Vec<_>>(),
              "marks_enabled": marks_enabled, "sub_boundaries_enabled": sub_enabled, "arms": out_arms, "o1_shadow": o1_extra, "o1_counters": o1_cnt}))
}

/// FNV-1a 64 over (title, text) of every passage, in order. Binds the input identity.
fn passage_digest(passages: &[PassageRecord]) -> String {
    let mut h: u64 = 0xcbf29ce484222325;
    for p in passages {
        for b in p.title.as_bytes().iter().chain([0x1f].iter()).chain(p.text.as_bytes().iter()).chain([0x1e].iter()) {
            h ^= u64::from(*b);
            h = h.wrapping_mul(0x100000001b3);
        }
    }
    format!("{h:016x}")
}

fn load(root: &str, rel: &str) -> Result<Value> {
    let p = PathBuf::from(root).join(rel);
    let text = fs::read_to_string(&p).with_context(|| format!("read {}", p.display()))?;
    serde_json::from_str(&text).with_context(|| format!("parse {}", p.display()))
}

fn build_label() -> String {
    std::env::var("OSEL_BUILD_LABEL").unwrap_or_else(|_| "unlabeled".to_string())
}

fn fnv_bytes(b: &[u8]) -> u64 {
    let mut h: u64 = 0xcbf29ce484222325;
    for x in b {
        h ^= u64::from(*x);
        h = h.wrapping_mul(0x100000001b3);
    }
    h
}

/// Complete ranked inventory of the last query (accessor `v3_inventory_into`): FNV-1a over ids.
fn inventory_digest(engine: &GenEngine, ws: &QueryWorkspace) -> (u64, usize) {
    let mut inv: Vec<u64> = Vec::new();
    engine.v3_inventory_into(ws, &mut inv);
    let mut b = Vec::with_capacity(inv.len() * 8);
    for id in &inv {
        b.extend_from_slice(&id.to_le_bytes());
    }
    (fnv_bytes(&b), inv.len())
}

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let out = PathBuf::from(a.last().context("out path")?);
    let root = std::env::var("S1C_ROOT").unwrap_or_else(|_| ROOT.to_string());
    let (passages, qs, meta) = match a.first().map(String::as_str) {
        Some("r23") => {
            let c = load(&root, R23_CORPUS)?;
            let q = load(&root, R23_QUESTIONS)?;
            let passages: Vec<PassageRecord> = c["docs"].as_array().context("docs")?.iter().enumerate()
                .map(|(i, d)| passage(i as u64, d["title"].as_str().unwrap_or("").to_string(), d["text"].as_str().unwrap_or("").to_string()))
                .collect();
            let qs: Vec<String> = q["questions"].as_array().context("questions")?.iter()
                .map(|x| x["query_text"].as_str().unwrap_or("").to_string()).collect();
            (passages, qs, json!({"dataset": "R23_titled", "corpus": R23_CORPUS, "questions": R23_QUESTIONS}))
        }
        Some("s01") => {
            let c = load(&root, S01_CORPUS)?;
            let q = load(&root, S01_QUERIES)?;
            let docs = c["docs"].as_array().or_else(|| c.as_array()).context("docs")?;
            let passages: Vec<PassageRecord> = docs.iter().enumerate()
                .map(|(i, d)| passage(i as u64, d["title"].as_str().unwrap_or("").to_string(), d["text"].as_str().unwrap_or("").to_string()))
                .collect();
            let qs: Vec<String> = q["queries"].as_array().context("queries")?.iter()
                .map(|x| x["query_text"].as_str().unwrap_or("").to_string()).collect();
            (passages, qs, json!({"dataset": "S01_titled", "corpus": S01_CORPUS, "queries": S01_QUERIES}))
        }
        Some("longprose") => {
            let s = load(&root, LP_SECTIONS)?;
            let q = load(&root, LP_SMOKE)?;
            let passages: Vec<PassageRecord> = s["sections"].as_array().context("sections")?.iter().enumerate()
                .map(|(i, d)| passage(i as u64, String::new(), d["text"].as_str().unwrap_or("").to_string()))
                .collect();
            let qs: Vec<String> = q["queries"].as_array().context("queries")?.iter()
                .map(|x| x["text"].as_str().unwrap_or("").to_string()).collect();
            (passages, qs, json!({"dataset": "LONGPROSE_DEV_V01", "classification": "DEVELOPMENTAL_ONLY", "sections": LP_SECTIONS, "smoke": LP_SMOKE}))
        }
        Some("scale") => {
            let regime = a.get(1).context("regime")?.clone();
            let seed: u64 = a.get(2).context("seed")?.parse()?;
            let ndocs: usize = a.get(3).and_then(|v| v.parse().ok()).unwrap_or(10_000);
            let (corp, _ids) = corpus(ndocs, 64, &regime, 0.1, 0.05, seed);
            let qs = queries(&corp, 8, 200, seed);
            let passages: Vec<PassageRecord> = corp.into_iter().enumerate().map(|(i, s)| passage(i as u64, String::new(), s)).collect();
            (passages, qs, json!({"dataset": format!("SCALE_{ndocs}_{regime}_G8"), "regime": regime, "seed": seed, "docs": ndocs}))
        }
        _ => bail!("usage: s1c_timing r23|s01|longprose <out> | scale <regime> <seed> <ndocs> <out>"),
    };
    let digest = passage_digest(&passages);
    let result = run_timing(&passages, &qs)?;
    let doc = json!({
        "schema": "genesis_v4_scale_o_sel_1.timing/v2",
        "build": build_label(),
        "build_identity": build_identity()?,
        "build_features": {
            "s1_timers": cfg!(feature = "s1_timers"),
            "s1c_timers": cfg!(feature = "s1c_timers"),
            "s1_counters": cfg!(feature = "s1_counters"),
            "s1c_counters": cfg!(feature = "s1c_counters"),
            "osel_counters": cfg!(feature = "osel_counters"),
            "o1_compact": cfg!(feature = "o1_compact"),
            "o1_shadow": cfg!(feature = "o1_shadow"),
            "o1_counters": cfg!(feature = "o1_counters"),
            "o1_defect_c1": cfg!(feature = "o1_defect_c1"),
            "o1_defect_c2": cfg!(feature = "o1_defect_c2"),
        },
        "classification": "SINGLE_HOST_DESCRIPTIVE",
        "admission_mode": std::env::var("OSEL_ADMISSION").unwrap_or_else(|_| "continuous".to_string()),
        "process": {"pid": std::process::id(), "rotation": rot(), "repeats": repeats(), "sweeps": sweeps()},
        "input": {"passage_digest_fnv64": digest, "docs": passages.len(),
                  "titled_docs": passages.iter().filter(|p| !p.title.is_empty()).count(), "queries": qs.len()},
        "meta": meta,
        "timing": result,
    });
    fs::create_dir_all(out.parent().unwrap_or(&PathBuf::from(".")))?;
    fs::write(&out, serde_json::to_vec(&doc)?)?;
    println!("wrote {} build {} digest {digest}", out.display(), build_label());
    Ok(())
}
