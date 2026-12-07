//! Durable eligibility, evaluated from stored state on every call.
//!
//! The four states are independent of runtime residency. Precedence is INVALID over
//! UNAVAILABLE over STALE over CURRENT. A generation is CURRENT only when it is the active
//! pointer's target, its passport and population verify, every representation digest matches, and
//! every consumed source revision is still the resource head. A warm activation is never a
//! certificate of currentness, so this check is repeated for each acquisition.

use memory_ascent_bc1::{Database, DatabaseError, RevisionRef};
use serde::{Deserialize, Serialize};

use crate::admission;
use crate::build::active_resource;
use crate::error::Result;
use crate::identity::{hex, parse_hex32, NumericalSpaceId};
use crate::passport::{
    sha256, source_set_digest, unique_sources, ActivePointer, PopulationRecord, RepresentationRef,
    VectorPassport, ACTIVE_SCHEMA, EXACT_FORMAT, PASSPORT_FORMAT, PASSPORT_SCHEMA,
    POPULATION_FORMAT, POPULATION_SCHEMA, QUANTIZED_FORMAT,
};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum ValidityState {
    Current,
    Stale,
    Unavailable,
    Invalid,
}

impl ValidityState {
    fn rank(self) -> u8 {
        match self {
            Self::Current => 0,
            Self::Stale => 1,
            Self::Unavailable => 2,
            Self::Invalid => 3,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Current => "CURRENT",
            Self::Stale => "STALE",
            Self::Unavailable => "UNAVAILABLE",
            Self::Invalid => "INVALID",
        }
    }
}

#[derive(Clone, Debug, Serialize)]
pub struct Inspection {
    pub generation: RevisionRef,
    pub state: ValidityState,
    pub reasons: Vec<String>,
    pub rows: usize,
    pub sources_checked: usize,
    /// The generation the active pointer currently selects in this space, when it could be read.
    pub active_generation: Option<RevisionRef>,
    /// Verified passport, present for CURRENT and STALE states.
    #[serde(skip)]
    pub passport: Option<VectorPassport>,
}

struct Verdict {
    state: ValidityState,
    reasons: Vec<String>,
}

impl Verdict {
    fn new() -> Self {
        Self {
            state: ValidityState::Current,
            reasons: Vec::new(),
        }
    }

    fn escalate(&mut self, state: ValidityState, reason: impl Into<String>) {
        if state.rank() > self.state.rank() {
            self.state = state;
        }
        self.reasons.push(reason.into());
    }
}

fn early(generation: &RevisionRef, state: ValidityState, reason: impl Into<String>) -> Inspection {
    Inspection {
        generation: generation.clone(),
        state,
        reasons: vec![reason.into()],
        rows: 0,
        sources_checked: 0,
        active_generation: None,
        passport: None,
    }
}

fn is_missing(error: &DatabaseError) -> bool {
    matches!(
        error,
        DatabaseError::RevisionNotFound { .. } | DatabaseError::ResourceNotFound(_)
    )
}

/// Evaluates durable eligibility of `generation` against the current store.
pub fn inspect(db: &Database, generation: &RevisionRef) -> Result<Inspection> {
    inspect_marked(db, generation, &mut None)
}

