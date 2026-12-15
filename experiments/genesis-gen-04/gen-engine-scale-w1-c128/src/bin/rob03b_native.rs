//! ROB-03B native diagnostics for the C128 candidate (read-only observation; no retrieval mathematics
//! changed by this file). Subcommands:
//!   boundary <out.json>   raw-token boundary battery (ROB-03B B1.1)
//!   highbit  <out.json>   group-coordinate oracle and width-schedule isolation (B1.2)
//!   kadiag   <out.json>   K_A = 8 admitted-prefix closure (B1.5)
//! //! Each output records per-case observations and the number of oracle mismatches.

use std::fs;
use std::path::PathBuf;

use anyhow::{bail, Context, Result};
use gen_engine::direct_runtime::{query_input_limit, set_query_input_limit};
use gen_engine::{CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff, V3Config};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

/// Consonant alphabet: no vowels, so no suffix stemming can fire on the synthetic terms.
const CONS: &[u8] = b"bcfhjkmpqvwxyz";

fn term(i: usize) -> String {
    let c = CONS.len();
    let a = CONS[(i / (c * c)) % c] as char;
    let b = CONS[(i / c) % c] as char;
    let d = CONS[i % c] as char;
    format!("z{a}{b}{d}")
}

/// OOV variant of a term: same shape, different prefix, never present in any passage.
fn oov_term(i: usize) -> String {
    format!("y{}", &term(i)[1..])
}

fn plan(query: &str, k_a: usize) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(k_a),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

