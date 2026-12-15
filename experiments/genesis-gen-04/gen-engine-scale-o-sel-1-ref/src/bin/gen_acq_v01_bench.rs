#![recursion_limit = "512"]
//! GEN Engineering Flight 01 · GEN-ACQ v01 — Gate 1 (allocation), Gate 2 (exposed NEON S01
//! ablations, controls, factorial, oracle ceilings) and Gate 3 (structural preservation on
//! GEN-04 Dev V02, GEN-00 G-E and the unobservable/insufficient packet).
//!
//! Arms are frozen in `results/GEN_ACQ_V01_ARM_LOCK_V01.json`. Output is append-only:
//! `results/GEN_ACQ_V01_GATE_RESULTS_V01.json`.

use std::alloc::{GlobalAlloc, Layout, System};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs::{self, File};
use std::hint::black_box;
use std::io::BufReader;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Instant;

use anyhow::{ensure, Context, Result};
use gen_engine::acq_v01::{COMPOUND_DEFAULT, STEM_DEFAULT, TIER2_DEFAULT};
use gen_engine::{
    AcqV01Config, AtlasPacket, CandidatePoolPolicy, DeliveryBudget, FrozenProfile, GenEngine,
    OovPolicy, PassageRecord, QueryPlan, StageTelemetry, StemConfig, StemWinnerPolicy,
    TelemetryOff,
};
use phoenix_lexical_qps::{DocumentInput, FieldConfig, QpsBuilder, QpsConfig, SearchScratch};
use rusqlite::{params, Connection};
use serde::Deserialize;
use serde_json::{json, Value};

// ------------------------------------------------------------------------------------------
// Counting allocator (process-wide; the library itself never installs one)
// ------------------------------------------------------------------------------------------

static COUNTING: AtomicBool = AtomicBool::new(false);
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);

struct CountingAllocator;

unsafe impl GlobalAlloc for CountingAllocator {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
        }
        System.alloc(layout)
    }
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
        }
        System.alloc_zeroed(layout)
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(new_size as u64, Ordering::Relaxed);
        }
        System.realloc(ptr, layout, new_size)
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        System.dealloc(ptr, layout)
    }
}

#[global_allocator]
static GLOBAL: CountingAllocator = CountingAllocator;

fn count_allocs<T>(f: impl FnOnce() -> T) -> (T, u64, u64) {
    ALLOC_CALLS.store(0, Ordering::SeqCst);
    ALLOC_BYTES.store(0, Ordering::SeqCst);
    COUNTING.store(true, Ordering::SeqCst);
    let out = f();
    COUNTING.store(false, Ordering::SeqCst);
    (
        out,
        ALLOC_CALLS.load(Ordering::SeqCst),
        ALLOC_BYTES.load(Ordering::SeqCst),
    )
}

// ------------------------------------------------------------------------------------------
// NEON S01 instrument
// ------------------------------------------------------------------------------------------

const CORPUS_REL: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json";
const QUERIES_REL: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_queries.json";
const QRELS_REL: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_qrels_frozen.json";
const V02_REL: &str = r"experiments\genesis-gen-04\developmental-inputs\gen04-dev-v02-mechanism-discrimination-20261129\track1_bundle.json";
const GE_REL: &str = r"experiments\genesis-gen-00\data\gen00-t1-diagnostic-ge-v02.json";
const UNOBS_REL: &str = r"experiments\genesis-gen-00\data\gen00-t1-diag-unobservable-v02.json";
const LOCK_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_ACQ_V01_ARM_LOCK_V01.json";
const OUTPUT_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_ACQ_V01_GATE_RESULTS_V01.json";
const TOP_K: usize = 24;
const BYTE_BUDGET: usize = 32_768;
const SWEEPS: usize = 11;

#[derive(Deserialize)]
struct CorpusFile {
    docs: Vec<CorpusDoc>,
}
#[derive(Clone, Deserialize)]
struct CorpusDoc {
    doc_id: String,
    title: String,
    text: String,
}
#[derive(Deserialize)]
struct QueryFile {
    queries: Vec<QueryRow>,
}
#[derive(Deserialize)]
struct QueryRow {
    query_id: String,
    primary_stratum: String,
    query_text: String,
}
#[derive(Deserialize)]
struct QrelsFile {
    judgments: Vec<Judgment>,
    complementary_requirements: BTreeMap<String, ComplementaryRequirement>,
}
#[derive(Deserialize)]
struct Judgment {
    query_id: String,
    doc_id: String,
    grade: i32,
    relation_tag: String,
}
#[derive(Deserialize)]
struct ComplementaryRequirement {
    required_components: Vec<Vec<String>>,
}
#[derive(Deserialize)]
struct Bundle {
    worlds: Vec<World>,
}
#[derive(Deserialize)]
struct World {
    packet: AtlasPacket,
}

struct Instrument {
    docs: Vec<CorpusDoc>,
    queries: Vec<QueryRow>,
    grades: HashMap<String, Vec<i32>>,
    unrelated: HashMap<String, Vec<bool>>,
    complementary: BTreeMap<String, ComplementaryRequirement>,
    passages: Vec<PassageRecord>,
}

// ------------------------------------------------------------------------------------------
// Arms
// ------------------------------------------------------------------------------------------

#[derive(Clone, Copy)]
enum Spec {
    Frozen(FrozenProfile),
    Acq(AcqV01Config),
}

#[derive(Clone)]
struct Arm {
    id: String,
    family: &'static str,
    spec: Spec,
}

fn acq(label: &'static str) -> AcqV01Config {
    AcqV01Config::parent(FrozenProfile::Gen, label)
}

fn factorial_config(mask: u8) -> AcqV01Config {
    let mut c = acq("FACTORIAL");
    if mask & 1 != 0 {
        c.idf_coverage = Some(OovPolicy::MaxOov);
    }
    if mask & 2 != 0 {
        c.tier2 = Some(TIER2_DEFAULT);
    }
    if mask & 4 != 0 {
        c.stem = Some(STEM_DEFAULT);
    }
    if mask & 8 != 0 {
        c.compound = Some(COMPOUND_DEFAULT);
    }
    c
}

fn factorial_name(mask: u8) -> String {
    let mut parts = Vec::new();
    for (bit, name) in [(1, "M07.1a"), (2, "M07.1b"), (4, "M04.2b"), (8, "M04.1b")] {
        if mask & bit != 0 {
            parts.push(name);
        }
    }
    if parts.is_empty() {
        "F0000 (GEN parent)".into()
    } else {
        format!("F{:04b} GEN+{}", mask, parts.join("+"))
    }
}

fn arms() -> Vec<Arm> {
    let mut v = vec![
        Arm {
            id: "GEN (frozen)".into(),
            family: "reference",
            spec: Spec::Frozen(FrozenProfile::Gen),
        },
        Arm {
            id: "GEN parent via descendant surface".into(),
            family: "reference",
            spec: Spec::Acq(acq("PARENT")),
        },
    ];
    let mut c1 = acq("C1");
    c1.coverage_floor_override = Some(0.0);
    let mut c2 = acq("C2");
    c2.coverage_floor_override = Some(0.0);
    c2.coverage_exponent_override = Some(0.0);
    v.push(Arm {
        id: "C1 floor=0".into(),
        family: "control",
        spec: Spec::Acq(c1),
    });
    v.push(Arm {
        id: "C2 floor=0, exponent=0".into(),
        family: "control",
        spec: Spec::Acq(c2),
    });
    for (name, policy) in [
        ("M07.1a MaxOov", OovPolicy::MaxOov),
        ("M07.1a CappedOov", OovPolicy::CappedOov),
        ("M07.1a VisibleOnly", OovPolicy::VisibleOnly),
    ] {
        let mut c = acq("ISO");
        c.idf_coverage = Some(policy);
        v.push(Arm {
            id: name.into(),
            family: "isolated",
            spec: Spec::Acq(c),
        });
    }
    let mut t2 = acq("ISO");
    t2.tier2 = Some(TIER2_DEFAULT);
    v.push(Arm {
        id: "M07.1b".into(),
        family: "isolated",
        spec: Spec::Acq(t2),
    });
    for (name, policy) in [
        ("M04.2b MaxImpact", StemWinnerPolicy::MaxImpact),
        ("M04.2b LiteralFirst", StemWinnerPolicy::LiteralFirst),
    ] {
        let mut c = acq("ISO");
        c.stem = Some(StemConfig {
            quality: 0.80,
            policy,
        });
        v.push(Arm {
            id: name.into(),
            family: "isolated",
            spec: Spec::Acq(c),
        });
    }
    let mut cm = acq("ISO");
    cm.compound = Some(COMPOUND_DEFAULT);
    v.push(Arm {
        id: "M04.1b".into(),
        family: "isolated",
        spec: Spec::Acq(cm),
    });
    for (name, mask) in [
        ("L1 GEN+M07.1a", 0b0001_u8),
        ("L2 GEN+M07.1a+M07.1b", 0b0011),
        ("L3 GEN+M07.1a+M07.1b+M04.2b", 0b0111),
    ] {
        v.push(Arm {
            id: name.into(),
            family: "ladder",
            spec: Spec::Acq(factorial_config(mask)),
        });
    }
    v.push(Arm {
        id: "GEN-ACQ-v01".into(),
        family: "composite",
        spec: Spec::Acq(AcqV01Config::gen_acq_v01()),
    });
    v.push(Arm {
        id: "GEN-ACQ-v01+META".into(),
        family: "composite",
        spec: Spec::Acq(AcqV01Config::gen_acq_v01_meta()),
    });
    for mask in 0..16_u8 {
        v.push(Arm {
            id: factorial_name(mask),
            family: "factorial",
            spec: Spec::Acq(factorial_config(mask)),
        });
    }
    v
}

fn build_engine(spec: Spec, passages: &[PassageRecord], multi_field: bool) -> Result<GenEngine> {
    Ok(match spec {
        Spec::Frozen(p) => GenEngine::build(passages, multi_field, p),
        Spec::Acq(c) => {
            GenEngine::build_acq(passages, multi_field, c).map_err(anyhow::Error::msg)?
        }
    })
}

// ------------------------------------------------------------------------------------------
// S01 execution and scoring
// ------------------------------------------------------------------------------------------

struct QueryRun {
    menu: Vec<usize>,
    delivered: Vec<usize>,
    tier_of: HashMap<usize, u8>,
    touched: Vec<usize>,
    admitted: Vec<usize>,
    counters: gen_engine::AcqCounters,
}

fn s01_plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(150),
        menu_depth: TOP_K,
        budget: DeliveryBudget {
            items: TOP_K,
            bytes: BYTE_BUDGET,
            tokens: None,
        },
    }
}

fn run_s01_arm(engine: &GenEngine, inst: &Instrument) -> Result<(Vec<QueryRun>, Value)> {
    let mut ws = engine.workspace();
    let mut off = TelemetryOff;
    let mut runs = Vec::with_capacity(inst.queries.len());
    let mut tiers = Vec::new();
    let mut touched = Vec::new();
    for q in &inst.queries {
        let scored = engine
            .acquire_score(s01_plan(&q.query_text), &mut ws, &mut off)
            .map_err(anyhow::Error::msg)?;
        scored.candidate_tiers_into(&mut tiers);
        scored.touched_coverage_into(&mut touched);
        let counters = scored.acq_counters();
        let selected = scored.select_menu(&mut off);
        let out = selected.pack(&[], &[], &mut off);
        runs.push(QueryRun {
            menu: out.menu_ids().iter().map(|&x| x as usize).collect(),
            delivered: out.packed_ids().iter().map(|&x| x as usize).collect(),
            tier_of: tiers.iter().map(|&(id, _, t)| (id as usize, t)).collect(),
            touched: touched.iter().map(|&(id, _)| id as usize).collect(),
            admitted: tiers.iter().map(|&(id, _, _)| id as usize).collect(),
            counters,
        });
    }
    // Deterministic replay.
    for (i, q) in inst.queries.iter().enumerate() {
        let out = engine
            .run(s01_plan(&q.query_text), &mut ws, &[], &[], &mut off)
            .map_err(anyhow::Error::msg)?;
        let menu: Vec<usize> = out.menu_ids().iter().map(|&x| x as usize).collect();
        ensure!(
            menu == runs[i].menu,
            "non-deterministic menu on {}",
            q.query_id
        );
    }
    // Latency: warm-up plus SWEEPS timed sweeps; capacity must not grow while warm.
    for q in &inst.queries {
        engine
            .run(s01_plan(&q.query_text), &mut ws, &[], &[], &mut off)
            .map_err(anyhow::Error::msg)?;
    }
    let warm_capacity = ws.buffer_capacity_snapshot();
    let mut sweep_p50 = Vec::new();
    let mut sweep_p95 = Vec::new();
    let mut all = Vec::new();
    for _ in 0..SWEEPS {
        let mut lat = Vec::with_capacity(inst.queries.len());
        for q in &inst.queries {
            let start = Instant::now();
            let out = engine
                .run(s01_plan(&q.query_text), &mut ws, &[], &[], &mut off)
                .map_err(anyhow::Error::msg)?;
            black_box(out.packed_ids().len());
            lat.push(start.elapsed().as_secs_f64() * 1e6);
        }
        all.extend_from_slice(&lat);
        lat.sort_by(f64::total_cmp);
        sweep_p50.push(percentile(&lat, 0.50));
        sweep_p95.push(percentile(&lat, 0.95));
    }
    let final_capacity = ws.buffer_capacity_snapshot();
    let first_sweep_p95 = sweep_p95[0];
    sweep_p50.sort_by(f64::total_cmp);
    sweep_p95.sort_by(f64::total_cmp);
    all.sort_by(f64::total_cmp);
    let latency = json!({
        "sweeps": SWEEPS,
        "median_sweep_p50_us": sweep_p50[SWEEPS / 2],
        "median_sweep_p95_us": sweep_p95[SWEEPS / 2],
        "first_sweep_p95_us_v01_protocol": first_sweep_p95,
        "pooled_p95_us": percentile(&all, 0.95),
        "warm_scratch_capacity_stable": warm_capacity == final_capacity,
    });
    Ok((runs, latency))
}

fn percentile(sorted: &[f64], q: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() as f64 - 1.0) * q).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn ndcg_of(ranked: &[usize], grades: &[i32]) -> f64 {
    let dcg: f64 = ranked
        .iter()
        .take(10)
        .enumerate()
        .map(|(r, &id)| (2_f64.powi(grades[id].max(0)) - 1.0) / ((r + 2) as f64).log2())
        .sum();
    let idcg = ideal_dcg(grades.iter().copied().filter(|&g| g > 0));
    if idcg == 0.0 {
        0.0
    } else {
        dcg / idcg
    }
}