/// `inspect`, also recording when metadata and integrity verification finished. Work before the
/// source read-set is metadata and integrity work; work after it is currentness work. The verdict
/// is `inspect`'s in every case. The mark stays unset when an early refusal returns.
pub(crate) fn inspect_marked(
    db: &Database,
    generation: &RevisionRef,
    metadata_done: &mut Option<std::time::Instant>,
) -> Result<Inspection> {
    let revision = match db.get_revision(generation) {
        Ok(revision) => revision,
        Err(error) if is_missing(&error) => {
            return Ok(early(
                generation,
                ValidityState::Unavailable,
                "generation passport revision is unavailable",
            ));
        }
        Err(error) => return Err(error.into()),
    };
    if revision.format_id != PASSPORT_FORMAT || sha256(&revision.payload) != revision.payload_digest
    {
        return Ok(early(
            generation,
            ValidityState::Invalid,
            "passport format or payload digest mismatch",
        ));
    }
    let passport: VectorPassport = match serde_json::from_slice(&revision.payload) {
        Ok(passport) => passport,
        Err(error) => {
            return Ok(early(
                generation,
                ValidityState::Invalid,
                format!("passport decode failed: {error}"),
            ));
        }
    };
    if serde_json::to_vec(&passport)? != revision.payload {
        return Ok(early(
            generation,
            ValidityState::Invalid,
            "passport is not in canonical form",
        ));
    }
    if passport.schema != PASSPORT_SCHEMA || passport.generation != *generation {
        return Ok(early(
            generation,
            ValidityState::Invalid,
            "passport identity or schema mismatch",
        ));
    }
    let space_id = match parse_hex32(&passport.space_id) {
        Ok(bytes) => NumericalSpaceId(bytes),
        Err(_) => {
            return Ok(early(
                generation,
                ValidityState::Invalid,
                "passport space identity is malformed",
            ))
        }
    };
    match passport.space.id() {
        Ok(recomputed) if recomputed == space_id => {}
        _ => {
            return Ok(early(
                generation,
                ValidityState::Invalid,
                "numerical space contract does not match its identity",
            ))
        }
    }
    if let Err(error) = structural_check(&passport) {
        return Ok(early(generation, ValidityState::Invalid, error));
    }

    let mut verdict = Verdict::new();
    let rows = passport.rows;
    let mut result = Inspection {
        generation: generation.clone(),
        state: ValidityState::Current,
        reasons: Vec::new(),
        rows,
        sources_checked: 0,
        active_generation: None,
        passport: None,
    };

    // Generation revision head.
    match db.get_resource(&generation.resource_id)? {
        Some(resource) if resource.current_revision_id == generation.revision_id => {}
        Some(_) => verdict.escalate(
            ValidityState::Stale,
            "generation revision is not the current immutable head",
        ),
        None => verdict.escalate(
            ValidityState::Unavailable,
            "generation resource is unavailable",
        ),
    }

    // Population inventory.
    match db.get_revision(&passport.population) {
        Ok(population_revision) => {
            if population_revision.format_id != POPULATION_FORMAT
                || sha256(&population_revision.payload) != population_revision.payload_digest
                || hex(&population_revision.payload_digest) != passport.population_payload_sha256
            {
                return Ok(early(
                    generation,
                    ValidityState::Invalid,
                    "population payload digest or format mismatch",
                ));
            }
            let population: PopulationRecord =
                match serde_json::from_slice(&population_revision.payload) {
                    Ok(population) => population,
                    Err(error) => {
                        return Ok(early(
                            generation,
                            ValidityState::Invalid,
                            format!("population decode failed: {error}"),
                        ));
                    }
                };
            if population.schema != POPULATION_SCHEMA
                || population.space_id != passport.space_id
                || population.entries != passport.entries
            {
                return Ok(early(
                    generation,
                    ValidityState::Invalid,
                    "population inventory differs from the passport",
                ));
            }
        }
        Err(error) if is_missing(&error) => {
            verdict.escalate(
                ValidityState::Unavailable,
                "population revision is unavailable",
            );
        }
        Err(error) => return Err(error.into()),
    }

    // Representations.
    for (label, reference, expected_format) in representation_refs(&passport) {
        match db.get_revision(&reference.representation) {
            Ok(revision) => {
                if revision.format_id != expected_format
                    || hex(&revision.payload_digest) != reference.payload_sha256
                    || sha256(&revision.payload) != revision.payload_digest
                {
                    return Ok(early(
                        generation,
                        ValidityState::Invalid,
                        format!("{label} representation digest or format mismatch"),
                    ));
                }
            }
            Err(error) if is_missing(&error) => {
                verdict.escalate(
                    ValidityState::Unavailable,
                    format!("{label} representation is unavailable"),
                );
            }
            Err(error) => return Err(error.into()),
        }
    }

    *metadata_done = Some(std::time::Instant::now());

    // Consumed source revisions: each must still be the resource head and keep its digest.
    let mut checked = 0_usize;
    for source in unique_sources(&passport.entries) {
        let expected_digest = passport
            .entries
            .iter()
            .find(|entry| entry.source == source)
            .map(|entry| entry.source_payload_sha256.clone())
            .unwrap_or_default();
        match db.get_resource(&source.resource_id)? {
            None => verdict.escalate(
                ValidityState::Unavailable,
                format!("source resource {} is unavailable", source.resource_id),
            ),
            Some(head) if head.current_revision_id != source.revision_id => verdict.escalate(
                ValidityState::Stale,
                format!(
                    "source revision {}/{} was replaced",
                    source.resource_id, source.revision_id
                ),
            ),
            Some(_) => {
                let revision = db.get_revision(&source)?;
                if hex(&revision.payload_digest) != expected_digest {
                    return Ok(early(
                        generation,
                        ValidityState::Invalid,
                        "source payload digest differs from the passport",
                    ));
                }
            }
        }
        checked += 1;
    }
    result.sources_checked = checked;

    // Active pointer for the numerical space.
    let space_resource = active_resource(&space_id);
    match db.get_resource(&space_resource)? {
        None => verdict.escalate(
            ValidityState::Stale,
            "no generation is active for this numerical space",
        ),
        Some(head) => {
            let pointer_ref =
                RevisionRef::new(space_resource.clone(), head.current_revision_id.clone());
            let pointer_revision = db.get_revision(&pointer_ref)?;
            let pointer: ActivePointer = match serde_json::from_slice(&pointer_revision.payload) {
                Ok(pointer) => pointer,
                Err(error) => {
                    return Ok(early(
                        generation,
                        ValidityState::Invalid,
                        format!("active pointer decode failed: {error}"),
                    ));
                }
            };
            if pointer.schema != ACTIVE_SCHEMA || pointer.space_id != passport.space_id {
                return Ok(early(
                    generation,
                    ValidityState::Invalid,
                    "active pointer identity mismatch",
                ));
            }
            result.active_generation = pointer.generation.clone();
            match pointer.generation {
                Some(active) if active == *generation => {}
                Some(_) => verdict.escalate(
                    ValidityState::Stale,
                    "another generation is the active pointer target",
                ),
                None => {
                    verdict.escalate(ValidityState::Stale, "the numerical space has been retired")
                }
            }
        }
    }

    result.state = verdict.state;
    result.reasons = verdict.reasons;
    if matches!(verdict.state, ValidityState::Current | ValidityState::Stale) {
        result.passport = Some(passport);
    }
    Ok(result)
}

