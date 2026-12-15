//! Deterministic failure fixtures (contract H7) and conformance checks (H2, H3, H6, H4).
//!
//! Each fixture is hand-built so the expected classification can be read off the table. The fixtures
//! use one world and the GR-01 construction registry, exactly as the learner sees them in a trial.

use grimoire_construction::registry::ConstructionSet;
use grimoire_correspondence::baselines::B1;
use grimoire_correspondence::checker;
use grimoire_correspondence::learner::{
    acquire, hypotheses, qualify, Acquisition, Authorization, Correspondence, Observation, Qualification, Setting, World,
};
use grimoire_correspondence::oracle::{self, envelope, pair_ids, Tok, NPAIRS, NPRED};
use grimoire_k0::registry::Registry;

const GR01_REGISTRY: &str = concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/../../grimoire-gr01-construction-bridge-v01/GR01-CONSTRUCTION-REGISTRY.json"
);

type Table = Vec<Vec<u8>>;

fn table(f: impl Fn(usize, usize) -> u8) -> Table {
    (0..NPRED).map(|p| (0..NPAIRS).map(|q| f(p, q)).collect()).collect()
}

/// One world: the registry and one table, admitted through the oracle's path.
fn one_world(reg: &Registry, t: &Table) -> Vec<World> {
    vec![oracle::build_world(reg, t)]
}

fn construction_set() -> ConstructionSet {
    let text = std::fs::read_to_string(GR01_REGISTRY).expect("GR-01 construction registry");
    ConstructionSet::from_json(&text).expect("GR-01 construction registry loads")
}

/// An observation of "Subject lemma Object ." at `pair`, with the status the truth gives.
fn observe(reg: &Registry, worlds: &[World], w: usize, truth: &str, pair: usize, id: &str) -> Observation {
    let (s, o) = pair_ids(pair);
    let env = envelope(id, &[Tok::Ent(s), Tok::Pred("wugfix", "finite"), Tok::Ent(o), Tok::Lex(".", ".")], "R0");
    Observation {
        id: id.into(),
        envelope: env,
        world: w,
        status: checker::status(reg, &worlds[w], truth, pair),
    }
}

fn setting<'a>(reg: &'a Registry, set: &'a ConstructionSet, worlds: &'a [World], budget: u64) -> Setting<'a> {
    Setting {
        registry: reg,
        set,
        environment: oracle::environment(reg, set.generation()),
        worlds,
        budget,
    }
}

const TRUTH_IN: &str = "P00@1";
const OUT_OF_SPACE: &str = "Q00@1";

#[test]
fn identifies_the_single_consistent_hypothesis() {
    let reg = oracle::registry();
    // P00 is SUPPORTED at pair 0; every other in-space predicate is REFUTED there.
    let t = table(|p, q| if q == 0 { if p == 0 { 1 } else { 2 } } else { 0 });
    let worlds = one_world(&reg, &t);
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 1_000_000);
    let obs = vec![observe(&reg, &worlds, 0, TRUTH_IN, 0, "f-a1")];
    let acq = acquire(&s, &obs);
    assert_eq!(acq.outcome, "IDENTIFIED");
    assert_eq!(acq.survivors, vec![TRUTH_IN.to_string()]);
    assert_eq!(acq.first_singleton, Some(0), "zero-based index of the observation that gave the singleton");
    assert!(!acq.eliminated.contains_key(TRUTH_IN), "true hypothesis must never be eliminated");
}

#[test]
fn unknown_is_not_treated_as_refuted() {
    // D04: the truth is UNKNOWN at pair 0 (no atom). A learner that maps UNKNOWN to REFUTED would
    // eliminate the truth. Every other predicate is REFUTED there.
    let reg = oracle::registry();
    let t = table(|p, q| if q == 0 && p != 0 { 2 } else { 0 });
    let worlds = one_world(&reg, &t);
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 1_000_000);
    let obs = vec![observe(&reg, &worlds, 0, TRUTH_IN, 0, "f-b1")];
    assert_eq!(obs[0].status, grimoire_k0::algebra::Status::UNKNOWN);
    let acq = acquire(&s, &obs);
    assert_eq!(acq.outcome, "IDENTIFIED");
    assert_eq!(acq.survivors, vec![TRUTH_IN.to_string()]);
}