fn passage(id: usize, text: String) -> PassageRecord {
    PassageRecord {
        id: id as u64,
        title: String::new(),
        text,
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

fn build(passages: &[PassageRecord]) -> Result<GenEngine> {
    GenEngine::build_v3(passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)
}

/// Full native observation of one query (refusal, group count, scored bits, touched bits, menu,
/// delivery, eligible inventory), reduced to a digest for comparison plus the counts.
#[derive(Debug, Default, Clone, PartialEq)]
struct Obs {
    refusal: Option<String>,
    group_count: usize,
    scored: Vec<(u64, u64, u8)>,
    touched: Vec<(u64, u32)>,
    inventory: Vec<u64>,
    menu: Vec<u64>,
    delivered: Vec<u64>,
}

impl Obs {
    fn digest(&self) -> String {
        let bytes = serde_json::to_vec(&json!({
            "refusal": self.refusal, "gc": self.group_count, "scored": self.scored,
            "touched": self.touched, "inventory": self.inventory, "menu": self.menu, "delivered": self.delivered,
        }))
        .expect("serialise");
        format!("{:x}", Sha256::digest(&bytes))
    }
}

fn observe(e: &GenEngine, ws: &mut QueryWorkspace, query: &str, k_a: usize) -> Obs {
    let mut off = TelemetryOff;
    let mut o = Obs::default();
    let scored = match e.acquire_score(plan(query, k_a), ws, &mut off) {
        Ok(s) => s,
        Err(m) => {
            o.refusal = Some(m.to_string());
            return o;
        }
    };
    o.group_count = scored.group_count();
    let mut tiers = Vec::new();
    scored.candidate_tiers_into(&mut tiers);
    o.scored = tiers.iter().map(|&(x, s, t)| (x, s.to_bits(), t)).collect();
    let mut cov = Vec::new();
    scored.touched_coverage_into(&mut cov);
    o.touched = cov.iter().map(|&(x, c)| (x, c.to_bits())).collect();
    let sel = scored.select_menu(&mut off);
    let packed = sel.pack(&[], &[], &mut off);
    o.menu = packed.menu_ids().to_vec();
    o.delivered = packed.packed_ids().to_vec();
    drop(packed);
    e.v3_inventory_into(ws, &mut o.inventory);
    o
}

/// Corpus for the boundary battery: passage j carries every term i with (i + j) % 8 == 0, plus filler.
fn boundary_corpus() -> Vec<PassageRecord> {
    (0..16)
        .map(|j| {
            let mut t: Vec<String> = (0..128).filter(|i| (i + j) % 8 == 0).map(term).collect();
            t.push("alpha beta gamma delta".into());
            passage(j, t.join(" "))
        })
        .collect()
}

/// Query of `n` raw tokens made of visible synthetic terms.
fn visible_query(n: usize) -> String {
    (0..n).map(term).collect::<Vec<_>>().join(" ")
}

fn boundary(out: &PathBuf, limit_override: Option<usize>) -> Result<()> {
    if let Some(l) = limit_override {
        set_query_input_limit(l).map_err(|m| anyhow::anyhow!(m))?;
    }
    let e = build(&boundary_corpus())?;
    let limit = query_input_limit();
    let mut cases: Vec<(String, usize, String)> = Vec::new();
    for n in [1usize, 31, 32, 33, 63, 64, 65, 127, 128, 129] {
        cases.push((format!("visible_{n}"), n, visible_query(n)));
    }
    // Compound merge: hyphen-joined pairs reduce the prepared group count below the raw count.
    let pairs = |raw: usize| -> String {
        // two hyphen pairs among `raw` raw tokens; prepared groups = raw - 2
        let mut v: Vec<String> = (0..raw).map(term).collect();
        v[0] = format!("{}-{}", term(0), term(1));
        v[1] = String::new();
        v[2] = format!("{}-{}", term(2), term(3));
        v[3] = String::new();
        v.retain(|s| !s.is_empty());
        v.join(" ")
    };
    cases.push(("compound_raw_128".into(), 128, pairs(128)));
    cases.push(("compound_raw_129".into(), 129, pairs(129)));
    cases.push(("duplicate_raw_128".into(), 128, vec![term(0); 128].join(" ")));
    cases.push(("oov_raw_128".into(), 128, (0..128).map(oov_term).collect::<Vec<_>>().join(" ")));
    cases.push(("oov_raw_129".into(), 129, (0..129).map(oov_term).collect::<Vec<_>>().join(" ")));
    cases.push(("empty".into(), 0, String::new()));
    cases.push(("punct_only".into(), 0, ". , ;".into()));

    let mut records = Vec::new();
    let mut ws = e.workspace();
    for (name, raw, q) in &cases {
        let obs = observe(&e, &mut ws, q, 150);
        let mut fresh_ws = e.workspace();
        let fresh = observe(&e, &mut fresh_ws, q, 150);
        let expected_accept = *raw >= 1 && *raw <= limit;
        let accepted = obs.refusal.is_none();
        records.push(json!({
            "case": name, "raw_tokens": raw, "limit": limit,
            "expected_accept": expected_accept, "accepted": accepted,
            "refusal": obs.refusal, "group_count": obs.group_count,
            "digest": obs.digest(), "fresh_digest": fresh.digest(),
            "contract_ok": expected_accept == accepted,
            "shared_equals_fresh": obs == fresh,
        }));
    }
    // Refusal then valid query on the same workspace must equal a fresh workspace.
    let after = observe(&e, &mut ws, &visible_query(8), 150);
    let fresh_after = observe(&e, &mut e.workspace(), &visible_query(8), 150);
    let refusal_isolation = after == fresh_after;
    let contract_mismatches = records.iter().filter(|r| r["contract_ok"] == json!(false)).count();
    let doc = json!({"schema": "rob03b.boundary/v1", "input_limit": limit, "cases": records,
        "contract_mismatches": contract_mismatches, "refusal_isolation_equals_fresh": refusal_isolation});
    fs::write(out, serde_json::to_vec_pretty(&doc)?)?;
    println!("boundary: limit {limit} cases {} contract_mismatches {contract_mismatches} refusal_isolation {refusal_isolation}", cases.len());
    Ok(())
}

/// Passage sets for the high-bit oracle. Each entry is the set of query groups the passage matches.
const HIGHBIT_SETS: &[&[usize]] = &[
    &[31], &[32], &[63], &[64], &[65], &[126], &[127], &[0], &[0, 64], &[63, 64], &[31, 32],
    &[0, 127], &[64, 127], &[1, 33, 65, 95, 127], &[10, 42, 74, 106], &[],
];

fn highbit_corpus() -> Vec<PassageRecord> {
    HIGHBIT_SETS
        .iter()
        .enumerate()
        .map(|(p, set)| {
            let mut t: Vec<String> = set.iter().map(|&g| term(g)).collect();
            t.push("alpha beta gamma delta epsilon".into());
            passage(p, t.join(" "))
        })
        .collect()
}

/// Group-coordinate oracle. For every passage the expected winner-group set is the set of query groups
/// the passage matches. Classification of each passage:
///   critical_untouched  expected groups but the passage never entered the touched set (posting failure)
///   critical_wrong      admitted to the scored pool with a winner-group set different from expected
///   admission_excluded  touched but not admitted (eligibility or structural depth); recorded, not an oracle failure
///   ok                  admitted and exact, or no expected groups and not admitted
fn highbit_oracle(e: &GenEngine, n: usize, ws: &mut QueryWorkspace) -> Result<(usize, usize, Vec<Value>)> {
    let q = visible_query(n);
    let mut off = TelemetryOff;
    let scored = e
        .acquire_score(plan(&q, 150), ws, &mut off)
        .map_err(|m| anyhow::anyhow!("refused N={n}: {m}"))?;
    let mut wp = Vec::new();
    scored.winner_positions_into(&mut wp);
    let observed: std::collections::BTreeMap<u64, Vec<usize>> = wp
        .iter()
        .map(|(ext, v)| {
            let mut gs: Vec<usize> = v.iter().map(|x| x.0).collect();
            gs.sort_unstable();
            (*ext, gs)
        })
        .collect();
    let mut cov = Vec::new();
    scored.touched_coverage_into(&mut cov);
    let touched: std::collections::BTreeMap<u64, f32> = cov.into_iter().collect();
    let mut tiers = Vec::new();
    scored.candidate_tiers_into(&mut tiers);
    let admitted: std::collections::BTreeSet<u64> = tiers.iter().map(|t| t.0).collect();
    let mut critical = 0usize;
    let mut excluded = 0usize;
    let mut rows = Vec::new();
    for (p, set) in HIGHBIT_SETS.iter().enumerate() {
        let mut expected: Vec<usize> = set.iter().copied().filter(|&g| g < n).collect();
        expected.sort_unstable();
        let pid = p as u64;
        let got = observed.get(&pid).cloned().unwrap_or_default();
        let class = if !expected.is_empty() && !touched.contains_key(&pid) {
            critical += 1;
            "critical_untouched"
        } else if admitted.contains(&pid) {
            if got == expected { "ok" } else { critical += 1; "critical_wrong" }
        } else if expected.is_empty() {
            "ok"
        } else {
            excluded += 1;
            "admission_excluded"
        };
        rows.push(json!({"passage": p, "expected": expected, "observed": got, "class": class,
            "touched": touched.contains_key(&pid), "coverage": touched.get(&pid).copied(),
            "admitted": admitted.contains(&pid)}));
    }
    Ok((critical, excluded, rows))
}

fn highbit(out: &PathBuf) -> Result<()> {
    let e = build(&highbit_corpus())?;
    let widths = [33usize, 63, 64, 65, 96, 127, 128];
    let mut per_width = Vec::new();
    let mut total_mismatch = 0usize;
    for &n in &widths {
        let mut ws = e.workspace();
        let (mm, ex, rows) = highbit_oracle(&e, n, &mut ws)?;
        total_mismatch += mm;
        per_width.push(json!({"n": n, "critical": mm, "admission_excluded": ex, "rows": rows}));
    }
    // Width schedule on one workspace; each step must equal a fresh-workspace observation.
    let schedule = [128usize, 8, 128, 33, 1, 127, 64, 65, 32];
    let mut ws = e.workspace();
    let mut sched = Vec::new();
    let mut sched_mismatch = 0usize;
    for &n in &schedule {
        let q = visible_query(n);
        let shared = observe(&e, &mut ws, &q, 150);
        let fresh = observe(&e, &mut e.workspace(), &q, 150);
        let ok = shared == fresh;
        if !ok {
            sched_mismatch += 1;
        }
        sched.push(json!({"n": n, "shared_digest": shared.digest(), "fresh_digest": fresh.digest(), "equal": ok}));
    }
    // Digest of the oracle-relevant outputs, for the differential defect comparison.
    let mut ws = e.workspace();
    let mut digest_src = Vec::new();
    for &n in &widths {
        digest_src.push(observe(&e, &mut ws, &visible_query(n), 150).digest());
    }
    let doc = json!({"schema": "rob03b.highbit/v1", "input_limit": query_input_limit(),
        "oracle_mismatches": total_mismatch, "schedule_mismatches": sched_mismatch,
        "per_width": per_width, "schedule": sched, "width_digests": digest_src});
    fs::write(out, serde_json::to_vec_pretty(&doc)?)?;
    println!("highbit: oracle_mismatches {total_mismatch} schedule_mismatches {sched_mismatch}");
    Ok(())
}

/// Mask-level oracle (ROB-03B addendum B4-R.1). Passage group sets are fixed by construction: one
/// passage per single group 0..127, boundary-crossing pairs and triples, a full-width passage and an
/// empty passage. Expected values are computed here, independently of the engine's masks:
///   expected group set   = passage set ∩ [0, n)                       (membership)
///   expected coverage    = min(1, Σ_{g ∈ set ∩ [0,n)} raw_g / Σ_{g<n} raw_g),  raw_g = idf(N, df_g)
/// where idf(N, df) = ln(1 + (N - df + 0.5)/(df + 0.5)) and N is the passage count (VisibleOnly, every
/// group is visible because each query term occurs in the corpus).
/// Checked per passage: touched membership, coverage within 1e-5, admitted winner-group set.
fn mask_sets() -> Vec<Vec<usize>> {
    let mut s: Vec<Vec<usize>> = (0..128).map(|g| vec![g]).collect();
    let extra: Vec<Vec<usize>> = vec![
        vec![31, 32], vec![63, 64], vec![0, 64], vec![63, 127], vec![64, 127], vec![31, 63, 64, 65],
        vec![65, 126], vec![126, 127], vec![1, 33, 65, 95, 127], vec![0, 31, 32, 63, 64, 65, 126, 127],
        (0..128).collect(), vec![],
    ];
    s.extend(extra);
    s
}

fn mask_corpus(sets: &[Vec<usize>]) -> Vec<PassageRecord> {
    sets.iter()
        .enumerate()
        .map(|(p, set)| {
            let mut t: Vec<String> = set.iter().map(|&g| term(g)).collect();
            t.push("alpha beta gamma delta epsilon".into());
            passage(p, t.join(" "))
        })
        .collect()
}

/// Expected per-passage coverage for a query of the first `n` groups, from the fixed sets alone.
fn expected_coverage(sets: &[Vec<usize>], n: usize) -> Vec<f64> {
    let nn = sets.len() as f64;
    let mut df = vec![0f64; 128];
    for set in sets {
        for &g in set {
            df[g] += 1.0;
        }
    }
    let raw: Vec<f64> = (0..n).map(|g| (1.0 + (nn - df[g] + 0.5) / (df[g] + 0.5)).ln()).collect();
    let w: f64 = raw.iter().sum();
    sets.iter()
        .map(|set| {
            let m: f64 = set.iter().filter(|&&g| g < n).map(|&g| raw[g]).sum();
            (m / w).min(1.0)
        })
        .collect()
}

fn mask_oracle_at(e: &GenEngine, sets: &[Vec<usize>], n: usize, ws: &mut QueryWorkspace) -> Result<(usize, usize, Vec<Value>, Vec<u32>)> {
    let q = visible_query(n);
    let mut off = TelemetryOff;
    let scored = e
        .acquire_score(plan(&q, 150), ws, &mut off)
        .map_err(|m| anyhow::anyhow!("refused N={n}: {m}"))?;
    let mut wp = Vec::new();
    scored.winner_positions_into(&mut wp);
    let observed: std::collections::BTreeMap<u64, Vec<usize>> = wp
        .iter()
        .map(|(ext, v)| {
            let mut gs: Vec<usize> = v.iter().map(|x| x.0).collect();
            gs.sort_unstable();
            (*ext, gs)
        })
        .collect();
    let mut cov = Vec::new();
    scored.touched_coverage_into(&mut cov);
    let touched: std::collections::BTreeMap<u64, f32> = cov.into_iter().collect();
    let mut tiers = Vec::new();
    scored.candidate_tiers_into(&mut tiers);
    let admitted: std::collections::BTreeSet<u64> = tiers.iter().map(|t| t.0).collect();
    let exp_cov = expected_coverage(sets, n);
    let mut critical = 0usize;
    let mut cov_checked = 0usize;
    let mut rows = Vec::new();
    let mut bits = Vec::new();
    for (p, set) in sets.iter().enumerate() {
        let mut expected: Vec<usize> = set.iter().copied().filter(|&g| g < n).collect();
        expected.sort_unstable();
        let pid = p as u64;
        let is_touched = touched.contains_key(&pid);
        let obs_cov = touched.get(&pid).copied();
        let mut class = "ok";
        if !expected.is_empty() && !is_touched {
            class = "critical_untouched";
        } else if expected.is_empty() && is_touched {
            class = "critical_spurious_touch";
        } else if let Some(c) = obs_cov {
            cov_checked += 1;
            if (c as f64 - exp_cov[p]).abs() > 1e-5 {
                class = "critical_coverage";
            }
        }
        if class == "ok" && admitted.contains(&pid) {
            let got = observed.get(&pid).cloned().unwrap_or_default();
            if got != expected {
                class = "critical_wrong_groups";
            }
        }
        if class != "ok" {
            critical += 1;
        }
        bits.push(obs_cov.map_or(0u32, |c| c.to_bits()));
        rows.push(json!({"passage": p, "expected": expected, "observed_groups": observed.get(&pid).cloned().unwrap_or_default(),
            "touched": is_touched, "obs_coverage": obs_cov, "exp_coverage": exp_cov[p], "admitted": admitted.contains(&pid), "class": class}));
    }
    Ok((critical, cov_checked, rows, bits))
}

/// Direct mask oracle (B4-R.1a). Expected values use explicit arithmetic (`1u128 << g`), never the
/// engine's `group_bit`, so the engine's constructor and its consumers are checked against the definition.
///   constructor: group_bit(g) == 1u128 << g for every g in 0..128
///   consumer:    exact-phrase over tokens whose masks hold group k at position k (true), with one
///                wrong group at the end or a position gap (false), for widths across the word boundary.
fn direct_mask_oracle() -> (usize, usize, Vec<Value>) {
    use gen_engine::direct_runtime::{rob03b_probe_exact_phrase, rob03b_probe_group_bit};
    let mut checks = 0usize;
    let mut failures = 0usize;
    let mut rows = Vec::new();
    // Constructor: each group has its own bit.
    let mut ctor_fail = Vec::new();
    for g in 0..128usize {
        checks += 1;
        let want: u128 = 1u128 << g;
        if rob03b_probe_group_bit(g) != want {
            failures += 1;
            ctor_fail.push(g);
        }
    }
    rows.push(json!({"check": "constructor_group_bit_0_127", "failing_groups": ctor_fail}));
    // Consumer: exact phrase, widths across the 64 boundary and the full width.
    for &t in &[1usize, 2, 31, 32, 33, 63, 64, 65, 96, 127, 128] {
        // A: consecutive positions, token k holds exactly group k -> phrase present.
        let fpg_a: Vec<(u32, u16, u128)> = (0..t).map(|k| (k as u32, 0u16, 1u128 << k)).collect();
        // A+: same with an extra high bit (group 127) on each token; still present.
        let fpg_a2: Vec<(u32, u16, u128)> =
            (0..t).map(|k| (k as u32, 0u16, (1u128 << k) | (1u128 << 127))).collect();
        // B: last token carries group t-2 instead of t-1 -> not present (only meaningful for t >= 2).
        let mut fpg_b = fpg_a.clone();
        if t >= 2 {
            fpg_b[t - 1].2 = 1u128 << (t - 2);
        }
        // C: gap at position t/2 -> not present (only meaningful for t >= 2).
        let mut fpg_c: Vec<(u32, u16, u128)> = Vec::new();
        for k in 0..t {
            let pos = if k < t / 2 || t < 2 { k as u32 } else { k as u32 + 1 };
            fpg_c.push((pos, 0u16, 1u128 << k));
        }
        for (label, fpg, want) in [("present", &fpg_a, true), ("present_extra_bit127", &fpg_a2, true), ("wrong_last_group", &fpg_b, t < 2), ("gap", &fpg_c, t < 2)] {
            if label == "wrong_last_group" && t < 2 || label == "gap" && t < 2 {
                continue;
            }
            checks += 1;
            let got = rob03b_probe_exact_phrase(fpg, t);
            let expected = if label.starts_with("present") { true } else { false };
            let _ = want;
            if got != expected {
                failures += 1;
                rows.push(json!({"check": "exact_phrase", "total_groups": t, "case": label, "expected": expected, "got": got}));
            }
        }
    }
    (checks, failures, rows)
}

fn maskoracle(out: &PathBuf) -> Result<()> {
    let (direct_checks, direct_failures, direct_rows) = direct_mask_oracle();
    println!("direct mask oracle: checks {direct_checks} failures {direct_failures}");
    let sets = mask_sets();
    let e = build(&mask_corpus(&sets))?;
    let widths = [33usize, 63, 64, 65, 96, 127, 128];
    let mut per_width = Vec::new();
    let mut total_critical = 0usize;
    let mut total_cov_checked = 0usize;
    let mut digests = Vec::new();
    for &n in &widths {
        let mut ws = e.workspace();
        let (crit, checked, rows, bits) = mask_oracle_at(&e, &sets, n, &mut ws)?;
        total_critical += crit;
        total_cov_checked += checked;
        let mut h = Sha256::new();
        for b in &bits {
            h.update(b.to_le_bytes());
        }
        digests.push(format!("{:x}", h.finalize()));
        per_width.push(json!({"n": n, "critical": crit, "coverage_checked": checked, "rows": rows}));
    }
    // Schedule on one workspace; every step must equal a fresh-workspace observation.
    let schedule = [128usize, 8, 128, 33, 1, 127, 64, 65, 32, 128];
    let mut ws = e.workspace();
    let mut sched_mismatch = 0usize;
    for &n in &schedule {
        let q = visible_query(n);
        let shared = observe(&e, &mut ws, &q, 150);
        let fresh = observe(&e, &mut e.workspace(), &q, 150);
        if shared != fresh {
            sched_mismatch += 1;
        }
    }
    let doc = json!({"schema": "rob03b.maskoracle/v3", "input_limit": query_input_limit(),
        "direct": {"checks": direct_checks, "failures": direct_failures, "rows": direct_rows},
        "engine_level": {"passages": sets.len(), "critical": total_critical, "coverage_checked": total_cov_checked,
            "schedule_mismatches": sched_mismatch, "per_width": per_width, "width_coverage_bit_digests": digests}});
    fs::write(out, serde_json::to_vec_pretty(&doc)?)?;
    println!("maskoracle: direct failures {direct_failures}/{direct_checks}; engine-level critical {total_critical}, coverage_checked {total_cov_checked}, schedule_mismatches {sched_mismatch}");
    Ok(())
}

fn kadiag(out: &PathBuf) -> Result<()> {
    // Corpus: the high-bit passages plus duplicates of one passage, to create a cutoff tie.
    let mut passages = highbit_corpus();
    for k in 0..4 {
        let id = passages.len();
        let _ = k;
        passages.push(passage(id, format!("{} alpha", term(31))));
    }
    let e = build(&passages)?;
    let mut rows = Vec::new();
    let mut mismatches = 0usize;
    for &n in &[8usize, 16, 32, 33, 64, 128] {
        let q = visible_query(n);
        let mut ws = e.workspace();
        let mut off = TelemetryOff;
        let scored = match e.acquire_score(plan(&q, 8), &mut ws, &mut off) {
            Ok(s) => s,
            Err(m) => {
                rows.push(json!({"n": n, "refusal": m}));
                continue;
            }
        };
        let mut tiers = Vec::new();
        scored.candidate_tiers_into(&mut tiers);
        let mut inv = Vec::new();
        e.v3_inventory_into(&ws, &mut inv);
        let c: std::collections::BTreeSet<u64> = tiers.iter().map(|t| t.0).collect();
        let prefix: std::collections::BTreeSet<u64> = inv.iter().take(8).copied().collect();
        // Admitted set must equal the first min(|E|, K_A) members of the full eligible order E.
        let ok = c == prefix;
        if !ok {
            mismatches += 1;
        }
        rows.push(json!({"n": n, "eligible_E": inv.len(), "admitted_C": tiers.len(),
            "C_equals_prefix8_E": c == prefix, "ok": ok, "E_order": inv, "C_ids": c}));
    }
    let doc = json!({"schema": "rob03b.kadiag/v1", "k_a": 8, "k_r": 24, "mismatches": mismatches, "rows": rows});
    fs::write(out, serde_json::to_vec_pretty(&doc)?)?;
    println!("kadiag: mismatches {mismatches}");
    Ok(())
}

/// K_A = 8 closure on an instrument file: for every query, the admitted set C must equal the first
/// min(|E|, 8) members of the full eligible order E. Records |E| so the cutoff regime is visible.
fn kadiag_worlds(input: &PathBuf, out: &PathBuf) -> Result<()> {
    let doc: Value = serde_json::from_slice(&fs::read(input)?)?;
    let mut rows = Vec::new();
    let mut mismatches = 0usize;
    let mut beyond_cutoff = 0usize;
    for world in doc["worlds"].as_array().context("worlds")? {
        let wid = world["world_id"].as_str().context("world_id")?.to_string();
        let passages: Vec<PassageRecord> = world["passages"]
            .as_array()
            .context("passages")?
            .iter()
            .enumerate()
            .map(|(i, p)| passage(i, p["text"].as_str().unwrap_or("").to_string()))
            .collect();
        let e = build(&passages)?;
        for q in world["queries"].as_array().context("queries")? {
            let qid = q["qid"].as_str().context("qid")?;
            let text = q["text"].as_str().context("text")?;
            let mut ws = e.workspace();
            let mut off = TelemetryOff;
            let scored = match e.acquire_score(plan(text, 8), &mut ws, &mut off) {
                Ok(s) => s,
                Err(m) => {
                    rows.push(json!({"world": wid, "qid": qid, "refusal": m}));
                    continue;
                }
            };
            let mut tiers = Vec::new();
            scored.candidate_tiers_into(&mut tiers);
            let mut inv = Vec::new();
            e.v3_inventory_into(&ws, &mut inv);
            let c: std::collections::BTreeSet<u64> = tiers.iter().map(|t| t.0).collect();
            let prefix: std::collections::BTreeSet<u64> = inv.iter().take(8).copied().collect();
            let ok = c == prefix;
            if !ok {
                mismatches += 1;
            }
            if inv.len() > 8 {
                beyond_cutoff += 1;
            }
            rows.push(json!({"world": wid, "qid": qid, "eligible_E": inv.len(), "admitted_C": c.len(), "ok": ok}));
        }
    }
    let doc = json!({"schema": "rob03b.kadiag_worlds/v1", "k_a": 8, "k_r": 24, "queries": rows.len(),
        "queries_with_E_above_8": beyond_cutoff, "mismatches": mismatches, "rows": rows});
    fs::write(out, serde_json::to_vec_pretty(&doc)?)?;
    println!("kadiag_worlds: queries {} E>8 {} mismatches {}", rows.len(), beyond_cutoff, mismatches);
    Ok(())
}

fn main() -> Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    if let Ok(v) = std::env::var("ROB03B_LIMIT") {
        set_query_input_limit(v.parse().context("ROB03B_LIMIT")?).map_err(anyhow::Error::msg)?;
    }
    match a.first().map(String::as_str) {
        Some("boundary") if a.len() == 2 => boundary(&PathBuf::from(&a[1]), None),
        Some("boundary") if a.len() == 3 => boundary(&PathBuf::from(&a[1]), Some(a[2].parse()?)),
        Some("maskoracle") if a.len() == 2 => maskoracle(&PathBuf::from(&a[1])),
        Some("highbit") if a.len() == 2 => highbit(&PathBuf::from(&a[1])),
        Some("kadiag") if a.len() == 2 => kadiag(&PathBuf::from(&a[1])),
        Some("kadiag_worlds") if a.len() == 3 => kadiag_worlds(&PathBuf::from(&a[1]), &PathBuf::from(&a[2])),
        _ => bail!("usage: rob03b_native <boundary|highbit|kadiag> <out.json> | kadiag_worlds <worlds.json> <out.json>"),
    }
}