fn representation_refs(
    passport: &VectorPassport,
) -> Vec<(&'static str, &RepresentationRef, &'static str)> {
    let mut refs = vec![("quantized", &passport.quantized, QUANTIZED_FORMAT)];
    if let Some(exact) = &passport.exact {
        refs.push(("exact", exact, EXACT_FORMAT));
    }
    refs
}

/// Structural checks that do not touch the store, so they cannot be affected by later writes.
fn structural_check(passport: &VectorPassport) -> std::result::Result<(), String> {
    admission::validate_dimension(passport.dimension).map_err(|error| error.to_string())?;
    admission::validate_bits(passport.bits).map_err(|error| error.to_string())?;
    if passport.rows == 0 || passport.rows > admission::MAX_OCCURRENCES {
        return Err("passport row count is outside the envelope".into());
    }
    if passport.entries.len() != passport.rows {
        return Err("passport entry count differs from its row count".into());
    }
    for (index, entry) in passport.entries.iter().enumerate() {
        if entry.ordinal as usize != index {
            return Err("passport ordinals are not dense and ordered".into());
        }
        if entry.start >= entry.end {
            return Err("passport contains an empty or reversed interval".into());
        }
    }
    let exact_expected = passport.retention == crate::passport::RETENTION_EXACT_BACKED;
    if exact_expected != passport.exact.is_some() {
        return Err("retention class disagrees with exact representation presence".into());
    }
    if passport.source_heads != unique_sources(&passport.entries) {
        return Err("passport source heads differ from its occurrence sources".into());
    }
    if hex(&source_set_digest(&passport.entries)).is_empty() {
        return Err("source set digest is empty".into());
    }
    Ok(())
}
