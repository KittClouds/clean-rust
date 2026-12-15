//! GR-02 supplementary H5 status experiment (owner authorisation OWNER_GO__GRIMOIRE__GR02__H5_CLOSURE).
//!
//! Usage: `h5_supplement <reconstruction_seed> <terminal_json or -> <evaluation_seed> <out.json>`
//!
//! 1. Reconstructs the lexical states of the frozen terminal campaign deterministically from its seed.
//!    The learner runs unchanged: acquisition, qualification, publication. Only acquisition and
//!    qualification observations are used. When a terminal JSON is given, each reconstructed
//!    publication is checked against the recorded terminal publication.
//! 2. Generates fresh evaluation worlds from `evaluation_seed`, one per publication, with 8 declarative
//!    sentences each. The sentences use the unchanged learner's published correspondence through
//!    GR-01 (`enrich`, `transduce`) and K0 (`ask`). Expected statuses come from a direct K0 check of
//!    the true predicate (the checker), not from the learner.
//! 3. Scores the predicted four-valued statuses. Absent predictions count as failures in overall
//!    accuracy and are reported separately. B1 is evaluated under its existing contract.
//!
//! Nothing in this file changes the frozen learner, checker, oracle or baselines.

use grimoire_construction::registry::ConstructionSet;
use grimoire_construction::transduce::{transduce, Act, Limits, Outcome};
use grimoire_correspondence::baselines::B1;
use grimoire_correspondence::checker;
use grimoire_correspondence::learner::{
    acquire, qualify, Authorization, Correspondence, Observation, Qualification, Setting, World, CONTEXT, status_name,
};
use grimoire_correspondence::oracle::{self, envelope, pair_ids, Table, Tok, NPAIRS, NPRED};
use grimoire_correspondence::rng::Rng;
use grimoire_k0::algebra::Status;
use grimoire_k0::canon::sha256_hex;
use grimoire_k0::eval::{ask, Completion};
use grimoire_k0::registry::Registry;
use serde::Serialize;
use std::collections::{BTreeMap, BTreeSet};
use std::time::Instant;

const GR01_REGISTRY: &str = concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/../../grimoire-gr01-construction-bridge-v01/GR01-CONSTRUCTION-REGISTRY.json"
);
const BUDGET: u64 = 1_000_000;
/// Evaluation sentences per published correspondence (declared before evaluation).
const PER_PUBLICATION: usize = 8;
const TEMPLATES: [&str; 3] = ["active", "passive", "negation"];

#[derive(Serialize)]
struct Case {
    id: String,
    trial: String,
    correct_publication: bool,
    template: &'static str,
    pair: usize,
    expected: &'static str,
    predicted: Option<&'static str>,
    absent_reason: Option<String>,
    correct: bool,
    b1: Option<&'static str>,
    world_digest: String,
    ms_apply: f64,
}

/// Same distribution as the oracle's generator, drawn from the supplementary seed.
fn random_table(rng: &mut Rng) -> Table {
    let mut t = Vec::with_capacity(NPRED);
    for _ in 0..NPRED {
        let mut row = Vec::with_capacity(NPAIRS);
        for _ in 0..NPAIRS {
            let c = match rng.below(100) {
                0..=29 => 1,
                30..=49 => 2,
                50..=54 => 3,
                _ => 0,
            };
            row.push(c);
        }
        t.push(row);
    }
    t
}

fn sentence(template: &str, lemma: &str, s: &str, o: &str, id: &str) -> grimoire_construction::envelope::Envelope {
    match template {
        "passive" => envelope(
            id,
            &[Tok::Ent(o), Tok::Lex("be", "is"), Tok::Pred(lemma, "participle"), Tok::Lex("by", "by"), Tok::Ent(s), Tok::Lex(".", ".")],
            "R0",
        ),
        "negation" => envelope(
            id,
            &[Tok::Ent(s), Tok::Lex("do", "does"), Tok::Lex("not", "not"), Tok::Pred(lemma, "base"), Tok::Ent(o), Tok::Lex(".", ".")],
            "R0",
        ),
        _ => envelope(id, &[Tok::Ent(s), Tok::Pred(lemma, "finite"), Tok::Ent(o), Tok::Lex(".", ".")], "R0"),
    }
}

