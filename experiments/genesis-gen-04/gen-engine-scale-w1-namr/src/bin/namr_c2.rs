//! ROB-03C C2/C3 harness (feature `namr_alloc`). Implements `ROB03C_C2_C3_PREREGISTRATION_V01.md`.
//!
//! Usage: namr_c2 <worlds.json> <ledger.json> <out.json>
//!
//! Every plan evaluation builds a fresh workspace, so queries do not share history. Native path = plan None.
//! Reports, per query: native parity, native G/Gm, U_BOUND, evaluator-only oracle G_L (budget 300),
//! observation collisions, and the label-free NAMR-proxy (18 anchors + 6 greedy reserve) with random controls.
//! Strong labels are used only for the oracle and for reporting; the greedy plan never reads them.

use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::PathBuf;

use anyhow::{bail, Context, Result};
use gen_engine::direct_runtime::PreDepthRecord;
use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace,
    TelemetryOff, V3Config,
};
use serde_json::{json, Value};

const CANDIDATE_LIMIT: usize = 150;
const K_R: usize = 24;
const ANCHORS: usize = 18;
const RESERVE: usize = 6;
const BUDGET: usize = 300;
const RANDOM_SEEDS: u64 = 5;
const SEED: u64 = 20261203;

fn plan_for(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

#[derive(Clone, Debug)]
struct Eval {
    tiers: Vec<(u64, u64, u8)>,
    menu: Vec<u64>,
    delivered: Vec<u64>,
    pre: Vec<PreDepthRecord>,
    weights: Vec<f32>,
}

fn evaluate(e: &GenEngine, text: &str, plan: Option<Vec<u16>>) -> Result<Eval, String> {
    let mut ws: QueryWorkspace = e.workspace();
    ws.namr_set_plan(plan);
    let mut off = TelemetryOff;
    let scored = e
        .acquire_score(plan_for(text), &mut ws, &mut off)
        .map_err(|m| m.to_string())?;
    let pre = scored.namr_predepth().to_vec();
    let weights = scored.namr_group_weights().to_vec();
    let mut tiers = Vec::new();
    scored.candidate_tiers_into(&mut tiers);
    let sel = scored.select_menu(&mut off);
    let packed = sel.pack(&[], &[], &mut off);
    let out = Eval {
        tiers: tiers.iter().map(|&(ext, s, t)| (ext, s.to_bits(), t)).collect(),
        menu: packed.menu_ids().to_vec(),
        delivered: packed.packed_ids().to_vec(),
        pre,
        weights,
    };
    Ok(out)
}

/// SplitMix64: fixed, dependency-free seeded stream.
struct Mix(u64);
impl Mix {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }
    fn pick(&mut self, n: usize) -> usize {
        (self.next() % n as u64) as usize
    }
}

fn strong_count(ids: &[u64], strong: &HashSet<u64>) -> usize {
    ids.iter().filter(|x| strong.contains(x)).count()
}

fn objective(ev: &Eval, strong: &HashSet<u64>) -> (usize, usize) {
    (strong_count(&ev.delivered, strong), strong_count(&ev.menu, strong))
}

/// Plan from ranks: plan is the admitted ranks, ascending.
fn norm(mut v: Vec<u16>) -> Vec<u16> {
    v.sort_unstable();
    v.dedup();
    v
}

struct Oracle {
    best_plan: Vec<u16>,
    best_obj: (usize, usize),
    evals: usize,
}

