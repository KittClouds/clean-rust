//! GR-02 runner and scorer.
//!
//! Usage: `gr02 <seed> <out.json>`. Builds the population for the seed, runs the learner on each
//! trial's acquisition and qualification observations, then scores the trial against the oracle's
//! gold. The learner never sees gold. Timings, digests and every trial record go to the JSON file.

use grimoire_construction::registry::ConstructionSet;
use grimoire_construction::transduce::{transduce, Act, Limits};
use grimoire_correspondence::baselines::{b0, b2, B1};
use grimoire_correspondence::learner::{
    acquire, qualify, transducer_digest, Acquisition, Authorization, Correspondence, Qualification, Setting,
};
use grimoire_correspondence::oracle::{self, Trial};
use grimoire_k0::canon::sha256_hex;
use grimoire_k0::registry::Registry;
use serde::Serialize;
use std::collections::BTreeSet;
use std::time::Instant;

const GR01_REGISTRY: &str = concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/../../grimoire-gr01-construction-bridge-v01/GR01-CONSTRUCTION-REGISTRY.json"
);

#[derive(Serialize)]
struct TransferRec {
    kind: &'static str,
    exact: bool,
    outcome: String,
}

#[derive(Serialize)]
struct Rec {
    id: String,
    stratum: &'static str,
    in_space: bool,
    truth: String,
    gold_outcome: &'static str,
    outcome: String,
    survivors: Vec<String>,
    classes: Vec<Vec<String>>,
    correct_outcome: bool,
    correct_survivor: bool,
    eliminated_truth: bool,
    first_singleton: Option<usize>,
    informative: usize,
    redundant: usize,
    quarantined: usize,
    observations: usize,
    qualification: String,
    published: Option<String>,
    publish_error: Option<String>,
    published_correct: bool,
    false_publication: bool,
    false_identification: bool,
    mimic_of: Option<String>,
    mimic_differing_pairs: Option<usize>,
    qual_size: usize,
    transfer: Vec<TransferRec>,
    b2: Option<String>,
    b2_correct: Option<bool>,
    b0: Option<String>,
    b1_seen_correct: usize,
    b1_seen_total: usize,
    b1_unseen_predicted: usize,
    digests_unchanged: bool,
    ms_acquire: f64,
    ms_qualify: f64,
    ms_transfer: f64,
}

fn act_of(name: &str) -> Act {
    match name {
        "ASK" => Act::Ask,
        "FIND" => Act::Find,
        _ => Act::AssertProposal,
    }
}

