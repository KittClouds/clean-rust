//! Publication: harness side. A publication is a new immutable GR-01 construction generation plus
//! the carriers its constructions need. Applying it is the overlay followed by the unmodified GR-01
//! transducer.

use crate::grammar::{self, Candidate, Carrier, Interface};
use crate::learner::{Condition, Induction, Qualification, Setting};
use grimoire_construction::envelope::Envelope;
use grimoire_construction::registry::{Construction, ConstructionSet};
use grimoire_construction::transduce::{transduce, Environment, Limits, Outcome, Report};
use grimoire_k0::canon::sha256_hex;
use grimoire_k0::registry::Snapshot;
use serde::Serialize;

/// Publication authority. Issued by the harness only; the learner never names this type.
#[derive(Debug)]
pub struct Authorization {
    _sealed: (),
}

impl Authorization {
    pub fn issue_for_harness() -> Self {
        Authorization { _sealed: () }
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct Record {
    pub construction_id: String,
    pub version: u32,
    /// Supplied by the experiment, not induced.
    pub condition_supplied: Condition,
    /// Supplied by the experiment, not induced.
    pub result_category_supplied: Interface,
    pub candidate: Candidate,
    pub construction: Construction,
    pub carriers: Vec<Carrier>,
    pub k0_generation: u64,
    pub acquisition_digest: String,
    pub qualification_digest: String,
    pub semantic_observations: usize,
    pub applicability_observations: usize,
    pub qualification_semantic: usize,
    pub qualification_near_misses: usize,
    pub parent_generation: String,
    pub published_generation: String,
}

/// One immutable publication generation.
#[derive(Debug, Clone)]
pub struct Publications {
    pub set: ConstructionSet,
    pub carriers: Vec<Carrier>,
}

impl Publications {
    pub fn base(set: &ConstructionSet) -> Self {
        Self { set: set.clone(), carriers: Vec::new() }
    }

    /// Identity of the generation: the GR-01 set and the carriers.
    pub fn generation(&self) -> String {
        let carriers = serde_json::to_string(&self.carriers).expect("carriers serialise");
        sha256_hex(format!("{}\n{carriers}", self.set.generation()).as_bytes())
    }

    /// Publishes a qualified identification as a new generation. On error nothing changes.
    #[allow(clippy::too_many_arguments)]
    pub fn publish(
        &self,
        _auth: &Authorization,
        setting: &Setting,
        induction: &Induction,
        qualification: &Qualification,
        acquisition_digest: &str,
        semantic_observations: usize,
        applicability_observations: usize,
    ) -> Result<(Publications, Record), String> {
        let Qualification::Passed { semantic, near_misses, digest } = qualification else {
            return Err("NOT_QUALIFIED".into());
        };
        if induction.outcome != "IDENTIFIED" || !induction.flags.all() || induction.survivors.len() != 1 {
            return Err("NOT_IDENTIFIED_OR_INCOMPLETE".into());
        }
        let candidate = induction.survivors[0].clone();
        let (next, lowered) = self.add(setting, &candidate)?;
        let record = Record {
            construction_id: lowered.construction.construction_id.clone(),
            version: lowered.construction.version,
            condition_supplied: setting.condition,
            result_category_supplied: candidate.interface,
            candidate,
            construction: lowered.construction,
            carriers: lowered.carriers,
            k0_generation: setting.environment.k0_generation,
            acquisition_digest: acquisition_digest.to_string(),
            qualification_digest: digest.clone(),
            semantic_observations,
            applicability_observations,
            qualification_semantic: *semantic,
            qualification_near_misses: *near_misses,
            parent_generation: self.generation(),
            published_generation: next.generation(),
        };
        Ok((next, record))
    }

    /// The registry step of publication. Used directly only by the cumulative-registry diagnostic
    /// and by the no-qualification ablation.
    pub fn add(&self, setting: &Setting, candidate: &Candidate) -> Result<(Publications, grammar::Lowered), String> {
        let lowered = grammar::lower(candidate, setting.vocabulary, &["induced".to_string()])?;
        let key = (lowered.construction.construction_id.clone(), lowered.construction.version);
        if self.set.get(&key).is_some() {
            return Err("ID_COLLISION".into());
        }
        let set = self.set.publish(vec![lowered.construction.clone()])?;
        let mut carriers = self.carriers.clone();
        carriers.extend(lowered.carriers.iter().cloned());
        Ok((Publications { set, carriers }, lowered))
    }

    /// Application: the overlay, then the unmodified transducer.
    pub fn transduce(&self, env: &Envelope, snapshot: &Snapshot, environment: &Environment) -> Result<Report, String> {
        let mut environment = environment.clone();
        environment.construction_generation = self.set.generation().to_string();
        transduce(&grammar::overlay(env, &self.carriers), &self.set, snapshot, &environment, Limits::default())
    }
}

/// How one prior expression's outcome moved when a generation was added.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
pub enum Change {
    Unchanged,
    NewAmbiguity,
    UnintendedNewInterpretation,
    ReplacedInterpretation,
    NewlySupported,
    Other,
}

/// `target` marks a sentence the publication is meant to support.
pub fn classify(before: &Report, after: &Report, target: bool) -> Change {
    let (b, a) = (before.programs(), after.programs());
    if b == a && before.outcome == after.outcome {
        return Change::Unchanged;
    }
    if b.is_empty() && !a.is_empty() {
        return if target { Change::NewlySupported } else { Change::UnintendedNewInterpretation };
    }
    if !b.is_empty() && a.is_superset(&b) && a.len() > b.len() {
        return Change::NewAmbiguity;
    }
    if !b.is_empty() && !a.is_superset(&b) {
        return Change::ReplacedInterpretation;
    }
    if after.outcome == Outcome::Ambiguous && before.outcome != Outcome::Ambiguous {
        return Change::NewAmbiguity;
    }
    Change::Other
}
