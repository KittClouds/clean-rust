//! GEN-V4-SCALE-S1a ordinal reconstruction shadow driver (diagnostic). For each query it runs one
//! shadow-enabled and one shadow-disabled persistent workspace over the same sequence, and compares
//! candidate identities, score bits, menu and packed outputs. Authoritative outputs must be identical.
//!
//! Usage:
//!   s1a_shadow rules <out.json>                          rule-level controls
//!   s1a_shadow engine-controls <out.json>                engine-level controls
//!   s1a_shadow r23 <out.json>
//!   s1a_shadow s01 <out.json>
//!   s1a_shadow longprose <out.json>
//!   s1a_shadow scale <regime> <seed> <out.json>          regime in rare|moderate|mixed|ubiquitous

use std::fs;
use std::path::PathBuf;

use anyhow::{bail, Context, Result};
use gen_engine::direct_runtime::{s1_rule_controls, S1Stats, S1_MODE_FALLBACK, S1_MODE_SUPPORTED};
use gen_engine::{
    AcqV01Config, CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace,
    StemConfig, StemWinnerPolicy, TelemetryOff, V3Config,
};
use serde_json::{json, Value};

const ROOT: &str = r"C:\code land\clean-rust";
const R23_CORPUS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_CORPUS_V01.json";
const R23_QUESTIONS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\questions_v02\QUESTION_SET_R23_FROZEN.json";
const S01_CORPUS: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json";
const S01_QUERIES: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_queries.json";
const LP_SECTIONS: &str = r"experiments\genesis-gen-04\gen-engine\fob-v4\bench-dev\LONGPROSE_DEV_V01_SECTIONS.json";
const LP_SMOKE: &str = r"experiments\genesis-gen-04\gen-engine\fob-v4\bench-dev\LONGPROSE_DEV_V01_SMOKE_QUERIES.json";

// ---- generator (verbatim from fob-v4/fob0c_scale.rs) ----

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



fn load(rel: &str) -> Result<Value> {
    let p = PathBuf::from(ROOT).join(rel);
    let text = fs::read_to_string(&p).with_context(|| format!("read {}", p.display()))?;
    serde_json::from_str(&text).with_context(|| format!("parse {}", p.display()))
}

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(150),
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

struct E2e {
    gc: usize,
    snap: Vec<(u64, u64)>,
    menu: Vec<u64>,
    packed: Vec<u64>,
}

/// Acquisition, menu selection and packing on one workspace. Scores are compared by bit pattern.
fn e2e(engine: &GenEngine, ws: &mut QueryWorkspace, text: &str) -> Result<E2e, &'static str> {
    let mut off = TelemetryOff;
    let scored = engine.acquire_score(plan(text), ws, &mut off)?;
    let gc = scored.group_count();
    let mut raw = Vec::new();
    scored.candidate_snapshot_into(&mut raw);
    let snap: Vec<(u64, u64)> = raw.iter().map(|(id, s)| (*id, s.to_bits())).collect();
    let selected = scored.select_menu(&mut off);
    let out = selected.pack(&[], &[], &mut off);
    let packed = out.packed_ids().to_vec();
    drop(out);
    let menu = ws.selected_menu().to_vec();
    Ok(E2e { gc, snap, menu, packed })
}

#[derive(Clone, Copy, Default)]
struct Delta {
    checkpoints: u64,
    group_checkpoints: u64,
    slots_compared: u64,
    mismatches: u64,
    postings_visited: u64,
    initial_assignments: u64,
    replacements: u64,
    rejected_not_greater: u64,
    equal_impact_rejections: u64,
    literal_first_rejections: u64,
    nonpositive_candidates: u64,
    nonfinite_candidates: u64,
    subnormal_candidates: u64,
    stage_checks: [u64; 8],
}

fn delta(a: &S1Stats, b: &S1Stats) -> Delta {
    let mut sc = [0u64; 8];
    for i in 0..8 {
        sc[i] = b.stage_checks[i] - a.stage_checks[i];
    }
    Delta {
        checkpoints: b.checkpoints - a.checkpoints,
        group_checkpoints: b.group_checkpoints - a.group_checkpoints,
        slots_compared: b.slots_compared - a.slots_compared,
        mismatches: b.mismatches - a.mismatches,
        postings_visited: b.postings_visited - a.postings_visited,
        initial_assignments: b.initial_assignments - a.initial_assignments,
        replacements: b.replacements - a.replacements,
        rejected_not_greater: b.rejected_not_greater - a.rejected_not_greater,
        equal_impact_rejections: b.equal_impact_rejections - a.equal_impact_rejections,
        literal_first_rejections: b.literal_first_rejections - a.literal_first_rejections,
        nonpositive_candidates: b.nonpositive_candidates - a.nonpositive_candidates,
        nonfinite_candidates: b.nonfinite_candidates - a.nonfinite_candidates,
        subnormal_candidates: b.subnormal_candidates - a.subnormal_candidates,
        stage_checks: sc,
    }
}