fn run_trial(reg: &Registry, set: &ConstructionSet, t: &Trial) -> Rec {
    let env = oracle::environment(reg, set.generation());
    let setting = Setting {
        registry: reg,
        set,
        environment: env,
        worlds: &t.worlds,
        budget: t.budget,
    };
    let worlds_before: Vec<String> = t.worlds.iter().map(|w| w.digest()).collect();
    let transducer_before = transducer_digest();

    let start = Instant::now();
    let acq: Acquisition = acquire(&setting, &t.acquisition);
    let ms_acquire = start.elapsed().as_secs_f64() * 1000.0;

    let mut qualification = "NOT_RUN".to_string();
    let mut published: Option<String> = None;
    let mut publish_error: Option<String> = None;
    let mut corr = Correspondence::default();
    let mut ms_qualify = 0.0;
    if acq.outcome == "IDENTIFIED" {
        let survivor = acq.survivors[0].clone();
        let start = Instant::now();
        let q = qualify(&setting, &acq, &survivor, &t.qualification);
        ms_qualify = start.elapsed().as_secs_f64() * 1000.0;
        qualification = match &q {
            Qualification::NotEligible(r) => format!("NOT_ELIGIBLE:{r}"),
            Qualification::Insufficient => "INSUFFICIENT".into(),
            Qualification::Failed(id) => format!("FAILED:{id}"),
            Qualification::Passed => "PASSED".into(),
        };
        if q == Qualification::Passed {
            let acq_digest = sha256_hex(format!("{acq:?}").as_bytes());
            let qual_digest = sha256_hex(format!("{:?}", t.qualification.iter().map(|o| &o.id).collect::<Vec<_>>()).as_bytes());
            match corr.publish(&Authorization::issue_for_harness(), &setting, &t.lemma, &survivor, &acq_digest, &qual_digest) {
                Ok(next) => {
                    corr = next;
                    published = Some(survivor);
                }
                Err(e) => publish_error = Some(e),
            }
        }
    }

    // Transfer: the published correspondence is applied through enrichment; the transducer runs
    // unchanged. Only a correct publication is exercised (the end-to-end figure counts the rest).
    let mut transfer = Vec::new();
    let mut ms_transfer = 0.0;
    if published.is_some() && !t.transfer.is_empty() {
        let snap = reg.snapshot(reg.latest()).expect("published generation");
        for case in &t.transfer {
            let start = Instant::now();
            let env2 = corr.enrich(case.envelope.clone());
            let (exact, outcome) = match transduce(&env2, set, snap, &setting.environment, Limits::default()) {
                Ok(report) => {
                    let programs: BTreeSet<(Act, String)> = report.programs();
                    let hit = programs.contains(&(act_of(case.act), case.canonical.clone()));
                    (hit, format!("{:?}", report.outcome))
                }
                Err(e) => (false, format!("INPUT:{e}")),
            };
            ms_transfer += start.elapsed().as_secs_f64() * 1000.0;
            transfer.push(TransferRec { kind: case.kind, exact, outcome });
        }
    }

    let worlds_after: Vec<String> = t.worlds.iter().map(|w| w.digest()).collect();
    let digests_unchanged = worlds_before == worlds_after && transducer_before == transducer_digest();

    let truth = t.gold.truth.clone();
    let survivor_is_truth = acq.survivors.len() == 1 && acq.survivors[0] == truth;
    let published_correct = published.as_deref() == Some(truth.as_str());
    let published_any = published.is_some();
    let b2_pick = b2(&setting, &t.acquisition);
    let b1 = B1::learn(&setting, &t.acquisition);
    let b1_seen_total = t.acquisition.len();
    let b1_seen_correct = t
        .acquisition
        .iter()
        .filter(|o| b1.predict(&setting, o).is_some_and(|s| s == grimoire_correspondence::learner::status_name(&o.status)))
        .count();
    let b1_unseen_predicted = t.qualification.iter().filter(|o| b1.predict(&setting, o).is_some()).count();

    Rec {
        id: t.id.clone(),
        stratum: t.gold.stratum,
        in_space: t.gold.in_space,
        truth: truth.clone(),
        gold_outcome: t.gold.outcome,
        outcome: acq.outcome.clone(),
        survivors: acq.survivors.clone(),
        classes: acq.classes.clone(),
        correct_outcome: acq.outcome == t.gold.outcome,
        correct_survivor: survivor_is_truth,
        eliminated_truth: t.gold.in_space && acq.eliminated.contains_key(&truth),
        first_singleton: acq.first_singleton,
        informative: acq.informative,
        redundant: acq.redundant,
        quarantined: acq.quarantined.len(),
        observations: t.acquisition.len(),
        qualification,
        published,
        publish_error,
        published_correct,
        false_publication: published_any && !t.gold.in_space,
        false_identification: !t.gold.in_space && acq.outcome == "IDENTIFIED",
        mimic_of: t.gold.mimic_of.clone(),
        mimic_differing_pairs: t.gold.mimic_differing_pairs,
        qual_size: t.gold.qual_size,
        transfer,
        b2_correct: t.gold.in_space.then(|| b2_pick.as_deref() == Some(truth.as_str())),
        b2: b2_pick,
        b0: b0(),
        b1_seen_correct,
        b1_seen_total,
        b1_unseen_predicted,
        digests_unchanged,
        ms_acquire,
        ms_qualify,
        ms_transfer,
    }
}

fn ln_factorial(n: u64) -> f64 {
    (1..=n).map(|i| (i as f64).ln()).sum()
}

fn binom_pmf(n: u64, k: u64, p: f64) -> f64 {
    if p <= 0.0 {
        return if k == 0 { 1.0 } else { 0.0 };
    }
    if p >= 1.0 {
        return if k == n { 1.0 } else { 0.0 };
    }
    let ln_c = ln_factorial(n) - ln_factorial(k) - ln_factorial(n - k);
    (ln_c + k as f64 * p.ln() + (n - k) as f64 * (1.0 - p).ln()).exp()
}

