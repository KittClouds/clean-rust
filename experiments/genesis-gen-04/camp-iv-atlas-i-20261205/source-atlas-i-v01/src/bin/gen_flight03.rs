#![recursion_limit = "512"]
//! GEN Engineering Flight 03 · GEN-V3-MATH-01 — decision-surface stability (Part A) and
//! adaptive witness utility (Parts B–D). Arms frozen in `results/GEN_V3_MATH_01_LOCK_V01.json`.
//! Output (append-only): `results/GEN_V3_MATH_01_RESULTS_V01.json`.

use std::alloc::{GlobalAlloc, Layout, System};
use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File};
use std::hint::black_box;
use std::io::BufReader;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Instant;

use anyhow::{ensure, Context, Result};
use gen_engine::pack_eval::{pack_cost_normalized_density, passage_tokens_count};
use gen_engine::v3_math::{m013_initial_objective, m013_replay};
use gen_engine::{
    AcqV01Config, AtlasPacket, AtlasQuery, CandidatePoolPolicy, DeliveryBudget, FrozenProfile,
    GenEngine, PassageRecord, QueryPlan, TelemetryOff, V3Config,
};
use hashbrown::HashMap;
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

static COUNTING: AtomicBool = AtomicBool::new(false);
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
struct CountingAllocator;
unsafe impl GlobalAlloc for CountingAllocator {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
        }
        System.alloc(l)
    }
    unsafe fn alloc_zeroed(&self, l: Layout) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
        }
        System.alloc_zeroed(l)
    }
    unsafe fn realloc(&self, p: *mut u8, l: Layout, n: usize) -> *mut u8 {
        if COUNTING.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
        }
        System.realloc(p, l, n)
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        System.dealloc(p, l)
    }
}
#[global_allocator]
static GLOBAL: CountingAllocator = CountingAllocator;
fn count<T>(f: impl FnOnce() -> T) -> (T, u64) {
    ALLOC_CALLS.store(0, Ordering::SeqCst);
    COUNTING.store(true, Ordering::SeqCst);
    let o = f();
    COUNTING.store(false, Ordering::SeqCst);
    (o, ALLOC_CALLS.load(Ordering::SeqCst))
}

const LOCK_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_V3_MATH_01_LOCK_V01.json";
const OUT_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\GEN_V3_MATH_01_RESULTS_V01.json";
const F02_REL: &str = r"experiments\genesis-gen-04\gen-engine\results\GEN_V3_MATH_RESULTS_V01.json";
const V02_REL: &str = r"experiments\genesis-gen-04\developmental-inputs\gen04-dev-v02-mechanism-discrimination-20261129\track1_bundle.json";
const GE_REL: &str = r"experiments\genesis-gen-00\data\gen00-t1-diagnostic-ge-v02.json";
const UN_REL: &str = r"experiments\genesis-gen-00\data\gen00-t1-diag-unobservable-v02.json";
const GEN_ALPHA: f64 = 0.10;
const GEN_BETA: f64 = 0.25;
const LAMBDA: f64 = 0.25;
const CONTROLS_PER_CLASS: usize = 16;

#[derive(Deserialize)]
struct Bundle {
    worlds: Vec<World>,
}
#[derive(Deserialize)]
struct World {
    packet: AtlasPacket,
}
#[derive(Deserialize)]
struct CorpusFile {
    docs: Vec<CorpusDoc>,
}
#[derive(Deserialize)]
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
struct Qrels {
    judgments: Vec<J>,
    complementary_requirements: BTreeMap<String, Comp>,
}
#[derive(Deserialize)]
struct J {
    query_id: String,
    doc_id: String,
    grade: i32,
}
#[derive(Deserialize)]
struct Comp {
    required_components: Vec<Vec<String>>,
}

#[derive(Clone, Copy)]
enum Arm {
    Gen,
    V02,
    V3(V3Config),
}
fn arm_name(a: Arm) -> &'static str {
    match a {
        Arm::Gen => "GEN (frozen)",
        Arm::V02 => "GEN-ACQ v02 (native)",
        Arm::V3(c) => c.label,
    }
}
fn build(a: Arm, p: &[PassageRecord], multi: bool) -> Result<GenEngine> {
    Ok(match a {
        Arm::Gen => GenEngine::build(p, multi, FrozenProfile::Gen),
        Arm::V02 => GenEngine::build_acq(p, multi, AcqV01Config::gen_acq_v02())
            .map_err(anyhow::Error::msg)?,
        Arm::V3(c) => GenEngine::build_v3(p, multi, c).map_err(anyhow::Error::msg)?,
    })
}
fn adaptive_arms() -> Vec<Arm> {
    vec![
        Arm::Gen,
        Arm::V3(V3Config::v3_ab()),
        Arm::V3(V3Config::v3_ab_ratio()),
        Arm::V3(V3Config::v3_abc()),
        Arm::V3(V3Config::v3_abc_wu()),
        Arm::V3(V3Config::v3_abc_r()),
        Arm::V3(V3Config::v3_abc_n()),
        Arm::V3(V3Config::v3_abc_rn()),
    ]
}
fn is_wu(a: Arm) -> bool {
    matches!(a, Arm::V3(c) if matches!(c.delivery, gen_engine::V3Delivery::WitnessUtility { .. }))
}