fn ideal_dcg(grades: impl Iterator<Item = i32>) -> f64 {
    let mut g: Vec<i32> = grades.collect();
    g.sort_unstable_by(|a, b| b.cmp(a));
    g.iter()
        .take(10)
        .enumerate()
        .map(|(r, &x)| (2_f64.powi(x) - 1.0) / ((r + 2) as f64).log2())
        .sum()
}

fn parse_doc_index(doc_id: &str) -> Option<usize> {
    doc_id
        .strip_prefix("DOC-")?
        .parse::<usize>()
        .ok()?
        .checked_sub(1)
}

#[derive(Default, Clone)]
struct Agg {
    recall: f64,
    ndcg: f64,
    hit: usize,
    n: usize,
}

fn score_s01(
    name: &str,
    family: &str,
    runs: &[QueryRun],
    inst: &Instrument,
    extra: Value,
) -> (Value, (f64, f64)) {
    let mut total = Agg::default();
    let mut strata: BTreeMap<String, Agg> = BTreeMap::new();
    let mut returned = 0_usize;
    let mut unrelated = 0_usize;
    let mut grade0 = 0_usize;
    let mut relevant_returned = 0_usize;
    let (mut under10, mut empty, mut full) = (0, 0, 0);
    let (mut comp_q, mut comp_ok) = (0, 0);
    let (mut t2_top10, mut t2_rel, mut t2_g0, mut t2_menu) = (0, 0, 0, 0);
    let mut collisions = 0_usize;
    let (mut c_touch, mut c_admit, mut c_rank, mut c_deliv) = (0.0, 0.0, 0.0, 0.0);
    let (mut n_touch, mut n_admit) = (0.0, 0.0);
    let mut counters_sum = [0_u64; 9];
    let mut unmet_sum = 0.0_f64;
    let mut per_query = Vec::new();
    for (q, run) in inst.queries.iter().zip(runs) {
        let g = &inst.grades[&q.query_id];
        let un = &inst.unrelated[&q.query_id];
        let top10: Vec<usize> = run.menu.iter().take(10).copied().collect();
        let r_total = g.iter().filter(|&&x| x > 0).count().max(1) as f64;
        let rel10 = top10.iter().filter(|&&d| g[d] > 0).count();
        let recall = rel10 as f64 / r_total;
        let ndcg = ndcg_of(&top10, g);
        total.recall += recall;
        total.ndcg += ndcg;
        total.hit += usize::from(rel10 > 0);
        total.n += 1;
        let s = strata.entry(q.primary_stratum.clone()).or_default();
        s.recall += recall;
        s.ndcg += ndcg;
        s.hit += usize::from(rel10 > 0);
        s.n += 1;
        returned += top10.len();
        relevant_returned += rel10;
        unrelated += top10.iter().filter(|&&d| un[d]).count();
        grade0 += top10.iter().filter(|&&d| g[d] == 0).count();
        under10 += usize::from(run.menu.len() < 10);
        empty += usize::from(run.menu.is_empty());
        full += usize::from(run.menu.len() >= TOP_K);
        let delivered: HashSet<usize> = run.delivered.iter().copied().collect();
        if let Some(req) = inst.complementary.get(&q.query_id) {
            comp_q += 1;
            comp_ok += usize::from(req.required_components.iter().all(|c| {
                c.iter()
                    .filter_map(|d| parse_doc_index(d))
                    .any(|d| delivered.contains(&d))
            }));
        }
        for &d in &top10 {
            if run.tier_of.get(&d) == Some(&1) {
                t2_top10 += 1;
                t2_rel += usize::from(g[d] > 0);
                t2_g0 += usize::from(g[d] == 0);
            }
        }
        t2_menu += run
            .menu
            .iter()
            .filter(|d| run.tier_of.get(d) == Some(&1))
            .count();
        if matches!(
            q.primary_stratum.as_str(),
            "identifier_cross_notation" | "high_overlap_distractor"
        ) && top10.first().is_some_and(|&d| g[d] == 0)
        {
            collisions += 1;
        }
        // Oracle ceilings.
        let rel_in = |set: &[usize]| set.iter().filter(|&&d| g[d] > 0).count();
        let (nt, na, nd) = (
            rel_in(&run.touched),
            rel_in(&run.admitted),
            rel_in(&run.delivered),
        );
        c_touch += nt.min(10) as f64 / r_total;
        c_admit += na.min(10) as f64 / r_total;
        c_rank += rel10 as f64 / r_total;
        c_deliv += nd.min(10) as f64 / r_total;
        let idcg = ideal_dcg(g.iter().copied().filter(|&x| x > 0));
        if idcg > 0.0 {
            n_touch += ideal_dcg(run.touched.iter().map(|&d| g[d]).filter(|&x| x > 0)) / idcg;
            n_admit += ideal_dcg(run.admitted.iter().map(|&d| g[d]).filter(|&x| x > 0)) / idcg;
        }
        let c = run.counters;
        for (slot, v) in counters_sum.iter_mut().zip([
            c.tier1_admitted,
            c.tier2_backfilled,
            c.idf_floor_rescues,
            c.backfill_df_suppressed,
            c.stem_hits,
            c.stem_over_literal,
            c.compound_key_hits,
            c.compound_groups,
            c.oov_groups,
        ]) {
            *slot += u64::from(v);
        }
        unmet_sum += f64::from(c.unmet_oov_demand);
        per_query.push(json!({
            "query_id": q.query_id,
            "stratum": q.primary_stratum,
            "menu_count": run.menu.len(),
            "top10": top10.iter().map(|&d| inst.docs[d].doc_id.clone()).collect::<Vec<_>>(),
            "top10_tier2": top10.iter().map(|d| run.tier_of.get(d) == Some(&1)).collect::<Vec<_>>(),
            "relevant_total": r_total as usize,
            "relevant_at_10": rel10,
            "recall_at_10": recall,
            "ndcg_at_10": ndcg,
            "relevant_touched": nt,
            "relevant_admitted": na,
            "relevant_delivered": nd,
        }));
    }
    let nq = total.n.max(1) as f64;
    let recall = total.recall / nq;
    let ndcg = total.ndcg / nq;
    let strata_json: BTreeMap<String, Value> = strata
        .into_iter()
        .map(|(k, a)| {
            (k, json!({"n": a.n, "recall_at_10": a.recall / a.n as f64, "ndcg_at_10": a.ndcg / a.n as f64, "hit_at_10": a.hit}))
        })
        .collect();
    let mut v = json!({
        "arm": name,
        "family": family,
        "recall_at_10_macro": recall,
        "ndcg_at_10_macro": ndcg,
        "hit_at_10_queries": total.hit,
        "returned_top10_slots": returned,
        "relevant_top10_entries": relevant_returned,
        "relevant_precision_at_10": relevant_returned as f64 / returned.max(1) as f64,
        "unrelated_tag_in_top10": unrelated,
        "unrelated_tag_proportion": unrelated as f64 / returned.max(1) as f64,
        "grade0_in_top10": grade0,
        "underfilled_menus_lt10": under10,
        "empty_menus": empty,
        "full_menus_24": full,
        "total_menu_entries": runs.iter().map(|r| r.menu.len()).sum::<usize>(),
        "complete_component_sets_delivered": format!("{comp_ok}/{comp_q}"),
        "tier2_menu_entries": t2_menu,
        "tier2_top10_entries": t2_top10,
        "tier2_top10_relevant": t2_rel,
        "false_tier2_admissions_top10_grade0": t2_g0,
        "identifier_collisions_rank1_grade0": collisions,
        "per_stratum": strata_json,
        "oracle_ceilings_recall_at_10_macro": {
            "acquisition_touched": c_touch / nq,
            "admission_pool": c_admit / nq,
            "ranking_top10": c_rank / nq,
            "delivery_packed": c_deliv / nq,
        },
        "oracle_ceilings_ndcg_at_10_macro": {
            "acquisition_touched": n_touch / nq,
            "admission_pool": n_admit / nq,
        },
        "acq_counter_totals": {
            "tier1_admitted": counters_sum[0], "tier2_backfilled": counters_sum[1],
            "idf_floor_rescues": counters_sum[2], "backfill_df_suppressed": counters_sum[3],
            "stem_hits": counters_sum[4], "stem_over_literal": counters_sum[5],
            "compound_key_hits": counters_sum[6], "compound_groups": counters_sum[7],
            "oov_groups": counters_sum[8], "mean_unmet_oov_demand": unmet_sum / nq,
        },
        "per_query": per_query,
    });
    if let (Value::Object(m), Value::Object(e)) = (&mut v, extra) {
        m.extend(e);
    }
    (v, (recall, ndcg))
}

// ------------------------------------------------------------------------------------------
// References (copied from the ARMORFORGE V01 open-library bench, unchanged semantics)
// ------------------------------------------------------------------------------------------

fn build_fts(docs: &[CorpusDoc]) -> Result<Connection> {
    let c = Connection::open_in_memory()?;
    c.execute_batch("CREATE VIRTUAL TABLE docs USING fts5(doc_id UNINDEXED, title, body, tokenize='unicode61');")?;
    let tx = c.unchecked_transaction()?;
    {
        let mut ins = tx.prepare("INSERT INTO docs(doc_id,title,body) VALUES (?1,?2,?3)")?;
        for (i, d) in docs.iter().enumerate() {
            ins.execute(params![i as i64, d.title, d.text])?;
        }
    }
    tx.commit()?;
    c.execute_batch("INSERT INTO docs(docs) VALUES('optimize');")?;
    Ok(c)
}

fn fts_or_query(query: &str) -> String {
    let mut tokens = Vec::new();
    let mut cur = String::new();
    for ch in query.chars() {
        if ch.is_alphanumeric() || ch == '_' {
            cur.extend(ch.to_lowercase());
        } else if !cur.is_empty() {
            tokens.push(std::mem::take(&mut cur));
        }
    }
    if !cur.is_empty() {
        tokens.push(cur);
    }
    tokens.dedup();
    tokens
        .into_iter()
        .map(|t| format!("\"{t}\"*"))
        .collect::<Vec<_>>()
        .join(" OR ")
}

fn reference_runs(inst: &Instrument) -> Result<Vec<(String, Vec<QueryRun>, f64)>> {
    let fts = build_fts(&inst.docs)?;
    let mut stmt = fts.prepare(
        "SELECT CAST(doc_id AS INTEGER) FROM docs WHERE docs MATCH ?1 ORDER BY bm25(docs, 2.0, 1.0), CAST(doc_id AS INTEGER) LIMIT ?2",
    )?;
    let mut fts_runs = Vec::new();
    let mut fts_lat = Vec::new();
    for pass in 0..2 {
        fts_runs.clear();
        fts_lat.clear();
        for q in &inst.queries {
            let start = Instant::now();
            let fq = fts_or_query(&q.query_text);
            let mut hits = Vec::new();
            if !fq.is_empty() {
                for h in stmt.query_map(params![fq, TOP_K as i64], |r| r.get::<_, usize>(0))? {
                    hits.push(h?);
                }
            }
            fts_lat.push(start.elapsed().as_secs_f64() * 1e6);
            if pass == 1 {
                fts_runs.push(ranked_run(hits, &inst.docs));
            }
        }
    }
    fts_lat.sort_by(f64::total_cmp);
    let mut qcfg = QpsConfig::default();
    qcfg.maximum_query_groups = 128;
    qcfg.maximum_candidate_pool = 256;
    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let mut b = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), qcfg)?;
    for (i, d) in inst.docs.iter().enumerate() {
        b.insert(DocumentInput {
            external_id: i as u64,
            fields: &[d.title.as_str(), d.text.as_str()],
        })?;
    }
    let qps = b.build()?;
    let mut scratch = SearchScratch::with_document_capacity(inst.docs.len(), 128);
    let mut hits = Vec::with_capacity(TOP_K);
    for q in &inst.queries {
        qps.search_into(&q.query_text, TOP_K, &mut scratch, &mut hits)?;
    }
    let mut qps_runs = Vec::new();
    let mut qps_lat = Vec::new();
    for q in &inst.queries {
        let start = Instant::now();
        qps.search_into(&q.query_text, TOP_K, &mut scratch, &mut hits)?;
        qps_lat.push(start.elapsed().as_secs_f64() * 1e6);
        qps_runs.push(ranked_run(
            hits.iter().map(|h| h.external_id as usize).collect(),
            &inst.docs,
        ));
    }
    qps_lat.sort_by(f64::total_cmp);
    Ok(vec![
        ("SQLite FTS5".into(), fts_runs, percentile(&fts_lat, 0.95)),
        (
            "Canonical Phoenix QPS V2.01".into(),
            qps_runs,
            percentile(&qps_lat, 0.95),
        ),
    ])
}

fn ranked_run(menu: Vec<usize>, docs: &[CorpusDoc]) -> QueryRun {
    let mut delivered = Vec::new();
    let mut bytes = 0;
    for &d in menu.iter().take(TOP_K) {
        if bytes + docs[d].text.len() <= BYTE_BUDGET {
            delivered.push(d);
            bytes += docs[d].text.len();
        }
    }
    QueryRun {
        touched: menu.clone(),
        admitted: menu.clone(),
        menu,
        delivered,
        tier_of: HashMap::new(),
        counters: Default::default(),
    }
}

// ------------------------------------------------------------------------------------------
// Gate 3
// ------------------------------------------------------------------------------------------

struct PacketQueryOutcome {
    complete: bool,
    menu_len: usize,
    tier2_menu: usize,
    margin: Option<f64>,
}