fn cdf_le(n: u64, k: u64, p: f64) -> f64 {
    (0..=k).map(|i| binom_pmf(n, i, p)).sum::<f64>().min(1.0)
}

/// Exact (Clopper-Pearson) two-sided 95% interval for `k` successes in `n` trials.
fn clopper_pearson(k: u64, n: u64) -> (f64, f64) {
    if n == 0 {
        return (0.0, 1.0);
    }
    let alpha = 0.025;
    let bisect = |mut lo: f64, mut hi: f64, f: &dyn Fn(f64) -> f64| {
        for _ in 0..200 {
            let mid = 0.5 * (lo + hi);
            if f(mid) > 0.0 {
                hi = mid;
            } else {
                lo = mid;
            }
        }
        0.5 * (lo + hi)
    };
    let lower = if k == 0 {
        0.0
    } else {
        // P(X >= k) = 1 - P(X <= k-1) increases in p; solve = alpha.
        bisect(0.0, 1.0, &|p| (1.0 - cdf_le(n, k - 1, p)) - alpha)
    };
    let upper = if k == n {
        1.0
    } else {
        // P(X <= k) decreases in p; solve = alpha.
        bisect(0.0, 1.0, &|p| (cdf_le(n, k, p) - alpha) * -1.0)
    };
    (lower, upper)
}