fn delta_json(d: &Delta) -> Value {
    json!({
        "checkpoints": d.checkpoints, "group_checkpoints": d.group_checkpoints, "slots_compared": d.slots_compared,
        "mismatches": d.mismatches, "postings_visited": d.postings_visited,
        "initial_assignments": d.initial_assignments, "replacements": d.replacements,
        "rejected_not_greater": d.rejected_not_greater, "equal_impact_rejections": d.equal_impact_rejections,
        "literal_first_rejections": d.literal_first_rejections, "nonpositive_candidates": d.nonpositive_candidates,
        "nonfinite_candidates": d.nonfinite_candidates, "subnormal_candidates": d.subnormal_candidates,
        "stage_checks_by_code": {"group": d.stage_checks[1], "accumulation": d.stage_checks[2], "structural": d.stage_checks[3],
                                  "acquisition": d.stage_checks[4], "menu": d.stage_checks[5], "pack": d.stage_checks[6],
                                  "diagnostic": d.stage_checks[7]},
    })
}

/// One arm over one query sequence. Returns per-query rows and a summary.
fn run_arm(name: &str, engine: &GenEngine, queries: &[(String, String)]) -> Value {
    let mut ws_on = engine.workspace();
    ws_on.s1_enable();
    let fault: u8 = std::env::var("S1_FAULT").ok().and_then(|v| v.parse().ok()).unwrap_or(0);
    ws_on.s1_set_fault(fault);
    let mut ws_off = engine.workspace();
    let mut rows = Vec::new();
    let (mut parity_ok, mut parity_bad, mut refused) = (0usize, 0usize, 0usize);
    let (mut supported, mut fallback) = (0usize, 0usize);
    let mut mismatch_queries = 0usize;
    let mut total = Delta::default();
    for (qid, text) in queries {
        let before = ws_on.s1_stats();
        let on = e2e(engine, &mut ws_on, text);
        engine.s1_check_diagnostic(&mut ws_on);
        let after = ws_on.s1_stats();
        let d = delta(&before, &after);
        let off = e2e(engine, &mut ws_off, text);
        let mode = ws_on.s1_mode();
        match (on, off) {
            (Ok(a), Ok(b)) => {
                let parity = a.gc == b.gc && a.snap == b.snap && a.menu == b.menu && a.packed == b.packed;
                if parity { parity_ok += 1 } else { parity_bad += 1 }
                match mode {
                    S1_MODE_SUPPORTED => supported += 1,
                    S1_MODE_FALLBACK => fallback += 1,
                    _ => {}
                }
                if d.mismatches > 0 {
                    mismatch_queries += 1;
                }
                total.checkpoints += d.checkpoints;
                total.group_checkpoints += d.group_checkpoints;
                total.slots_compared += d.slots_compared;
                total.mismatches += d.mismatches;
                total.postings_visited += d.postings_visited;
                total.initial_assignments += d.initial_assignments;
                total.replacements += d.replacements;
                total.rejected_not_greater += d.rejected_not_greater;
                total.equal_impact_rejections += d.equal_impact_rejections;
                total.literal_first_rejections += d.literal_first_rejections;
                total.nonpositive_candidates += d.nonpositive_candidates;
                total.nonfinite_candidates += d.nonfinite_candidates;
                total.subnormal_candidates += d.subnormal_candidates;
                for i in 0..8 {
                    total.stage_checks[i] += d.stage_checks[i];
                }
                rows.push(json!({
                    "query_id": qid, "refusal": Value::Null, "group_count": a.gc,
                    "mode": match mode { S1_MODE_SUPPORTED => "supported", S1_MODE_FALLBACK => "fallback", _ => "off" },
                    "fallback_group_plus_one": ws_on.s1_fallback_group(),
                    "authoritative_equal_to_unobserved": parity,
                    "candidate_count": a.snap.len(), "menu_len": a.menu.len(), "packed_len": a.packed.len(),
                    "shadow": delta_json(&d),
                }));
            }
            (Err(ra), Err(rb)) => {
                refused += 1;
                rows.push(json!({"query_id": qid, "refusal": ra, "unobserved_refusal": rb, "matched": ra == rb}));
            }
            (ra, rb) => {
                parity_bad += 1;
                rows.push(json!({"query_id": qid, "observed_result": format!("{:?}", ra.is_ok()), "unobserved_result": format!("{:?}", rb.is_ok()), "authoritative_equal_to_unobserved": false}));
            }
        }
    }
    let cum: S1Stats = ws_on.s1_stats();
    json!({
        "arm": name,
        "queries": queries.len(),
        "refused_queries": refused,
        "supported_queries": supported,
        "fallback_queries": fallback,
        "authoritative_parity_queries_equal": parity_ok,
        "authoritative_parity_queries_different": parity_bad,
        "queries_with_slot_mismatch": mismatch_queries,
        "totals_shadow": delta_json(&total),
        "cumulative_stats": {
            "mismatches": cum.mismatches,
            "mismatches_by_field": cum.mismatches_by_field,
            "first_mismatch": cum.first_mismatch.map(|m| json!({"stage": m.stage, "doc": m.doc, "group": m.group,
                "ordinal": m.ordinal, "field": m.field, "auth_bits": m.auth_bits, "shadow_bits": m.shadow_bits})),
            "additive_groups_seen": cum.additive_groups_seen,
            "fallback_queries": cum.fallback_queries,
            "supported_queries": cum.supported_queries,
        },
        "rows": rows,
    })
}

