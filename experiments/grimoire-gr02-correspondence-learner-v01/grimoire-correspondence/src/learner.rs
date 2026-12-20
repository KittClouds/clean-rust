//! Correspondence learner (GR-02 A1 to A3).
//!
//! The learner reads observations, read-only evidence worlds, the frozen GR-01 transducer and the
//! K0 registry. It never sees a trial's truth, plan or gold, never constructs `Authorization`,
//! never calls the trusted admission path and never writes evidence. `tests/fixtures.rs` and the
//! source check there enforce this.

use grimoire_construction::envelope::Envelope;
use grimoire_construction::registry::ConstructionSet;
use grimoire_construction::transduce::{transduce, Environment, Limits, Outcome, Report};
use grimoire_k0::algebra::Status;
use grimoire_k0::canon::sha256_hex;
use grimoire_k0::eval::{ask, Completion};
use grimoire_k0::registry::{Registry, Snapshot};
use grimoire_k0::store::Store;
use grimoire_k0::types::Type;
use std::collections::{BTreeMap, BTreeSet};

pub const CONTEXT: &str = "w";
pub const INTERFACE: &str = "entity-entity";
/// Predictions per trial before the search reports `INCOMPLETE` for the work limit.
pub const MAX_PREDICTIONS: u64 = 4096;
/// Minimum qualification observations (publication contract section 1).
pub const MIN_QUALIFICATION: usize = 4;

/// Read-only evidence for one world. The oracle builds it; the learner only reads it.
pub struct World {
    pub store: Store,
}

impl World {
    /// Digest of the admitted evidence, checked before and after every trial (H6).
    pub fn digest(&self) -> String {
        let mut body = String::new();
        if let Some(ctx) = self.store.context(CONTEXT) {
            for r in ctx.admitted() {
                body.push_str(&format!("{} {} {}\n", r.key, r.positive, r.receipt));
            }
        }
        sha256_hex(body.as_bytes())
    }
}

/// One acquisition or qualification observation. It carries no predicate, program or role.
#[derive(Clone)]
pub struct Observation {
    pub id: String,
    pub envelope: Envelope,
    pub world: usize,
    pub status: Status,
}

impl Observation {
    /// Observation key: sentence content, context and world digest (observation contract rule 3).
    /// The envelope's source identifier is excluded, so two observations of one sentence collide.
    pub fn key(&self, world: &World) -> String {
        let body = serde_json::to_string(&(&self.envelope.source.text, &self.envelope.tokens, &self.envelope.occurrences))
            .expect("envelope serialises");
        sha256_hex(format!("{body}\n{CONTEXT}\n{}", world.digest()).as_bytes())
    }
}

pub fn status_name(s: &Status) -> &'static str {
    if s == &Status::SUPPORTED {
        "SUPPORTED"
    } else if s == &Status::REFUTED {
        "REFUTED"
    } else if s == &Status::BOTH {
        "BOTH"
    } else {
        "UNKNOWN"
    }
}

/// Everything the learner may use. The transducer and registry are read-only.
pub struct Setting<'a> {
    pub registry: &'a Registry,
    pub set: &'a ConstructionSet,
    pub environment: Environment,
    pub worlds: &'a [World],
    pub budget: u64,
}

/// Hypotheses H0: registered binary predicates with two entity roles that have a role-map entry.
/// Sorted by key bytes.
pub fn hypothesis_space(snap: &Snapshot, env: &Environment) -> Vec<String> {
    let mut out: Vec<String> = snap
        .predicate_keys()
        .filter(|k| {
            snap.predicate(k.as_str()).is_some_and(|sig| {
                sig.roles.len() == 2 && sig.roles.iter().all(|r| r.ty == Type::Entity)
            }) && env.roles.contains_key(k.as_str())
        })
        .cloned()
        .collect();
    out.sort();
    out
}