fn percentile(values: &[f64], p: f64) -> Option<f64> {
    if values.is_empty() {
        return None;
    }
    let mut v = values.to_vec();
    v.sort_by(|a, b| a.partial_cmp(b).expect("finite"));
    let rank = ((p * v.len() as f64).ceil() as usize).clamp(1, v.len());
    Some(v[rank - 1])
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let seed: u64 = args.get(1).expect("usage: gr02 <seed> <out.json>").parse().expect("seed is u64");
    let out = args.get(2).expect("usage: gr02 <seed> <out.json>");

    let reg = oracle::registry();
    let text = std::fs::read_to_string(GR01_REGISTRY).expect("GR-01 construction registry");
    let set = ConstructionSet::from_json(&text).expect("GR-01 construction registry loads");
    let population = oracle::population(&reg, seed);

    let recs: Vec<Rec> = population.iter().map(|t| run_trial(&reg, &set, t)).collect();

    let count = |f: &dyn Fn(&Rec) -> bool| recs.iter().filter(|r| f(r)).count();
    let identifiable: Vec<&Rec> = recs.iter().filter(|r| r.stratum == "identifiable").collect();
    let never: Vec<&Rec> = recs.iter().filter(|r| r.stratum == "indistinguishable-never").collect();
    let mimic: Vec<&Rec> = recs.iter().filter(|r| r.stratum == "out-of-space-mimic").collect();
    let eligible: Vec<&Rec> = recs.iter().filter(|r| !r.transfer.is_empty()).collect();
    let attempts = count(&|r| r.qualification == "PASSED" || r.qualification.starts_with("FAILED") || r.qualification == "INSUFFICIENT");

    let transfer_cases: usize = recs.iter().map(|r| r.transfer.len()).sum();
    let transfer_exact_conditional: usize = recs
        .iter()
        .filter(|r| r.published_correct)
        .flat_map(|r| r.transfer.iter())
        .filter(|x| x.exact)
        .count();
    let transfer_cases_conditional: usize = recs.iter().filter(|r| r.published_correct).map(|r| r.transfer.len()).sum();
    let end_to_end = eligible.iter().filter(|r| r.published_correct && r.transfer.iter().all(|x| x.exact)).count();

    // Mimic groups: qualification size and the declared differing-pair count.
    let mut groups: Vec<serde_json::Value> = Vec::new();
    for size in [4usize, 8, 16] {
        for diff in [2usize, 16] {
            let g: Vec<&&Rec> = mimic.iter().filter(|r| r.qual_size == size && r.mimic_differing_pairs == Some(diff)).collect();
            let n = g.len() as u64;
            let k = g.iter().filter(|r| r.false_publication).count() as u64;
            let (lo, hi) = clopper_pearson(k, n);
            groups.push(serde_json::json!({ "qual_size": size, "differing_pairs": diff, "n": n, "false_publications": k, "ci95": [lo, hi] }));
        }
    }

    // `first_singleton` is a zero-based index; the reported count includes that observation.
    let first_singletons: Vec<f64> = identifiable.iter().filter_map(|r| r.first_singleton.map(|v| (v + 1) as f64)).collect();
    let redundant: Vec<f64> = identifiable.iter().map(|r| r.redundant as f64).collect();
    let ms = |f: &dyn Fn(&Rec) -> f64| -> Vec<f64> { recs.iter().map(f).collect() };
    let timing = |v: &[f64]| serde_json::json!({ "p50": percentile(v, 0.50), "p95": percentile(v, 0.95) });

    let b2_wrong = recs.iter().filter(|r| r.b2_correct == Some(false)).count();
    let b2_total = recs.iter().filter(|r| r.b2_correct.is_some()).count();
    let strata: Vec<&'static str> = oracle::PLAN.iter().map(|(s, _)| *s).collect();
    let per_stratum: Vec<serde_json::Value> = strata
        .iter()
        .map(|s| {
            let g: Vec<&Rec> = recs.iter().filter(|r| r.stratum == *s).collect();
            serde_json::json!({
                "stratum": s,
                "n": g.len(),
                "outcome_correct": g.iter().filter(|r| r.correct_outcome).count(),
                "outcomes": g.iter().fold(std::collections::BTreeMap::<String, usize>::new(), |mut m, r| {
                    *m.entry(r.outcome.clone()).or_default() += 1;
                    m
                }),
            })
        })
        .collect();
    let summary = serde_json::json!({
        "seed": seed,
        "trials": recs.len(),
        "per_stratum": per_stratum,
        "transducer_digest": transducer_digest(),
        "h1_identifiable_correct": { "correct": count(&|r| r.stratum == "identifiable" && r.correct_outcome && r.correct_survivor), "n": identifiable.len() },
        "h2_incorrect_eliminations": count(&|r| r.eliminated_truth),
        "h3_never_separable_singletons": count(&|r| r.stratum == "indistinguishable-never" && (r.first_singleton.is_some() || r.survivors.len() == 1)),
        "h3_never_separable_n": never.len(),
        "h4_publish_errors": count(&|r| r.publish_error.is_some()),
        "h4_publication_attempts": attempts,
        "h5_transfer_conditional": { "exact": transfer_exact_conditional, "cases": transfer_cases_conditional },
        "h5_transfer_end_to_end": { "exact_trials": end_to_end, "eligible_trials": eligible.len(), "transfer_cases_total": transfer_cases },
        "h6_unchanged_digests": count(&|r| r.digests_unchanged),
        "false_identification_mimic": { "k": count(&|r| r.false_identification), "n": mimic.len() },
        "false_publication_mimic": { "k": count(&|r| r.false_publication), "n": mimic.len(), "groups": groups },
        "observations_to_first_singleton_identifiable": timing(&first_singletons),
        "note_first_singleton": "count of usable observations up to and including the first singleton",
        "redundant_identifiable": timing(&redundant),
        "b2_wrong": { "wrong": b2_wrong, "answered": b2_total },
        "b0_answers": count(&|r| r.b0.is_some()),
        "b1_seen": { "correct": recs.iter().map(|r| r.b1_seen_correct).sum::<usize>(), "total": recs.iter().map(|r| r.b1_seen_total).sum::<usize>() },
        "b1_unseen_predictions": recs.iter().map(|r| r.b1_unseen_predicted).sum::<usize>(),
        "timing_ms": {
            "acquire": timing(&ms(&|r| r.ms_acquire)),
            "qualify": timing(&ms(&|r| r.ms_qualify)),
            "transfer": timing(&ms(&|r| r.ms_transfer)),
        },
    });

    let report = serde_json::json!({ "summary": summary, "records": recs });
    let body = serde_json::to_string_pretty(&report).expect("report serialises");
    std::fs::write(out, &body).expect("write report");
    println!("{}", serde_json::to_string_pretty(&report["summary"]).expect("summary serialises"));
}