fn acquire_group_counts(engine: &GenEngine, queries: &[(String, String)]) -> usize {
    let mut ws = engine.workspace();
    queries.iter().filter(|(_, t)| e2e(engine, &mut ws, t).is_ok()).count()
}

fn engines_for(passages: &[PassageRecord]) -> Result<Vec<(&'static str, GenEngine)>> {
    let a0 = GenEngine::build_v3(passages, true, V3Config::v3_a()).map_err(anyhow::Error::msg)?;
    let ab = GenEngine::build_v3(passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    let mut full = V3Config::v3_ab();
    full.structural_depth = usize::MAX;
    let fe = GenEngine::build_v3(passages, true, full).map_err(anyhow::Error::msg)?;
    Ok(vec![("A0_V3-A_K_R10", a0), ("A1_V3-AB_K_R24", ab), ("A2_exhaustive", fe)])
}

fn dataset_run(label: &str, passages: Vec<PassageRecord>, queries: Vec<(String, String)>, meta: Value) -> Result<Value> {
    let engines = engines_for(&passages)?;
    let mut arms = Vec::new();
    for (name, eng) in &engines {
        arms.push(run_arm(name, eng, &queries));
    }
    Ok(json!({"dataset": label, "meta": meta, "docs": passages.len(), "queries": queries.len(), "arms": arms}))
}

/// Engine-level controls: additive fragment groups, literal-first rejection, alternating lifecycle.
fn engine_controls() -> Result<Value> {
    // Additive: compound identifiers under the fragment-credit acquisition profile (gen_acq_v01).
    let docs: Vec<PassageRecord> = [
        "parse_query_intent is a helper; query intent parsing uses parse_query_intent",
        "the alpha beta gamma routine is unrelated to parse query intent",
        "parseQueryIntent wraps the query intent helper for callers",
        "plain prose about gardens and rivers without identifiers",
        "query intent and parse query intent are described in one paragraph",
        "alpha_beta_gamma identifiers appear in this record",
    ].iter().enumerate().map(|(i, t)| passage(i as u64, String::new(), t.to_string())).collect();
    let mut v = V3Config::v3_ab();
    v.acq = AcqV01Config::gen_acq_v01();
    let eng_frag = GenEngine::build_v3(&docs, true, v).map_err(anyhow::Error::msg)?;
    let frag_queries: Vec<(String, String)> = [
        ("CQ-compound", "parse_query_intent"),
        ("CQ-plain", "query intent helper"),
        ("CQ-camel", "parseQueryIntent"),
        ("CQ-compound-2", "alpha_beta_gamma"),
        ("CQ-plain-2", "garden river"),
    ].iter().map(|(a, b)| (a.to_string(), b.to_string())).collect();
    let frag_arm = run_arm("additive_profile_gen_acq_v01", &eng_frag, &frag_queries);

    // Literal-first stem policy: a stem candidate must not replace a literal winner.
    let docs_lf: Vec<PassageRecord> = [
        "running shoes and runs for the running club",
        "a run of rain fell over the running track",
        "the runner ran and runners run far",
        "unrelated prose about tables and chairs",
    ].iter().enumerate().map(|(i, t)| passage(i as u64, String::new(), t.to_string())).collect();
    let mut lfv = V3Config::v3_ab();
    let mut acq = AcqV01Config::gen_acq_v02();
    acq.stem = Some(StemConfig { quality: 0.80, policy: StemWinnerPolicy::LiteralFirst });
    lfv.acq = acq;
    let eng_lf = GenEngine::build_v3(&docs_lf, true, lfv).map_err(anyhow::Error::msg)?;
    let lf_queries: Vec<(String, String)> = [
        ("LF-1", "running"), ("LF-2", "runs running"), ("LF-3", "runner run"), ("LF-4", "running track rain"),
    ].iter().map(|(a, b)| (a.to_string(), b.to_string())).collect();
    let lf_arm = run_arm("literal_first_stem_policy", &eng_lf, &lf_queries);

    // Alternating lifecycle: supported and additive-fallback queries interleaved on one workspace.
    let alt_queries: Vec<(String, String)> = [
        ("ALT-1", "query intent helper"), ("ALT-2", "parse_query_intent"), ("ALT-3", "garden river"),
        ("ALT-4", "parse_query_intent"), ("ALT-5", "alpha beta gamma"), ("ALT-6", "query intent helper"),
    ].iter().map(|(a, b)| (a.to_string(), b.to_string())).collect();
    let alt_arm = run_arm("alternating_supported_fallback_lifecycle", &eng_frag, &alt_queries);

    Ok(json!({
        "controls": [frag_arm, lf_arm, alt_arm],
        "acquisition_group_counts_probe": acquire_group_counts(&eng_frag, &frag_queries),
    }))
}

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let mode = a.first().map(String::as_str).unwrap_or("");
    let out = PathBuf::from(a.last().context("out path")?);
    let doc = match mode {
        "rules" => s1_rule_controls(),
        "engine-controls" => engine_controls()?,
        "r23" => {
            let c = load(R23_CORPUS)?;
            let q = load(R23_QUESTIONS)?;
            let passages: Vec<PassageRecord> = c["docs"].as_array().context("docs")?.iter().enumerate()
                .map(|(i, d)| passage(i as u64, d["title"].as_str().unwrap_or("").into(), d["text"].as_str().unwrap_or("").into()))
                .collect();
            let qs: Vec<(String, String)> = q["questions"].as_array().context("questions")?.iter()
                .map(|x| (x["query_id"].as_str().unwrap_or("").into(), x["query_text"].as_str().unwrap_or("").into()))
                .collect();
            dataset_run("R23_titled", passages, qs, json!({"corpus": R23_CORPUS, "questions": R23_QUESTIONS}))?
        }
        "s01" => {
            let c = load(S01_CORPUS)?;
            let q = load(S01_QUERIES)?;
            let docs = c["docs"].as_array().or_else(|| c.as_array()).context("docs")?;
            let passages: Vec<PassageRecord> = docs.iter().enumerate()
                .map(|(i, d)| passage(i as u64, d["title"].as_str().unwrap_or("").into(), d["text"].as_str().unwrap_or("").into()))
                .collect();
            let qs: Vec<(String, String)> = q["queries"].as_array().context("queries")?.iter()
                .map(|x| (x["query_id"].as_str().unwrap_or("").into(), x["query_text"].as_str().unwrap_or("").into()))
                .collect();
            dataset_run("S01", passages, qs, json!({"corpus": S01_CORPUS, "queries": S01_QUERIES}))?
        }
        "longprose" => {
            let s = load(LP_SECTIONS)?;
            let q = load(LP_SMOKE)?;
            let passages: Vec<PassageRecord> = s["sections"].as_array().context("sections")?.iter().enumerate()
                .map(|(i, d)| passage(i as u64, String::new(), d["text"].as_str().unwrap_or("").into()))
                .collect();
            let qs: Vec<(String, String)> = q["queries"].as_array().context("queries")?.iter()
                .map(|x| (x["smoke_id"].as_str().unwrap_or("").into(), x["text"].as_str().unwrap_or("").into()))
                .collect();
            dataset_run("LONGPROSE_DEV_V01", passages, qs, json!({"sections": LP_SECTIONS, "smoke": LP_SMOKE, "classification": "DEVELOPMENTAL_ONLY"}))?
        }
        "scale" => {
            let regime = a.get(1).context("regime")?.clone();
            let seed: u64 = a.get(2).context("seed")?.parse()?;
            let (corp, _ids) = corpus(10_000, 64, &regime, 0.1, 0.05, seed);
            let qs = queries(&corp, 8, 200, seed);
            let passages: Vec<PassageRecord> = corp.into_iter().enumerate().map(|(i, s)| passage(i as u64, String::new(), s)).collect();
            let qlist: Vec<(String, String)> = qs.into_iter().enumerate().map(|(i, s)| (format!("SQ{:03}", i + 1), s)).collect();
            dataset_run(&format!("SCALE_10K_{regime}_G8"), passages, qlist,
                        json!({"docs": 10000, "tokens_per_doc": 64, "regime": regime, "burst_rate": 0.1, "identifier_rate": 0.05, "seed": seed, "groups": 8}))?
        }
        _ => bail!("usage: s1a_shadow rules|engine-controls|r23|s01|longprose|scale <regime> <seed> <out>"),
    };
    fs::create_dir_all(out.parent().unwrap_or(&PathBuf::from(".")))?;
    fs::write(&out, serde_json::to_vec_pretty(&doc)?)?;
    println!("wrote {}", out.display());
    Ok(())
}
