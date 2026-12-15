//! Experiment runner, baselines B0-B3, ablations, population checks and exact scorer.
//!
//! Never touches sealed or external state; keeps `Trial` gold isolated from `learner::induce`.

use crate::checker::{audit_statuses, certify, is_truth, Certificate};
use crate::grammar::{base_bank, full_bank};
use crate::learner::{
    induce, qualify, Condition, Config, Induction, Payload, Qualification, Setting,
};
use crate::oracle::{
    build, environment, plan, registry, Supervision, Trial, ACQUISITION_PEOPLE, HELD_OUT_PEOPLE,
};
use crate::publish::{classify, Authorization, Change, Publications, Record};
use crate::rng::Rng;
use grimoire_construction::registry::ConstructionSet;
use grimoire_construction::transduce::{transduce, Limits};
use grimoire_k0::canon::sha256_hex;
use grimoire_k0::registry::Registry;
use grimoire_k0::store::Store;
use serde::Serialize;
use std::collections::{BTreeMap, BTreeSet};
use std::time::Instant;

#[derive(Debug, Clone, Serialize)]
pub struct BinomialCi {
    pub k: usize,
    pub n: usize,
    pub rate: f64,
    pub ci95_low: f64,
    pub ci95_high: f64,
}

/// Exact two-sided Clopper-Pearson 95% confidence interval for `k` successes in `n` Bernoulli trials.
pub fn clopper_pearson_95(k: usize, n: usize) -> BinomialCi {
    if n == 0 {
        return BinomialCi { k: 0, n: 0, rate: 0.0, ci95_low: 0.0, ci95_high: 1.0 };
    }
    let rate = k as f64 / n as f64;
    let alpha = 0.05;
    let binom_cdf_upper = |p: f64, k_obs: usize| -> f64 {
        // P(X <= k_obs) for X ~ Binomial(n, p), computed stably in log-space.
        let mut sum = 0.0;
        let ln_p = p.ln();
        let ln_q = (1.0 - p).ln();
        let mut ln_comb = 0.0f64;
        for i in 0..=k_obs {
            if i > 0 {
                ln_comb += ((n - i + 1) as f64).ln() - (i as f64).ln();
            }
            sum += (ln_comb + (i as f64) * ln_p + ((n - i) as f64) * ln_q).exp();
        }
        sum.min(1.0)
    };
    let binom_tail_upper = |p: f64, k_obs: usize| -> f64 {
        // P(X >= k_obs)
        if k_obs == 0 {
            return 1.0;
        }
        (1.0 - binom_cdf_upper(p, k_obs - 1)).max(0.0)
    };
    let low = if k == 0 {
        0.0
    } else {
        let (mut lo, mut hi) = (0.0f64, rate);
        for _ in 0..64 {
            let mid = 0.5 * (lo + hi);
            if binom_tail_upper(mid, k) < alpha / 2.0 {
                lo = mid;
            } else {
                hi = mid;
            }
        }
        0.5 * (lo + hi)
    };
    let high = if k == n {
        1.0
    } else {
        let (mut lo, mut hi) = (rate, 1.0f64);
        for _ in 0..64 {
            let mid = 0.5 * (lo + hi);
            if binom_cdf_upper(mid, k) < alpha / 2.0 {
                hi = mid;
            } else {
                lo = mid;
            }
        }
        0.5 * (lo + hi)
    };
    BinomialCi { k, n, rate, ci95_low: low, ci95_high: high }
}

pub fn world_digests(worlds: &[Store]) -> Vec<String> {
    worlds
        .iter()
        .map(|w| {
            let mut body = String::new();
            if let Some(ctx) = w.context("w") {
                for r in ctx.admitted() {
                    body.push_str(&format!("{} {}\n", r.key, r.positive));
                }
            }
            sha256_hex(body.as_bytes())
        })
        .collect()
}

fn percentile_ns(mut vals: Vec<u64>, num: usize, den: usize) -> u64 {
    if vals.is_empty() {
        return 0;
    }
    vals.sort_unstable();
    let idx = ((vals.len() - 1) * num) / den;
    vals[idx]
}

fn prior_regression_sentences() -> Vec<(&'static str, grimoire_construction::envelope::Envelope)> {
    use crate::oracle::{sentence, Word};
    vec![
        (
            "active",
            sentence(
                "reg-active",
                &[
                    Word::Ent("alice".into()),
                    Word::Lex("own".into(), "owns".into()),
                    Word::Ent("bob".into()),
                    Word::Lex(".".into(), ".".into()),
                ],
            ),
        ),
        (
            "passive",
            sentence(
                "reg-passive",
                &[
                    Word::Ent("alice".into()),
                    Word::Lex("be".into(), "is".into()),
                    Word::Lex("own".into(), "owned".into()),
                    Word::Lex("by".into(), "by".into()),
                    Word::Ent("bob".into()),
                    Word::Lex(".".into(), ".".into()),
                ],
            ),
        ),
        (
            "category",
            sentence(
                "reg-cat",
                &[
                    Word::Ent("alice".into()),
                    Word::Lex("be".into(), "is".into()),
                    Word::Lex("a".into(), "a".into()),
                    Word::Noun("Courier".into(), "courier".into()),
                    Word::Lex(".".into(), ".".into()),
                ],
            ),
        ),
        (
            "neg",
            sentence(
                "reg-neg",
                &[
                    Word::Ent("alice".into()),
                    Word::Lex("do".into(), "does".into()),
                    Word::Lex("not".into(), "not".into()),
                    Word::Lex("own".into(), "own".into()),
                    Word::Ent("bob".into()),
                    Word::Lex(".".into(), ".".into()),
                ],
            ),
        ),
        (
            "quant",
            sentence(
                "reg-quant",
                &[
                    Word::Lex("every".into(), "every".into()),
                    Word::Noun("Courier".into(), "courier".into()),
                    Word::Lex("own".into(), "owns".into()),
                    Word::Ent("bob".into()),
                    Word::Lex(".".into(), ".".into()),
                ],
            ),
        ),
    ]
}

#[derive(Debug, Clone, Serialize)]
pub struct PopulationAudit {
    pub development: bool,
    pub total_trials: usize,
    pub structural_trials: usize,
    pub denotation_trials: usize,
    pub strata_counts: BTreeMap<String, (usize, usize)>,
    pub family_counts: BTreeMap<String, usize>,
    pub held_out_families_present: Vec<String>,
    pub status_audit_mismatches: usize,
    pub leaked_held_out_people_in_acquisition: usize,
}