#[test]
fn both_is_not_collapsed_to_one_side() {
    // D05: the truth is BOTH at pair 0. Every other in-space predicate is SUPPORTED there.
    let reg = oracle::registry();
    let t = table(|p, q| if q == 0 { if p == 0 { 3 } else { 1 } } else { 0 });
    let worlds = one_world(&reg, &t);
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 1_000_000);
    let obs = vec![observe(&reg, &worlds, 0, TRUTH_IN, 0, "f-c1")];
    assert_eq!(obs[0].status, grimoire_k0::algebra::Status::BOTH);
    let acq = acquire(&s, &obs);
    assert_eq!(acq.outcome, "IDENTIFIED");
    assert_eq!(acq.survivors, vec![TRUTH_IN.to_string()]);
}

#[test]
fn never_separable_pair_stays_underdetermined_without_singleton() {
    // H3: P00 and P01 are identical on every pair. No observation can separate them.
    let reg = oracle::registry();
    let t = table(|p, q| if p == 1 { 0 } else if p == 0 && q == 0 { 1 } else if q == 0 { 2 } else { 0 });
    let t = {
        let mut t = t;
        t[1] = t[0].clone();
        t
    };
    let worlds = one_world(&reg, &t);
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 1_000_000);
    let obs = vec![observe(&reg, &worlds, 0, TRUTH_IN, 0, "f-e1")];
    let acq = acquire(&s, &obs);
    assert_eq!(acq.outcome, "UNDERDETERMINED");
    assert!(acq.first_singleton.is_none(), "no singleton may be reported for a never-separable pair");
    assert!(acq.survivors.contains(&"P00@1".to_string()) && acq.survivors.contains(&"P01@1".to_string()));
    assert!(acq.classes.iter().any(|c| c.contains(&"P00@1".to_string()) && c.contains(&"P01@1".to_string())));
}

#[test]
fn same_key_conflict_is_quarantined() {
    // Same sentence, same world, opposite statuses: the key is quarantined, not resolved.
    let reg = oracle::registry();
    let t = table(|p, q| if q == 0 && p == 0 { 1 } else { 0 });
    let worlds = one_world(&reg, &t);
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 1_000_000);
    let a = observe(&reg, &worlds, 0, TRUTH_IN, 0, "f-f1");
    let mut b = a.clone();
    b.id = "f-f2".into();
    b.status = grimoire_k0::algebra::Status::REFUTED;
    let acq = acquire(&s, &[a, b]);
    assert_eq!(acq.outcome, "INCONSISTENT_OBSERVATIONS");
    assert!(!acq.quarantined.is_empty());
}

#[test]
fn budget_exhaustion_is_incomplete_and_eliminates_nothing() {
    // D08: a budget of one step cannot finish evaluation. No hypothesis may be eliminated on it.
    let reg = oracle::registry();
    let t = table(|p, q| if q == 0 && p == 0 { 1 } else { 0 });
    let worlds = one_world(&reg, &t);
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 0);
    let obs = vec![observe(&reg, &worlds, 0, TRUTH_IN, 0, "f-g1")];
    let acq = acquire(&s, &obs);
    assert_eq!(acq.outcome, "INCOMPLETE");
    assert!(acq.eliminated.is_empty(), "an incomplete evaluation must not eliminate");
    assert_eq!(acq.survivors.len(), hypotheses(&s).len());
}