fn run_packet(engine: &GenEngine, p: &AtlasPacket) -> Result<Vec<PacketQueryOutcome>> {
    let mut ws = engine.workspace();
    let mut off = TelemetryOff;
    let mut tiers = Vec::new();
    let mut out = Vec::with_capacity(p.queries.len());
    for q in &p.queries {
        let plan = QueryPlan {
            query: &q.text,
            pool: CandidatePoolPolicy::LegacyForMenuDepth(p.primary_depth),
            menu_depth: p.primary_depth,
            budget: DeliveryBudget {
                items: p.item_budget,
                bytes: p.byte_budget,
                tokens: p.token_budget,
            },
        };
        let scored = match engine.acquire_score(plan, &mut ws, &mut off) {
            Ok(s) => s,
            Err(_) => {
                out.push(PacketQueryOutcome {
                    complete: false,
                    menu_len: 0,
                    tier2_menu: 0,
                    margin: None,
                });
                continue;
            }
        };
        scored.candidate_tiers_into(&mut tiers);
        let score_of: HashMap<u64, f64> = tiers.iter().map(|&(id, s, _)| (id, s)).collect();
        let tier_of: HashMap<u64, u8> = tiers.iter().map(|&(id, _, t)| (id, t)).collect();
        let witness_ids: HashSet<u64> = q
            .witness_alternatives
            .iter()
            .flatten()
            .map(|w| w.passage_id)
            .collect();
        let best_w = witness_ids
            .iter()
            .filter_map(|id| score_of.get(id))
            .copied()
            .fold(None, |a: Option<f64>, x| Some(a.map_or(x, |y| y.max(x))));
        let best_f = q
            .semantic_foils
            .iter()
            .filter_map(|f| score_of.get(&f.passage_id))
            .copied()
            .fold(None, |a: Option<f64>, x| Some(a.map_or(x, |y| y.max(x))));
        let margin = match (best_w, best_f) {
            (Some(w), Some(f)) => Some(w - f),
            (Some(_), None) => Some(f64::INFINITY),
            (None, Some(_)) => Some(f64::NEG_INFINITY),
            (None, None) => None,
        };
        let selected = scored.select_menu(&mut off);
        let menu: Vec<u64> = selected.ids().to_vec();
        let outcome = selected.pack(&q.witness_alternatives, &q.semantic_foils, &mut off);
        out.push(PacketQueryOutcome {
            complete: outcome.summary.complete,
            menu_len: menu.len(),
            tier2_menu: menu.iter().filter(|id| tier_of.get(id) == Some(&1)).count(),
            margin,
        });
    }
    Ok(out)
}

fn gate3_compare(name: &str, packets: &[&AtlasPacket], candidate: AcqV01Config) -> Result<Value> {
    let (mut n, mut gen_ok, mut acq_ok, mut regress, mut improve) = (0, 0, 0, 0, 0);
    let mut regressions = Vec::new();
    let (
        mut rs_n,
        mut rs_gen_ok,
        mut rs_acq_ok,
        mut rs_gen_pos,
        mut rs_acq_pos,
        mut rs_margin_drop,
    ) = (0, 0, 0, 0, 0, 0);
    let (
        mut ins_n,
        mut ins_gen_nonempty,
        mut ins_acq_nonempty,
        mut ins_t2_queries,
        mut ins_t2_entries,
    ) = (0, 0, 0, 0, 0);
    let (mut zero_n, mut zero_gen_nonempty, mut zero_acq_nonempty) = (0, 0, 0);
    let (mut t2_queries, mut t2_entries) = (0, 0);
    let (mut mw_n, mut mw_gen, mut mw_acq, mut mw_reg) = (0, 0, 0, 0);
    let (mut hy_n, mut hy_gen, mut hy_acq, mut hy_reg) = (0, 0, 0, 0);
    for p in packets {
        let gen = GenEngine::build(&p.passages, p.multi_field, candidate.base);
        let acq = GenEngine::build_acq(&p.passages, p.multi_field, candidate)
            .map_err(anyhow::Error::msg)?;
        let a = run_packet(&gen, p)?;
        let b = run_packet(&acq, p)?;
        for ((q, x), y) in p.queries.iter().zip(&a).zip(&b) {
            n += 1;
            gen_ok += usize::from(x.complete);
            acq_ok += usize::from(y.complete);
            if x.complete && !y.complete {
                regress += 1;
                regressions.push(
                    json!({"query_id": q.query_id, "sub_type": q.sub_type, "cell_id": q.cell_id}),
                );
            }
            improve += usize::from(!x.complete && y.complete);
            if q.witness_alternatives.iter().any(|a| a.len() >= 2) {
                mw_n += 1;
                mw_gen += usize::from(x.complete);
                mw_acq += usize::from(y.complete);
                mw_reg += usize::from(x.complete && !y.complete);
            }
            if has_hyphen_compound(&q.text) {
                hy_n += 1;
                hy_gen += usize::from(x.complete);
                hy_acq += usize::from(y.complete);
                hy_reg += usize::from(x.complete && !y.complete);
            }
            t2_queries += usize::from(y.tier2_menu > 0);
            t2_entries += y.tier2_menu;
            if q.sub_type.as_deref() == Some("M05.2_adversarial") {
                rs_n += 1;
                rs_gen_ok += usize::from(x.complete);
                rs_acq_ok += usize::from(y.complete);
                rs_gen_pos += usize::from(x.margin.is_some_and(|m| m > 0.0));
                rs_acq_pos += usize::from(y.margin.is_some_and(|m| m > 0.0));
                rs_margin_drop += usize::from(
                    x.margin.is_some_and(|m| m > 0.0) && !y.margin.is_some_and(|m| m > 0.0),
                );
            }
            if q.outcome_insufficient {
                ins_n += 1;
                ins_gen_nonempty += usize::from(x.menu_len > 0);
                ins_acq_nonempty += usize::from(y.menu_len > 0);
                ins_t2_queries += usize::from(y.tier2_menu > 0);
                ins_t2_entries += y.tier2_menu;
            }
            if q.is_zero_overlap_control {
                zero_n += 1;
                zero_gen_nonempty += usize::from(x.menu_len > 0);
                zero_acq_nonempty += usize::from(y.menu_len > 0);
            }
        }
    }
    regressions.truncate(50);
    Ok(json!({
        "packet_set": name,
        "candidate": candidate.label,
        "parent": candidate.base.as_str(),
        "queries": n,
        "parent_complete": gen_ok,
        "candidate_complete": acq_ok,
        "delivery_regressions": regress,
        "delivery_improvements": improve,
        "regression_examples": regressions,
        "queries_with_tier2_in_menu": t2_queries,
        "tier2_menu_entries": t2_entries,
        "role_swap_M05_2_adversarial": {
            "n": rs_n, "parent_complete": rs_gen_ok, "candidate_complete": rs_acq_ok,
            "parent_positive_target_minus_foil_margin": rs_gen_pos,
            "candidate_positive_target_minus_foil_margin": rs_acq_pos,
            "positive_margins_lost": rs_margin_drop,
        },
        "outcome_insufficient": {
            "n": ins_n, "parent_nonempty_menus": ins_gen_nonempty, "candidate_nonempty_menus": ins_acq_nonempty,
            "candidate_queries_with_tier2": ins_t2_queries, "candidate_tier2_entries": ins_t2_entries,
        },
        "complementary_multi_witness": {"n": mw_n, "parent_complete": mw_gen, "candidate_complete": mw_acq, "regressions": mw_reg},
        "hyphenated_compound_queries": {"n": hy_n, "parent_complete": hy_gen, "candidate_complete": hy_acq, "regressions": hy_reg},
        "zero_overlap_controls": {"n": zero_n, "parent_nonempty_menus": zero_gen_nonempty, "candidate_nonempty_menus": zero_acq_nonempty},
    }))
}

// ------------------------------------------------------------------------------------------

const POSTHOC_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_ACQ_V01_POSTHOC_DIAGNOSTIC_V01.json";

/// Post-hoc diagnosis after the v01 Gate-3 failure: (1) attribute the G-E regressions by
/// isolated operator, (2) re-measure v01 to prove it is reproduced unchanged, (3) measure the
/// separately named exploratory `GEN-ACQ-v01.1-posthoc` (M04.1b-r1 defect corrections only).
fn posthoc(root: &Path, inst: &Instrument, lock_sha: &str) -> Result<()> {
    ensure!(
        !root.join(POSTHOC_REL).exists(),
        "append-only: post-hoc file already exists"
    );
    let v02: Bundle = serde_json::from_reader(BufReader::new(File::open(root.join(V02_REL))?))?;
    let ge: AtlasPacket = serde_json::from_reader(BufReader::new(File::open(root.join(GE_REL))?))?;
    let unobs: AtlasPacket =
        serde_json::from_reader(BufReader::new(File::open(root.join(UNOBS_REL))?))?;
    let v02_packets: Vec<&AtlasPacket> = v02.worlds.iter().map(|w| &w.packet).collect();
    let strip = |mut v: Value| {
        if let Value::Object(m) = &mut v {
            m.remove("regression_examples");
        }
        v
    };

    let mut ge_isolated = Vec::new();
    for (label, mask) in [
        ("M07.1a", 1_u8),
        ("M07.1b", 2),
        ("M04.2b", 4),
        ("M04.1b", 8),
    ] {
        let mut c = factorial_config(mask);
        c.label = label;
        ge_isolated.push(strip(gate3_compare("GEN-00 T1 G-E v02 (144)", &[&ge], c)?));
    }
    let mut r1_only = acq("M04.1b-r1");
    r1_only.compound = Some(gen_engine::acq_v01::COMPOUND_R1);
    let v011 = AcqV01Config::gen_acq_v01_1_posthoc();

    let mut s01 = Vec::new();
    for (id, cfg) in [
        ("GEN-ACQ-v01 (re-measured)", AcqV01Config::gen_acq_v01()),
        ("M04.1b-r1 isolated", r1_only),
        ("GEN-ACQ-v01.1-posthoc", v011),
    ] {
        let engine = GenEngine::build_acq(&inst.passages, true, cfg).map_err(anyhow::Error::msg)?;
        let fp = engine.index_footprint().clone();
        let (runs, latency) = run_s01_arm(&engine, inst)?;
        let (mut v, rn) = score_s01(
            id,
            "posthoc",
            &runs,
            inst,
            json!({"latency": latency, "index_bytes_total": fp.total_index_bytes}),
        );
        if let Value::Object(m) = &mut v {
            m.remove("per_query");
        }
        eprintln!("{id:<42} rec={:.3} ndcg={:.3}", rn.0, rn.1);
        s01.push(v);
    }
    let mut gate3 = Vec::new();
    for cfg in [r1_only, v011] {
        gate3.push(gate3_compare("GEN-04 Dev V02 (1,200)", &v02_packets, cfg)?);
        gate3.push(gate3_compare("GEN-00 T1 G-E v02 (144)", &[&ge], cfg)?);
        gate3.push(gate3_compare(
            "GEN-00 T1 unobservable v02 (40)",
            &[&unobs],
            cfg,
        )?);
    }
    let result = json!({
        "schema": "genesis.gen_acq_v01.posthoc_diagnostic/v1",
        "run_id": "GEN-ACQ-V01-POSTHOC-DIAGNOSTIC-V01",
        "disposition": "POST-HOC EXPLORATORY DIAGNOSIS on exposed material. Defined after observing the v01 Gate-3 failure; does not alter or rescue the v01 verdict. AI-only, single operator, not independently reviewed.",
        "arm_lock_sha256": lock_sha,
        "revision": "M04.1b-r1 = retain frozen M04.1 alias inside compound groups + credit each distinct fragment literal once; all quality values unchanged",
        "gate3_ge_isolated_operator_attribution_v01": ge_isolated,
        "s01": s01,
        "gate3": gate3,
    });
    fs::write(root.join(POSTHOC_REL), serde_json::to_vec_pretty(&result)?)?;
    println!("{}", serde_json::to_string_pretty(&result["gate3"])?);
    Ok(())
}

fn has_hyphen_compound(text: &str) -> bool {
    let mut found = false;
    gen_engine::acq_v01::scan_compound_spans(text, |c| {
        if text[c.start..c.end].contains('-') {
            found = true;
        }
    });
    found
}

const V02_LOCK_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_ACQ_V02_ARM_LOCK_V01.json";
const V02_OUTPUT_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_ACQ_V02_GATE_RESULTS_V01.json";