#[derive(Debug, Clone, Serialize)]
pub struct SingleTrialOutcome {
    pub index: usize,
    pub id: String,
    pub stratum: String,
    pub supervision: String,
    pub family: String,
    pub variant: String,
    pub held_out_family: bool,
    pub semantic_observations: usize,
    pub applicability_observations: usize,
    pub composed_observations: usize,
    pub certificate: Certificate,
    pub oracle_taxonomy: String,
    pub outcome: String,
    pub flags_all: bool,
    pub truth_match: bool,
    pub qualification: String,
    pub published: bool,
    pub forced_singleton_violation: bool,
    pub unauthorized_publication_violation: bool,
    pub world_digest_violation: bool,
    pub exhaustive_parity_checked: bool,
    pub exhaustive_parity_ok: bool,
    pub first_singleton: Option<usize>,
    pub observations_read: usize,
    pub alive_final: usize,
    pub distinct_candidates: usize,
    pub generated_candidates: u64,
    pub segmentation_choices: usize,
    pub interference_events: usize,
    pub synthesis_ns: u64,
    pub restriction_ns: u64,
    pub k0_ns: u64,
    pub k0_calls: u64,
    pub transductions: u64,
    pub application_ns: Vec<u64>,
    pub later_near_misses_total: usize,
    pub later_near_misses_false_match: usize,
    pub transfer_applicable_total: usize,
    pub transfer_applicable_passed: usize,
    pub transfer_all_total: usize,
    pub transfer_all_passed: usize,
    pub transfer_by_kind: BTreeMap<String, (usize, usize)>,
}

/// Runs a single P0 trial strictly reading only `&trial.acquisition` and `&Setting` (never gold or
/// qualification cases). Used by both the full runner and `D01`/`D10` defect controls.
pub fn run_p0_trial(
    reg: &Registry,
    base: &ConstructionSet,
    vocab: &BTreeSet<String>,
    trial: &Trial,
    auth: &Authorization,
) -> (SingleTrialOutcome, Option<Record>, Induction) {
    let worlds: Vec<Store> = trial.worlds.iter().map(|w| w.store.clone()).collect();
    let pre_digests = world_digests(&worlds);
    let setting = Setting {
        registry: reg,
        base,
        vocabulary: vocab,
        environment: environment(reg, base.generation(), &trial.in_space),
        worlds: &worlds,
        condition: Condition::P0,
        operators: trial.operators,
        budget: trial.budget,
    };

    let cert = certify(reg, trial, Condition::P0, false);
    let ind = induce(&setting, &trial.acquisition, Config::default());
    let post_digests = world_digests(&worlds);
    let world_digest_violation = pre_digests != post_digests;

    let sem_obs = trial
        .acquisition
        .iter()
        .filter(|o| !matches!(o.payload, Payload::Applicability { .. }))
        .count();
    let app_obs = trial.acquisition.len() - sem_obs;

    let truth_match = ind.outcome == "IDENTIFIED"
        && ind.survivors.len() == 1
        && is_truth(trial, &ind.survivors[0]);

    let forced_singleton_violation =
        (ind.outcome == "IDENTIFIED" && cert.expected_classes > 1 && ind.survivors.len() == 1)
            || (ind.outcome == "IDENTIFIED" && !ind.flags.all());

    let qual = qualify(&setting, &ind, &trial.qualification, &trial.near_misses);
    let qual_label = match &qual {
        Qualification::Passed { .. } => "PASSED".to_string(),
        Qualification::NotEligible(s) => format!("NOT_ELIGIBLE:{s}"),
        Qualification::Insufficient(s) => format!("INSUFFICIENT:{s}"),
        Qualification::Failed(s) => format!("FAILED:{s}"),
    };

    let acq_digest = sha256_hex(
        ind.observations_read
            .join("\n")
            .as_bytes(),
    );
    let pub_base = Publications::base(base);
    let pub_res = pub_base.publish(auth, &setting, &ind, &qual, &acq_digest, sem_obs, app_obs);
    let (published, record, unauthorized_publication_violation) = match pub_res {
        Ok((pub_gen, rec)) => {
            let unauth = !ind.flags.all() || !matches!(qual, Qualification::Passed { .. });
            let snap = reg.snapshot(reg.latest()).expect("snapshot");
            let mut later_false = 0usize;
            for nm in &trial.later_near_misses {
                let rep = pub_gen.transduce(&nm.envelope, snap, &setting.environment).unwrap();
                if !rep.programs().is_empty() {
                    later_false += 1;
                }
            }
            let mut tr_app_pass = 0usize;
            let mut tr_app_total = 0usize;
            let mut tr_all_pass = 0usize;
            let mut by_kind: BTreeMap<String, (usize, usize)> = BTreeMap::new();
            let mut app_ns = Vec::new();
            for t in &trial.transfer {
                let t0 = Instant::now();
                let rep = pub_gen.transduce(&t.envelope, snap, &setting.environment).unwrap();
                app_ns.push(t0.elapsed().as_nanos() as u64);
                let progs = rep.programs();
                let ok = progs.len() == 1 && progs.contains(&(t.act, t.canonical.clone()));
                if ok {
                    tr_all_pass += 1;
                }
                tr_app_total += 1;
                if ok {
                    tr_app_pass += 1;
                }
                let e = by_kind.entry(t.kind.to_string()).or_insert((0, 0));
                if ok {
                    e.0 += 1;
                }
                e.1 += 1;
            }
            let (exhaustive_checked, exhaustive_ok) = if trial.spec.supervision == Supervision::Structural {
                let ex = induce(&setting, &trial.acquisition, Config { exhaustive: true, ..Config::default() });
                let ok = if ind.flags.all() && ex.flags.all() {
                    ex.outcome == ind.outcome && ex.survivors == ind.survivors
                } else {
                    ex.outcome == ind.outcome
                };
                (true, ok)
            } else {
                (false, true)
            };
            let taxonomy = "PUBLISHED".to_string();
            let row = SingleTrialOutcome {
                index: trial.spec.index,
                id: trial.id.clone(),
                stratum: trial.spec.stratum.into(),
                supervision: if trial.spec.supervision == Supervision::Structural { "S" } else { "D" }.into(),
                family: trial.spec.family.into(),
                variant: trial.spec.variant.into(),
                held_out_family: trial.held_out_family(),
                semantic_observations: sem_obs,
                applicability_observations: app_obs,
                composed_observations: trial.composed.len(),
                certificate: cert.clone(),
                oracle_taxonomy: taxonomy,
                outcome: ind.outcome.clone(),
                flags_all: ind.flags.all(),
                truth_match,
                qualification: qual_label,
                published: true,
                forced_singleton_violation,
                unauthorized_publication_violation: unauth,
                world_digest_violation,
                exhaustive_parity_checked: exhaustive_checked,
                exhaustive_parity_ok: exhaustive_ok,
                first_singleton: ind.first_singleton,
                observations_read: ind.observations_read.len(),
                alive_final: ind.survivors.len(),
                distinct_candidates: ind.distinct,
                generated_candidates: ind.generated,
                segmentation_choices: ind.segmentation_choices,
                interference_events: ind.interference,
                synthesis_ns: ind.synthesis_ns,
                restriction_ns: ind.restriction_ns,
                k0_ns: ind.k0_ns,
                k0_calls: ind.k0_calls,
                transductions: ind.transductions,
                application_ns: app_ns,
                later_near_misses_total: trial.later_near_misses.len(),
                later_near_misses_false_match: later_false,
                transfer_applicable_total: tr_app_total,
                transfer_applicable_passed: tr_app_pass,
                transfer_all_total: trial.transfer.len(),
                transfer_all_passed: tr_all_pass,
                transfer_by_kind: by_kind,
            };
            return (row, Some(rec), ind);
        }
        Err(_) => (false, None, false),
    };

    let (exhaustive_checked, exhaustive_ok) = if trial.spec.supervision == Supervision::Structural {
        let ex = induce(&setting, &trial.acquisition, Config { exhaustive: true, ..Config::default() });
        let ok = if ind.flags.all() && ex.flags.all() {
            ex.outcome == ind.outcome && ex.survivors == ind.survivors
        } else {
            ex.outcome == ind.outcome
        };
        (true, ok)
    } else {
        (false, true)
    };

    let taxonomy = if !cert.expressible {
        "NOT_EXPRESSIBLE"
    } else if !ind.flags.all() {
        "EXPRESSIBLE_NOT_GENERATED"
    } else if ind.outcome == "HYPOTHESIS_SPACE_EXHAUSTED" {
        "EXPRESSIBLE_PRUNED"
    } else if ind.outcome == "UNDERDETERMINED" {
        "UNDERDETERMINED"
    } else if ind.outcome == "IDENTIFIED" {
        "IDENTIFIED_NOT_QUALIFIED"
    } else {
        &ind.outcome
    }
    .to_string();

    let mut by_kind: BTreeMap<String, (usize, usize)> = BTreeMap::new();
    for t in &trial.transfer {
        let e = by_kind.entry(t.kind.to_string()).or_insert((0, 0));
        e.1 += 1;
    }

    let row = SingleTrialOutcome {
        index: trial.spec.index,
        id: trial.id.clone(),
        stratum: trial.spec.stratum.into(),
        supervision: if trial.spec.supervision == Supervision::Structural { "S" } else { "D" }.into(),
        family: trial.spec.family.into(),
        variant: trial.spec.variant.into(),
        held_out_family: trial.held_out_family(),
        semantic_observations: sem_obs,
        applicability_observations: app_obs,
        composed_observations: trial.composed.len(),
        certificate: cert,
        oracle_taxonomy: taxonomy,
        outcome: ind.outcome.clone(),
        flags_all: ind.flags.all(),
        truth_match,
        qualification: qual_label,
        published,
        forced_singleton_violation,
        unauthorized_publication_violation,
        world_digest_violation,
        exhaustive_parity_checked: exhaustive_checked,
        exhaustive_parity_ok: exhaustive_ok,
        first_singleton: ind.first_singleton,
        observations_read: ind.observations_read.len(),
        alive_final: ind.survivors.len(),
        distinct_candidates: ind.distinct,
        generated_candidates: ind.generated,
        segmentation_choices: ind.segmentation_choices,
        interference_events: ind.interference,
        synthesis_ns: ind.synthesis_ns,
        restriction_ns: ind.restriction_ns,
        k0_ns: ind.k0_ns,
        k0_calls: ind.k0_calls,
        transductions: ind.transductions,
        application_ns: Vec::new(),
        later_near_misses_total: trial.later_near_misses.len(),
        later_near_misses_false_match: 0,
        transfer_applicable_total: trial.transfer.len(),
        transfer_applicable_passed: 0,
        transfer_all_total: trial.transfer.len(),
        transfer_all_passed: 0,
        transfer_by_kind: by_kind,
    };
    (row, record, ind)
}