fn sha(path: &Path) -> Result<String> {
    Ok(format!("{:x}", Sha256::digest(fs::read(path)?)))
}

struct Out {
    complete: bool,
    menu: Vec<u64>,
    delivered: Vec<u64>,
    bytes: usize,
    tokens: usize,
    margin: Option<f64>,
    pool: Vec<(u64, f64, Vec<f32>)>,
    steps: Vec<Value>,
    explain: Vec<(u64, Value, String)>,
    stop: String,
    prefix_complete: Option<bool>,
    prefix_delivered: Vec<u64>,
}

#[allow(clippy::too_many_arguments)]
fn run_one(
    e: &GenEngine,
    arm: Arm,
    ws: &mut gen_engine::QueryWorkspace,
    text: &str,
    pool: CandidatePoolPolicy,
    menu_depth: usize,
    budget: DeliveryBudget,
    q: Option<&AtlasQuery>,
    witness_ids: &[u64],
    corpus: &HashMap<u64, &PassageRecord>,
    toks: &HashMap<u64, usize>,
) -> Result<Out> {
    let mut off = TelemetryOff;
    let plan = QueryPlan {
        query: text,
        pool,
        menu_depth,
        budget,
    };
    let (alts, foils) = q.map_or((&[][..], &[][..]), |q| {
        (&q.witness_alternatives[..], &q.semantic_foils[..])
    });
    let Ok(scored) = e.acquire_score(plan, ws, &mut off) else {
        return Ok(Out {
            complete: false,
            menu: vec![],
            delivered: vec![],
            bytes: 0,
            tokens: 0,
            margin: None,
            pool: vec![],
            steps: vec![],
            explain: vec![],
            stop: "query_rejected".into(),
            prefix_complete: None,
            prefix_delivered: vec![],
        });
    };
    let mut feats = Vec::new();
    scored.pool_features_into(&mut feats);
    let score_of: HashMap<u64, f64> = feats.iter().map(|x| (x.0, x.1)).collect();
    let margin = q.map(|q| {
        let best = |ids: &mut dyn Iterator<Item = u64>| {
            ids.filter_map(|i| score_of.get(&i))
                .copied()
                .fold(None, |a: Option<f64>, x| Some(a.map_or(x, |y| y.max(x))))
        };
        let w: BTreeSet<u64> = q
            .witness_alternatives
            .iter()
            .flatten()
            .map(|w| w.passage_id)
            .collect();
        match (
            best(&mut w.iter().copied()),
            best(&mut q.semantic_foils.iter().map(|f| f.passage_id)),
        ) {
            (Some(a), Some(b)) => a - b,
            (Some(_), None) => f64::INFINITY,
            (None, Some(_)) => f64::NEG_INFINITY,
            _ => f64::NAN,
        }
    });
    let o = scored.select_menu(&mut off).pack(alts, foils, &mut off);
    let complete = o.summary.complete;
    let menu = o.menu_ids().to_vec();
    let delivered = o.packed_ids().to_vec();
    let (bytes, tokens) = (o.summary.used_bytes, o.summary.used_tokens);
    drop(o);
    let diag = e.v3_diagnostics(ws);
    let mut steps = Vec::new();
    let mut explain = Vec::new();
    if is_wu(arm) {
        for s in e.v3_steps(ws) {
            steps.push(json!({"id": s.ext_id, "rel": s.relevance, "s_hat": s.bounded_score, "dF": s.delta_f, "R": s.redundancy, "cost": s.cost, "U": s.utility}));
        }
        for &w in witness_ids {
            if let Some(b) = e.v3_explain(ws, w) {
                explain.push((w, json!({"in_menu": b.in_menu, "selected": b.selected, "delivered": b.delivered, "feasible": b.feasible, "rel": b.relevance, "s_hat": b.bounded_score, "dF": b.delta_f, "R": b.redundancy, "cost": b.cost, "U": b.utility}), format!("{:?}", b.reason)));
            }
        }
    }
    // Ordinary ranked prefix with the same realized count, through the frozen reference packer.
    let (prefix_complete, prefix_delivered) = if matches!(arm, Arm::V3(c) if !matches!(c.delivery, gen_engine::V3Delivery::Original))
    {
        let k = delivered.len();
        let prefix: Vec<u64> = menu.iter().take(k).copied().collect();
        let scores: HashMap<u64, f64> = prefix.iter().map(|id| (*id, score_of[id])).collect();
        let strengths: HashMap<u64, Vec<f32>> = feats
            .iter()
            .filter(|x| prefix.contains(&x.0))
            .map(|x| (x.0, x.2.clone()))
            .collect();
        let po = pack_cost_normalized_density(
            &prefix,
            &scores,
            &strengths,
            alts,
            foils,
            corpus,
            toks,
            budget.items,
            budget.bytes,
            budget.tokens,
            GEN_ALPHA,
            GEN_BETA,
        );
        (Some(po.complete), po.packed_text.clone())
    } else {
        (None, vec![])
    };
    Ok(Out {
        complete,
        menu,
        delivered,
        bytes,
        tokens,
        margin,
        pool: feats,
        steps,
        explain,
        stop: format!("{:?}", diag.stop_reason),
        prefix_complete,
        prefix_delivered,
    })
}