fn oracle(e: &GenEngine, text: &str, pre_len: usize, doc_of: &[u64], strong: &HashSet<u64>, qseed: u64) -> Oracle {
    let k = K_R.min(pre_len);
    let native: Vec<u16> = (0..k as u16).collect();
    if pre_len <= K_R {
        return Oracle { best_plan: native, best_obj: (0, 0), evals: 0 };
    }
    let strong_ranks: Vec<u16> = (0..pre_len as u16).filter(|&r| strong.contains(&doc_of[r as usize])).collect();
    let non_strong_ranks: Vec<u16> = (0..pre_len as u16).filter(|&r| !strong.contains(&doc_of[r as usize])).collect();
    let mut starts: Vec<Vec<u16>> = vec![native.clone()];
    let mut sf: Vec<u16> = strong_ranks.iter().copied().take(k).collect();
    for &r in non_strong_ranks.iter() {
        if sf.len() >= k {
            break;
        }
        sf.push(r);
    }
    starts.push(norm(sf));

    let mut rng = Mix(SEED ^ qseed);
    let mut evals = 0usize;
    let mut best: Option<(Vec<u16>, (usize, usize))> = None;
    let mut cache: HashMap<Vec<u16>, (usize, usize)> = HashMap::new();

    let mut score = |plan: &Vec<u16>, evals: &mut usize| -> Option<(usize, usize)> {
        if let Some(v) = cache.get(plan) {
            return Some(*v);
        }
        if *evals >= BUDGET {
            return None;
        }
        *evals += 1;
        let ev = evaluate(e, text, Some(plan.clone())).ok()?;
        let obj = objective(&ev, strong);
        cache.insert(plan.clone(), obj);
        Some(obj)
    };

    for s in starts {
        let mut cur = s;
        let Some(mut cur_obj) = score(&cur, &mut evals) else { break };
        loop {
            let in_set: HashSet<u16> = cur.iter().copied().collect();
            let mut ins: Vec<u16> = strong_ranks.iter().copied().filter(|r| !in_set.contains(r)).collect();
            let mut others: Vec<u16> = non_strong_ranks.iter().copied().filter(|r| !in_set.contains(r)).collect();
            // 16 seeded non-strong entrants
            let mut picked = 0;
            while picked < 16 && !others.is_empty() {
                let j = rng.pick(others.len());
                ins.push(others.swap_remove(j));
                picked += 1;
            }
            let mut improved = false;
            'outer: for oi in 0..cur.len() {
                for &ii in ins.iter() {
                    let mut cand = cur.clone();
                    cand[oi] = ii;
                    let cand = norm(cand);
                    if cand.len() != k {
                        continue;
                    }
                    let Some(obj) = score(&cand, &mut evals) else { break 'outer };
                    if obj > cur_obj {
                        cur = cand;
                        cur_obj = obj;
                        improved = true;
                        break 'outer;
                    }
                }
            }
            if !improved {
                break;
            }
            if evals >= BUDGET {
                break;
            }
        }
        if best.as_ref().map_or(true, |(_, b)| cur_obj > *b) {
            best = Some((cur.clone(), cur_obj));
        }
    }
    let (plan, obj) = best.unwrap_or((native, (0, 0)));
    Oracle { best_plan: plan, best_obj: obj, evals }
}