/// Expected status of a declarative sentence: negation applies K0 negation to the atom's status.
fn expected_status(template: &str, base: Status) -> Status {
    if template == "negation" {
        base.not()
    } else {
        base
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

/// Exact (Clopper-Pearson) two-sided 95% interval.
fn clopper_pearson(k: u64, n: u64) -> (f64, f64) {
    if n == 0 {
        return (0.0, 1.0);
    }
    let alpha = 0.025;
    let bisect = |f: &dyn Fn(f64) -> f64| {
        let (mut lo, mut hi) = (0.0f64, 1.0f64);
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
    let lower = if k == 0 { 0.0 } else { bisect(&|p| (1.0 - cdf_le(n, k - 1, p)) - alpha) };
    let upper = if k == n { 1.0 } else { bisect(&|p| (cdf_le(n, k, p) - alpha) * -1.0) };
    (lower, upper)
}

fn interval(k: u64, n: u64) -> serde_json::Value {
    let (lo, hi) = clopper_pearson(k, n);
    serde_json::json!({ "k": k, "n": n, "point": if n == 0 { serde_json::Value::Null } else { serde_json::json!(k as f64 / n as f64) }, "ci95": [lo, hi] })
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

/// The application path: the published correspondence enriches the sentence, GR-01 transduces it,
/// and K0 evaluates every assertion candidate in the evaluation world. A single distinct status
/// is a prediction; anything else is an absent prediction, with the reason recorded.
fn apply(
    reg: &Registry,
    set: &ConstructionSet,
    corr: &Correspondence,
    world: &World,
    env: grimoire_construction::envelope::Envelope,
) -> (Option<&'static str>, Option<String>) {
    let environment = oracle::environment(reg, set.generation());
    let snap = reg.snapshot(reg.latest()).expect("published generation");
    let enriched = corr.enrich(env);
    let report = match transduce(&enriched, set, snap, &environment, Limits::default()) {
        Ok(r) => r,
        Err(e) => return (None, Some(format!("INPUT:{e}"))),
    };
    if report.outcome != Outcome::Resolved {
        return (None, Some(format!("TRANSDUCE:{:?}", report.outcome)));
    }
    let mut statuses: BTreeSet<&'static str> = BTreeSet::new();
    let mut programs = 0usize;
    for c in report.candidates.iter().filter(|c| c.act == Act::AssertProposal) {
        let Some(program) = c.program.as_deref() else { continue };
        programs += 1;
        match ask(reg, &world.store, CONTEXT, reg.latest(), BUDGET, program, "h5-application") {
            Ok(r) => match r.completion {
                Completion::Complete(s) => {
                    statuses.insert(status_name(&s));
                }
                Completion::Incomplete(_) => return (None, Some("BUDGET".into())),
            },
            Err(_) => return (None, Some("K0_REJECTED".into())),
        }
    }
    if programs == 0 {
        return (None, Some("NO_PROGRAM".into()));
    }
    if statuses.len() == 1 {
        let s = *statuses.iter().next().expect("one status");
        (Some(s), None)
    } else {
        (None, Some(format!("AMBIGUOUS:{}", statuses.len())))
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() != 5 {
        eprintln!("usage: h5_supplement <reconstruction_seed> <terminal_json or -> <evaluation_seed> <out.json>");
        std::process::exit(2);
    }
    let recon_seed: u64 = args[1].parse().expect("reconstruction seed is u64");
    let eval_seed: u64 = args[3].parse().expect("evaluation seed is u64");
    let out = &args[4];

    let reg = oracle::registry();
    let text = std::fs::read_to_string(GR01_REGISTRY).expect("GR-01 construction registry");
    let set = ConstructionSet::from_json(&text).expect("GR-01 construction registry loads");
    let population = oracle::population(&reg, recon_seed);

    // Terminal publications recorded in A001, for the reconstruction check.
    let recorded: BTreeMap<String, Option<String>> = if args[2] == "-" {
        BTreeMap::new()
    } else {
        let v: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(&args[2]).expect("terminal json"))
            .expect("terminal json parses");
        v["records"]
            .as_array()
            .expect("records")
            .iter()
            .map(|r| (r["id"].as_str().unwrap().to_string(), r["published"].as_str().map(|s| s.to_string())))
            .collect()
    };

    let auth = Authorization::issue_for_harness();
    let mut rng = Rng::new(eval_seed);
    let mut cases: Vec<Case> = Vec::new();
    let mut recon_matches = 0usize;
    let mut recon_checked = 0usize;
    let mut published_count = 0usize;
    let mut ms_acquire = Vec::new();
    let mut ms_qualify = Vec::new();
    let mut ms_apply_all = Vec::new();
    let mut trial_digests: BTreeSet<String> = BTreeSet::new();
    let mut eval_digests: BTreeSet<String> = BTreeSet::new();

    for t in &population {
        for w in &t.worlds {
            trial_digests.insert(w.digest());
        }
        let env = oracle::environment(&reg, set.generation());
        let setting = Setting {
            registry: &reg,
            set: &set,
            environment: env,
            worlds: &t.worlds,
            budget: t.budget,
        };
        let start = Instant::now();
        let acq = acquire(&setting, &t.acquisition);
        ms_acquire.push(start.elapsed().as_secs_f64() * 1000.0);

        let mut corr = Correspondence::default();
        let mut published: Option<String> = None;
        if acq.outcome == "IDENTIFIED" {
            let survivor = acq.survivors[0].clone();
            let start = Instant::now();
            let q = qualify(&setting, &acq, &survivor, &t.qualification);
            ms_qualify.push(start.elapsed().as_secs_f64() * 1000.0);
            if q == Qualification::Passed {
                let acq_digest = sha256_hex(format!("{acq:?}").as_bytes());
                let qual_digest = sha256_hex(
                    format!("{:?}", t.qualification.iter().map(|o| &o.id).collect::<Vec<_>>()).as_bytes(),
                );
                if let Ok(next) = corr.publish(&auth, &setting, &t.lemma, &survivor, &acq_digest, &qual_digest) {
                    corr = next;
                    published = Some(survivor);
                }
            }
        }
        if let Some(recorded_pub) = recorded.get(&t.id) {
            recon_checked += 1;
            if *recorded_pub == published {
                recon_matches += 1;
            }
        }
        let Some(predicate) = published.clone() else { continue };
        published_count += 1;
        let correct_publication = predicate == t.gold.truth;

        // B1 under its existing contract, learned from this trial's acquisition observations only.
        let b1 = B1::learn(&setting, &t.acquisition);

        // Fresh evaluation world for this publication. Its digest must not match any trial world.
        let table = random_table(&mut rng);
        let world = oracle::build_world(&reg, &table);
        let world_digest = world.digest();
        eval_digests.insert(world_digest.clone());

        let mut pairs: Vec<usize> = (0..NPAIRS).collect();
        rng.shuffle(&mut pairs);
        let eval_worlds = std::slice::from_ref(&world);
        let eval_setting = Setting {
            registry: &reg,
            set: &set,
            environment: oracle::environment(&reg, set.generation()),
            worlds: eval_worlds,
            budget: BUDGET,
        };

        for (i, &pair) in pairs.iter().take(PER_PUBLICATION).enumerate() {
            let template = TEMPLATES[i % TEMPLATES.len()];
            let (s, o) = pair_ids(pair);
            let case_id = format!("{}-e{i}", t.id);
            let base = checker::status(&reg, &world, &t.gold.truth, pair);
            let expected = expected_status(template, base);
            let sent = sentence(template, &t.lemma, s, o, &case_id);

            let start = Instant::now();
            let (predicted, absent_reason) = apply(&reg, &set, &corr, &world, sent.clone());
            let ms = start.elapsed().as_secs_f64() * 1000.0;
            ms_apply_all.push(ms);

            let obs = Observation { id: case_id.clone(), envelope: sent, world: 0, status: base };
            let b1_pred = b1.predict(&eval_setting, &obs);
            let expected_name = status_name(&expected);
            cases.push(Case {
                id: case_id,
                trial: t.id.clone(),
                correct_publication,
                template,
                pair,
                expected: expected_name,
                predicted,
                absent_reason,
                correct: predicted == Some(expected_name),
                b1: b1_pred,
                world_digest: world_digest.clone(),
                ms_apply: ms,
            });
        }
    }

    // Disjointness: no evaluation world coincides with any trial world (so no evaluation key was
    // ever a key of acquisition or qualification).
    let overlap = eval_digests.intersection(&trial_digests).count();

    let n = cases.len() as u64;
    let answered = cases.iter().filter(|c| c.predicted.is_some()).count() as u64;
    let correct = cases.iter().filter(|c| c.correct).count() as u64;
    let b1_correct = cases.iter().filter(|c| c.b1.is_some_and(|b| Some(b) == Some(c.expected))).count() as u64;
    let b1_answered = cases.iter().filter(|c| c.b1.is_some()).count() as u64;

    let mut per_expected = serde_json::Map::new();
    for s in ["SUPPORTED", "REFUTED", "BOTH", "UNKNOWN"] {
        let g: Vec<&Case> = cases.iter().filter(|c| c.expected == s).collect();
        per_expected.insert(
            s.to_string(),
            serde_json::json!({
                "n": g.len(),
                "correct": g.iter().filter(|c| c.correct).count(),
                "answered": g.iter().filter(|c| c.predicted.is_some()).count(),
                "accuracy_overall": interval(g.iter().filter(|c| c.correct).count() as u64, g.len() as u64),
            }),
        );
    }
    let correct_pub: Vec<&Case> = cases.iter().filter(|c| c.correct_publication).collect();
    let false_pub: Vec<&Case> = cases.iter().filter(|c| !c.correct_publication).collect();
    let mut abstain_reasons: BTreeMap<String, usize> = BTreeMap::new();
    for c in &cases {
        if let Some(r) = &c.absent_reason {
            *abstain_reasons.entry(r.clone()).or_default() += 1;
        }
    }

    // H5 status clause, declared before evaluation: the learner's overall accuracy on these unseen
    // keys (absent counted as failure) must exceed B1's overall accuracy on the same cases, and the
    // lower 95% bound of the learner's interval must exceed B1's point estimate.
    let learner_interval = clopper_pearson(correct, n);
    let b1_point = b1_correct as f64 / n as f64;
    let h5_status_pass = correct > b1_correct && learner_interval.0 > b1_point;

    let summary = serde_json::json!({
        "reconstruction": {
            "seed": recon_seed,
            "trials": population.len(),
            "publications": published_count,
            "checked_against_terminal": recon_checked,
            "matches_terminal": recon_matches,
        },
        "evaluation": {
            "seed": eval_seed,
            "publications_evaluated": published_count,
            "sentences_per_publication": PER_PUBLICATION,
            "templates": TEMPLATES,
            "cases": n,
            "evaluation_worlds": eval_digests.len(),
            "world_overlap_with_trials": overlap,
        },
        "learner_overall_accuracy": interval(correct, n),
        "learner_accuracy_answered": interval(correct, answered),
        "learner_coverage": interval(answered, n),
        "learner_abstention": interval(n - answered, n),
        "absent_reasons": abstain_reasons,
        "by_expected_status": per_expected,
        "correct_publications": { "cases": correct_pub.len(), "correct": correct_pub.iter().filter(|c| c.correct).count(), "answered": correct_pub.iter().filter(|c| c.predicted.is_some()).count() },
        "false_publications": { "cases": false_pub.len(), "correct": false_pub.iter().filter(|c| c.correct).count(), "answered": false_pub.iter().filter(|c| c.predicted.is_some()).count() },
        "b1": {
            "answered": b1_answered,
            "correct_overall": interval(b1_correct, n),
            "coverage": interval(b1_answered, n),
        },
        "h5_status_clause": {
            "declared_rule": "learner overall accuracy exceeds B1 overall accuracy, and the learner's lower 95% bound exceeds B1's point estimate",
            "pass": h5_status_pass,
        },
        "timing_ms": {
            "acquire_per_trial": { "p50": percentile(&ms_acquire, 0.5), "p95": percentile(&ms_acquire, 0.95) },
            "qualify_per_identified_trial": { "p50": percentile(&ms_qualify, 0.5), "p95": percentile(&ms_qualify, 0.95) },
            "application_per_case": { "p50": percentile(&ms_apply_all, 0.5), "p95": percentile(&ms_apply_all, 0.95) },
        },
        "transducer_digest": grimoire_correspondence::learner::transducer_digest(),
    });

    let report = serde_json::json!({ "summary": summary, "cases": cases });
    std::fs::write(out, serde_json::to_string_pretty(&report).expect("serialises")).expect("write report");
    println!("{}", serde_json::to_string_pretty(&report["summary"]).expect("serialises"));
}