#[test]
fn exhaustion_when_truth_is_out_of_space() {
    // The truth is Q00 (registered, no role map). Its SUPPORTED status at pair 0 refutes every
    // in-space hypothesis, so the space is exhausted.
    let reg = oracle::registry();
    let t = table(|p, q| if q == 0 && p == NPRED - 4 { 1 } else { 0 });
    let worlds = one_world(&reg, &t);
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 1_000_000);
    let obs = vec![observe(&reg, &worlds, 0, OUT_OF_SPACE, 0, "f-x1")];
    let acq = acquire(&s, &obs);
    assert_eq!(acq.outcome, "HYPOTHESIS_SPACE_EXHAUSTED");
    assert!(acq.survivors.is_empty());
}

#[test]
fn qualification_with_too_few_observations_is_insufficient() {
    // D07: a unique survivor may not be published without enough qualification observations.
    let reg = oracle::registry();
    let t = table(|p, q| if q == 0 && p == 0 { 1 } else if q == 0 { 2 } else { 0 });
    let worlds = one_world(&reg, &t);
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 1_000_000);
    let obs = vec![observe(&reg, &worlds, 0, TRUTH_IN, 0, "f-d1")];
    let acq = acquire(&s, &obs);
    let q = qualify(&s, &acq, TRUTH_IN, &[]);
    assert_eq!(q, Qualification::Insufficient);
}

#[test]
fn repeated_observation_is_redundant_not_a_reduction() {
    // D12: the second copy of an informative observation eliminates nothing new.
    let reg = oracle::registry();
    let t = table(|p, q| if q == 0 && p == 0 { 1 } else if q == 0 { 2 } else { 0 });
    let worlds = one_world(&reg, &t);
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 1_000_000);
    let once = observe(&reg, &worlds, 0, TRUTH_IN, 0, "f-r1");
    let mut twice = once.clone();
    twice.id = "f-r2".into();
    let acq: Acquisition = acquire(&s, &[once, twice]);
    assert_eq!(acq.outcome, "IDENTIFIED");
    assert_eq!(acq.informative, 1);
    assert_eq!(acq.redundant, 1);
}

#[test]
fn acquisition_does_not_depend_on_observation_order() {
    let reg = oracle::registry();
    let t = table(|p, q| if q == 0 && p == 0 { 1 } else if q == 0 { 2 } else if q == 1 && p == 3 { 2 } else { 0 });
    let worlds = one_world(&reg, &t);
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 1_000_000);
    let a = observe(&reg, &worlds, 0, TRUTH_IN, 0, "f-o1");
    let b = observe(&reg, &worlds, 0, TRUTH_IN, 1, "f-o2");
    let forward = acquire(&s, &[a.clone(), b.clone()]);
    let backward = acquire(&s, &[b, a]);
    assert_eq!(forward.survivors, backward.survivors);
    assert_eq!(forward.outcome, backward.outcome);
}

#[test]
fn acquisition_leaves_the_evidence_unchanged() {
    // D09: the learner reads evidence and never writes it. The world digest is the check.
    let reg = oracle::registry();
    let t = table(|p, q| if q == 0 && p == 0 { 1 } else if q == 0 { 2 } else { 0 });
    let worlds = one_world(&reg, &t);
    let before = worlds[0].digest();
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 1_000_000);
    let obs = vec![observe(&reg, &worlds, 0, TRUTH_IN, 0, "f-w1")];
    let _ = acquire(&s, &obs);
    assert_eq!(before, worlds[0].digest());
}

#[test]
fn publication_keeps_earlier_mappings() {
    // D11: publishing a second lemma must not alter the first generation.
    let reg = oracle::registry();
    let t = table(|p, q| if q == 0 && p == 0 { 1 } else if q == 0 { 2 } else { 0 });
    let worlds = one_world(&reg, &t);
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 1_000_000);
    let auth = Authorization::issue_for_harness();
    let c1 = Correspondence::default().publish(&auth, &s, "wuga", TRUTH_IN, "a", "q").expect("first publication");
    let before = c1.digest();
    let c2 = c1.publish(&auth, &s, "wugb", TRUTH_IN, "a", "q").expect("second publication");
    assert_eq!(before, c1.digest(), "earlier generation must be unchanged");
    assert_eq!(c2.entries.len(), 2);
    assert_eq!(c2.generation, 2);
}