fn maps(p: &[PassageRecord]) -> (HashMap<u64, &PassageRecord>, HashMap<u64, usize>) {
    (
        p.iter().map(|x| (x.id, x)).collect(),
        p.iter().map(|x| (x.id, passage_tokens_count(x))).collect(),
    )
}

fn legacy(p: &AtlasPacket) -> (CandidatePoolPolicy, usize, DeliveryBudget) {
    (
        CandidatePoolPolicy::LegacyForMenuDepth(p.primary_depth),
        p.primary_depth,
        DeliveryBudget {
            items: p.item_budget,
            bytes: p.byte_budget,
            tokens: p.token_budget,
        },
    )
}

// ---------------------------------------------------------------------------------------------
// Part A
// ---------------------------------------------------------------------------------------------

fn part_a(v02: &Bundle) -> Result<Value> {
    let mut rows = Vec::new();
    let mut recovered = Vec::new();
    let mut unchanged_ok = Vec::new();
    let mut unchanged_fail = Vec::new();
    // Pass 1: classify every V02 query by native v02 vs V3-B (tiered, K_R 24) completeness.
    for (wi, w) in v02.worlds.iter().enumerate() {
        let p = &w.packet;
        let (pool, md, bud) = legacy(p);
        let (corpus, toks) = maps(&p.passages);
        let ev = build(Arm::V02, &p.passages, p.multi_field)?;
        let eb = build(Arm::V3(V3Config::v3_b()), &p.passages, p.multi_field)?;
        let (mut wv, mut wb) = (ev.workspace(), eb.workspace());
        for (qi, q) in p.queries.iter().enumerate() {
            let a = run_one(
                &ev,
                Arm::V02,
                &mut wv,
                &q.text,
                pool,
                md,
                bud,
                Some(q),
                &[],
                &corpus,
                &toks,
            )?;
            let b = run_one(
                &eb,
                Arm::V3(V3Config::v3_b()),
                &mut wb,
                &q.text,
                pool,
                md,
                bud,
                Some(q),
                &[],
                &corpus,
                &toks,
            )?;
            let key = (wi, qi, q.query_id.clone());
            let h = format!("{:x}", Sha256::digest(q.query_id.as_bytes()));
            match (a.complete, b.complete) {
                (false, true) => recovered.push(key),
                (true, true) => unchanged_ok.push((h, key)),
                (false, false) => unchanged_fail.push((h, key)),
                (true, false) => {}
            }
        }
    }
    unchanged_ok.sort();
    unchanged_fail.sort();
    let controls: Vec<_> = unchanged_ok
        .iter()
        .take(CONTROLS_PER_CLASS)
        .chain(unchanged_fail.iter().take(CONTROLS_PER_CLASS))
        .map(|x| x.1.clone())
        .collect();
    let mut summary: BTreeMap<String, BTreeMap<String, usize>> = BTreeMap::new();
    let mut replay_identity = (0, 0);
    for (class, set) in [("recovered", &recovered), ("control", &controls)] {
        for (wi, qi, qid) in set.iter() {
            let p = &v02.worlds[*wi].packet;
            let q = &p.queries[*qi];
            let (pool, md, bud) = legacy(p);
            let (corpus, toks) = maps(&p.passages);
            let wit: Vec<u64> = q
                .witness_alternatives
                .iter()
                .flatten()
                .map(|w| w.passage_id)
                .collect::<BTreeSet<_>>()
                .into_iter()
                .collect();
            let mut res = BTreeMap::new();
            let mut native_pool = Vec::new();
            let mut retained = Vec::new();
            for arm in [Arm::Gen, Arm::V02, Arm::V3(V3Config::v3_b())] {
                let e = build(arm, &p.passages, p.multi_field)?;
                let mut ws = e.workspace();
                let o = run_one(
                    &e,
                    arm,
                    &mut ws,
                    &q.text,
                    pool,
                    md,
                    bud,
                    Some(q),
                    &wit,
                    &corpus,
                    &toks,
                )?;
                if matches!(arm, Arm::V02) {
                    native_pool = o.pool.clone();
                }
                if matches!(arm, Arm::V3(_)) {
                    retained = o.pool.clone();
                }
                res.insert(arm_name(arm), (o.complete, o.menu, o.delivered));
            }
            // Bounded frozen-GEN structural pool control: K_A = K_R = 24 (ExactLimit).
            let eg = build(Arm::Gen, &p.passages, p.multi_field)?;
            let mut wg = eg.workspace();
            let gk = run_one(
                &eg,
                Arm::Gen,
                &mut wg,
                &q.text,
                CandidatePoolPolicy::ExactLimit(24),
                md,
                bud,
                Some(q),
                &wit,
                &corpus,
                &toks,
            )?;
            let gc = native_pool.first().map_or(0, |x| x.2.len());
            // Replays over the native v02 pool features.
            let (r_native, norm_full) = m013_replay(LAMBDA, &native_pool, gc, md, None);
            let native_menu = &res["GEN-ACQ v02 (native)"].1;
            replay_identity.0 += 1;
            replay_identity.1 += usize::from(&r_native == native_menu);
            let retained_ids: BTreeSet<u64> = retained.iter().map(|x| x.0).collect();
            let native_by_id: HashMap<u64, (f64, Vec<f32>)> = native_pool
                .iter()
                .map(|x| (x.0, (x.1, x.2.clone())))
                .collect();
            let subset: Vec<(u64, f64, Vec<f32>)> = native_pool
                .iter()
                .filter(|x| retained_ids.contains(&x.0))
                .cloned()
                .collect();
            let identical_features = retained.iter().all(|r| {
                native_by_id
                    .get(&r.0)
                    .is_some_and(|n| n.0.to_bits() == r.1.to_bits() && n.1 == r.2)
            });
            let (r_sub_subnorm, norm_sub) = m013_replay(LAMBDA, &subset, gc, md, None);
            let (r_sub_fullnorm, _) = m013_replay(LAMBDA, &subset, gc, md, Some(norm_full));
            let (r_full_subnorm, _) = m013_replay(LAMBDA, &native_pool, gc, md, Some(norm_sub));
            let pack = |menu: &[u64]| {
                let scores: HashMap<u64, f64> =
                    menu.iter().map(|id| (*id, native_by_id[id].0)).collect();
                let strengths: HashMap<u64, Vec<f32>> = menu
                    .iter()
                    .map(|id| (*id, native_by_id[id].1.clone()))
                    .collect();
                let po = pack_cost_normalized_density(
                    menu,
                    &scores,
                    &strengths,
                    &q.witness_alternatives,
                    &q.semantic_foils,
                    &corpus,
                    &toks,
                    bud.items,
                    bud.bytes,
                    bud.tokens,
                    GEN_ALPHA,
                    GEN_BETA,
                );
                (po.complete, po.packed_text)
            };
            let in_set = |m: &[u64]| wit.iter().filter(|w| m.contains(w)).count();
            let mut replays = BTreeMap::new();
            for (name, m) in [
                ("R1_native_pool_native_norm", &r_native),
                ("R2_retained_subset_subset_norm", &r_sub_subnorm),
                ("R3_retained_subset_fullpool_norm", &r_sub_fullnorm),
                ("R4_native_pool_subset_norm", &r_full_subnorm),
            ] {
                let (c, packed) = pack(m);
                replays.insert(name, json!({"menu_size": m.len(), "witnesses_in_menu": in_set(m), "witnesses_delivered": in_set(&packed), "complete": c}));
            }
            let native_ok = res["GEN-ACQ v02 (native)"].0;
            let v3_ok = res["V3-B"].0;
            let oversubscribed = native_pool.len() > md;
            let subset_fits = subset.len() <= md;
            let r3_ok = replays["R3_retained_subset_fullpool_norm"]["complete"]
                .as_bool()
                .unwrap_or(false);
            let r4_ok = replays["R4_native_pool_subset_norm"]["complete"]
                .as_bool()
                .unwrap_or(false);
            let witnesses_retained = wit.iter().filter(|w| retained_ids.contains(w)).count();
            let attribution = if native_ok == v3_ok {
                "unchanged"
            } else if !identical_features {
                "feature_mismatch_replay_invalid"
            } else if subset_fits && r3_ok {
                "candidate_removal_relieves_menu_oversubscription (retained set fits menu; normalization cannot change menu membership)"
            } else if !subset_fits && !r3_ok {
                "pool_dependent_M01.3_normalization"
            } else if r4_ok {
                "normalization_sufficient_without_removal"
            } else {
                "candidate_removal_with_packing_interaction"
            };
            let witness_detail: Vec<Value> = wit.iter().map(|w| {
                let rank = native_pool.iter().position(|x| x.0 == *w);
                let f = native_by_id.get(w);
                json!({
                    "id": w,
                    "native_pool_rank": rank,
                    "in_native_menu": native_menu.contains(w),
                    "retained_in_K24": retained_ids.contains(w),
                    "initial_M013_objective_fullpool_norm": f.map(|f| m013_initial_objective(LAMBDA, f.0, &f.1, norm_full)),
                    "initial_M013_objective_subset_norm": f.map(|f| m013_initial_objective(LAMBDA, f.0, &f.1, norm_sub)),
                })
            }).collect();
            *summary
                .entry(class.into())
                .or_default()
                .entry(attribution.split(' ').next().unwrap().into())
                .or_default() += 1;
            rows.push(json!({
                "class": class, "query_id": qid, "sub_type": q.sub_type,
                "native_pool_size": native_pool.len(), "menu_capacity": md, "native_pool_oversubscribes_menu": oversubscribed,
                "retained_K24_size": subset.len(), "retained_fits_menu": subset_fits, "retained_features_identical_bits": identical_features,
                "witnesses": wit.len(), "witnesses_retained_K24": witnesses_retained,
                "norm_fullpool": {"max_v2": norm_full.0, "m_pool": norm_full.1},
                "norm_subset": {"max_v2": norm_sub.0, "m_pool": norm_sub.1},
                "complete": {"GEN": res["GEN (frozen)"].0, "GEN-K24_control": gk.complete, "GEN-ACQ_v02": native_ok, "V3-B": v3_ok},
                "replays": replays, "witness_detail": witness_detail, "attribution": attribution,
            }));
        }
    }
    Ok(json!({
        "recovered_cases": recovered.len(),
        "controls": controls.len(),
        "control_selection": "first 16 both-complete and first 16 both-incomplete V02 queries by SHA-256(query_id) order",
        "replay_reproduces_native_menu": format!("{}/{}", replay_identity.1, replay_identity.0),
        "attribution_summary": summary,
        "cases": rows,
    }))
}