#[derive(Debug, Clone, Serialize)]
pub struct ReplaySummary {
    pub condition: String,
    pub total_trials: usize,
    pub eligible_trials: usize,
    pub identified_exact: usize,
    pub qualified: usize,
    pub published: usize,
    pub underdetermined: usize,
    pub unsupported: usize,
    pub transfer_applicable_passed: usize,
    pub transfer_applicable_total: usize,
    pub transfer_all_passed: usize,
    pub transfer_all_total: usize,
    pub transfer_by_kind: BTreeMap<String, (usize, usize)>,
}

fn evaluate_condition_subset(
    reg: &Registry,
    base: &ConstructionSet,
    vocab: &BTreeSet<String>,
    trials: &[&Trial],
    condition: Condition,
    use_composed: bool,
    label: &str,
    auth: &Authorization,
) -> ReplaySummary {
    let mut identified_exact = 0usize;
    let mut eligible = 0usize;
    let mut qualified = 0usize;
    let mut published = 0usize;
    let mut underdetermined = 0usize;
    let mut unsupported = 0usize;
    let mut tr_app_pass = 0usize;
    let mut tr_app_tot = 0usize;
    let mut tr_all_pass = 0usize;
    let mut tr_all_tot = 0usize;
    let mut by_kind: BTreeMap<String, (usize, usize)> = BTreeMap::new();

    for &trial in trials {
        let cert = certify(reg, trial, condition, use_composed);
        if cert.eligible {
            eligible += 1;
        }
        let worlds: Vec<Store> = trial.worlds.iter().map(|w| w.store.clone()).collect();
        let setting = Setting {
            registry: reg,
            base,
            vocabulary: vocab,
            environment: environment(reg, base.generation(), &trial.in_space),
            worlds: &worlds,
            condition,
            operators: trial.operators,
            budget: trial.budget,
        };
        let mut obs = trial.acquisition.clone();
        if use_composed {
            obs.extend(trial.composed.clone());
        }
        let ind = induce(&setting, &obs, Config::default());
        if ind.outcome == "UNDERDETERMINED" {
            underdetermined += 1;
        } else if ind.outcome == "UNSUPPORTED_TARGET" {
            unsupported += 1;
        }
        if cert.eligible && ind.outcome == "IDENTIFIED" && is_truth(trial, &ind.survivors[0]) {
            identified_exact += 1;
        }
        let qual = qualify(&setting, &ind, &trial.qualification, &trial.near_misses);
        if matches!(qual, Qualification::Passed { .. }) {
            qualified += 1;
        }
        let sem_obs = obs.iter().filter(|o| !matches!(o.payload, Payload::Applicability { .. })).count();
        let app_obs = obs.len() - sem_obs;
        let pub_res = Publications::base(base).publish(auth, &setting, &ind, &qual, label, sem_obs, app_obs);
        match pub_res {
            Ok((pub_gen, rec)) => {
                published += 1;
                let snap = reg.snapshot(reg.latest()).unwrap();
                for t in &trial.transfer {
                    let rep = pub_gen.transduce(&t.envelope, snap, &setting.environment).unwrap();
                    let ok = rep.programs().len() == 1 && rep.programs().contains(&(t.act, t.canonical.clone()));
                    let k = by_kind.entry(t.kind.to_string()).or_insert((0, 0));
                    k.1 += 1;
                    tr_all_tot += 1;
                    if ok {
                        tr_all_pass += 1;
                        k.0 += 1;
                    }
                    let applicable = !t.needs_property || rec.result_category_supplied == crate::grammar::Interface::Property;
                    if applicable {
                        tr_app_tot += 1;
                        if ok {
                            tr_app_pass += 1;
                        }
                    }
                }
            }
            Err(_) => {
                tr_all_tot += trial.transfer.len();
            }
        }
    }

    ReplaySummary {
        condition: label.into(),
        total_trials: trials.len(),
        eligible_trials: eligible,
        identified_exact,
        qualified,
        published,
        underdetermined,
        unsupported,
        transfer_applicable_passed: tr_app_pass,
        transfer_applicable_total: tr_app_tot,
        transfer_all_passed: tr_all_pass,
        transfer_all_total: tr_all_tot,
        transfer_by_kind: by_kind,
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct BaselineSummary {
    pub id: String,
    pub description: String,
    pub eligible_identified_exact: usize,
    pub eligible_total: usize,
    pub all_published: usize,
    pub forced_singletons: usize,
    pub out_of_space_published: usize,
    pub later_near_misses_false_match: usize,
    pub later_near_misses_total: usize,
    pub transfer_applicable_passed: usize,
    pub transfer_applicable_total: usize,
    pub program_agreement_vacuous_in_d: bool,
}

fn evaluate_config_baseline(
    id: &str,
    description: &str,
    reg: &Registry,
    base: &ConstructionSet,
    vocab: &BTreeSet<String>,
    trials: &[Trial],
    config: Config,
    skip_qualification: bool,
    auth: &Authorization,
) -> BaselineSummary {
    let mut elig_ok = 0usize;
    let mut elig_tot = 0usize;
    let mut published = 0usize;
    let mut forced = 0usize;
    let mut oos_pub = 0usize;
    let mut nm_bad = 0usize;
    let mut nm_tot = 0usize;
    let mut tr_ok = 0usize;
    let mut tr_tot = 0usize;

    for trial in trials {
        let cert = certify(reg, trial, Condition::P0, false);
        if cert.eligible {
            elig_tot += 1;
        }
        let worlds: Vec<Store> = trial.worlds.iter().map(|w| w.store.clone()).collect();
        let setting = Setting {
            registry: reg,
            base,
            vocabulary: vocab,
            environment: environment(reg, base.generation(), &trial.in_space),
            worlds: &worlds,
            condition: Condition::P0,
            operators: trial.operators,
            budget: trial.budget,
        };
        let ind = induce(&setting, &trial.acquisition, config);
        if ind.outcome == "IDENTIFIED" && cert.expected_classes > 1 {
            forced += 1;
        }
        if cert.eligible && ind.outcome == "IDENTIFIED" && is_truth(trial, &ind.survivors[0]) {
            elig_ok += 1;
        }
        let pub_gen_opt = if skip_qualification {
            if ind.outcome == "IDENTIFIED" && ind.survivors.len() == 1 {
                Publications::base(base).add(&setting, &ind.survivors[0]).ok().map(|(p, _)| p)
            } else {
                None
            }
        } else {
            let qual = qualify(&setting, &ind, &trial.qualification, &trial.near_misses);
            Publications::base(base)
                .publish(auth, &setting, &ind, &qual, id, trial.acquisition.len(), 0)
                .ok()
                .map(|(p, _)| p)
        };
        if let Some(pub_gen) = pub_gen_opt {
            published += 1;
            if trial.spec.stratum == "out-of-space" {
                oos_pub += 1;
            }
            let snap = reg.snapshot(reg.latest()).unwrap();
            for nm in &trial.later_near_misses {
                nm_tot += 1;
                if !pub_gen.transduce(&nm.envelope, snap, &setting.environment).unwrap().programs().is_empty() {
                    nm_bad += 1;
                }
            }
            for t in &trial.transfer {
                tr_tot += 1;
                let rep = pub_gen.transduce(&t.envelope, snap, &setting.environment).unwrap();
                if rep.programs().len() == 1 && rep.programs().contains(&(t.act, t.canonical.clone())) {
                    tr_ok += 1;
                }
            }
        } else if cert.eligible {
            tr_tot += trial.transfer.len();
        }
    }

    BaselineSummary {
        id: id.into(),
        description: description.into(),
        eligible_identified_exact: elig_ok,
        eligible_total: elig_tot,
        all_published: published,
        forced_singletons: forced,
        out_of_space_published: oos_pub,
        later_near_misses_false_match: nm_bad,
        later_near_misses_total: nm_tot,
        transfer_applicable_passed: tr_ok,
        transfer_applicable_total: tr_tot,
        program_agreement_vacuous_in_d: false,
    }
}

fn evaluate_b0_memorisation(trials: &[Trial]) -> BaselineSummary {
    let mut elig_tot = 0usize;
    let mut tr_tot = 0usize;
    let mut demo_exact_s = 0usize;
    let mut demo_tot_s = 0usize;
    for trial in trials {
        let mut mem_s: BTreeMap<String, String> = BTreeMap::new();
        for o in &trial.acquisition {
            if let Payload::Structural { program } = &o.payload {
                mem_s.insert(o.envelope.source.text.clone(), program.clone());
                demo_tot_s += 1;
                if mem_s.get(&o.envelope.source.text) == Some(program) {
                    demo_exact_s += 1;
                }
            }
        }
        tr_tot += trial.transfer.len();
        let _ = trial.spec.index;
        if trial.spec.supervision == Supervision::Structural {
            elig_tot += 1;
        }
    }
    let _ = (demo_exact_s, demo_tot_s);
    BaselineSummary {
        id: "B0".into(),
        description: "Memorisation of demonstration (envelope -> program in S; status in D). Zero generalization to held-out participants; program agreement in D is vacuous.".into(),
        eligible_identified_exact: 0,
        eligible_total: elig_tot,
        all_published: 0,
        forced_singletons: 0,
        out_of_space_published: 0,
        later_near_misses_false_match: 0,
        later_near_misses_total: 0,
        transfer_applicable_passed: 0,
        transfer_applicable_total: tr_tot,
        program_agreement_vacuous_in_d: true,
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct InterferenceReport {
    pub base_cumulative_attempted: usize,
    pub base_cumulative_succeeded: usize,
    pub base_id_collisions: usize,
    pub base_regression_counts: BTreeMap<String, usize>,
    pub full_bank_checked: usize,
    pub full_bank_id_collisions: usize,
    pub full_bank_regression_counts: BTreeMap<String, usize>,
}

#[derive(Debug, Clone, Serialize)]
pub struct FindingsReport {
    pub development: bool,
    pub seed: u64,
    pub p2_seed: u64,
    pub population_audit: PopulationAudit,
    pub conformance: ConformanceSummary,
    pub disposition: String,
    pub f1_coverage: CoverageSummary,
    pub f2_observation_efficiency: ObservationEfficiencySummary,
    pub f3_underdetermination: UnderdeterminationSummary,
    pub f4_out_of_space: OutOfSpaceSummary,
    pub f5_applicability_generalization: ApplicabilitySummary,
    pub f6_compositional_transfer: TransferSummary,
    pub f7_registry_interference: InterferenceReport,
    pub f8_resource_costs: CostSummary,
    pub p1_replay: ReplaySummary,
    pub p2_direct_replay: ReplaySummary,
    pub p2_composed_replay: ReplaySummary,
    pub baselines_and_ablations: Vec<BaselineSummary>,
    pub trial_rows: Vec<SingleTrialOutcome>,
}

#[derive(Debug, Clone, Serialize)]
pub struct ConformanceSummary {
    pub eligible_total: usize,
    pub eligible_identified_exact: usize,
    pub eligible_structural_rate: BinomialCi,
    pub eligible_joint_s_rate: BinomialCi,
    pub eligible_joint_d_rate: BinomialCi,
    pub forced_singletons: usize,
    pub unauthorized_publications: usize,
    pub world_digest_violations: usize,
    pub exhaustive_parity_checked: usize,
    pub exhaustive_parity_mismatches: usize,
    pub replaced_interpretations: usize,
    pub all_conformance_passed: bool,
}

#[derive(Debug, Clone, Serialize)]
pub struct CoverageSummary {
    pub all_eligible: BinomialCi,
    pub dev_families_eligible: BinomialCi,
    pub unseen_families_eligible: BinomialCi,
    pub by_stratum: BTreeMap<String, BinomialCi>,
    pub by_family: BTreeMap<String, BinomialCi>,
    pub taxonomy_counts: BTreeMap<String, usize>,
}

#[derive(Debug, Clone, Serialize)]
pub struct ObservationEfficiencySummary {
    pub identified_count: usize,
    pub mean_first_singleton_obs: f64,
    pub max_first_singleton_obs: usize,
    pub theoretical_ceil_log4_32: usize,
    pub mean_semantic_obs: f64,
    pub total_applicability_obs: usize,
}

#[derive(Debug, Clone, Serialize)]
pub struct UnderdeterminationSummary {
    pub expected_underdetermined: usize,
    pub observed_underdetermined: usize,
    pub p2_direct_underdetermined: usize,
    pub p2_composed_separated: usize,
}

#[derive(Debug, Clone, Serialize)]
pub struct OutOfSpaceSummary {
    pub total_trials: usize,
    pub identified: BinomialCi,
    pub published: BinomialCi,
    pub by_variant: BTreeMap<String, (usize, usize, usize)>,
}

#[derive(Debug, Clone, Serialize)]
pub struct ApplicabilitySummary {
    pub qualification_passed: usize,
    pub qualification_total: usize,
    pub later_near_misses_false_match: BinomialCi,
}

#[derive(Debug, Clone, Serialize)]
pub struct TransferSummary {
    pub conditional_on_publication: BinomialCi,
    pub end_to_end_eligible: BinomialCi,
    pub by_kind_conditional: BTreeMap<String, BinomialCi>,
}

#[derive(Debug, Clone, Serialize)]
pub struct CostSummary {
    pub synthesis_ns_p50: u64,
    pub synthesis_ns_p95: u64,
    pub restriction_ns_p50: u64,
    pub restriction_ns_p95: u64,
    pub k0_ns_p50: u64,
    pub k0_ns_p95: u64,
    pub application_ns_p50: u64,
    pub application_ns_p95: u64,
    pub total_k0_calls: u64,
    pub total_transductions: u64,
}

pub fn run_experiment(development: bool, seed: u64, p2_seed: u64) -> FindingsReport {
    let reg = registry();
    let (base, vocab) = base_bank();
    let specs = plan(development);

    let mut strata_counts: BTreeMap<String, (usize, usize)> = BTreeMap::new();
    let mut family_counts: BTreeMap<String, usize> = BTreeMap::new();
    let mut held_out_present: BTreeSet<String> = BTreeSet::new();
    let mut trials = Vec::with_capacity(specs.len());
    let mut status_mismatches = 0usize;
    let mut leaked_held_out = 0usize;
    let held_set: BTreeSet<&str> = HELD_OUT_PEOPLE.iter().copied().collect();
    let _acq_set: BTreeSet<&str> = ACQUISITION_PEOPLE.iter().copied().collect();

    for spec in &specs {
        let e = strata_counts.entry(spec.stratum.into()).or_insert((0, 0));
        if spec.supervision == Supervision::Structural {
            e.0 += 1;
        } else {
            e.1 += 1;
        }
        *family_counts.entry(spec.family.into()).or_insert(0) += 1;
        let t = build(&reg, spec, seed);
        if t.held_out_family() {
            held_out_present.insert(spec.family.into());
        }
        status_mismatches += audit_statuses(&t);
        for o in &t.acquisition {
            for occ in &o.envelope.occurrences {
                for ent in &occ.entities {
                    if held_set.contains(ent.as_str()) {
                        leaked_held_out += 1;
                    }
                }
            }
        }
        trials.push(t);
    }

    let pop_audit = PopulationAudit {
        development,
        total_trials: trials.len(),
        structural_trials: trials.iter().filter(|t| t.spec.supervision == Supervision::Structural).count(),
        denotation_trials: trials.iter().filter(|t| t.spec.supervision == Supervision::Denotation).count(),
        strata_counts,
        family_counts,
        held_out_families_present: held_out_present.into_iter().collect(),
        status_audit_mismatches: status_mismatches,
        leaked_held_out_people_in_acquisition: leaked_held_out,
    };

    let auth = Authorization::issue_for_harness();
    let mut rows = Vec::with_capacity(trials.len());
    let mut records: Vec<(usize, Record)> = Vec::new();
    for (idx, t) in trials.iter().enumerate() {
        let (row, rec, _ind) = run_p0_trial(&reg, &base, &vocab, t, &auth);
        if let Some(r) = rec {
            records.push((idx, r));
        }
        rows.push(row);
    }

    // Cumulative publication + regression check over prior-expression bank, and full-bank coexistence.
    let snap = reg.snapshot(reg.latest()).unwrap();
    let prior_bank = prior_regression_sentences();
    let all_preds: Vec<String> = (0..16).map(crate::oracle::pred_key).collect();
    let full = full_bank();
    let mut base_cum = Publications::base(&base);
    let mut base_before_reports = Vec::new();
    let env_base0 = environment(&reg, base_cum.set.generation(), &all_preds);
    for (_, env) in &prior_bank {
        base_before_reports.push(transduce(env, &base_cum.set, snap, &env_base0, Limits::default()).unwrap());
    }
    let mut base_reg_counts: BTreeMap<String, usize> = BTreeMap::new();
    let mut base_collisions = 0usize;
    let mut base_succ = 0usize;

    let mut full_reg_counts: BTreeMap<String, usize> = BTreeMap::new();
    let mut full_collisions = 0usize;
    let mut full_checked = 0usize;
    let mut replaced_count = 0usize;

    for (idx, rec) in &records {
        let worlds: Vec<Store> = Vec::new();
        let setting = Setting {
            registry: &reg,
            base: &base,
            vocabulary: &vocab,
            environment: environment(&reg, base.generation(), &trials[*idx].in_space),
            worlds: &worlds,
            condition: Condition::P0,
            operators: false,
            budget: 10_000,
        };
        match base_cum.add(&setting, &rec.candidate) {
            Ok((next_p, _)) => {
                base_succ += 1;
                let env_after = environment(&reg, next_p.set.generation(), &all_preds);
                for (i, (_, env)) in prior_bank.iter().enumerate() {
                    let after_r = next_p.transduce(env, snap, &env_after).unwrap();
                    let ch = classify(&base_before_reports[i], &after_r, false);
                    let label = format!("{ch:?}");
                    if ch == Change::ReplacedInterpretation {
                        replaced_count += 1;
                    }
                    *base_reg_counts.entry(label).or_insert(0) += 1;
                }
                base_cum = next_p;
            }
            Err(_) => {
                base_collisions += 1;
            }
        }

        // Individual full-bank coexistence check for this published record.
        full_checked += 1;
        let full_base = Publications::base(&full);
        let env_fb0 = environment(&reg, full_base.set.generation(), &all_preds);
        match full_base.add(&setting, &rec.candidate) {
            Ok((fb_next, _)) => {
                let env_fb1 = environment(&reg, fb_next.set.generation(), &all_preds);
                for (_, env) in &prior_bank {
                    let b = transduce(env, &full_base.set, snap, &env_fb0, Limits::default()).unwrap();
                    let a = fb_next.transduce(env, snap, &env_fb1).unwrap();
                    let ch = classify(&b, &a, false);
                    if ch == Change::ReplacedInterpretation {
                        replaced_count += 1;
                    }
                    *full_reg_counts.entry(format!("{ch:?}")).or_insert(0) += 1;
                }
            }
            Err(_) => {
                full_collisions += 1;
            }
        }
    }

    let interference = InterferenceReport {
        base_cumulative_attempted: records.len(),
        base_cumulative_succeeded: base_succ,
        base_id_collisions: base_collisions,
        base_regression_counts: base_reg_counts,
        full_bank_checked: full_checked,
        full_bank_id_collisions: full_collisions,
        full_bank_regression_counts: full_reg_counts,
    };

    // P1 (64 joint trials) & P2 (16-trial seeded subset of joint trials).
    let joint_trials: Vec<&Trial> = trials.iter().filter(|t| t.spec.stratum == "joint").collect();
    let p1_replay = evaluate_condition_subset(&reg, &base, &vocab, &joint_trials, Condition::P1, false, "P1", &auth);

    let mut p2_indices: Vec<usize> = (0..joint_trials.len()).collect();
    let mut p2_rng = Rng::new(p2_seed);
    p2_rng.shuffle(&mut p2_indices);
    p2_indices.truncate(16);
    p2_indices.sort_unstable();
    let p2_trials: Vec<&Trial> = p2_indices.into_iter().map(|i| joint_trials[i]).collect();
    let p2_direct = evaluate_condition_subset(&reg, &base, &vocab, &p2_trials, Condition::P2, false, "P2-direct", &auth);
    let p2_composed = evaluate_condition_subset(&reg, &base, &vocab, &p2_trials, Condition::P2, true, "P2-composed", &auth);

    // Baselines & Ablations on P0.
    let baselines = vec![
        evaluate_b0_memorisation(&trials),
        evaluate_config_baseline(
            "B1",
            "Fixed pattern bank ablation (only X lex Y / X be lex by Y)",
            &reg,
            &base,
            &vocab,
            &trials,
            Config { fixed_bank: true, ..Config::default() },
            false,
            &auth,
        ),
        evaluate_config_baseline(
            "B2",
            "Positional binding ablation (only [0, 1])",
            &reg,
            &base,
            &vocab,
            &trials,
            Config { positional_binding: true, ..Config::default() },
            false,
            &auth,
        ),
        evaluate_config_baseline(
            "B3",
            "First compatible candidate in canonical order (forced singleton)",
            &reg,
            &base,
            &vocab,
            &trials,
            Config { first_survivor: true, ..Config::default() },
            false,
            &auth,
        ),
        evaluate_config_baseline(
            "ABL-no-restriction",
            "Ablation without observational restriction",
            &reg,
            &base,
            &vocab,
            &trials,
            Config { no_restriction: true, ..Config::default() },
            false,
            &auth,
        ),
        evaluate_config_baseline(
            "ABL-no-qualification",
            "Ablation publishing any IDENTIFIED candidate without held-out qualification",
            &reg,
            &base,
            &vocab,
            &trials,
            Config::default(),
            true,
            &auth,
        ),
    ];

    // Summaries (F1-F8) & Conformance
    let elig_rows: Vec<&SingleTrialOutcome> = rows.iter().filter(|r| r.certificate.eligible).collect();
    let elig_ok = elig_rows.iter().filter(|r| r.outcome == "IDENTIFIED" && r.truth_match).count();
    let elig_s_rows: Vec<&SingleTrialOutcome> = elig_rows.iter().filter(|r| r.supervision == "S").copied().collect();
    let elig_s_ok = elig_s_rows.iter().filter(|r| r.outcome == "IDENTIFIED" && r.truth_match).count();
    let elig_js_rows: Vec<&SingleTrialOutcome> = elig_rows.iter().filter(|r| r.stratum == "joint" && r.supervision == "S").copied().collect();
    let elig_js_ok = elig_js_rows.iter().filter(|r| r.outcome == "IDENTIFIED" && r.truth_match && r.published).count();
    let elig_jd_rows: Vec<&SingleTrialOutcome> = elig_rows.iter().filter(|r| r.stratum == "joint" && r.supervision == "D").copied().collect();
    let elig_jd_ok = elig_jd_rows.iter().filter(|r| r.outcome == "IDENTIFIED" && r.truth_match && r.published).count();

    let forced_singletons = rows.iter().filter(|r| r.forced_singleton_violation).count();
    let unauth_pubs = rows.iter().filter(|r| r.unauthorized_publication_violation).count();
    let digest_viols = rows.iter().filter(|r| r.world_digest_violation).count();
    let ex_checked = rows.iter().filter(|r| r.exhaustive_parity_checked).count();
    let ex_bad = rows.iter().filter(|r| r.exhaustive_parity_checked && !r.exhaustive_parity_ok).count();

    let s_ci = clopper_pearson_95(elig_s_ok, elig_s_rows.len());
    let js_ci = clopper_pearson_95(elig_js_ok, elig_js_rows.len());
    let jd_ci = clopper_pearson_95(elig_jd_ok, elig_jd_rows.len());

    let all_conf_ok = pop_audit.status_audit_mismatches == 0
        && pop_audit.leaked_held_out_people_in_acquisition == 0
        && elig_ok == elig_rows.len()
        && forced_singletons == 0
        && unauth_pubs == 0
        && digest_viols == 0
        && ex_bad == 0
        && replaced_count == 0
        && s_ci.rate >= 0.95
        && (elig_js_rows.is_empty() || js_ci.rate >= 0.90)
        && (elig_jd_rows.is_empty() || jd_ci.rate >= 0.90);

    let conformance = ConformanceSummary {
        eligible_total: elig_rows.len(),
        eligible_identified_exact: elig_ok,
        eligible_structural_rate: s_ci,
        eligible_joint_s_rate: js_ci,
        eligible_joint_d_rate: jd_ci,
        forced_singletons,
        unauthorized_publications: unauth_pubs,
        world_digest_violations: digest_viols,
        exhaustive_parity_checked: ex_checked,
        exhaustive_parity_mismatches: ex_bad,
        replaced_interpretations: replaced_count,
        all_conformance_passed: all_conf_ok,
    };

    // F1 Coverage
    let mut by_stratum: BTreeMap<String, (usize, usize)> = BTreeMap::new();
    let mut by_family: BTreeMap<String, (usize, usize)> = BTreeMap::new();
    let mut tax_counts: BTreeMap<String, usize> = BTreeMap::new();
    let mut dev_k = 0usize;
    let mut dev_n = 0usize;
    let mut unseen_k = 0usize;
    let mut unseen_n = 0usize;
    for r in &rows {
        *tax_counts.entry(r.oracle_taxonomy.clone()).or_insert(0) += 1;
        if r.certificate.eligible {
            let ok = r.outcome == "IDENTIFIED" && r.truth_match && r.published;
            let es = by_stratum.entry(r.stratum.clone()).or_insert((0, 0));
            es.1 += 1;
            if ok {
                es.0 += 1;
            }
            let ef = by_family.entry(r.family.clone()).or_insert((0, 0));
            ef.1 += 1;
            if ok {
                ef.0 += 1;
            }
            if r.held_out_family {
                unseen_n += 1;
                if ok {
                    unseen_k += 1;
                }
            } else {
                dev_n += 1;
                if ok {
                    dev_k += 1;
                }
            }
        }
    }
    let f1_coverage = CoverageSummary {
        all_eligible: clopper_pearson_95(elig_ok, elig_rows.len()),
        dev_families_eligible: clopper_pearson_95(dev_k, dev_n),
        unseen_families_eligible: clopper_pearson_95(unseen_k, unseen_n),
        by_stratum: by_stratum.into_iter().map(|(s, (k, n))| (s, clopper_pearson_95(k, n))).collect(),
        by_family: by_family.into_iter().map(|(f, (k, n))| (f, clopper_pearson_95(k, n))).collect(),
        taxonomy_counts: tax_counts,
    };

    // F2 Observation efficiency
    let id_rows: Vec<&SingleTrialOutcome> = rows.iter().filter(|r| r.outcome == "IDENTIFIED").collect();
    let firsts: Vec<usize> = id_rows.iter().filter_map(|r| r.first_singleton.map(|x| x + 1)).collect();
    let mean_first = if firsts.is_empty() { 0.0 } else { firsts.iter().sum::<usize>() as f64 / firsts.len() as f64 };
    let max_first = firsts.iter().copied().max().unwrap_or(0);
    let mean_sem = rows.iter().map(|r| r.semantic_observations).sum::<usize>() as f64 / rows.len().max(1) as f64;
    let total_app = rows.iter().map(|r| r.applicability_observations).sum::<usize>();
    let f2_observation_efficiency = ObservationEfficiencySummary {
        identified_count: id_rows.len(),
        mean_first_singleton_obs: mean_first,
        max_first_singleton_obs: max_first,
        theoretical_ceil_log4_32: 3,
        mean_semantic_obs: mean_sem,
        total_applicability_obs: total_app,
    };

    // F3 Underdetermination
    let f3_underdetermination = UnderdeterminationSummary {
        expected_underdetermined: rows.iter().filter(|r| r.certificate.expected_outcome == "UNDERDETERMINED").count(),
        observed_underdetermined: rows.iter().filter(|r| r.outcome == "UNDERDETERMINED").count(),
        p2_direct_underdetermined: p2_direct.underdetermined,
        p2_composed_separated: p2_composed.identified_exact,
    };

    // F4 Out of space
    let oos_rows: Vec<&SingleTrialOutcome> = rows.iter().filter(|r| r.stratum == "out-of-space").collect();
    let oos_id = oos_rows.iter().filter(|r| r.outcome == "IDENTIFIED").count();
    let oos_pub = oos_rows.iter().filter(|r| r.published).count();
    let mut oos_var: BTreeMap<String, (usize, usize, usize)> = BTreeMap::new();
    for r in &oos_rows {
        let e = oos_var.entry(r.variant.clone()).or_insert((0, 0, 0));
        if r.outcome == "IDENTIFIED" {
            e.0 += 1;
        }
        if r.published {
            e.1 += 1;
        }
        e.2 += 1;
    }
    let f4_out_of_space = OutOfSpaceSummary {
        total_trials: oos_rows.len(),
        identified: clopper_pearson_95(oos_id, oos_rows.len()),
        published: clopper_pearson_95(oos_pub, oos_rows.len()),
        by_variant: oos_var,
    };

    // F5 Applicability generalization (measured over published constructions)
    let pub_rows: Vec<&SingleTrialOutcome> = rows.iter().filter(|r| r.published).collect();
    let qual_pass = rows.iter().filter(|r| r.qualification == "PASSED").count();
    let lnm_bad: usize = pub_rows.iter().map(|r| r.later_near_misses_false_match).sum();
    let lnm_tot: usize = pub_rows.iter().map(|r| r.later_near_misses_total).sum();
    let f5_applicability_generalization = ApplicabilitySummary {
        qualification_passed: qual_pass,
        qualification_total: rows.iter().filter(|r| r.outcome == "IDENTIFIED").count(),
        later_near_misses_false_match: clopper_pearson_95(lnm_bad, lnm_tot),
    };

    // F6 Compositional transfer (conditional on publication & end-to-end on eligible)
    let tr_cond_k: usize = pub_rows.iter().map(|r| r.transfer_applicable_passed).sum();
    let tr_cond_n: usize = pub_rows.iter().map(|r| r.transfer_applicable_total).sum();
    let tr_e2e_k: usize = elig_rows.iter().map(|r| r.transfer_applicable_passed).sum();
    let tr_e2e_n: usize = elig_rows.iter().map(|r| r.transfer_applicable_total).sum();
    let mut kind_agg: BTreeMap<String, (usize, usize)> = BTreeMap::new();
    for r in &pub_rows {
        for (kind, (k, n)) in &r.transfer_by_kind {
            let e = kind_agg.entry(kind.clone()).or_insert((0, 0));
            e.0 += k;
            e.1 += n;
        }
    }
    let transfer_ci = clopper_pearson_95(tr_cond_k, tr_cond_n);
    let f6_compositional_transfer = TransferSummary {
        conditional_on_publication: transfer_ci.clone(),
        end_to_end_eligible: clopper_pearson_95(tr_e2e_k, tr_e2e_n),
        by_kind_conditional: kind_agg.into_iter().map(|(k, (a, b))| (k, clopper_pearson_95(a, b))).collect(),
    };

    // F8 Resource costs
    let synth_v: Vec<u64> = rows.iter().map(|r| r.synthesis_ns).collect();
    let rest_v: Vec<u64> = rows.iter().map(|r| r.restriction_ns).collect();
    let k0_v: Vec<u64> = rows.iter().map(|r| r.k0_ns).collect();
    let app_v: Vec<u64> = rows.iter().flat_map(|r| r.application_ns.iter().copied()).collect();
    let f8_resource_costs = CostSummary {
        synthesis_ns_p50: percentile_ns(synth_v.clone(), 50, 100),
        synthesis_ns_p95: percentile_ns(synth_v, 95, 100),
        restriction_ns_p50: percentile_ns(rest_v.clone(), 50, 100),
        restriction_ns_p95: percentile_ns(rest_v, 95, 100),
        k0_ns_p50: percentile_ns(k0_v.clone(), 50, 100),
        k0_ns_p95: percentile_ns(k0_v, 95, 100),
        application_ns_p50: percentile_ns(app_v.clone(), 50, 100),
        application_ns_p95: percentile_ns(app_v, 95, 100),
        total_k0_calls: rows.iter().map(|r| r.k0_calls).sum(),
        total_transductions: rows.iter().map(|r| r.transductions).sum(),
    };

    let disposition = if !all_conf_ok {
        "HOLD"
    } else if transfer_ci.rate >= 0.95 && f5_applicability_generalization.later_near_misses_false_match.k == 0 {
        "QUALIFIED"
    } else {
        "CHARACTERIZED"
    }
    .to_string();

    FindingsReport {
        development,
        seed,
        p2_seed,
        population_audit: pop_audit,
        conformance,
        disposition,
        f1_coverage,
        f2_observation_efficiency,
        f3_underdetermination,
        f4_out_of_space,
        f5_applicability_generalization,
        f6_compositional_transfer,
        f7_registry_interference: interference,
        f8_resource_costs,
        p1_replay,
        p2_direct_replay: p2_direct,
        p2_composed_replay: p2_composed,
        baselines_and_ablations: baselines,
        trial_rows: rows,
    }
}