/// GEN-ACQ v02 bounded corrective flight; arms frozen in the v02 lock.
fn run_v02(root: &Path, inst: &Instrument) -> Result<()> {
    let lock_sha =
        sha256_file(&root.join(V02_LOCK_REL)).context("v02 lock must exist before measurement")?;
    ensure!(
        !root.join(V02_OUTPUT_REL).exists(),
        "append-only: v02 results already exist"
    );
    use gen_engine::acq_v01::{COMPOUND_V02, TIER2_V02};
    let mut w = acq("W whole-identifier");
    w.compound = Some(COMPOUND_V02);
    let mut v = acq("V visible-only");
    v.idf_coverage = Some(OovPolicy::VisibleOnly);
    let mut b = acq("B bounded backfill");
    b.tier2 = Some(TIER2_V02);
    let mut st = acq("M04.2b");
    st.stem = Some(STEM_DEFAULT);
    let arms: Vec<(&str, &str, Spec)> = vec![
        (
            "GEN (frozen)",
            "reference",
            Spec::Frozen(FrozenProfile::Gen),
        ),
        (
            "GEN-ACQ-v01 (FAILED, reference)",
            "reference",
            Spec::Acq(AcqV01Config::gen_acq_v01()),
        ),
        (
            "GEN-ACQ-v01.1 (post-hoc, reference)",
            "reference",
            Spec::Acq(AcqV01Config::gen_acq_v01_1_posthoc()),
        ),
        ("W whole-identifier transport", "isolated", Spec::Acq(w)),
        ("V VisibleOnly coverage", "isolated", Spec::Acq(v)),
        ("B bounded quality-gated backfill", "isolated", Spec::Acq(b)),
        ("M04.2b (retained from v01)", "isolated", Spec::Acq(st)),
        (
            "GEN-ACQ-v02",
            "composite",
            Spec::Acq(AcqV01Config::gen_acq_v02()),
        ),
        (
            "GEN-ACQ-v02+META",
            "composite",
            Spec::Acq(AcqV01Config::gen_acq_v02_meta()),
        ),
    ];
    let mut systems = Vec::new();
    for (name, runs, p95) in reference_runs(inst)? {
        let (val, rn) = score_s01(
            &name,
            "reference",
            &runs,
            inst,
            json!({"latency": {"single_pass_p95_us": p95}}),
        );
        eprintln!("{name:<42} rec={:.3} ndcg={:.3}", rn.0, rn.1);
        systems.push(val);
    }
    let hyphen_queries: Vec<usize> = inst
        .queries
        .iter()
        .enumerate()
        .filter(|(_, q)| has_hyphen_compound(&q.query_text))
        .map(|(i, _)| i)
        .collect();
    for (id, family, spec) in &arms {
        let started = Instant::now();
        let engine = build_engine(*spec, &inst.passages, true)?;
        let build_ms = started.elapsed().as_secs_f64() * 1000.0;
        let fp = engine.index_footprint().clone();
        let (runs, latency) = run_s01_arm(&engine, inst)?;
        let hy_recall: f64 = hyphen_queries
            .iter()
            .map(|&i| {
                let g = &inst.grades[&inst.queries[i].query_id];
                let r = g.iter().filter(|&&x| x > 0).count().max(1) as f64;
                runs[i].menu.iter().take(10).filter(|&&d| g[d] > 0).count() as f64 / r
            })
            .sum::<f64>()
            / hyphen_queries.len().max(1) as f64;
        let (val, rn) = score_s01(
            id,
            family,
            &runs,
            inst,
            json!({
                "latency": latency,
                "index_build_ms": build_ms,
                "index_bytes_total": fp.total_index_bytes,
                "hyphenated_compound_queries": {"n": hyphen_queries.len(), "recall_at_10_macro": hy_recall},
            }),
        );
        eprintln!("{id:<42} rec={:.3} ndcg={:.3}", rn.0, rn.1);
        systems.push(val);
    }

    // Gate 1 allocation for the v02 composite.
    let composite = GenEngine::build_acq(&inst.passages, true, AcqV01Config::gen_acq_v02())
        .map_err(anyhow::Error::msg)?;
    let mut ws = composite.workspace();
    let mut off = TelemetryOff;
    for q in &inst.queries {
        composite
            .run(s01_plan(&q.query_text), &mut ws, &[], &[], &mut off)
            .map_err(anyhow::Error::msg)?;
    }
    let before = ws.buffer_capacity_snapshot();
    let ((), q_calls, q_bytes) = count_allocs(|| {
        for q in &inst.queries {
            let out = composite
                .run(s01_plan(&q.query_text), &mut ws, &[], &[], &mut off)
                .unwrap();
            black_box(out.packed_ids().len());
        }
    });
    let mut pack_calls = 0;
    let mut pack_bytes = 0;
    for q in &inst.queries {
        let scored = composite
            .acquire_score(s01_plan(&q.query_text), &mut ws, &mut off)
            .unwrap();
        let selected = scored.select_menu(&mut off);
        let (_, c, bb) = count_allocs(|| {
            let out = selected.pack(&[], &[], &mut off);
            black_box(out.packed_ids().len())
        });
        pack_calls += c;
        pack_bytes += bb;
    }
    let stable = before == ws.buffer_capacity_snapshot();
    let (_, pos_calls, _) = count_allocs(|| black_box(Vec::<u64>::with_capacity(8)));
    let (_, free_calls, _) = count_allocs(|| black_box(17_u64));
    ensure!(
        pos_calls > 0 && free_calls == 0,
        "allocation controls failed"
    );

    let v02b: Bundle = serde_json::from_reader(BufReader::new(File::open(root.join(V02_REL))?))?;
    let ge: AtlasPacket = serde_json::from_reader(BufReader::new(File::open(root.join(GE_REL))?))?;
    let unobs: AtlasPacket =
        serde_json::from_reader(BufReader::new(File::open(root.join(UNOBS_REL))?))?;
    let pk: Vec<&AtlasPacket> = v02b.worlds.iter().map(|w| &w.packet).collect();
    let mut gate3 = Vec::new();
    for (label, cfg) in [
        ("W", w),
        ("V", v),
        ("B", b),
        ("GEN-ACQ-v02", AcqV01Config::gen_acq_v02()),
        ("GEN-ACQ-v02+META", AcqV01Config::gen_acq_v02_meta()),
    ] {
        let mut c = cfg;
        c.label = label;
        gate3.push(gate3_compare("GEN-04 Dev V02 (1,200)", &pk, c)?);
        gate3.push(gate3_compare("GEN-00 T1 G-E v02 (144)", &[&ge], c)?);
        gate3.push(gate3_compare(
            "GEN-00 T1 unobservable v02 (40)",
            &[&unobs],
            c,
        )?);
    }
    let result = json!({
        "schema": "genesis.gen_acq_v02.gate_results/v1",
        "run_id": "GEN-ACQ-V02-GATES-V01",
        "campaign": "GEN Engineering Flight 01 / NAKED ASCENT / OWNER:GO bounded corrective flight v02",
        "disposition": "DEVELOPMENTAL_EXPOSED_MATERIAL (final corrective use of NEON S01); proposed engineering evidence; AI-only, single operator, not independently reviewed",
        "arm_lock_sha256": lock_sha,
        "gate1_allocation_v02": {
            "whole_query_alloc_calls_per_query": q_calls as f64 / inst.queries.len() as f64,
            "whole_query_alloc_bytes_per_query": q_bytes as f64 / inst.queries.len() as f64,
            "direct_pack_alloc_calls_total": pack_calls,
            "direct_pack_alloc_bytes_total": pack_bytes,
            "warm_scratch_capacity_stable": stable,
            "positive_control_calls": pos_calls,
            "free_control_calls": free_calls,
            "stage_telemetry_bytes": StageTelemetry::byte_size(),
        },
        "gate2_s01_systems": systems,
        "gate3_structural_preservation": gate3,
    });
    fs::write(
        root.join(V02_OUTPUT_REL),
        serde_json::to_vec_pretty(&result)?,
    )?;
    Ok(())
}

// ------------------------------------------------------------------------------------------
// GEN-V3-MATH-00 measurement (Flight 02)
// ------------------------------------------------------------------------------------------

const V3_LOCK_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_V3_MATH_LOCK_V01.json";
const V3_OUTPUT_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_V3_MATH_RESULTS_V01.json";

#[derive(Clone, Copy)]
enum V3Arm {
    Gen,
    V02,
    V3(gen_engine::V3Config),
}

fn v3_arm_name(a: V3Arm) -> &'static str {
    match a {
        V3Arm::Gen => "GEN (frozen)",
        V3Arm::V02 => "GEN-ACQ v02 (native)",
        V3Arm::V3(c) => c.label,
    }
}

fn v3_build(a: V3Arm, passages: &[PassageRecord], multi: bool) -> Result<GenEngine> {
    Ok(match a {
        V3Arm::Gen => GenEngine::build(passages, multi, FrozenProfile::Gen),
        V3Arm::V02 => GenEngine::build_acq(passages, multi, AcqV01Config::gen_acq_v02())
            .map_err(anyhow::Error::msg)?,
        V3Arm::V3(c) => GenEngine::build_v3(passages, multi, c).map_err(anyhow::Error::msg)?,
    })
}

struct V3Run {
    base: QueryRun,
    pool: Vec<usize>,
    inventory: Vec<usize>,
    selected: Vec<usize>,
    diag: gen_engine::V3DiagnosticSummary,
}

fn boundary_of(d: usize, r: &V3Run, is_v3: bool, k_r: usize) -> &'static str {
    if r.base.delivered.contains(&d) {
        return "delivered";
    }
    if !r.base.touched.contains(&d) {
        return "not_touched_lexical_visibility";
    }
    if is_v3 {
        match r.inventory.iter().position(|&x| x == d) {
            None => return "not_eligible",
            Some(i) if i >= r.diag.admitted as usize => return "acquisition_capacity_K_A",
            Some(i) if i >= k_r => return "structural_depth_K_R",
            _ => {}
        }
    }
    if !r.pool.contains(&d) {
        return if is_v3 {
            "temporal_or_validity_filter"
        } else {
            "not_admitted"
        };
    }
    if !r.base.menu.contains(&d) {
        return "menu_K_D";
    }
    if is_v3 && !r.selected.contains(&d) {
        return "adaptive_selection";
    }
    "physical_packing"
}

fn run_v3_s01(engine: &GenEngine, inst: &Instrument) -> Result<(Vec<V3Run>, Value, Value)> {
    let mut ws = engine.workspace();
    let mut off = TelemetryOff;
    let mut runs = Vec::new();
    let (mut tiers, mut touched, mut inv, mut sel) =
        (Vec::new(), Vec::new(), Vec::new(), Vec::new());
    for q in &inst.queries {
        let scored = engine
            .acquire_score(s01_plan(&q.query_text), &mut ws, &mut off)
            .map_err(anyhow::Error::msg)?;
        scored.candidate_tiers_into(&mut tiers);
        scored.touched_coverage_into(&mut touched);
        let counters = scored.acq_counters();
        let out = scored.select_menu(&mut off).pack(&[], &[], &mut off);
        let menu: Vec<usize> = out.menu_ids().iter().map(|&x| x as usize).collect();
        let delivered: Vec<usize> = out.packed_ids().iter().map(|&x| x as usize).collect();
        drop(out);
        engine.v3_inventory_into(&ws, &mut inv);
        engine.v3_selected_into(&ws, &mut sel);
        runs.push(V3Run {
            base: QueryRun {
                menu,
                delivered,
                tier_of: tiers.iter().map(|&(id, _, t)| (id as usize, t)).collect(),
                touched: touched.iter().map(|&(id, _)| id as usize).collect(),
                admitted: tiers.iter().map(|&(id, _, _)| id as usize).collect(),
                counters,
            },
            pool: tiers.iter().map(|&(id, _, _)| id as usize).collect(),
            inventory: inv.iter().map(|&x| x as usize).collect(),
            selected: sel.iter().map(|&x| x as usize).collect(),
            diag: engine.v3_diagnostics(&ws),
        });
    }
    for (i, q) in inst.queries.iter().enumerate() {
        let out = engine
            .run(s01_plan(&q.query_text), &mut ws, &[], &[], &mut off)
            .map_err(anyhow::Error::msg)?;
        let packed: Vec<usize> = out.packed_ids().iter().map(|&x| x as usize).collect();
        ensure!(
            packed == runs[i].base.delivered,
            "non-deterministic delivery {}",
            q.query_id
        );
    }
    // Stage-specific and whole-query allocations (warm).
    let (mut a_acq, mut a_menu, mut a_pack, mut b_acq, mut b_menu, mut b_pack) = (0, 0, 0, 0, 0, 0);
    for q in &inst.queries {
        let (scored, c, b) =
            count_allocs(|| engine.acquire_score(s01_plan(&q.query_text), &mut ws, &mut off));
        let scored = scored.map_err(anyhow::Error::msg)?;
        a_acq += c;
        b_acq += b;
        let (selected, c, b) = count_allocs(|| scored.select_menu(&mut off));
        a_menu += c;
        b_menu += b;
        let (_, c, b) =
            count_allocs(|| black_box(selected.pack(&[], &[], &mut off).packed_ids().len()));
        a_pack += c;
        b_pack += b;
    }
    let cap_before = (
        ws.buffer_capacity_snapshot(),
        engine.v3_capacity_snapshot(&ws),
    );
    let mut p50s = Vec::new();
    let mut p95s = Vec::new();
    for _ in 0..SWEEPS {
        let mut lat = Vec::with_capacity(inst.queries.len());
        for q in &inst.queries {
            let t = Instant::now();
            let out = engine
                .run(s01_plan(&q.query_text), &mut ws, &[], &[], &mut off)
                .map_err(anyhow::Error::msg)?;
            black_box(out.packed_ids().len());
            lat.push(t.elapsed().as_secs_f64() * 1e6);
        }
        lat.sort_by(f64::total_cmp);
        p50s.push(percentile(&lat, 0.5));
        p95s.push(percentile(&lat, 0.95));
    }
    let cap_after = (
        ws.buffer_capacity_snapshot(),
        engine.v3_capacity_snapshot(&ws),
    );
    let sweep_p95 = p95s.clone();
    p50s.sort_by(f64::total_cmp);
    p95s.sort_by(f64::total_cmp);
    let n = inst.queries.len() as f64;
    let latency = json!({
        "sweeps": SWEEPS,
        "median_sweep_p50_us": p50s[SWEEPS / 2],
        "median_sweep_p95_us": p95s[SWEEPS / 2],
        "min_sweep_p95_us": p95s[0],
        "max_sweep_p95_us": p95s[SWEEPS - 1],
        "per_sweep_p95_us_in_execution_order": sweep_p95,
        "warm_scratch_capacity_stable": cap_before == cap_after,
    });
    let alloc = json!({
        "acquire_alloc_calls_per_query": a_acq as f64 / n, "acquire_alloc_bytes_per_query": b_acq as f64 / n,
        "menu_alloc_calls_per_query": a_menu as f64 / n, "menu_alloc_bytes_per_query": b_menu as f64 / n,
        "delivery_and_pack_alloc_calls_total": a_pack, "delivery_and_pack_alloc_bytes_total": b_pack,
        "whole_query_alloc_calls_per_query": (a_acq + a_menu + a_pack) as f64 / n,
    });
    Ok((runs, latency, alloc))
}