fn build_world(world: &Value) -> Result<GenEngine> {
    let passages: Vec<PassageRecord> = world["passages"]
        .as_array()
        .context("passages")?
        .iter()
        .enumerate()
        .map(|(i, p)| -> Result<PassageRecord> {
            Ok(PassageRecord {
                id: i as u64,
                title: String::new(),
                text: p["text"].as_str().context("text")?.to_string(),
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: false,
            })
        })
        .collect::<Result<Vec<_>>>()?;
    GenEngine::build_v3(&passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)
}

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    if a.len() != 3 {
        bail!("usage: namr_c2 <worlds.json> <ledger.json> <out.json>");
    }
    let doc: Value = serde_json::from_slice(&fs::read(PathBuf::from(&a[0]))?)?;
    let ledger: Value = serde_json::from_slice(&fs::read(PathBuf::from(&a[1]))?)?;
    let mut meta: HashMap<String, (String, String, String, Vec<u64>)> = HashMap::new();
    for e in ledger["entries"].as_array().context("entries")? {
        let strong: Vec<u64> = e["strong"].as_array().map(|v| v.iter().filter_map(|x| x.as_u64()).collect()).unwrap_or_default();
        meta.insert(
            e["qid"].as_str().context("qid")?.to_string(),
            (
                e["world"].as_str().unwrap_or("").to_string(),
                e["partition"].as_str().unwrap_or("").to_string(),
                e["root_kind"].as_str().unwrap_or("").to_string(),
                strong,
            ),
        );
    }
    let worlds = doc["worlds"].as_array().context("worlds")?.clone();
    let mut rows = Vec::new();
    let mut parity_fail = 0usize;
    let mut u_violation = 0usize;
    for world in &worlds {
        let wid = world["world_id"].as_str().context("world_id")?;
        let e = build_world(world)?;
        for q in world["queries"].as_array().context("queries")? {
            let qid = q["qid"].as_str().context("qid")?;
            let text = q["text"].as_str().context("text")?;
            let (_, partition, root_kind, strong_v) = meta.get(qid).cloned().unwrap_or_default();
            let strong: HashSet<u64> = strong_v.iter().copied().collect();
            let native = match evaluate(&e, text, None) {
                Ok(ev) => ev,
                Err(msg) => {
                    rows.push(json!({"world": wid, "qid": qid, "partition": partition, "root_kind": root_kind, "refusal": msg}));
                    continue;
                }
            };
            let pre_len = native.pre.len();
            let doc_of: Vec<u64> = native.pre.iter().map(|r| r.doc as u64).collect();
            let k = K_R.min(pre_len);
            let g_n = strong_count(&native.delivered, &strong);
            let gm_n = strong_count(&native.menu, &strong);
            let strong_in_p = doc_of.iter().filter(|d| strong.contains(d)).count();
            let u = K_R.min(strong_in_p);

            // Native-prefix parity (required). Parity is only meaningful when a prefix plan exists.
            let prefix: Vec<u16> = (0..k as u16).collect();
            let parity_ok = match evaluate(&e, text, Some(prefix.clone())) {
                Ok(p) => p.tiers == native.tiers && p.menu == native.menu && p.delivered == native.delivered && p.pre.len() == native.pre.len(),
                Err(_) => false,
            };
            if !parity_ok {
                parity_fail += 1;
            }

            // C2 oracle (evaluator only). Seed index: stable hash of qid.
            let qseed = qid.bytes().fold(0u64, |h, b| h.wrapping_mul(131).wrapping_add(b as u64));
            let orc = oracle(&e, text, pre_len, &doc_of, &strong, qseed);
            // No choice when admitted <= K_R: the oracle is the native plan by definition.
            let (g_l, gm_l) = if pre_len <= K_R { (g_n, gm_n) } else { orc.best_obj };
            if g_l > u || g_n > u {
                u_violation += 1;
            }

            // C3 observation collisions among beyond-cut candidates.
            let mut strong_beyond = 0usize;
            let mut collided_strong = 0usize;
            let mut beyond = 0usize;
            let mut sig_count: HashMap<(u64, i64), (usize, usize)> = HashMap::new();
            for r in K_R..pre_len {
                let rec = native.pre[r];
                let key = (rec.mask, (rec.cov * 1000.0).round() as i64);
                let ent = sig_count.entry(key).or_insert((0, 0));
                if strong.contains(&(rec.doc as u64)) {
                    ent.0 += 1;
                } else {
                    ent.1 += 1;
                }
            }
            for r in K_R..pre_len {
                let rec = native.pre[r];
                beyond += 1;
                if strong.contains(&(rec.doc as u64)) {
                    strong_beyond += 1;
                    let key = (rec.mask, (rec.cov * 1000.0).round() as i64);
                    if sig_count.get(&key).map_or(false, |&(_, ns)| ns > 0) {
                        collided_strong += 1;
                    }
                }
            }

            // C3 NAMR-proxy: 18 native anchors + 6 greedy reserve from beyond-cut candidates (label-free).
            let mut g_greedy = None;
            let mut gm_greedy = None;
            let mut greedy_plan: Vec<u16> = Vec::new();
            let mut g_random: Vec<usize> = Vec::new();
            if pre_len > K_R {
                let gc = native.weights.len();
                let anchors: Vec<u16> = (0..ANCHORS as u16).collect();
                let mut m = vec![0.0f32; gc];
                for &r in &anchors {
                    let rec = native.pre[r as usize];
                    for g in 0..gc {
                        if rec.mask >> g & 1 == 1 {
                            m[g] = m[g].max(rec.quals[g]);
                        }
                    }
                }
                let mut pool: Vec<u16> = (K_R as u16..pre_len as u16).collect();
                let mut reserve: Vec<u16> = Vec::new();
                for _ in 0..RESERVE.min(pool.len()) {
                    let mut best_r: Option<(f32, usize)> = None;
                    for (pi, &r) in pool.iter().enumerate() {
                        let rec = native.pre[r as usize];
                        let mut gain = 0.0f32;
                        for g in 0..gc {
                            if rec.mask >> g & 1 == 1 {
                                gain += native.weights[g] * (rec.quals[g] - m[g]).max(0.0);
                            }
                        }
                        match best_r {
                            None => best_r = Some((gain, pi)),
                            Some((bg, bpi)) => {
                                if gain > bg || (gain == bg && pool[pi] < pool[bpi]) {
                                    best_r = Some((gain, pi));
                                }
                            }
                        }
                    }
                    let (_, pi) = best_r.unwrap();
                    let r = pool.swap_remove(pi);
                    let rec = native.pre[r as usize];
                    for g in 0..gc {
                        if rec.mask >> g & 1 == 1 {
                            m[g] = m[g].max(rec.quals[g]);
                        }
                    }
                    reserve.push(r);
                }
                greedy_plan = norm(anchors.iter().copied().chain(reserve.iter().copied()).collect());
                if let Ok(ev) = evaluate(&e, text, Some(greedy_plan.clone())) {
                    g_greedy = Some(strong_count(&ev.delivered, &strong));
                    gm_greedy = Some(strong_count(&ev.menu, &strong));
                }
                let beyond_all: Vec<u16> = (K_R as u16..pre_len as u16).collect();
                for s in 0..RANDOM_SEEDS {
                    let mut rr = Mix(SEED ^ qseed ^ (s + 1).wrapping_mul(0x51_7C_C1_B7_27_22_0A_95));
                    let mut pool2 = beyond_all.clone();
                    let mut res2: Vec<u16> = Vec::new();
                    for _ in 0..RESERVE.min(pool2.len()) {
                        let j = rr.pick(pool2.len());
                        res2.push(pool2.swap_remove(j));
                    }
                    let plan = norm(anchors.iter().copied().chain(res2.into_iter()).collect());
                    if let Ok(ev) = evaluate(&e, text, Some(plan)) {
                        g_random.push(strong_count(&ev.delivered, &strong));
                    }
                }
            }
            let g_random_med = if g_random.is_empty() {
                None
            } else {
                let mut s = g_random.clone();
                s.sort_unstable();
                Some(s[s.len() / 2])
            };

            rows.push(json!({
                "world": wid, "qid": qid, "partition": partition, "root_kind": root_kind, "refusal": null,
                "admitted": pre_len, "k_r": K_R,
                "n_strong_in_p": strong_in_p,
                "G_N": g_n, "Gm_N": gm_n, "U": u,
                "G_L": g_l, "Gm_L": gm_l, "oracle_evals": orc.evals,
                "oracle_plan": orc.best_plan,
                "parity_ok": parity_ok,
                "beyond": beyond, "strong_beyond": strong_beyond, "collided_strong": collided_strong,
                "G_greedy": g_greedy, "Gm_greedy": gm_greedy, "greedy_plan": greedy_plan,
                "G_random": g_random, "G_random_med": g_random_med,
            }));
        }
    }
    let out = json!({
        "schema": "namr.c2_c3/v1", "k_r": K_R, "k_a": CANDIDATE_LIMIT, "budget": BUDGET,
        "anchors": ANCHORS, "reserve": RESERVE, "random_seeds": RANDOM_SEEDS, "seed": SEED,
        "parity_fail": parity_fail, "u_violation": u_violation, "rows": rows,
    });
    fs::write(PathBuf::from(&a[2]), serde_json::to_vec_pretty(&out)?)?;
    println!("rows={} parity_fail={} u_violation={}", rows_len(&out), parity_fail, u_violation);
    Ok(())
}

fn rows_len(v: &Value) -> usize {
    v["rows"].as_array().map(|r| r.len()).unwrap_or(0)
}