pub fn hypotheses(setting: &Setting) -> Vec<String> {
    match setting.registry.snapshot(setting.environment.k0_generation) {
        Ok(snap) => hypothesis_space(snap, &setting.environment),
        Err(_) => Vec::new(),
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Prediction {
    Status(StatusName),
    Unresolved(String),
}

/// `Status` as a comparable name, so predictions have simple equality.
pub type StatusName = &'static str;

/// Predicts the status of `obs` under `hypothesis`: substitute the hypothesis as the anchor's only
/// candidate, transduce, evaluate the program in the observation's world.
/// Transduces an envelope with the hypothesis substituted as the candidate of every unknown
/// predicate occurrence. Used by prediction and by transfer, so both see the same program.
pub fn transduce_under(setting: &Setting, envelope: &Envelope, hypothesis: &str) -> Result<Report, String> {
    let generation = setting.environment.k0_generation;
    let snap = setting.registry.snapshot(generation).map_err(|e| format!("{e:?}"))?;
    let mut env = envelope.clone();
    for o in env.occurrences.iter_mut() {
        if o.category.as_deref() == Some("predicate") && o.predicates.is_empty() {
            o.predicates = vec![hypothesis.to_string()];
        }
    }
    transduce(&env, setting.set, snap, &setting.environment, Limits::default())
}

pub fn predict(setting: &Setting, obs: &Observation, hypothesis: &str) -> Prediction {
    let generation = setting.environment.k0_generation;
    let report = match transduce_under(setting, &obs.envelope, hypothesis) {
        Ok(r) => r,
        Err(e) => return Prediction::Unresolved(format!("INPUT {e}")),
    };
    if report.outcome != Outcome::Resolved {
        return Prediction::Unresolved(format!("{:?}", report.outcome));
    }
    let Some(program) = report
        .candidates
        .iter()
        .find_map(|c| c.canonical.as_ref().and_then(|_| c.program.clone()))
    else {
        return Prediction::Unresolved("NO_PROGRAM".into());
    };
    let world = &setting.worlds[obs.world];
    match ask(setting.registry, &world.store, CONTEXT, generation, setting.budget, &program, "gr02-learner") {
        Ok(r) => match r.completion {
            Completion::Complete(s) => Prediction::Status(status_name(&s)),
            Completion::Incomplete(_) => Prediction::Unresolved("BUDGET".into()),
        },
        Err(_) => Prediction::Unresolved("K0_REJECTED".into()),
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Acquisition {
    pub outcome: String,
    pub survivors: Vec<String>,
    /// Hypothesis to the observation that first eliminated it.
    pub eliminated: BTreeMap<String, String>,
    pub quarantined: Vec<String>,
    pub predictions: u64,
    pub unresolved: u64,
    /// Observations that eliminated at least one hypothesis.
    pub informative: usize,
    /// Observations that eliminated nothing (zero reduction).
    pub redundant: usize,
    /// Index, among usable observations, after which the survivor set first had one member.
    pub first_singleton: Option<usize>,
    /// Observationally indistinguishable classes of survivors (only for UNDERDETERMINED).
    pub classes: Vec<Vec<String>>,
    pub hypothesis_space: usize,
    pub supported: bool,
    pub limit_hit: bool,
}

/// Acquisition: filter H0 by the observations, in order. Same-key conflicts are quarantined first.
pub fn acquire(setting: &Setting, observations: &[Observation]) -> Acquisition {
    let hypotheses = hypotheses(setting);
    let keys: Vec<String> = observations
        .iter()
        .map(|o| o.key(&setting.worlds[o.world]))
        .collect();
    let mut statuses: BTreeMap<&str, BTreeSet<&str>> = BTreeMap::new();
    for (o, k) in observations.iter().zip(&keys) {
        statuses.entry(k.as_str()).or_default().insert(status_name(&o.status));
    }
    let conflicted: BTreeSet<&str> = statuses
        .iter()
        .filter(|(_, s)| s.len() > 1)
        .map(|(k, _)| *k)
        .collect();
    let quarantined: Vec<String> = observations
        .iter()
        .zip(&keys)
        .filter(|(_, k)| conflicted.contains(k.as_str()))
        .map(|(o, _)| o.id.clone())
        .collect();
    let usable: Vec<&Observation> = observations
        .iter()
        .zip(&keys)
        .filter(|(_, k)| !conflicted.contains(k.as_str()))
        .map(|(o, _)| o)
        .collect();

    let mut alive: BTreeSet<String> = hypotheses.iter().cloned().collect();
    let mut trace: BTreeMap<String, Vec<String>> = hypotheses.iter().map(|h| (h.clone(), Vec::new())).collect();
    let mut eliminated = BTreeMap::new();
    let (mut predictions, mut unresolved, mut informative, mut redundant) = (0u64, 0u64, 0usize, 0usize);
    let mut first_singleton = None;
    let mut limit_hit = false;

    for (i, o) in usable.iter().enumerate() {
        if predictions + alive.len() as u64 > MAX_PREDICTIONS {
            limit_hit = true;
            break;
        }
        let before = alive.len();
        for h in alive.clone() {
            predictions += 1;
            let p = predict(setting, o, &h);
            let label = match &p {
                Prediction::Status(s) => s.to_string(),
                Prediction::Unresolved(c) => format!("UNRESOLVED:{c}"),
            };
            trace.entry(h.clone()).or_default().push(label);
            match p {
                Prediction::Status(s) => {
                    if s != status_name(&o.status) {
                        alive.remove(&h);
                        eliminated.insert(h, o.id.clone());
                    }
                }
                Prediction::Unresolved(_) => unresolved += 1,
            }
        }
        if alive.len() < before {
            informative += 1;
        } else {
            redundant += 1;
        }
        if alive.len() == 1 && first_singleton.is_none() {
            first_singleton = Some(i);
        }
    }

    let pending = alive.iter().any(|h| trace[h].iter().any(|l| l.starts_with("UNRESOLVED")));
    let outcome = if !quarantined.is_empty() {
        "INCONSISTENT_OBSERVATIONS"
    } else if hypotheses.is_empty() {
        "NO_COMPATIBLE_HYPOTHESES"
    } else if limit_hit || pending {
        "INCOMPLETE"
    } else if alive.is_empty() {
        "HYPOTHESIS_SPACE_EXHAUSTED"
    } else if alive.len() > 1 {
        "UNDERDETERMINED"
    } else {
        "IDENTIFIED"
    };

    let mut groups: BTreeMap<Vec<String>, Vec<String>> = BTreeMap::new();
    for h in &alive {
        groups.entry(trace[h].clone()).or_default().push(h.clone());
    }
    Acquisition {
        outcome: outcome.into(),
        survivors: alive.iter().cloned().collect(),
        eliminated,
        quarantined,
        predictions,
        unresolved,
        informative,
        redundant,
        first_singleton,
        classes: if outcome == "UNDERDETERMINED" { groups.into_values().collect() } else { Vec::new() },
        hypothesis_space: hypotheses.len(),
        supported: informative > 0 && !alive.is_empty(),
        limit_hit,
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Qualification {
    NotEligible(String),
    Insufficient,
    Failed(String),
    Passed,
}

/// Qualification: the survivor must match every fixed qualification observation. It can only falsify.
pub fn qualify(setting: &Setting, acq: &Acquisition, survivor: &str, qual: &[Observation]) -> Qualification {
    if acq.outcome != "IDENTIFIED" {
        return Qualification::NotEligible(acq.outcome.clone());
    }
    if !acq.quarantined.is_empty() || acq.unresolved > 0 {
        return Qualification::NotEligible("QUARANTINE_OR_UNRESOLVED".into());
    }
    let has = |s: &Status| qual.iter().any(|o| &o.status == s);
    if qual.len() < MIN_QUALIFICATION || !has(&Status::SUPPORTED) || !has(&Status::REFUTED) {
        return Qualification::Insufficient;
    }
    for o in qual {
        match predict(setting, o, survivor) {
            Prediction::Status(s) if s == status_name(&o.status) => {}
            _ => return Qualification::Failed(o.id.clone()),
        }
    }
    Qualification::Passed
}

/// Publication authority. Issued by the harness only; the learner must never call this.
#[derive(Debug)]
pub struct Authorization {
    _sealed: (),
}

impl Authorization {
    pub fn issue_for_harness() -> Self {
        Authorization { _sealed: () }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Entry {
    pub lemma: String,
    pub interface: String,
    pub predicate: String,
    pub correspondence_id: String,
    pub acquisition_digest: String,
    pub qualification_digest: String,
    pub parent_generation: u64,
    pub published_generation: u64,
}

/// A versioned lexical correspondence generation. Generations are immutable values.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Correspondence {
    pub generation: u64,
    pub entries: BTreeMap<(String, String), Entry>,
}

impl Correspondence {
    pub fn publish(
        &self,
        _auth: &Authorization,
        setting: &Setting,
        lemma: &str,
        predicate: &str,
        acquisition_digest: &str,
        qualification_digest: &str,
    ) -> Result<Correspondence, String> {
        let key = (lemma.to_string(), INTERFACE.to_string());
        if self.entries.contains_key(&key) {
            return Err("ALREADY_MAPPED".into());
        }
        let snap = setting
            .registry
            .snapshot(setting.environment.k0_generation)
            .map_err(|_| "UNKNOWN_GENERATION".to_string())?;
        let sig = snap.predicate(predicate).ok_or_else(|| "UNKNOWN_PREDICATE".to_string())?;
        if sig.roles.len() != 2 || sig.roles.iter().any(|r| r.ty != Type::Entity) {
            return Err("BAD_INTERFACE".into());
        }
        if !setting.environment.roles.contains_key(predicate) {
            return Err("NO_ROLE_MAP".into());
        }
        let generation = self.generation + 1;
        let mut entries = self.entries.clone();
        entries.insert(
            key,
            Entry {
                lemma: lemma.into(),
                interface: INTERFACE.into(),
                predicate: predicate.into(),
                correspondence_id: format!("corr-{generation}"),
                acquisition_digest: acquisition_digest.into(),
                qualification_digest: qualification_digest.into(),
                parent_generation: self.generation,
                published_generation: generation,
            },
        );
        Ok(Correspondence { generation, entries })
    }

    pub fn digest(&self) -> String {
        sha256_hex(format!("{:?}", self.entries).as_bytes())
    }

    /// Adapter: fill the candidate list of an unresolved predicate occurrence from this generation.
    /// Only the candidate list and provenance change.
    pub fn enrich(&self, mut env: Envelope) -> Envelope {
        for o in env.occurrences.iter_mut() {
            if o.category.as_deref() == Some("predicate") && o.predicates.is_empty() {
                if let Some(a) = &o.anchor {
                    if let Some(e) = self.entries.get(&(a.lemma.clone(), INTERFACE.to_string())) {
                        o.predicates = vec![e.predicate.clone()];
                        o.provenance = format!("correspondence:{}", e.correspondence_id);
                    }
                }
            }
        }
        env
    }
}

/// Digest of the frozen GR-01 transducer source (H6: unchanged by any learning step).
pub fn transducer_digest() -> String {
    let parts = [
        include_str!("../../../grimoire-gr01-construction-bridge-v01/grimoire-construction/src/transduce.rs"),
        include_str!("../../../grimoire-gr01-construction-bridge-v01/grimoire-construction/src/semantic.rs"),
        include_str!("../../../grimoire-gr01-construction-bridge-v01/grimoire-construction/src/registry.rs"),
        include_str!("../../../grimoire-gr01-construction-bridge-v01/grimoire-construction/src/envelope.rs"),
    ];
    sha256_hex(parts.concat().as_bytes())
}