fn delivery_metrics(runs: &[V3Run], inst: &Instrument, is_v3: bool, k_r: usize) -> Value {
    let (mut items, mut bytes, mut rel_deliv, mut empty) = (0, 0, 0, 0);
    let (mut recall_sum, mut prec_sum, mut prec_n) = (0.0, 0.0, 0);
    let mut stops: BTreeMap<String, usize> = BTreeMap::new();
    let mut boundaries: BTreeMap<&str, usize> = BTreeMap::new();
    let mut lost_kr_relevant = 0;
    let mut menu_beyond_10_relevant = 0;
    let mut cov = [0.0_f64; 3];
    let mut diag_sum = [0_u64; 8];
    let mut per_query = Vec::new();
    for (q, r) in inst.queries.iter().zip(runs) {
        let g = &inst.grades[&q.query_id];
        let rel_total = g.iter().filter(|&&x| x > 0).count().max(1);
        let rd = r.base.delivered.iter().filter(|&&d| g[d] > 0).count();
        items += r.base.delivered.len();
        bytes += r
            .base
            .delivered
            .iter()
            .map(|&d| inst.docs[d].text.len())
            .sum::<usize>();
        rel_deliv += rd;
        empty += usize::from(r.base.delivered.is_empty());
        recall_sum += rd as f64 / rel_total as f64;
        if !r.base.delivered.is_empty() {
            prec_sum += rd as f64 / r.base.delivered.len() as f64;
            prec_n += 1;
        }
        *stops
            .entry(format!("{:?}", r.diag.stop_reason))
            .or_default() += 1;
        let mut q_bound: BTreeMap<&str, usize> = BTreeMap::new();
        for d in (0..g.len()).filter(|&d| g[d] > 0) {
            let b = boundary_of(d, r, is_v3, k_r);
            *boundaries.entry(b).or_default() += 1;
            *q_bound.entry(b).or_default() += 1;
        }
        let cut: Vec<usize> = if is_v3 {
            r.inventory
                .iter()
                .skip(k_r.min(r.diag.admitted as usize))
                .take((r.diag.admitted as usize).saturating_sub(k_r))
                .copied()
                .collect()
        } else {
            Vec::new()
        };
        lost_kr_relevant += cut.iter().filter(|&&d| g[d] > 0).count();
        menu_beyond_10_relevant += r.base.menu.iter().skip(10).filter(|&&d| g[d] > 0).count();
        cov[0] += r.diag.coverage_menu;
        cov[1] += r.diag.coverage_selected;
        cov[2] += r.diag.coverage_delivered;
        let d = r.diag;
        for (slot, v) in diag_sum.iter_mut().zip([
            d.eligible,
            d.admitted,
            d.structurally_scored,
            d.truncated_by_kr,
            d.rank_changes,
            d.inversion_pairs,
            d.utility_evaluations,
            d.bound_violations,
        ]) {
            *slot += u64::from(v);
        }
        per_query.push(json!({
            "query_id": q.query_id,
            "stratum": q.primary_stratum,
            "delivered": r.base.delivered.iter().map(|&d| inst.docs[d].doc_id.clone()).collect::<Vec<_>>(),
            "selected": r.selected.iter().map(|&d| inst.docs[d].doc_id.clone()).collect::<Vec<_>>(),
            "relevant_delivered": rd,
            "relevant_total": rel_total,
            "evidence_recall": rd as f64 / rel_total as f64,
            "delivered_bytes": r.base.delivered.iter().map(|&d| inst.docs[d].text.len()).sum::<usize>(),
            "structural_truncation_ids": cut.iter().map(|&d| inst.docs[d].doc_id.clone()).collect::<Vec<_>>(),
            "relevant_boundaries": q_bound,
            "diag": {
                "touched": d.touched, "visible_groups": d.visible_groups, "zero_visible": d.zero_visible,
                "eligible": d.eligible, "eligible_tier1": d.eligible_tier1, "eligible_tier2": d.eligible_tier2,
                "admitted": d.admitted, "structurally_scored": d.structurally_scored, "pool": d.pool,
                "truncated_by_kr": d.truncated_by_kr, "rank_changes": d.rank_changes, "inversion_pairs": d.inversion_pairs,
                "lexical_bound": d.lexical_bound, "score_bound": d.score_bound, "lexical_ratio_max": d.lexical_ratio_max,
                "score_hat_min": d.score_hat_min, "score_hat_max": d.score_hat_max, "bound_violations": d.bound_violations,
                "menu": d.menu, "selected": d.selected, "delivered": d.delivered, "selected_undelivered": d.selected_undelivered,
                "coverage_menu": d.coverage_menu, "coverage_selected": d.coverage_selected, "coverage_delivered": d.coverage_delivered,
                "utility_evaluations": d.utility_evaluations, "infeasible_skips": d.infeasible_skips,
                "redundancy_sum": d.redundancy_sum, "cost_sum": d.cost_sum, "last_utility": d.last_utility,
                "stop_reason": format!("{:?}", d.stop_reason),
            },
        }));
    }
    let n = inst.queries.len() as f64;
    json!({
        "delivered_items_total": items,
        "delivered_bytes_total": bytes,
        "delivered_relevant_passages": rel_deliv,
        "delivered_packet_precision_micro": rel_deliv as f64 / items.max(1) as f64,
        "delivered_packet_precision_macro_nonempty": if prec_n > 0 { prec_sum / prec_n as f64 } else { 0.0 },
        "evidence_recall_macro": recall_sum / n,
        "empty_deliveries": empty,
        "token_accounting": "not measured by NEON S01 (byte and item budgets only)",
        "stop_reasons": stops,
        "relevant_first_failing_boundary": boundaries,
        "relevant_lost_to_structural_depth": lost_kr_relevant,
        "relevant_in_menu_beyond_rank_10": menu_beyond_10_relevant,
        "mean_coverage_menu_selected_delivered": [cov[0] / n, cov[1] / n, cov[2] / n],
        "v3_diag_totals": {
            "eligible": diag_sum[0], "admitted": diag_sum[1], "structurally_scored": diag_sum[2],
            "truncated_by_kr": diag_sum[3], "rank_changes": diag_sum[4], "inversion_pairs": diag_sum[5],
            "utility_evaluations": diag_sum[6], "bound_violations": diag_sum[7],
        },
        "per_query_delivery": per_query,
    })
}

struct PQ {
    complete: bool,
    menu: usize,
    delivered: usize,
    margin: Option<f64>,
    boundary: &'static str,
}

fn run_packet_v3(engine: &GenEngine, p: &AtlasPacket, is_v3: bool, k_r: usize) -> Result<Vec<PQ>> {
    let mut ws = engine.workspace();
    let mut off = TelemetryOff;
    let (mut tiers, mut touched, mut inv, mut sel) =
        (Vec::new(), Vec::new(), Vec::new(), Vec::new());
    let mut out = Vec::new();
    for q in &p.queries {
        let plan = QueryPlan {
            query: &q.text,
            pool: CandidatePoolPolicy::LegacyForMenuDepth(p.primary_depth),
            menu_depth: p.primary_depth,
            budget: DeliveryBudget {
                items: p.item_budget,
                bytes: p.byte_budget,
                tokens: p.token_budget,
            },
        };
        let Ok(scored) = engine.acquire_score(plan, &mut ws, &mut off) else {
            out.push(PQ {
                complete: false,
                menu: 0,
                delivered: 0,
                margin: None,
                boundary: "query_rejected",
            });
            continue;
        };
        scored.candidate_tiers_into(&mut tiers);
        scored.touched_coverage_into(&mut touched);
        let score_of: HashMap<u64, f64> = tiers.iter().map(|&(id, s, _)| (id, s)).collect();
        let wit: HashSet<u64> = q
            .witness_alternatives
            .iter()
            .flatten()
            .map(|w| w.passage_id)
            .collect();
        let best = |ids: &mut dyn Iterator<Item = u64>| {
            ids.filter_map(|id| score_of.get(&id))
                .copied()
                .fold(None, |a: Option<f64>, x| Some(a.map_or(x, |y| y.max(x))))
        };
        let bw = best(&mut wit.iter().copied());
        let bf = best(&mut q.semantic_foils.iter().map(|f| f.passage_id));
        let margin = match (bw, bf) {
            (Some(w), Some(f)) => Some(w - f),
            (Some(_), None) => Some(f64::INFINITY),
            (None, Some(_)) => Some(f64::NEG_INFINITY),
            _ => None,
        };
        let o =
            scored
                .select_menu(&mut off)
                .pack(&q.witness_alternatives, &q.semantic_foils, &mut off);
        let complete = o.summary.complete;
        let menu: Vec<usize> = o.menu_ids().iter().map(|&x| x as usize).collect();
        let delivered: Vec<usize> = o.packed_ids().iter().map(|&x| x as usize).collect();
        drop(o);
        engine.v3_inventory_into(&ws, &mut inv);
        engine.v3_selected_into(&ws, &mut sel);
        let run = V3Run {
            base: QueryRun {
                menu: menu.clone(),
                delivered: delivered.clone(),
                tier_of: HashMap::new(),
                touched: touched.iter().map(|&(id, _)| id as usize).collect(),
                admitted: Vec::new(),
                counters: Default::default(),
            },
            pool: tiers.iter().map(|&(id, _, _)| id as usize).collect(),
            inventory: inv.iter().map(|&x| x as usize).collect(),
            selected: sel.iter().map(|&x| x as usize).collect(),
            diag: engine.v3_diagnostics(&ws),
        };
        // Earliest failing boundary among undelivered witnesses (pipeline order).
        const ORDER: [&str; 9] = [
            "not_touched_lexical_visibility",
            "not_eligible",
            "not_admitted",
            "acquisition_capacity_K_A",
            "structural_depth_K_R",
            "temporal_or_validity_filter",
            "menu_K_D",
            "adaptive_selection",
            "physical_packing",
        ];
        let mut boundary = if complete {
            "complete"
        } else if wit.is_empty() {
            "no_witness"
        } else {
            "attachment_or_alternative"
        };
        if !complete {
            let found: Vec<&str> = wit
                .iter()
                .map(|&w| boundary_of(w as usize, &run, is_v3, k_r))
                .filter(|b| *b != "delivered")
                .collect();
            if let Some(b) = ORDER.iter().find(|o| found.contains(o)) {
                boundary = b;
            }
        }
        out.push(PQ {
            complete,
            menu: menu.len(),
            delivered: delivered.len(),
            margin,
            boundary,
        });
    }
    Ok(out)
}

fn gate3_v3(
    name: &str,
    packets: &[&AtlasPacket],
    arms: &[V3Arm],
    second_label: &str,
) -> Result<Value> {
    let mut per_arm: Vec<Vec<(String, Option<String>, bool, bool, usize, PQ)>> =
        arms.iter().map(|_| Vec::new()).collect();
    for p in packets {
        for (ai, &arm) in arms.iter().enumerate() {
            let e = v3_build(arm, &p.passages, p.multi_field)?;
            let (is_v3, k_r) = match arm {
                V3Arm::V3(c) => (true, c.structural_depth),
                _ => (false, usize::MAX),
            };
            for (q, r) in p.queries.iter().zip(run_packet_v3(&e, p, is_v3, k_r)?) {
                let multi = q.witness_alternatives.iter().any(|a| a.len() >= 2);
                per_arm[ai].push((
                    q.query_id.clone(),
                    q.sub_type.clone(),
                    q.outcome_insufficient,
                    q.is_zero_overlap_control,
                    usize::from(multi),
                    r,
                ));
            }
        }
    }
    let gen = &per_arm[0];
    let v02 = &per_arm[1];
    let mut rows = Vec::new();
    for (ai, &arm) in arms.iter().enumerate() {
        let me = &per_arm[ai];
        let cmp = |base: &Vec<(String, Option<String>, bool, bool, usize, PQ)>| {
            let mut reg: BTreeMap<&str, usize> = BTreeMap::new();
            let (mut r, mut i) = (0, 0);
            let mut ex = Vec::new();
            for (x, y) in base.iter().zip(me) {
                if x.5.complete && !y.5.complete {
                    r += 1;
                    *reg.entry(y.5.boundary).or_default() += 1;
                    if ex.len() < 12 {
                        ex.push(json!([y.0, y.1, y.5.boundary]));
                    }
                }
                i += usize::from(!x.5.complete && y.5.complete);
            }
            json!({"regressions": r, "improvements": i, "regression_boundaries": reg, "examples": ex})
        };
        let rs: Vec<_> = me
            .iter()
            .filter(|x| x.1.as_deref() == Some("M05.2_adversarial"))
            .collect();
        let ins: Vec<_> = me.iter().filter(|x| x.2).collect();
        let zero: Vec<_> = me.iter().filter(|x| x.3).collect();
        let mw: Vec<_> = me.iter().filter(|x| x.4 == 1).collect();
        rows.push(json!({
            "packet_set": name,
            "arm": v3_arm_name(arm),
            "queries": me.len(),
            "complete": me.iter().filter(|x| x.5.complete).count(),
            "vs_frozen_gen": cmp(gen),
            second_label: cmp(v02),
            "role_swap_M05_2_adversarial": {
                "n": rs.len(),
                "delivered_complete": rs.iter().filter(|x| x.5.complete).count(),
                "positive_target_minus_foil_margin": rs.iter().filter(|x| x.5.margin.is_some_and(|m| m > 0.0)).count(),
            },
            "complementary_multi_witness": {"n": mw.len(), "complete": mw.iter().filter(|x| x.5.complete).count()},
            "outcome_insufficient": {"n": ins.len(), "nonempty_menu": ins.iter().filter(|x| x.5.menu > 0).count(), "nonempty_delivery": ins.iter().filter(|x| x.5.delivered > 0).count()},
            "zero_overlap_controls": {"n": zero.len(), "nonempty_menu": zero.iter().filter(|x| x.5.menu > 0).count(), "nonempty_delivery": zero.iter().filter(|x| x.5.delivered > 0).count()},
            "per_query": me.iter().map(|x| json!([x.0, x.5.complete, x.5.menu, x.5.delivered, x.5.margin.map(|m| if m.is_finite() { json!(m) } else { json!(m.to_string()) }), x.5.boundary])).collect::<Vec<_>>(),
        }));
    }
    Ok(Value::Array(rows))
}