// ---------------------------------------------------------------------------------------------
// Parts B-D
// ---------------------------------------------------------------------------------------------

struct S01 {
    passages: Vec<PassageRecord>,
    docs: Vec<CorpusDoc>,
    queries: Vec<QueryRow>,
    grades: HashMap<String, Vec<i32>>,
    comp: BTreeMap<String, Comp>,
}

fn load_s01(root: &Path) -> Result<S01> {
    let c: CorpusFile = serde_json::from_reader(BufReader::new(File::open(
        root.join(r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json"),
    )?))?;
    let q: QueryFile = serde_json::from_reader(BufReader::new(File::open(
        root.join(r"experiments\neon-standalone\instrument\s01_exhaustive_queries.json"),
    )?))?;
    let r: Qrels = serde_json::from_reader(BufReader::new(File::open(
        root.join(r"experiments\neon-standalone\instrument\s01_exhaustive_qrels_frozen.json"),
    )?))?;
    let idx: HashMap<String, usize> = c
        .docs
        .iter()
        .enumerate()
        .map(|(i, d)| (d.doc_id.clone(), i))
        .collect();
    let mut grades: HashMap<String, Vec<i32>> = HashMap::new();
    for j in &r.judgments {
        grades
            .entry(j.query_id.clone())
            .or_insert_with(|| vec![0; idx.len()])[idx[&j.doc_id]] = j.grade;
    }
    let passages = c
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
    Ok(S01 {
        passages,
        docs: c.docs,
        queries: q.queries,
        grades,
        comp: r.complementary_requirements,
    })
}

fn s01_eval(s: &S01, arm: Arm) -> Result<(Value, Vec<Vec<u64>>)> {
    let e = build(arm, &s.passages, true)?;
    let (corpus, toks) = maps(&s.passages);
    let mut ws = e.workspace();
    let bud = DeliveryBudget {
        items: 24,
        bytes: 32_768,
        tokens: None,
    };
    let (mut items, mut bytes, mut rel, mut rel_prefix, mut empty, mut comp_ok, mut comp_ok_prefix) =
        (0, 0, 0, 0, 0, 0, 0);
    let mut recall = 0.0;
    let mut reasons: BTreeMap<String, usize> = BTreeMap::new();
    let mut stops: BTreeMap<String, usize> = BTreeMap::new();
    let mut per_query = Vec::new();
    let mut delivered_all = Vec::new();
    for q in &s.queries {
        let g = &s.grades[&q.query_id];
        let relevant: Vec<u64> = (0..g.len())
            .filter(|&d| g[d] > 0)
            .map(|d| d as u64)
            .collect();
        let o = run_one(
            &e,
            arm,
            &mut ws,
            &q.query_text,
            CandidatePoolPolicy::ExactLimit(150),
            24,
            bud,
            None,
            &relevant,
            &corpus,
            &toks,
        )?;
        let rd = o.delivered.iter().filter(|&&d| g[d as usize] > 0).count();
        let rp = o
            .prefix_delivered
            .iter()
            .filter(|&&d| g[d as usize] > 0)
            .count();
        items += o.delivered.len();
        bytes += o.bytes;
        rel += rd;
        rel_prefix += rp;
        empty += usize::from(o.delivered.is_empty());
        recall += rd as f64 / relevant.len().max(1) as f64;
        *stops.entry(o.stop.clone()).or_default() += 1;
        let comp_check = |set: &[u64]| {
            s.comp.get(&q.query_id).map(|c| {
                c.required_components.iter().all(|comp| {
                    comp.iter()
                        .filter_map(|d| d.strip_prefix("DOC-")?.parse::<u64>().ok()?.checked_sub(1))
                        .any(|d| set.contains(&d))
                })
            })
        };
        let cc = comp_check(&o.delivered);
        if cc == Some(true) {
            comp_ok += 1;
        }
        if comp_check(&o.prefix_delivered) == Some(true) {
            comp_ok_prefix += 1;
        }
        for (_, _, r) in &o.explain {
            *reasons.entry(r.clone()).or_default() += 1;
        }
        per_query.push(json!({
            "query_id": q.query_id, "stratum": q.primary_stratum,
            "delivered": o.delivered.iter().map(|&d| s.docs[d as usize].doc_id.clone()).collect::<Vec<_>>(),
            "delivered_count": o.delivered.len(), "delivered_bytes": o.bytes,
            "relevant_delivered": rd, "relevant_total": relevant.len(),
            "complementary_complete": cc, "stop_reason": o.stop,
            "ranked_prefix_same_count_relevant": if o.prefix_complete.is_some() { json!(rp) } else { Value::Null },
            "selection_steps": o.steps,
            "relevant_not_delivered": o.explain.iter().filter(|x| x.2 != "Delivered").map(|(id, v, r)| json!({"doc": s.docs[*id as usize].doc_id, "reason": r, "components": v})).collect::<Vec<_>>(),
        }));
        delivered_all.push(o.delivered);
    }
    // Runtime and allocations (warm).
    let mut off = TelemetryOff;
    let mut lat = Vec::new();
    let cap0 = (ws.buffer_capacity_snapshot(), e.v3_capacity_snapshot(&ws));
    let mut pack_allocs = 0;
    for q in &s.queries {
        let p = QueryPlan {
            query: &q.query_text,
            pool: CandidatePoolPolicy::ExactLimit(150),
            menu_depth: 24,
            budget: bud,
        };
        let sel = e
            .acquire_score(p, &mut ws, &mut off)
            .map_err(anyhow::Error::msg)?
            .select_menu(&mut off);
        let (_, a) = count(|| black_box(sel.pack(&[], &[], &mut off).packed_ids().len()));
        pack_allocs += a;
    }
    let mut p95s = Vec::new();
    let mut p50s = Vec::new();
    for _ in 0..11 {
        lat.clear();
        for q in &s.queries {
            let p = QueryPlan {
                query: &q.query_text,
                pool: CandidatePoolPolicy::ExactLimit(150),
                menu_depth: 24,
                budget: bud,
            };
            let t = Instant::now();
            black_box(
                e.run(p, &mut ws, &[], &[], &mut off)
                    .map_err(anyhow::Error::msg)?
                    .packed_ids()
                    .len(),
            );
            lat.push(t.elapsed().as_secs_f64() * 1e6);
        }
        lat.sort_by(f64::total_cmp);
        p50s.push(lat[lat.len() / 2]);
        p95s.push(lat[((lat.len() - 1) as f64 * 0.95).round() as usize]);
    }
    let stable = cap0 == (ws.buffer_capacity_snapshot(), e.v3_capacity_snapshot(&ws));
    let raw_p95 = p95s.clone();
    p95s.sort_by(f64::total_cmp);
    p50s.sort_by(f64::total_cmp);
    let n = s.queries.len() as f64;
    Ok((
        json!({
            "arm": arm_name(arm),
            "delivered_items": items, "delivered_bytes": bytes, "delivered_relevant": rel,
            "delivered_precision_micro": rel as f64 / items.max(1) as f64,
            "evidence_recall_macro": recall / n, "empty_deliveries": empty,
            "complementary_sets_complete": format!("{comp_ok}/{}", s.comp.len()),
            "ranked_prefix_same_count": if is_adaptive(arm) { json!({"relevant_delivered": rel_prefix, "complementary_sets_complete": format!("{comp_ok_prefix}/{}", s.comp.len())}) } else { Value::Null },
            "stop_reasons": stops, "relevant_miss_reasons": reasons,
            "latency": {"median_p50_us": p50s[5], "median_p95_us": p95s[5], "p95_range_us": [p95s[0], p95s[10]], "per_sweep_p95_us": raw_p95, "warm_scratch_capacity_stable": stable},
            "delivery_and_pack_alloc_calls_total": pack_allocs,
            "per_query": per_query,
        }),
        delivered_all,
    ))
}

fn is_adaptive(a: Arm) -> bool {
    matches!(a, Arm::V3(c) if !matches!(c.delivery, gen_engine::V3Delivery::Original))
}

fn gate3(name: &str, packets: &[&AtlasPacket], arms: &[Arm]) -> Result<Value> {
    let mut per: Vec<Vec<(String, Option<String>, bool, bool, bool, Out)>> =
        arms.iter().map(|_| vec![]).collect();
    for p in packets {
        let (pool, md, bud) = legacy(p);
        let (corpus, toks) = maps(&p.passages);
        for (ai, &arm) in arms.iter().enumerate() {
            let e = build(arm, &p.passages, p.multi_field)?;
            let mut ws = e.workspace();
            for q in &p.queries {
                let wit: Vec<u64> = q
                    .witness_alternatives
                    .iter()
                    .flatten()
                    .map(|w| w.passage_id)
                    .collect::<BTreeSet<_>>()
                    .into_iter()
                    .collect();
                let mut o = run_one(
                    &e,
                    arm,
                    &mut ws,
                    &q.text,
                    pool,
                    md,
                    bud,
                    Some(q),
                    &wit,
                    &corpus,
                    &toks,
                )?;
                o.pool.clear();
                let multi = q.witness_alternatives.iter().any(|a| a.len() >= 2);
                per[ai].push((
                    q.query_id.clone(),
                    q.sub_type.clone(),
                    q.outcome_insufficient,
                    q.is_zero_overlap_control,
                    multi,
                    o,
                ));
            }
        }
    }
    let mut rows = Vec::new();
    for (ai, &arm) in arms.iter().enumerate() {
        let me = &per[ai];
        let cmp = |base: &Vec<(String, Option<String>, bool, bool, bool, Out)>| {
            let (r, i) = base.iter().zip(me).fold((0, 0), |(r, i), (x, y)| {
                (
                    r + usize::from(x.5.complete && !y.5.complete),
                    i + usize::from(!x.5.complete && y.5.complete),
                )
            });
            json!({"regressions": r, "improvements": i})
        };
        let mut reasons: BTreeMap<String, usize> = BTreeMap::new();
        for x in me.iter().filter(|x| !x.5.complete) {
            for (_, _, r) in &x.5.explain {
                if r != "Delivered" {
                    *reasons.entry(r.clone()).or_default() += 1;
                }
            }
        }
        let rs: Vec<_> = me
            .iter()
            .filter(|x| x.1.as_deref() == Some("M05.2_adversarial"))
            .collect();
        let mw: Vec<_> = me.iter().filter(|x| x.4).collect();
        let ins: Vec<_> = me.iter().filter(|x| x.2).collect();
        let zero: Vec<_> = me.iter().filter(|x| x.3).collect();
        let prefix_complete = me
            .iter()
            .filter(|x| x.5.prefix_complete == Some(true))
            .count();
        let total_items: usize = me.iter().map(|x| x.5.delivered.len()).sum();
        rows.push(json!({
            "packet_set": name, "arm": arm_name(arm), "queries": me.len(),
            "complete": me.iter().filter(|x| x.5.complete).count(),
            "vs_frozen_gen": cmp(&per[0]), "vs_v3_ab": cmp(&per[1]),
            "delivered_items_total": total_items,
            "delivered_bytes_total": me.iter().map(|x| x.5.bytes).sum::<usize>(),
            "delivered_tokens_total": me.iter().map(|x| x.5.tokens).sum::<usize>(),
            "ranked_prefix_same_count_complete": if is_adaptive(arm) { json!(prefix_complete) } else { Value::Null },
            "role_swap_M05_2_adversarial": {"n": rs.len(), "delivered_complete": rs.iter().filter(|x| x.5.complete).count(), "positive_margin": rs.iter().filter(|x| x.5.margin.is_some_and(|m| m > 0.0)).count()},
            "complementary_multi_witness": {"n": mw.len(), "complete": mw.iter().filter(|x| x.5.complete).count()},
            "outcome_insufficient": {"n": ins.len(), "nonempty_delivery": ins.iter().filter(|x| !x.5.delivered.is_empty()).count()},
            "zero_overlap_controls": {"n": zero.len(), "nonempty_delivery": zero.iter().filter(|x| !x.5.delivered.is_empty()).count()},
            "missing_witness_reasons_incomplete_queries": reasons,
            "stop_reasons": me.iter().fold(BTreeMap::<String, usize>::new(), |mut m, x| { *m.entry(x.5.stop.clone()).or_default() += 1; m }),
            "per_query": me.iter().map(|x| json!([x.0, x.5.complete, x.5.delivered.len(), x.5.bytes, x.5.margin.map(|m| if m.is_finite() { json!(m) } else { json!(m.to_string()) }), x.5.prefix_complete, x.5.explain.iter().filter(|e| e.2 != "Delivered").map(|e| json!([e.0, e.2])).collect::<Vec<_>>()])).collect::<Vec<_>>(),
        }));
    }
    Ok(Value::Array(rows))
}

fn main() -> Result<()> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .ancestors()
        .nth(3)
        .context("root")?
        .to_path_buf();
    let lock = sha(&root.join(LOCK_REL)).context("lock must exist before measurement")?;
    ensure!(!root.join(OUT_REL).exists(), "append-only: results exist");
    let v02: Bundle = serde_json::from_reader(BufReader::new(File::open(root.join(V02_REL))?))?;
    let ge: AtlasPacket = serde_json::from_reader(BufReader::new(File::open(root.join(GE_REL))?))?;
    let un: AtlasPacket = serde_json::from_reader(BufReader::new(File::open(root.join(UN_REL))?))?;
    let s01 = load_s01(&root)?;
    let f02: Value = serde_json::from_slice(&fs::read(root.join(F02_REL))?)?;

    eprintln!("Part A");
    let a = part_a(&v02)?;
    eprintln!("Parts B-D: S01");
    let arms = adaptive_arms();
    let mut s01_rows = Vec::new();
    let mut delivered_by_arm: BTreeMap<&str, Vec<Vec<u64>>> = BTreeMap::new();
    for &arm in &arms {
        let (v, d) = s01_eval(&s01, arm)?;
        eprintln!(
            "  {:<14} items={} rel={} P={:.3} ER={:.3} comp={} empty={}",
            arm_name(arm),
            v["delivered_items"],
            v["delivered_relevant"],
            v["delivered_precision_micro"].as_f64().unwrap(),
            v["evidence_recall_macro"].as_f64().unwrap(),
            v["complementary_sets_complete"],
            v["empty_deliveries"]
        );
        delivered_by_arm.insert(arm_name(arm), d);
        s01_rows.push(v);
    }
    // Identity checks: Flight-02 arms reproduce their recorded S01 deliveries; WU == ABC.
    let mut identity = BTreeMap::new();
    for name in ["V3-AB", "V3-AB-Ratio", "V3-ABC"] {
        let rec = f02["s01_systems"]
            .as_array()
            .unwrap()
            .iter()
            .find(|x| x["arm"] == name)
            .unwrap();
        let recorded: Vec<Vec<String>> = rec["delivered_evidence"]["per_query_delivery"]
            .as_array()
            .unwrap()
            .iter()
            .map(|q| {
                q["delivered"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|x| x.as_str().unwrap().to_owned())
                    .collect()
            })
            .collect();
        let now: Vec<Vec<String>> = delivered_by_arm[name]
            .iter()
            .map(|d| {
                d.iter()
                    .map(|&i| s01.docs[i as usize].doc_id.clone())
                    .collect()
            })
            .collect();
        identity.insert(
            format!("{name}_reproduces_flight02_s01"),
            json!(recorded == now),
        );
    }
    identity.insert(
        "V3-ABC-WU_equals_V3-ABC_s01".into(),
        json!(delivered_by_arm["V3-ABC-WU"] == delivered_by_arm["V3-ABC"]),
    );
    eprintln!("  identity {identity:?}");
    // Factorial relative-relevance x redundancy-removal on S01.
    let get = |n: &str, k: &str| {
        s01_rows.iter().find(|x| x["arm"] == n).unwrap()[k]
            .as_f64()
            .unwrap_or(0.0)
    };
    let mut factorial = BTreeMap::new();
    for k in [
        "delivered_relevant",
        "delivered_items",
        "delivered_precision_micro",
        "evidence_recall_macro",
        "empty_deliveries",
    ] {
        let (b, r, nn, rn) = (
            get("V3-ABC", k),
            get("V3-ABC-R", k),
            get("V3-ABC-N", k),
            get("V3-ABC-RN", k),
        );
        factorial.insert(k, json!({"V3-ABC": b, "V3-ABC-R": r, "V3-ABC-N": nn, "V3-ABC-RN": rn, "main_relative": ((r + rn) - (b + nn)) / 2.0, "main_no_redundancy": ((nn + rn) - (b + r)) / 2.0, "interaction_dod": (rn - nn) - (r - b)}));
    }
    eprintln!("Gate 3");
    let pk: Vec<&AtlasPacket> = v02.worlds.iter().map(|w| &w.packet).collect();
    let g3 = vec![
        gate3("GEN-04 Dev V02 (1,200)", &pk, &arms)?,
        gate3("GEN-00 T1 G-E v02 (144)", &[&ge], &arms)?,
        gate3("GEN-00 T1 unobservable v02 (40)", &[&un], &arms)?,
    ];
    let f02_g3 = &f02["gate3"];
    for name in ["V3-AB", "V3-AB-Ratio", "V3-ABC"] {
        for (bi, block) in g3.iter().enumerate() {
            let rec = f02_g3[bi]
                .as_array()
                .unwrap()
                .iter()
                .find(|x| x["arm"] == name)
                .unwrap();
            let rec_c: Vec<bool> = rec["per_query"]
                .as_array()
                .unwrap()
                .iter()
                .map(|x| x[1].as_bool().unwrap())
                .collect();
            let now = block
                .as_array()
                .unwrap()
                .iter()
                .find(|x| x["arm"] == name)
                .unwrap();
            let now_c: Vec<bool> = now["per_query"]
                .as_array()
                .unwrap()
                .iter()
                .map(|x| x[1].as_bool().unwrap())
                .collect();
            identity.insert(
                format!("{name}_reproduces_flight02_gate3_set{bi}"),
                json!(rec_c == now_c),
            );
        }
    }
    for (bi, block) in g3.iter().enumerate() {
        let arr = block.as_array().unwrap();
        let pick = |n: &str| arr.iter().find(|x| x["arm"] == n).unwrap()["per_query"].clone();
        identity.insert(
            format!("V3-ABC-WU_equals_V3-ABC_gate3_set{bi}"),
            json!(pick("V3-ABC-WU") == pick("V3-ABC")),
        );
    }
    let (_, pos) = count(|| black_box(Vec::<u64>::with_capacity(8)));
    let (_, free) = count(|| black_box(7_u64));
    ensure!(pos > 0 && free == 0);
    let result = json!({
        "schema": "genesis.gen_v3_math_01.results/v1",
        "campaign": "GEN Engineering Flight 03 / GEN-V3-MATH-01 / Decision-Surface Stability and Witness Utility",
        "disposition": "EXPOSED developmental material; proposed research evidence; AI-only, single operator, not independently reviewed",
        "lock_sha256": lock,
        "identity_checks": identity,
        "allocation_controls": {"positive": pos, "free": free},
        "part_a_decision_surface": a,
        "part_bd_s01": s01_rows,
        "part_bd_s01_factorial_relative_x_no_redundancy": factorial,
        "part_bd_gate3": g3,
    });
    fs::write(root.join(OUT_REL), serde_json::to_vec_pretty(&result)?)?;
    println!(
        "{}",
        serde_json::to_string_pretty(
            &json!({"identity": result["identity_checks"], "part_a": {"recovered": a["recovered_cases"], "controls": a["controls"], "replay_identity": a["replay_reproduces_native_menu"], "attribution": a["attribution_summary"]}, "factorial": result["part_bd_s01_factorial_relative_x_no_redundancy"]})
        )?
    );
    Ok(())
}