#[test]
fn publication_refuses_remapping_and_unsupported_predicates() {
    let reg = oracle::registry();
    let t = table(|_, _| 0);
    let worlds = one_world(&reg, &t);
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 1_000_000);
    let auth = Authorization::issue_for_harness();
    let c1 = Correspondence::default().publish(&auth, &s, "wuga", TRUTH_IN, "a", "q").expect("first publication");
    assert_eq!(c1.publish(&auth, &s, "wuga", "P01@1", "a", "q").unwrap_err(), "ALREADY_MAPPED");
    assert_eq!(
        Correspondence::default().publish(&auth, &s, "wugc", OUT_OF_SPACE, "a", "q").unwrap_err(),
        "NO_ROLE_MAP"
    );
    assert_eq!(
        Correspondence::default().publish(&auth, &s, "wugd", "Zzz@1", "a", "q").unwrap_err(),
        "UNKNOWN_PREDICATE"
    );
}

#[test]
fn memorised_status_gives_no_prediction_for_unseen_keys() {
    // D10 control: a memoriser has nothing to say about an observation it has not stored.
    let reg = oracle::registry();
    let t = table(|p, q| if q == 0 && p == 0 { 1 } else if q == 0 { 2 } else { 0 });
    let worlds = one_world(&reg, &t);
    let set = construction_set();
    let s = setting(&reg, &set, &worlds, 1_000_000);
    let seen = vec![observe(&reg, &worlds, 0, TRUTH_IN, 0, "f-m1")];
    let unseen = observe(&reg, &worlds, 0, TRUTH_IN, 1, "f-m2");
    let b1 = B1::learn(&s, &seen);
    assert!(b1.predict(&s, &seen[0]).is_some());
    assert!(b1.predict(&s, &unseen).is_none());
}

#[test]
fn learner_source_holds_no_trusted_capability_or_write_path() {
    // H6 / D09 source check: the learner and checker may not obtain the trusted harness capability
    // or write assertions. Only the oracle admits evidence.
    let learner = include_str!("../src/learner.rs");
    let checker = include_str!("../src/checker.rs");
    let baselines = include_str!("../src/baselines.rs");
    for (name, src) in [("learner", learner), ("checker", checker), ("baselines", baselines)] {
        assert!(!src.contains("TrustedHarness"), "{name} names the trusted harness");
        assert!(!src.contains("admit("), "{name} calls admit");
        assert!(!src.contains("record_assertion"), "{name} calls record_assertion");
    }
    // D01: the learner never references the oracle (gold is not reachable from the learner's API).
    assert!(!learner.contains("oracle::") && !learner.contains("crate::oracle"), "learner references the oracle");
    // The learner defines the authority type and its constructor; nothing in the learner calls it.
    assert_eq!(learner.matches("issue_for_harness").count(), 1, "learner must not call issue_for_harness");
    assert_eq!(checker.matches("issue_for_harness").count(), 0);
    assert_eq!(baselines.matches("issue_for_harness").count(), 0);
    let _ = hypotheses; // referenced so the import is used in the fixtures above
}

#[test]
fn population_plan_matches_the_contract_counts() {
    let plan: usize = oracle::PLAN.iter().map(|(_, n)| n).sum();
    assert_eq!(plan, 256);
    let stratum = |name: &str| oracle::PLAN.iter().find(|(s, _)| *s == name).map(|(_, n)| *n).unwrap();
    assert_eq!(stratum("identifiable"), 96);
    assert_eq!(stratum("indistinguishable-separable") + stratum("indistinguishable-never"), 48);
    assert_eq!(stratum("insufficient"), 32);
    assert_eq!(stratum("out-of-space-exhaust") + stratum("out-of-space-mimic"), 32);
    assert_eq!(stratum("inconsistent"), 24);
    assert_eq!(stratum("resource-limited"), 24);
}