fn run_v3(root: &Path, inst: &Instrument) -> Result<()> {
    let lock_sha =
        sha256_file(&root.join(V3_LOCK_REL)).context("V3 lock must exist before measurement")?;
    ensure!(
        !root.join(V3_OUTPUT_REL).exists(),
        "append-only: V3 results already exist"
    );
    let mut arms = vec![V3Arm::Gen, V3Arm::V02];
    arms.extend(gen_engine::V3Config::matrix().into_iter().map(V3Arm::V3));
    let mut systems = Vec::new();
    for (name, runs, p95) in reference_runs(inst)? {
        let (v, rn) = score_s01(
            &name,
            "reference",
            &runs,
            inst,
            json!({"latency": {"single_pass_p95_us": p95}}),
        );
        eprintln!("{name:<26} rec={:.3} ndcg={:.3}", rn.0, rn.1);
        systems.push(v);
    }
    let mut summary: BTreeMap<String, (f64, f64, Value)> = BTreeMap::new();
    let mut order = Vec::new();
    for &arm in &arms {
        let name = v3_arm_name(arm);
        order.push(name);
        let started = Instant::now();
        let engine = v3_build(arm, &inst.passages, true)?;
        let build_ms = started.elapsed().as_secs_f64() * 1000.0;
        let fp = engine.index_footprint().clone();
        let (runs, latency, alloc) = run_v3_s01(&engine, inst)?;
        let (is_v3, k_r) = match arm {
            V3Arm::V3(c) => (true, c.structural_depth),
            _ => (false, usize::MAX),
        };
        let delivery = delivery_metrics(&runs, inst, is_v3, k_r);
        let base: Vec<QueryRun> = runs.into_iter().map(|r| r.base).collect();
        let (mut v, rn) = score_s01(
            name,
            "gen-v3-matrix",
            &base,
            inst,
            json!({
                "latency": latency, "allocation": alloc, "index_build_ms": build_ms, "index_bytes_total": fp.total_index_bytes,
                "structural_depth_K_R": if is_v3 { json!(k_r) } else { json!("native") },
                "delivered_evidence": delivery.clone(),
            }),
        );
        if let Value::Object(m) = &mut v {
            m.insert("execution_order_index".into(), json!(order.len() - 1));
        }
        eprintln!(
            "{name:<26} rec={:.3} ndcg={:.3} unrel={} deliv_rel={} deliv_items={}",
            rn.0,
            rn.1,
            v["unrelated_tag_in_top10"],
            delivery["delivered_relevant_passages"],
            delivery["delivered_items_total"]
        );
        summary.insert(name.to_string(), (rn.0, rn.1, json!({
            "unrelated": v["unrelated_tag_in_top10"], "grade0": v["grade0_in_top10"], "relevant_precision": v["relevant_precision_at_10"],
            "delivered_relevant": delivery["delivered_relevant_passages"], "delivered_items": delivery["delivered_items_total"],
            "delivered_precision": delivery["delivered_packet_precision_micro"], "evidence_recall": delivery["evidence_recall_macro"],
            "complete_sets": v["complete_component_sets_delivered"], "p95": v["latency"]["median_sweep_p95_us"],
        })));
        systems.push(v);
    }
    // 2x2 accessibility x structural depth factorial.
    let get = |k: &str, f: &dyn Fn(&(f64, f64, Value)) -> f64| f(&summary[k]);
    let mut factorial = BTreeMap::new();
    let metrics: Vec<(&str, Box<dyn Fn(&(f64, f64, Value)) -> f64>)> = vec![
        ("recall_at_10", Box::new(|x: &(f64, f64, Value)| x.0)),
        ("ndcg_at_10", Box::new(|x: &(f64, f64, Value)| x.1)),
        (
            "unrelated_tag_top10",
            Box::new(|x: &(f64, f64, Value)| x.2["unrelated"].as_f64().unwrap_or(0.0)),
        ),
        (
            "relevant_precision_at_10",
            Box::new(|x: &(f64, f64, Value)| x.2["relevant_precision"].as_f64().unwrap_or(0.0)),
        ),
        (
            "delivered_relevant",
            Box::new(|x: &(f64, f64, Value)| x.2["delivered_relevant"].as_f64().unwrap_or(0.0)),
        ),
        (
            "evidence_recall",
            Box::new(|x: &(f64, f64, Value)| x.2["evidence_recall"].as_f64().unwrap_or(0.0)),
        ),
    ];
    for (m, f) in &metrics {
        let (a0b0, a1b0, a0b1, a1b1) = (
            get("V3-0", f),
            get("V3-A", f),
            get("V3-B", f),
            get("V3-AB", f),
        );
        factorial.insert(
            m.to_string(),
            json!({
                "V3-0": a0b0, "V3-A": a1b0, "V3-B": a0b1, "V3-AB": a1b1,
                "main_effect_continuous_A": ((a1b0 + a1b1) - (a0b0 + a0b1)) / 2.0,
                "main_effect_depth24_B": ((a0b1 + a1b1) - (a0b0 + a1b0)) / 2.0,
                "interaction_difference_of_differences": (a1b1 - a0b1) - (a1b0 - a0b0),
            }),
        );
    }
    let mut adaptive = BTreeMap::new();
    for arm in ["V3-AB-Ratio", "V3-ABC"] {
        let mut d = BTreeMap::new();
        for (m, f) in &metrics {
            d.insert(m.to_string(), json!(get(arm, f) - get("V3-AB", f)));
        }
        adaptive.insert(arm, d);
    }

    let v02b: Bundle = serde_json::from_reader(BufReader::new(File::open(root.join(V02_REL))?))?;
    let ge: AtlasPacket = serde_json::from_reader(BufReader::new(File::open(root.join(GE_REL))?))?;
    let un: AtlasPacket =
        serde_json::from_reader(BufReader::new(File::open(root.join(UNOBS_REL))?))?;
    let pk: Vec<&AtlasPacket> = v02b.worlds.iter().map(|w| &w.packet).collect();
    let mut gate3 = Vec::new();
    for (name, set) in [
        ("GEN-04 Dev V02 (1,200)", pk.clone()),
        ("GEN-00 T1 G-E v02 (144)", vec![&ge]),
        ("GEN-00 T1 unobservable v02 (40)", vec![&un]),
    ] {
        eprintln!("gate3 {name}");
        gate3.push(gate3_v3(name, &set, &arms, "vs_gen_acq_v02")?);
    }
    let (_, pos, _) = count_allocs(|| black_box(Vec::<u64>::with_capacity(8)));
    let (_, free, _) = count_allocs(|| black_box(17_u64));
    ensure!(pos > 0 && free == 0, "allocation controls failed");
    let result = json!({
        "schema": "genesis.gen_v3_math.results/v1",
        "run_id": "GEN-V3-MATH-00-RESULTS-V01",
        "campaign": "GEN Engineering Flight 02 / GEN-V3-MATH-00 / The Three Laws of Computational Retrieval",
        "disposition": "EXPOSED developmental material (NEON S01 + GEN-00/04 instruments); proposed research evidence; AI-only, single operator, not independently reviewed",
        "lock_sha256": lock_sha,
        "execution_order": {"references": ["SQLite FTS5", "Canonical Phoenix QPS V2.01"], "arms_in_order": order, "per_arm": "build, 40-query capture, determinism replay, per-stage allocation pass, 11 timed sweeps"},
        "allocation_controls": {"positive_calls": pos, "free_calls": free},
        "s01_systems": systems,
        "s01_factorial_accessibility_x_depth": factorial,
        "s01_adaptive_minus_v3_ab": adaptive,
        "gate3": gate3,
    });
    fs::write(
        root.join(V3_OUTPUT_REL),
        serde_json::to_vec_pretty(&result)?,
    )?;
    let compact: BTreeMap<_, _> = summary
        .iter()
        .map(|(k, (r, n, x))| (k.clone(), json!({"rec": r, "ndcg": n, "x": x})))
        .collect();
    println!("{}", serde_json::to_string_pretty(&compact)?);
    println!("{}", serde_json::to_string_pretty(&factorial)?);
    Ok(())
}

// ------------------------------------------------------------------------------------------
// GEN-V3-ENTROPY-00 (Flight 04)
// ------------------------------------------------------------------------------------------

const ENT_LOCK_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_V3_ENTROPY_LOCK_V01.json";
const ENT_MU_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_V3_ENTROPY_MU_V01.json";
const ENT_OUT_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_V3_ENTROPY_RESULTS_V01.json";

fn s01_passages_and_queries(root: &Path) -> Result<(Vec<PassageRecord>, Vec<QueryRow>)> {
    let corpus: CorpusFile =
        serde_json::from_reader(BufReader::new(File::open(root.join(CORPUS_REL))?))?;
    let queries: QueryFile =
        serde_json::from_reader(BufReader::new(File::open(root.join(QUERIES_REL))?))?;
    let passages = corpus
        .docs
        .iter()
        .enumerate()
        .map(|(i, d)| PassageRecord {
            id: i as u64,
            title: d.title.clone(),
            text: d.text.clone(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect();
    Ok((passages, queries.queries))
}

/// mu: computed from the exposed S01 query strings and corpus statistics only. No qrels and no
/// retrieval outcome are read; only the E4 per-query entropy preparation is used.
fn run_entropy_mu(root: &Path) -> Result<()> {
    ensure!(
        !root.join(ENT_MU_REL).exists(),
        "append-only: mu already recorded"
    );
    let (passages, queries) = s01_passages_and_queries(root)?;
    let arm = gen_engine::V3Config::entropy_arm(
        "E4 RESO-ENT",
        gen_engine::entropy_math::EntropyArm::ResoEntropy,
    );
    let e = GenEngine::build_v3(&passages, true, arm).map_err(anyhow::Error::msg)?;
    let mut ws = e.workspace();
    let mut off = TelemetryOff;
    let (mut sum_e, mut sum_v) = (0.0_f64, 0_u64);
    let mut per_query = Vec::new();
    for q in &queries {
        let _ = e
            .acquire_score(s01_plan(&q.query_text), &mut ws, &mut off)
            .map_err(anyhow::Error::msg)?;
        let d = e.entropy_diagnostics(&ws);
        sum_e += d.sum_e;
        sum_v += u64::from(d.visible_groups);
        per_query.push(
            json!({"query_id": q.query_id, "visible_groups": d.visible_groups, "sum_e": d.sum_e}),
        );
    }
    let mu = sum_e / sum_v.max(1) as f64;
    let out = json!({
        "schema": "genesis.gen_v3_entropy.mu/v1",
        "definition": "mu = sum_q sum_{g in V_q} E_g / sum_q |V_q| over the 40 exposed NEON S01 query strings, E_g from the historical ResoRank statistic over the S01 corpus; no qrels or retrieval outcomes read",
        "mu": mu,
        "mu_f32": mu as f32,
        "total_visible_groups": sum_v,
        "per_query": per_query,
    });
    fs::write(root.join(ENT_MU_REL), serde_json::to_vec_pretty(&out)?)?;
    println!("mu = {mu:.9}  (visible groups {sum_v})");
    Ok(())
}

fn spearman(a: &[f64], b: &[f64]) -> f64 {
    fn ranks(v: &[f64]) -> Vec<f64> {
        let mut idx: Vec<usize> = (0..v.len()).collect();
        idx.sort_by(|&i, &j| v[i].total_cmp(&v[j]));
        let mut r = vec![0.0; v.len()];
        let mut i = 0;
        while i < idx.len() {
            let mut j = i;
            while j + 1 < idx.len() && v[idx[j + 1]] == v[idx[i]] {
                j += 1;
            }
            let avg = (i + j) as f64 / 2.0 + 1.0;
            for k in i..=j {
                r[idx[k]] = avg;
            }
            i = j + 1;
        }
        r
    }
    let (ra, rb) = (ranks(a), ranks(b));
    let n = ra.len() as f64;
    if n < 2.0 {
        return f64::NAN;
    }
    let (ma, mb) = (ra.iter().sum::<f64>() / n, rb.iter().sum::<f64>() / n);
    let cov: f64 = ra.iter().zip(&rb).map(|(x, y)| (x - ma) * (y - mb)).sum();
    let va: f64 = ra.iter().map(|x| (x - ma).powi(2)).sum();
    let vb: f64 = rb.iter().map(|y| (y - mb).powi(2)).sum();
    cov / (va * vb).sqrt()
}

fn quantiles(mut v: Vec<f64>) -> Value {
    v.sort_by(f64::total_cmp);
    if v.is_empty() {
        return json!(null);
    }
    let q = |p: f64| v[((v.len() - 1) as f64 * p).round() as usize];
    json!({"n": v.len(), "min": q(0.0), "p10": q(0.1), "p25": q(0.25), "median": q(0.5), "p75": q(0.75), "p90": q(0.9), "max": q(1.0), "mean": v.iter().sum::<f64>() / v.len() as f64})
}

fn distributional_diagnostics(engine: &GenEngine) -> Value {
    let rows = engine.entropy_term_rows();
    let ix = engine.entropy_index().expect("entropy index");
    let n = ix.n_docs as f64;
    let mut by_channel = BTreeMap::new();
    for chan in ["lit", "alias", "stem", "compound"] {
        let r: Vec<_> = rows.iter().filter(|x| x.channel == chan).collect();
        let multi: Vec<_> = r.iter().filter(|x| x.df >= 2).collect();
        let f = |g: &dyn Fn(&&&gen_engine::direct_runtime::EntropyTermRow) -> f64| {
            multi.iter().map(g).collect::<Vec<f64>>()
        };
        let (pr, pw, pn, idf, df, occ) = (
            f(&|x| x.pci_rate),
            f(&|x| x.pci_raw),
            f(&|x| x.pci_ntf),
            f(&|x| x.idf),
            f(&|x| f64::from(x.df)),
            f(&|x| f64::from(x.total_occ)),
        );
        by_channel.insert(chan, json!({
            "terms": r.len(),
            "terms_df_ge_2": multi.len(),
            "singleton_terms_h_is_1": r.iter().filter(|x| x.df == 1).count(),
            "pci_rate_norm_df_ge_2": quantiles(pr.clone()),
            "pci_raw_norm_df_ge_2": quantiles(pw.clone()),
            "pci_ntf_norm_df_ge_2": quantiles(pn.clone()),
            "spearman_pci_rate_vs_idf": spearman(&pr, &idf),
            "spearman_pci_rate_vs_df": spearman(&pr, &df),
            "spearman_pci_rate_vs_total_occurrences": spearman(&pr, &occ),
            "spearman_pci_raw_vs_pci_rate": spearman(&pw, &pr),
            "spearman_pci_ntf_vs_pci_rate": spearman(&pn, &pr),
            "mean_abs_raw_minus_rate": pw.iter().zip(&pr).map(|(a, b)| (a - b).abs()).sum::<f64>() / pr.len().max(1) as f64,
        }));
    }
    let lit: Vec<_> = rows.iter().filter(|x| x.channel == "lit").collect();
    let mut cohorts = BTreeMap::new();
    for (lo, hi, name) in [
        (2, 2, "df=2"),
        (3, 4, "df=3-4"),
        (5, 9, "df=5-9"),
        (10, 19, "df=10-19"),
        (20, 37, "df=20-37"),
        (38, usize::MAX, "df>=38 (df/N>0.25)"),
    ] {
        let c: Vec<f64> = lit
            .iter()
            .filter(|x| (x.df as usize) >= lo && (x.df as usize) <= hi)
            .map(|x| x.pci_rate)
            .collect();
        cohorts.insert(name, quantiles(c));
    }
    let is_ident = |t: &str| t.contains('_') || t.chars().any(|c| c.is_ascii_digit());
    let mut top: Vec<_> = lit.iter().filter(|x| x.df >= 3).collect();
    top.sort_by(|a, b| {
        b.pci_rate
            .total_cmp(&a.pci_rate)
            .then_with(|| a.term.cmp(&b.term))
    });
    let top_rows: Vec<Value> = top.iter().take(25).map(|x| json!({"term": x.term, "df": x.df, "occ": x.total_occ, "idf": x.idf, "pci_rate": x.pci_rate, "pci_raw": x.pci_raw, "h": x.h, "H_R": x.historical_entropy})).collect();
    let generic: Vec<f64> = lit
        .iter()
        .filter(|x| f64::from(x.df) / n > 0.25)
        .map(|x| x.pci_rate)
        .collect();
    let idents: Vec<f64> = lit
        .iter()
        .filter(|x| x.df >= 2 && is_ident(&x.term))
        .map(|x| x.pci_rate)
        .collect();
    let words: Vec<f64> = lit
        .iter()
        .filter(|x| x.df >= 2 && !is_ident(&x.term))
        .map(|x| x.pci_rate)
        .collect();
    // Historical statistic versus df at fixed (minimal) frequency: tf=1 everywhere.
    let tf1: Vec<_> = lit.iter().filter(|x| x.total_occ == x.df).collect();
    json!({
        "documents": ix.n_docs,
        "per_channel": by_channel,
        "lit_pci_rate_by_df_cohort": cohorts,
        "lit_top25_concentrated_df_ge_3": top_rows,
        "lit_generic_terms_df_over_N_gt_0_25": quantiles(generic),
        "lit_identifier_like_df_ge_2": quantiles(idents),
        "lit_word_like_df_ge_2": quantiles(words),
        "historical_entropy_tf1_only_terms_spearman_vs_df": spearman(&tf1.iter().map(|x| x.historical_entropy).collect::<Vec<_>>(), &tf1.iter().map(|x| f64::from(x.df)).collect::<Vec<_>>()),
        "historical_entropy_all_lit_spearman_vs_df": spearman(&lit.iter().map(|x| x.historical_entropy).collect::<Vec<_>>(), &lit.iter().map(|x| f64::from(x.df)).collect::<Vec<_>>()),
        "raw_pci_out_of_range_before_clamp": {"lit": ix.lit.out_of_range, "alias": ix.alias.out_of_range, "stem": ix.stem.out_of_range, "compound": ix.compound.out_of_range},
        "duplicate_occurrences_removed": ix.duplicate_occurrences_removed,
        "occurrence_mapping": "lit: one physical token = one occurrence; stem: each eligible non-protected token maps to exactly one inflection key; alias (M04.1): one per whitespace span; compound: one surface key and one identity key per raw compound span (separate terms, never summed); morph: unused. Mass counted as distinct (field, position) per term and document.",
        "length_units": "occurrence rate x = f / l with l = number of indexed literal token occurrences of the document (title + body as indexed)",
    })
}

fn entropy_arms(mu: f32) -> Vec<(&'static str, V3Arm)> {
    use gen_engine::entropy_math::EntropyArm as A;
    use gen_engine::V3Config as C;
    vec![
        ("GEN (frozen)", V3Arm::Gen),
        ("E0 V3-AB", V3Arm::V3(C::v3_ab())),
        (
            "E1 PCI-C",
            V3Arm::V3(C::entropy_arm("E1 PCI-C", A::PciCoverage)),
        ),
        (
            "E2 PCI-L",
            V3Arm::V3(C::entropy_arm("E2 PCI-L", A::PciLexical)),
        ),
        (
            "E3a ADD-UNIT",
            V3Arm::V3(C::entropy_arm("E3a ADD-UNIT", A::AddUnit)),
        ),
        (
            "E3b ADD-MEAN",
            V3Arm::V3(C::entropy_arm("E3b ADD-MEAN", A::AddMean { mu })),
        ),
        (
            "E4 RESO-ENT",
            V3Arm::V3(C::entropy_arm("E4 RESO-ENT", A::ResoEntropy)),
        ),
    ]
}

/// Per-query comparison against E0 with the entropy view and term contributions of every
/// query whose top-10 or nDCG@10 changed.
fn entropy_query_changes(
    inst: &Instrument,
    e0: &GenEngine,
    arm_engine: &GenEngine,
    e0_runs: &[V3Run],
    runs: &[V3Run],
) -> Result<Value> {
    let mut off = TelemetryOff;
    let (mut w0, mut wa) = (e0.workspace(), arm_engine.workspace());
    let mut rows = Vec::new();
    let (mut improved, mut degraded, mut pool_changed, mut enter, mut leave) = (0, 0, 0, 0, 0);
    let mut ratio_means = Vec::new();
    let mut coefs = Vec::new();
    for (i, q) in inst.queries.iter().enumerate() {
        let g = &inst.grades[&q.query_id];
        let (a, b) = (&e0_runs[i], &runs[i]);
        let top = |r: &V3Run| r.base.menu.iter().take(10).copied().collect::<Vec<_>>();
        let (t0, t1) = (top(a), top(b));
        let (n0, n1) = (ndcg_of(&t0, g), ndcg_of(&t1, g));
        let s0: HashSet<usize> = a.pool.iter().copied().collect();
        let s1: HashSet<usize> = b.pool.iter().copied().collect();
        let entered: Vec<usize> = b.pool.iter().copied().filter(|d| !s0.contains(d)).collect();
        let left: Vec<usize> = a.pool.iter().copied().filter(|d| !s1.contains(d)).collect();
        pool_changed += usize::from(!entered.is_empty() || !left.is_empty());
        enter += entered.len();
        leave += left.len();
        let _ = arm_engine
            .acquire_score(s01_plan(&q.query_text), &mut wa, &mut off)
            .map_err(anyhow::Error::msg)?;
        let d = arm_engine.entropy_diagnostics(&wa);
        ratio_means.push(d.additive_ratio_mean);
        coefs.push(json!({"query_id": q.query_id, "visible_groups": d.visible_groups, "sum_e": d.sum_e, "additive_coefficient": d.additive_coefficient, "additive_ratio_mean": d.additive_ratio_mean, "additive_ratio_max": d.additive_ratio_max}));
        if t0 == t1 && (n1 - n0).abs() < 1e-12 {
            continue;
        }
        improved += usize::from(n1 > n0 + 1e-12);
        degraded += usize::from(n1 < n0 - 1e-12);
        let groups: Vec<Value> = arm_engine
            .entropy_group_rows(&wa)
            .into_iter()
            .map(|r| json!({"term": r.term, "channel": r.channel, "df": r.df, "idf": r.idf, "J_norm": r.pci_j_norm, "h": r.pci_h, "H_R": r.historical_entropy, "E_g": r.e_g, "visible_share": r.visible_share, "pci_share": r.pci_share}))
            .collect();
        // Winner strengths of the documents that entered or left the top 10.
        let mut f0 = Vec::new();
        let mut f1 = Vec::new();
        e0.acquire_score(s01_plan(&q.query_text), &mut w0, &mut off)
            .map_err(anyhow::Error::msg)?
            .pool_features_into(&mut f0);
        arm_engine
            .acquire_score(s01_plan(&q.query_text), &mut wa, &mut off)
            .map_err(anyhow::Error::msg)?
            .pool_features_into(&mut f1);
        let feat = |f: &[(u64, f64, Vec<f32>)], d: usize| {
            f.iter()
                .find(|x| x.0 as usize == d)
                .map(|x| json!({"score": x.1, "group_winner_scores": x.2}))
        };
        let moved: Vec<Value> = t1
            .iter()
            .filter(|d| !t0.contains(d))
            .map(|&d| json!({"doc": inst.docs[d].doc_id, "direction": "entered_top10", "grade": g[d], "e0": feat(&f0, d), "arm": feat(&f1, d)}))
            .chain(t0.iter().filter(|d| !t1.contains(d)).map(|&d| json!({"doc": inst.docs[d].doc_id, "direction": "left_top10", "grade": g[d], "e0": feat(&f0, d), "arm": feat(&f1, d)})))
            .collect();
        rows.push(json!({
            "query_id": q.query_id, "stratum": q.primary_stratum,
            "ndcg_e0": n0, "ndcg_arm": n1, "delta_ndcg": n1 - n0,
            "recall_e0": t0.iter().filter(|&&x| g[x] > 0).count(), "relevant_top10_arm": t1.iter().filter(|&&x| g[x] > 0).count(),
            "pool_entered": entered.iter().map(|&x| inst.docs[x].doc_id.clone()).collect::<Vec<_>>(),
            "pool_left": left.iter().map(|&x| inst.docs[x].doc_id.clone()).collect::<Vec<_>>(),
            "query_groups": groups, "moved_documents": moved,
            "entropy": {"sum_e": d.sum_e, "additive_coefficient": d.additive_coefficient, "additive_ratio_mean": d.additive_ratio_mean},
        }));
    }
    Ok(json!({
        "queries_changed": rows.len(), "ndcg_improved": improved, "ndcg_degraded": degraded,
        "queries_with_structural_pool_change": pool_changed, "pool_entries": enter, "pool_exits": leave,
        "additive_ratio_mean_over_queries": quantiles(ratio_means),
        "per_query_entropy": coefs,
        "changed_queries": rows,
    }))
}

fn stage_timing(engine: &GenEngine, inst: &Instrument) -> Result<Value> {
    let mut ws = engine.workspace();
    let (mut a, mut m, mut p) = (Vec::new(), Vec::new(), Vec::new());
    for _ in 0..SWEEPS {
        let (mut sa, mut sm, mut sp) = (0_u64, 0_u64, 0_u64);
        for q in &inst.queries {
            let mut t = StageTelemetry::default();
            engine
                .run(s01_plan(&q.query_text), &mut ws, &[], &[], &mut t)
                .map_err(anyhow::Error::msg)?;
            sa += t.acquisition_score_ns;
            sm += t.menu_select_ns;
            sp += t.evidence_pack_ns;
        }
        let n = inst.queries.len() as f64;
        a.push(sa as f64 / n / 1000.0);
        m.push(sm as f64 / n / 1000.0);
        p.push(sp as f64 / n / 1000.0);
    }
    for v in [&mut a, &mut m, &mut p] {
        v.sort_by(f64::total_cmp);
    }
    Ok(
        json!({"sweeps": SWEEPS, "median_mean_acquire_score_us": a[SWEEPS / 2], "median_mean_menu_us": m[SWEEPS / 2], "median_mean_pack_us": p[SWEEPS / 2], "note": "acquire/score includes query preparation, lexical accumulation, PCI/entropy preparation and structural scoring"}),
    )
}

fn run_entropy(root: &Path, inst: &Instrument) -> Result<()> {
    let lock: Value =
        serde_json::from_slice(&fs::read(root.join(ENT_LOCK_REL)).context("lock must exist")?)?;
    let lock_sha = sha256_file(&root.join(ENT_LOCK_REL))?;
    ensure!(
        !root.join(ENT_OUT_REL).exists(),
        "append-only: entropy results exist"
    );
    let mu = lock["frozen_constants"]["mu_f32"]
        .as_f64()
        .context("frozen mu")? as f32;
    let arms = entropy_arms(mu);
    let mut systems = Vec::new();
    for (name, runs, p95) in reference_runs(inst)? {
        let (v, rn) = score_s01(
            &name,
            "reference",
            &runs,
            inst,
            json!({"latency": {"single_pass_p95_us": p95}}),
        );
        eprintln!("{name:<20} rec={:.3} ndcg={:.3}", rn.0, rn.1);
        systems.push(v);
    }
    let e0 = v3_build(arms[1].1, &inst.passages, true)?;
    let (e0_runs, _, _) = run_v3_s01(&e0, inst)?;
    let mut changes = BTreeMap::new();
    let mut index_costs = BTreeMap::new();
    let mut diagnostics = Value::Null;
    for &(name, arm) in &arms {
        let started = Instant::now();
        let engine = v3_build(arm, &inst.passages, true)?;
        let build_ms = started.elapsed().as_secs_f64() * 1000.0;
        let fp = engine.index_footprint().clone();
        if let Some(ix) = engine.entropy_index() {
            index_costs.insert(name, json!({"entropy_stats_build_ms": ix.build_ns as f64 / 1e6, "scoring_bytes": ix.scoring_bytes, "diagnostic_bytes": ix.diagnostic_bytes, "total_index_bytes": fp.total_index_bytes, "entropy_index_bytes": fp.entropy_index_bytes}));
            if diagnostics.is_null() {
                diagnostics = distributional_diagnostics(&engine);
            }
        }
        let (runs, latency, alloc) = run_v3_s01(&engine, inst)?;
        let (is_v3, k_r) = match arm {
            V3Arm::V3(c) => (true, c.structural_depth),
            _ => (false, usize::MAX),
        };
        let delivery = delivery_metrics(&runs, inst, is_v3, k_r);
        if is_v3 && name != "E0 V3-AB" {
            changes.insert(
                name,
                entropy_query_changes(inst, &e0, &engine, &e0_runs, &runs)?,
            );
        }
        let timing = stage_timing(&engine, inst)?;
        let base: Vec<QueryRun> = runs.into_iter().map(|r| r.base).collect();
        let (v, rn) = score_s01(
            name,
            "gen-v3-entropy",
            &base,
            inst,
            json!({
                "latency": latency, "allocation": alloc, "stage_timing": timing,
                "index_build_ms": build_ms, "index_bytes_total": fp.total_index_bytes,
                "delivered_evidence": delivery,
            }),
        );
        eprintln!(
            "{name:<20} rec={:.3} ndcg={:.3} unrel={} deliv_rel={}",
            rn.0,
            rn.1,
            v["unrelated_tag_in_top10"],
            v["delivered_evidence"]["delivered_relevant_passages"]
        );
        systems.push(v);
    }
    // Identity: E0 reproduces the recorded Flight-02 V3-AB deliveries (S01 and Gate 3).
    let f02: Value = serde_json::from_slice(&fs::read(
        root.join(r"experiments\genesis-gen-04\gen-engine\results\GEN_V3_MATH_RESULTS_V01.json"),
    )?)?;
    let rec = f02["s01_systems"]
        .as_array()
        .context("f02")?
        .iter()
        .find(|x| x["arm"] == "V3-AB")
        .context("V3-AB")?;
    let recorded: Vec<Value> = rec["delivered_evidence"]["per_query_delivery"]
        .as_array()
        .context("pq")?
        .iter()
        .map(|q| q["delivered"].clone())
        .collect();
    let now: Vec<Value> = e0_runs
        .iter()
        .map(|r| {
            json!(r
                .base
                .delivered
                .iter()
                .map(|&d| inst.docs[d].doc_id.clone())
                .collect::<Vec<_>>())
        })
        .collect();
    let mut identity = BTreeMap::new();
    identity.insert(
        "E0_reproduces_flight02_V3-AB_S01_deliveries".to_string(),
        json!(recorded == now),
    );

    let v02b: Bundle = serde_json::from_reader(BufReader::new(File::open(root.join(V02_REL))?))?;
    let ge: AtlasPacket = serde_json::from_reader(BufReader::new(File::open(root.join(GE_REL))?))?;
    let un: AtlasPacket =
        serde_json::from_reader(BufReader::new(File::open(root.join(UNOBS_REL))?))?;
    let pk: Vec<&AtlasPacket> = v02b.worlds.iter().map(|w| &w.packet).collect();
    let arm_list: Vec<V3Arm> = arms.iter().map(|x| x.1).collect();
    let mut gate3 = Vec::new();
    for (bi, (name, set)) in [
        ("GEN-04 Dev V02 (1,200)", pk.clone()),
        ("GEN-00 T1 G-E v02 (144)", vec![&ge]),
        ("GEN-00 T1 unobservable v02 (40)", vec![&un]),
    ]
    .into_iter()
    .enumerate()
    {
        eprintln!("gate3 {name}");
        let rows = gate3_v3(name, &set, &arm_list, "vs_E0_V3-AB")?;
        let rec = f02["gate3"][bi]
            .as_array()
            .context("f02 gate3")?
            .iter()
            .find(|x| x["arm"] == "V3-AB")
            .context("f02 V3-AB gate3")?;
        let rc: Vec<bool> = rec["per_query"]
            .as_array()
            .context("pq")?
            .iter()
            .map(|x| x[1].as_bool().unwrap_or(false))
            .collect();
        let e0r = rows
            .as_array()
            .context("rows")?
            .iter()
            .find(|x| x["arm"] == "V3-AB")
            .context("E0 row")?;
        let nc: Vec<bool> = e0r["per_query"]
            .as_array()
            .context("pq")?
            .iter()
            .map(|x| x[1].as_bool().unwrap_or(false))
            .collect();
        identity.insert(
            format!("E0_reproduces_flight02_V3-AB_gate3_set{bi}"),
            json!(rc == nc),
        );
        gate3.push(rows);
    }
    let (_, pos, _) = count_allocs(|| black_box(Vec::<u64>::with_capacity(8)));
    let (_, free, _) = count_allocs(|| black_box(17_u64));
    ensure!(pos > 0 && free == 0, "allocation controls failed");
    let result = json!({
        "schema": "genesis.gen_v3_entropy.results/v1",
        "run_id": "GEN-V3-ENTROPY-00-RESULTS-V01",
        "campaign": "GEN Engineering Flight 04 / GEN-V3-ENTROPY-00 / ENTROPIC ASCENT",
        "disposition": "EXPOSED developmental material; proposed research evidence; AI-only, single operator, not independently reviewed",
        "lock_sha256": lock_sha,
        "frozen_mu": mu,
        "identity_checks": identity,
        "allocation_controls": {"positive_calls": pos, "free_calls": free},
        "execution_order": arms.iter().map(|x| x.0).collect::<Vec<_>>(),
        "index_costs": index_costs,
        "distributional_diagnostics": diagnostics,
        "s01_systems": systems,
        "s01_changes_vs_e0": changes,
        "gate3": gate3,
    });
    fs::write(root.join(ENT_OUT_REL), serde_json::to_vec_pretty(&result)?)?;
    println!("{}", serde_json::to_string_pretty(&identity)?);
    Ok(())
}

fn sha256_file(path: &Path) -> Result<String> {
    use sha2::{Digest, Sha256};
    Ok(format!("{:x}", Sha256::digest(fs::read(path)?)))
}

fn load_instrument(root: &Path) -> Result<Instrument> {
    let corpus: CorpusFile =
        serde_json::from_reader(BufReader::new(File::open(root.join(CORPUS_REL))?))?;
    let queries: QueryFile =
        serde_json::from_reader(BufReader::new(File::open(root.join(QUERIES_REL))?))?;
    let qrels: QrelsFile =
        serde_json::from_reader(BufReader::new(File::open(root.join(QRELS_REL))?))?;
    ensure!(
        corpus.docs.len() == 150 && queries.queries.len() == 40 && qrels.judgments.len() == 6_000
    );
    let idx: HashMap<String, usize> = corpus
        .docs
        .iter()
        .enumerate()
        .map(|(i, d)| (d.doc_id.clone(), i))
        .collect();
    let mut grades: HashMap<String, Vec<i32>> = HashMap::new();
    let mut unrelated: HashMap<String, Vec<bool>> = HashMap::new();
    for j in &qrels.judgments {
        grades
            .entry(j.query_id.clone())
            .or_insert_with(|| vec![0; idx.len()])[idx[&j.doc_id]] = j.grade;
        unrelated
            .entry(j.query_id.clone())
            .or_insert_with(|| vec![false; idx.len()])[idx[&j.doc_id]] =
            j.relation_tag == "unrelated";
    }
    let passages = corpus
        .docs
        .iter()
        .enumerate()
        .map(|(i, d)| PassageRecord {
            id: i as u64,
            title: d.title.clone(),
            text: d.text.clone(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect();
    Ok(Instrument {
        docs: corpus.docs,
        queries: queries.queries,
        grades,
        unrelated,
        complementary: qrels.complementary_requirements,
        passages,
    })
}

fn main() -> Result<()> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .ancestors()
        .nth(3)
        .context("repository root")?
        .to_path_buf();
    let lock_sha =
        sha256_file(&root.join(LOCK_REL)).context("arm lock must exist before measurement")?;
    // mu is computed from query strings and corpus statistics only: dispatch before any qrels load.
    if std::env::args().any(|a| a == "--entropy-mu") {
        return run_entropy_mu(&root);
    }
    let inst = load_instrument(&root)?;
    if std::env::args().any(|a| a == "--entropy") {
        return run_entropy(&root, &inst);
    }
    if std::env::args().any(|a| a == "--v3") {
        return run_v3(&root, &inst);
    }
    if std::env::args().any(|a| a == "--v02") {
        return run_v02(&root, &inst);
    }
    if std::env::args().any(|a| a == "--posthoc") {
        return posthoc(&root, &inst, &lock_sha);
    }
    ensure!(
        !root.join(OUTPUT_REL).exists(),
        "append-only: {} already exists; the locked v01 run is not re-recorded",
        OUTPUT_REL
    );

    // ---------------- Gate 2: S01 ----------------
    let mut systems = Vec::new();
    let mut summary = BTreeMap::new();
    for (name, runs, p95) in reference_runs(&inst)? {
        let (v, rn) = score_s01(
            &name,
            "reference",
            &runs,
            &inst,
            json!({"latency": {"single_pass_p95_us": p95}}),
        );
        summary.insert(name, rn);
        systems.push(v);
    }
    let mut factorial: BTreeMap<u8, (f64, f64)> = BTreeMap::new();
    let mut gen_menus: Option<Vec<Vec<usize>>> = None;
    for arm in arms() {
        let started = Instant::now();
        let engine = build_engine(arm.spec, &inst.passages, true)?;
        let build_ms = started.elapsed().as_secs_f64() * 1000.0;
        let fp = engine.index_footprint().clone();
        let (runs, latency) = run_s01_arm(&engine, &inst)?;
        let menus: Vec<Vec<usize>> = runs.iter().map(|r| r.menu.clone()).collect();
        let parity_with_gen = match &gen_menus {
            None => {
                gen_menus = Some(menus.clone());
                Value::Null
            }
            Some(g) => json!(g == &menus),
        };
        let (v, rn) = score_s01(
            &arm.id,
            arm.family,
            &runs,
            &inst,
            json!({
                "latency": latency,
                "index_build_ms": build_ms,
                "index_bytes_total": fp.total_index_bytes,
                "index_bytes_stem": fp.stem_index_bytes,
                "index_bytes_compound": fp.compound_index_bytes,
                "menus_identical_to_frozen_gen": parity_with_gen,
            }),
        );
        if arm.family == "factorial" {
            let mask = u8::from_str_radix(&arm.id[1..5], 2)?;
            factorial.insert(mask, rn);
        }
        summary.insert(arm.id.clone(), rn);
        eprintln!("{:<42} rec={:.3} ndcg={:.3}", arm.id, rn.0, rn.1);
        systems.push(v);
    }
    // Factorial effects with +/-1 coding over the 16 configurations.
    let names = ["M07.1a", "M07.1b", "M04.2b", "M04.1b"];
    let mut effects = Vec::new();
    for subset in 1..16_u8 {
        let (mut er, mut en) = (0.0, 0.0);
        for (&mask, &(r, nd)) in &factorial {
            let sign: f64 = (0..4)
                .filter(|b| subset & (1 << b) != 0)
                .map(|b| if mask & (1 << b) != 0 { 1.0 } else { -1.0 })
                .product();
            er += sign * r;
            en += sign * nd;
        }
        let label: Vec<&str> = (0..4)
            .filter(|b| subset & (1 << b) != 0)
            .map(|b| names[b])
            .collect();
        effects.push(json!({
            "term": label.join(" x "),
            "order": subset.count_ones(),
            "recall_at_10_effect": er / 8.0,
            "ndcg_at_10_effect": en / 8.0,
        }));
    }

    // ---------------- Gate 1: allocation & telemetry ----------------
    let composite = GenEngine::build_acq(&inst.passages, true, AcqV01Config::gen_acq_v01())
        .map_err(anyhow::Error::msg)?;
    let frozen = GenEngine::build(&inst.passages, true, FrozenProfile::Gen);
    let mut alloc = BTreeMap::new();
    for (label, engine) in [("GEN", &frozen), ("GEN-ACQ-v01", &composite)] {
        let mut ws = engine.workspace();
        let mut off = TelemetryOff;
        for q in &inst.queries {
            engine
                .run(s01_plan(&q.query_text), &mut ws, &[], &[], &mut off)
                .map_err(anyhow::Error::msg)?;
        }
        let before = ws.buffer_capacity_snapshot();
        let ((), calls, bytes) = count_allocs(|| {
            for q in &inst.queries {
                let out = engine
                    .run(s01_plan(&q.query_text), &mut ws, &[], &[], &mut off)
                    .unwrap();
                black_box(out.packed_ids().len());
            }
        });
        let mut pack_calls = 0;
        let mut pack_bytes = 0;
        for q in &inst.queries {
            let scored = engine
                .acquire_score(s01_plan(&q.query_text), &mut ws, &mut off)
                .unwrap();
            let selected = scored.select_menu(&mut off);
            let (_, c, b) = count_allocs(|| {
                let out = selected.pack(&[], &[], &mut off);
                black_box(out.packed_ids().len());
            });
            pack_calls += c;
            pack_bytes += b;
        }
        let after = ws.buffer_capacity_snapshot();
        alloc.insert(
            label,
            json!({
                "whole_query_alloc_calls_per_query": calls as f64 / inst.queries.len() as f64,
                "whole_query_alloc_bytes_per_query": bytes as f64 / inst.queries.len() as f64,
                "direct_pack_alloc_calls_total": pack_calls,
                "direct_pack_alloc_bytes_total": pack_bytes,
                "warm_scratch_capacity_stable": before == after,
            }),
        );
    }
    let (_, pos_calls, _) = count_allocs(|| black_box(Vec::<u64>::with_capacity(8)));
    let (_, free_calls, _) = count_allocs(|| black_box(17_u64));
    ensure!(pos_calls > 0, "allocation-positive control not detected");
    ensure!(free_calls == 0, "allocation-free control misclassified");
    let mut telem = StageTelemetry::default();
    let mut ws = composite.workspace();
    composite
        .run(
            s01_plan(&inst.queries[35].query_text),
            &mut ws,
            &[],
            &[],
            &mut telem,
        )
        .map_err(anyhow::Error::msg)?;

    // ---------------- Gate 3 ----------------
    let v02: Bundle = serde_json::from_reader(BufReader::new(File::open(root.join(V02_REL))?))?;
    let ge: AtlasPacket = serde_json::from_reader(BufReader::new(File::open(root.join(GE_REL))?))?;
    let unobs: AtlasPacket =
        serde_json::from_reader(BufReader::new(File::open(root.join(UNOBS_REL))?))?;
    let v02_packets: Vec<&AtlasPacket> = v02.worlds.iter().map(|w| &w.packet).collect();
    let mut gate3 = Vec::new();
    for cand in [
        AcqV01Config::gen_acq_v01(),
        AcqV01Config::gen_acq_v01_meta(),
    ] {
        gate3.push(gate3_compare("GEN-04 Dev V02 (1,200)", &v02_packets, cand)?);
        gate3.push(gate3_compare("GEN-00 T1 G-E v02 (144)", &[&ge], cand)?);
        gate3.push(gate3_compare(
            "GEN-00 T1 unobservable v02 (40)",
            &[&unobs],
            cand,
        )?);
    }
    // Isolated-operator attribution of any V02 regression.
    let mut gate3_isolated = Vec::new();
    for (label, mask) in [
        ("M07.1a", 1_u8),
        ("M07.1b", 2),
        ("M04.2b", 4),
        ("M04.1b", 8),
    ] {
        let mut c = factorial_config(mask);
        c.label = label;
        let mut v = gate3_compare("GEN-04 Dev V02 (1,200)", &v02_packets, c)?;
        if let Value::Object(m) = &mut v {
            m.remove("regression_examples");
        }
        gate3_isolated.push(v);
    }

    let source_hashes: BTreeMap<String, String> = [
        ("corpus_sha256", CORPUS_REL),
        ("queries_sha256", QUERIES_REL),
        ("qrels_sha256", QRELS_REL),
        ("v02_bundle_sha256", V02_REL),
        ("ge_v02_sha256", GE_REL),
        ("unobservable_v02_sha256", UNOBS_REL),
    ]
    .iter()
    .map(|(k, rel)| Ok((k.to_string(), sha256_file(&root.join(rel))?)))
    .collect::<Result<_>>()?;

    let result = json!({
        "schema": "genesis.gen_acq_v01.gate_results/v1",
        "run_id": "GEN-ACQ-V01-GATES-V01",
        "campaign": "GEN Engineering Flight 01 / NAKED ASCENT",
        "disposition": "DEVELOPMENTAL_EXPOSED_MATERIAL; proposed engineering evidence; AI-only, single-operator, not independently reviewed",
        "arm_lock_sha256": lock_sha,
        "source_hashes": source_hashes,
        "gate1_allocation_and_telemetry": {
            "per_engine": alloc,
            "allocation_positive_control_calls": pos_calls,
            "allocation_free_control_calls": free_calls,
            "stage_telemetry_bytes": StageTelemetry::byte_size(),
            "sample_q36_acq_counters": format!("{:?}", telem.acq),
        },
        "gate2_s01_systems": systems,
        "gate2_factorial_effects": effects,
        "gate3_structural_preservation": gate3,
        "gate3_isolated_operator_attribution_v02": gate3_isolated,
    });
    fs::write(root.join(OUTPUT_REL), serde_json::to_vec_pretty(&result)?)?;
    let compact: BTreeMap<_, _> = summary
        .iter()
        .map(|(k, (r, n))| (k.clone(), format!("{r:.3}/{n:.3}")))
        .collect();
    println!("{}", serde_json::to_string_pretty(&compact)?);
    Ok(())
}
