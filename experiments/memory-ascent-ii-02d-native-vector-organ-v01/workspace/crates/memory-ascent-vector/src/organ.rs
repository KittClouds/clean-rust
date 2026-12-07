//! Runtime residency and numerical acquisition.
//!
//! Residency is separate from durable eligibility. At most one generation is activated per organ
//! instance. Activation verifies the representation against its passport before swapping the handle,
//! so a failed activation never leaves a partially initialized handle or destroys the previous
//! one. Release drops executable state and deletes nothing from the store.

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::time::Instant;

use memory_ascent_bc1::{Database, DatabaseError, RevisionRef};
use phoenix_turboquant_owned::{
    exact_rerank_candidates_into, ExactSearchScratch, SearchHit, SearchKernel, SearchScratch,
    VerifiedQuantizedIndex,
};
use serde::{Deserialize, Serialize};

use crate::acquire::{
    AcquisitionHit, AcquisitionMode, AcquisitionRequest, AcquisitionResponse, Completeness,
    CurrentnessSnapshot, INTEGRITY_SCOPE, METRIC, SCORE_DIRECTION,
};
use crate::admission;
use crate::build::{authority_from_passport, quantized_authority};
use crate::error::{OrganError, Result};
use crate::exact;
use crate::identity::{hex, parse_hex32, ActivationId, NumericalSpaceId};
use crate::inspect::{inspect, inspect_marked, Inspection, ValidityState};
use crate::passport::{sha256, PassportEntry, VectorPassport};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Profile {
    /// Packed PHXTQ001 codes only. Approximate acquisition only.
    Compact,
    /// Packed codes plus the dense verified PHXEM001 slab. Enables shortlist exact refinement.
    Refined,
}

impl Profile {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Compact => "compact",
            Self::Refined => "refined",
        }
    }
}

/// Whether a stale generation may be read. Historical reads are always explicit.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ReadPolicy {
    RequireCurrent,
    AllowHistorical,
}

struct ActiveGeneration {
    generation: RevisionRef,
    space_id: NumericalSpaceId,
    passport: VectorPassport,
    profile: Profile,
    historical: bool,
    activation: ActivationId,
    index: VerifiedQuantizedIndex,
    exact: Option<Vec<f32>>,
    subject_ids: Vec<u64>,
    estimated_bytes: u64,
}

#[derive(Clone, Debug, Serialize)]
pub struct ActivationReport {
    pub activation: u64,
    pub generation: RevisionRef,
    pub generation_id: String,
    pub profile: String,
    pub historical: bool,
    pub replaced_previous: bool,
    pub rows: usize,
    pub dimension: u32,
    pub bits: u8,
    pub estimated_bytes: u64,
    pub activation_micros: u64,
    pub residency: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct ReleaseReport {
    pub released: bool,
    pub generation: Option<RevisionRef>,
    pub activation: Option<u64>,
    pub estimated_bytes_released: u64,
    /// Always false: release changes executable state only, never the store.
    pub database_changed: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct ResolvedOccurrence {
    pub generation: RevisionRef,
    pub ordinal: u32,
    pub occurrence_id: String,
    pub kind: String,
    pub source: RevisionRef,
    pub start: u64,
    pub end: u64,
    /// The stored interval only. The whole source payload is never returned.
    pub evidence: String,
    pub evidence_sha256: String,
    pub currentness: ValidityState,
}

#[derive(Clone, Debug, Serialize)]
pub struct ActiveSummary {
    pub generation: RevisionRef,
    pub generation_id: String,
    pub space_id: String,
    pub profile: String,
    pub historical: bool,
    pub activation: u64,
    pub rows: usize,
    pub dimension: u32,
    pub bits: u8,
    pub exact_backing_present: bool,
    pub exact_backing_resident: bool,
    pub estimated_bytes: u64,
}

#[derive(Clone, Debug, Serialize)]
pub struct Envelope {
    pub max_occurrences: usize,
    pub min_dimension: u32,
    pub max_dimension: u32,
    pub dimension_multiple: u32,
    pub allowed_bits: Vec<u8>,
    pub max_top_k: usize,
    pub max_shortlist_depth: usize,
    pub activation_budget_bytes: u64,
    pub norm_squared_tolerance: f32,
}

#[derive(Clone, Debug, Serialize)]
pub struct OrganDescription {
    pub organ: String,
    pub contract: String,
    pub residency: String,
    pub active: Option<ActiveSummary>,
    pub envelope: Envelope,
    pub supported_modes: Vec<String>,
    pub supported_profiles: Vec<String>,
    pub metric: String,
    pub score_direction: String,
    pub integrity_scope: String,
    pub database_path: String,
}

pub struct NativeVectorOrgan {
    db: Database,
    path: PathBuf,
    active: Option<ActiveGeneration>,
    activations: u64,
}

/// Where one acquisition spent its time, in nanoseconds. These are timings of one call on the host
/// that ran it. They are not part of the answer and carry no authority.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, Serialize)]
pub struct AcquisitionPhases {
    /// The whole call, from admission to the finished response.
    pub total_ns: u64,
    /// Passport, population and representation reads with their digest and format checks.
    pub metadata_integrity_ns: u64,
    /// Source read-set, active pointer and the verdict that follows them.
    pub currentness_read_set_ns: u64,
    /// The approximate scan, or the shortlist scan in refined mode.
    pub search_ns: u64,
    /// Exact f32 rescoring of the shortlist. Zero for approximate acquisition.
    pub refinement_ns: u64,
    /// Everything else: permission filtering, hit construction and response assembly.
    pub permission_result_ns: u64,
}

fn nanos(duration: std::time::Duration) -> u64 {
    u64::try_from(duration.as_nanos()).unwrap_or(u64::MAX)
}

impl NativeVectorOrgan {
    /// Opens the authoritative SQLite store. Opening activates nothing.
    pub fn open(path: impl AsRef<Path>) -> Result<Self> {
        let path = path.as_ref().to_path_buf();
        let db = Database::open(&path)?;
        Ok(Self {
            db,
            path,
            active: None,
            activations: 0,
        })
    }

    pub fn database(&self) -> &Database {
        &self.db
    }

    pub fn database_mut(&mut self) -> &mut Database {
        &mut self.db
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    pub fn active_generation(&self) -> Option<&RevisionRef> {
        self.active.as_ref().map(|active| &active.generation)
    }

    pub fn describe(&self) -> OrganDescription {
        OrganDescription {
            organ: "memory-ascent-vector".into(),
            contract: "II-02D First Breath native numerical acquisition organ v01".into(),
            residency: if self.active.is_some() {
                "activated"
            } else {
                "dormant"
            }
            .into(),
            active: self.active.as_ref().map(|active| ActiveSummary {
                generation: active.generation.clone(),
                generation_id: active.passport.generation_id.clone(),
                space_id: active.passport.space_id.clone(),
                profile: active.profile.as_str().into(),
                historical: active.historical,
                activation: active.activation.0,
                rows: active.passport.rows,
                dimension: active.passport.dimension,
                bits: active.passport.bits,
                exact_backing_present: active.passport.exact.is_some(),
                exact_backing_resident: active.exact.is_some(),
                estimated_bytes: active.estimated_bytes,
            }),
            envelope: Envelope {
                max_occurrences: admission::MAX_OCCURRENCES,
                min_dimension: admission::MIN_DIMENSION,
                max_dimension: admission::MAX_DIMENSION,
                dimension_multiple: admission::DIMENSION_MULTIPLE,
                allowed_bits: admission::ALLOWED_BITS.to_vec(),
                max_top_k: admission::MAX_TOP_K,
                max_shortlist_depth: admission::MAX_SHORTLIST_DEPTH,
                activation_budget_bytes: admission::ACTIVATION_BUDGET_BYTES,
                norm_squared_tolerance: admission::NORM_SQUARED_TOLERANCE,
            },
            supported_modes: vec!["approximate".into(), "shortlist_exact_refined".into()],
            supported_profiles: vec!["compact".into(), "refined".into()],
            metric: METRIC.into(),
            score_direction: SCORE_DIRECTION.into(),
            integrity_scope: INTEGRITY_SCOPE.into(),
            database_path: self.path.display().to_string(),
        }
    }

    /// Durable eligibility of a generation, evaluated now.
    pub fn inspect(&self, generation: &RevisionRef) -> Result<Inspection> {
        inspect(&self.db, generation)
    }

    /// Activates a generation. The previous activation is replaced only after the new one verifies.
    pub fn activate(
        &mut self,
        generation: &RevisionRef,
        profile: Profile,
        policy: ReadPolicy,
    ) -> Result<ActivationReport> {
        let started = Instant::now();
        let inspection = inspect(&self.db, generation)?;
        let historical = match inspection.state {
            ValidityState::Current => false,
            ValidityState::Stale if policy == ReadPolicy::AllowHistorical => true,
            state => {
                return Err(OrganError::NotReadable(format!(
                    "{} ({})",
                    state.as_str(),
                    inspection.reasons.join("; ")
                )));
            }
        };
        let passport = inspection
            .passport
            .clone()
            .ok_or_else(|| OrganError::NotReadable("no verified passport is available".into()))?;
        let refined = profile == Profile::Refined;
        if refined && passport.exact.is_none() {
            return Err(OrganError::ExactBackingUnavailable(
                passport.generation_id.clone(),
            ));
        }
        let estimated_bytes = admission::estimate_activation_bytes(
            passport.rows,
            passport.dimension,
            passport.bits,
            refined,
        )?;

        let fields = authority_from_passport(&passport)?;
        let quantized = self.db.get_revision(&passport.quantized.representation)?;
        if sha256(&quantized.payload) != quantized.payload_digest
            || hex(&quantized.payload_digest) != passport.quantized.payload_sha256
        {
            return Err(OrganError::BindingMismatch(
                "PHXTQ001 payload differs from its passport digest".into(),
            ));
        }
        let index = VerifiedQuantizedIndex::open_owned_bytes(
            &quantized.payload,
            Some(quantized_authority(&fields)),
        )
        .map_err(|error| {
            OrganError::BindingMismatch(format!("PHXTQ001 verification failed: {error}"))
        })?;
        if index.len() != passport.rows
            || index.dimension() != passport.dimension as usize
            || index.bits() != passport.bits
        {
            return Err(OrganError::BindingMismatch(
                "PHXTQ001 shape differs from the passport".into(),
            ));
        }

        let exact_values = match (&passport.exact, refined) {
            (Some(reference), true) => {
                let revision = self.db.get_revision(&reference.representation)?;
                if sha256(&revision.payload) != revision.payload_digest
                    || hex(&revision.payload_digest) != reference.payload_sha256
                {
                    return Err(OrganError::BindingMismatch(
                        "PHXEM001 payload differs from its passport digest".into(),
                    ));
                }
                let (_header, values) = exact::parse_exact_payload(
                    &revision.payload,
                    passport.rows,
                    passport.dimension,
                )
                .map_err(|error| OrganError::BindingMismatch(error.to_string()))?;
                if hex(&sha256(bytemuck::cast_slice(&values))) != passport.vector_values_sha256 {
                    return Err(OrganError::BindingMismatch(
                        "exact slab differs from the passport vector digest".into(),
                    ));
                }
                Some(values)
            }
            _ => None,
        };

        let space_id = NumericalSpaceId(parse_hex32(&passport.space_id)?);
        let report = ActivationReport {
            activation: self.activations + 1,
            generation: generation.clone(),
            generation_id: passport.generation_id.clone(),
            profile: profile.as_str().into(),
            historical,
            replaced_previous: self.active.is_some(),
            rows: passport.rows,
            dimension: passport.dimension,
            bits: passport.bits,
            estimated_bytes,
            activation_micros: u64::try_from(started.elapsed().as_micros()).unwrap_or(u64::MAX),
            residency: "activated".into(),
        };
        self.activations += 1;
        let subject_ids: Vec<u64> = (1..=passport.rows as u64).collect();
        self.active = Some(ActiveGeneration {
            generation: generation.clone(),
            space_id,
            passport,
            profile,
            historical,
            activation: ActivationId(self.activations),
            index,
            exact: exact_values,
            subject_ids,
            estimated_bytes,
        });
        Ok(report)
    }

    /// Returns the activated generation to dormancy. The store is unchanged.
    pub fn release(&mut self) -> ReleaseReport {
        match self.active.take() {
            Some(active) => ReleaseReport {
                released: true,
                generation: Some(active.generation),
                activation: Some(active.activation.0),
                estimated_bytes_released: active.estimated_bytes,
                database_changed: false,
            },
            None => ReleaseReport {
                released: false,
                generation: None,
                activation: None,
                estimated_bytes_released: 0,
                database_changed: false,
            },
        }
    }

    /// Numerical acquisition against the activated generation.
    pub fn acquire(&self, request: &AcquisitionRequest) -> Result<AcquisitionResponse> {
        self.acquire_measured(request).map(|(response, _)| response)
    }

    /// `acquire` with phase timings. It runs the same code path, so the response is the same
    /// answer; the phases only add clock reads around the stages of that path.
    pub fn acquire_measured(
        &self,
        request: &AcquisitionRequest,
    ) -> Result<(AcquisitionResponse, AcquisitionPhases)> {
        let started = Instant::now();
        let active = self.active.as_ref().ok_or(OrganError::NotActivated)?;
        if request.space != active.space_id {
            return Err(OrganError::IncompatibleSpace(
                "the query names a different numerical space than the activated generation".into(),
            ));
        }
        admission::validate_top_k(request.top_k)?;
        let passport = &active.passport;
        let dimension = passport.dimension as usize;
        admission::validate_query(passport.dimension, &request.query)?;
        let rows = passport.rows;
        match request.mode {
            AcquisitionMode::Approximate => {}
            AcquisitionMode::ShortlistExactRefined { depth } => {
                if active.profile != Profile::Refined {
                    return Err(OrganError::RefinementNotActivated(
                        active.profile.as_str().into(),
                    ));
                }
                admission::validate_depth(depth, request.top_k, rows)?;
            }
        }

        // Currentness is rechecked on every acquisition. A warm activation is not a certificate.
        let inspection_started = Instant::now();
        let mut metadata_done = None;
        let inspection = inspect_marked(&self.db, &active.generation, &mut metadata_done)?;
        let inspected = Instant::now();
        let historical_read = match inspection.state {
            ValidityState::Current => false,
            ValidityState::Stale if request.policy == ReadPolicy::AllowHistorical => true,
            state => {
                return Err(OrganError::NotReadable(format!(
                    "{} ({})",
                    state.as_str(),
                    inspection.reasons.join("; ")
                )));
            }
        };
        let currentness = CurrentnessSnapshot {
            state: inspection.state,
            reasons: inspection.reasons.clone(),
            active_generation: inspection.active_generation.clone(),
            sources_checked: inspection.sources_checked,
        };

        // Each acquisition mode assigns the search timing exactly once; refinement is zero unless it runs.
        let search_ns: u64;
        let mut refinement_ns = 0_u64;
        let filtered = !request.denied_sources.is_empty();
        let mut limitations = Vec::new();
        let (completeness, selected, score_source, engine_kernel) = match request.mode {
            AcquisitionMode::Approximate => {
                // With a permission filter, scan the full population so the authorized top-k is
                // complete under approximate scores. Without one, search directly to top_k.
                let search_k = if filtered { rows } else { request.top_k };
                let mut scratch = SearchScratch::new(dimension, search_k);
                let mut output = Vec::with_capacity(search_k);
                let search_started = Instant::now();
                let kernel = active.index.search_into(
                    &request.query,
                    search_k,
                    SearchKernel::Auto,
                    &mut scratch,
                    &mut output,
                )?;
                search_ns = nanos(search_started.elapsed());
                let mut kept = Vec::with_capacity(request.top_k);
                for hit in output {
                    let entry = entry_for(passport, &hit)?;
                    if request.denied_sources.contains(&entry.source) {
                        continue;
                    }
                    kept.push(hit);
                    if kept.len() == request.top_k {
                        break;
                    }
                }
                let completeness = if filtered {
                    limitations.push(
                        "approximate scores over a full scan, restricted to the authorized population; complete under approximate scores"
                            .into(),
                    );
                    Completeness::ApproximateAuthorizedPopulation
                } else {
                    limitations.push(
                        "approximate packed-representation scores; no exact nearest-neighbor guarantee is claimed"
                            .into(),
                    );
                    Completeness::ApproximateFullPopulation
                };
                (
                    completeness,
                    kept,
                    "approximate_packed_score",
                    format!("{kernel:?}"),
                )
            }
            AcquisitionMode::ShortlistExactRefined { depth } => {
                let exact_values = active.exact.as_deref().ok_or_else(|| {
                    OrganError::ExactBackingUnavailable(passport.generation_id.clone())
                })?;
                let mut scratch = SearchScratch::new(dimension, depth);
                let mut candidates = Vec::with_capacity(depth);
                let search_started = Instant::now();
                let kernel = active.index.search_into(
                    &request.query,
                    depth,
                    SearchKernel::Auto,
                    &mut scratch,
                    &mut candidates,
                )?;
                search_ns = nanos(search_started.elapsed());
                if filtered {
                    // Filtering happens before rescoring, so unauthorized scores are never computed.
                    let mut denied_rows = Vec::new();
                    for hit in &candidates {
                        let entry = entry_for(passport, hit)?;
                        if request.denied_sources.contains(&entry.source) {
                            denied_rows.push(hit.row);
                        }
                    }
                    candidates.retain(|hit| !denied_rows.contains(&hit.row));
                }
                let mut exact_scratch = ExactSearchScratch::new(request.top_k);
                let mut output = Vec::with_capacity(request.top_k);
                let refinement_started = Instant::now();
                exact_rerank_candidates_into(
                    exact_values,
                    &active.subject_ids,
                    dimension,
                    &request.query,
                    &candidates,
                    request.top_k,
                    &mut exact_scratch,
                    &mut output,
                )?;
                refinement_ns = nanos(refinement_started.elapsed());
                let completeness = if filtered {
                    limitations.push(
                        "the permission filter was applied after the global shortlist; this is not a complete authorized top-k"
                            .into(),
                    );
                    Completeness::RefinedAuthorizedShortlist { depth }
                } else {
                    limitations.push(
                        "exact scores were computed only for the approximate shortlist; globally exact membership is not established"
                            .into(),
                    );
                    Completeness::RefinedGlobalShortlist { depth }
                };
                let mut selected = Vec::with_capacity(output.len());
                for hit in output {
                    entry_for(passport, &hit)?;
                    selected.push(hit);
                }
                (
                    completeness,
                    selected,
                    "exact_f32_score",
                    format!("{kernel:?}"),
                )
            }
        };
        if selected.len() < request.top_k {
            limitations.push(format!(
                "returned {} of requested {} after authorization and shortlist limits",
                selected.len(),
                request.top_k
            ));
        }

        let mut hits = Vec::with_capacity(selected.len());
        for (index, hit) in selected.iter().enumerate() {
            let entry = entry_for(passport, hit)?;
            hits.push(AcquisitionHit {
                rank: index + 1,
                occurrence_id: entry.occurrence_id.clone(),
                ordinal: entry.ordinal,
                source: entry.source.clone(),
                start: entry.start,
                end: entry.end,
                score: hit.score,
                score_bits: hit.score.to_bits(),
            });
        }

        limitations.push(format!("numerical engine kernel executed: {engine_kernel}"));
        let finished = Instant::now();
        let split = metadata_done.unwrap_or(inspected);
        let total_ns = nanos(finished.duration_since(started));
        let metadata_integrity_ns = nanos(split.duration_since(inspection_started));
        let currentness_read_set_ns = nanos(inspected.duration_since(split));
        let accounted = metadata_integrity_ns
            .saturating_add(currentness_read_set_ns)
            .saturating_add(search_ns)
            .saturating_add(refinement_ns);
        let phases = AcquisitionPhases {
            total_ns,
            metadata_integrity_ns,
            currentness_read_set_ns,
            search_ns,
            refinement_ns,
            permission_result_ns: total_ns.saturating_sub(accounted),
        };
        Ok((
            AcquisitionResponse {
                generation: active.generation.clone(),
                generation_id: passport.generation_id.clone(),
                space_id: passport.space_id.clone(),
                representation_id: passport.quantized.representation_id.clone(),
                activation_id: active.activation.0,
                profile: active.profile.as_str().into(),
                historical_read,
                requested_mode: request.mode,
                executed_mode: request.mode,
                requested_top_k: request.top_k,
                returned: hits.len(),
                completeness,
                metric: METRIC.into(),
                score_direction: SCORE_DIRECTION.into(),
                score_source: score_source.into(),
                integrity_scope: INTEGRITY_SCOPE.into(),
                currentness,
                hits,
                limitations,
            },
            phases,
        ))
    }

    /// Source correspondence for one occurrence. Denial is enforced here as well as in acquisition.
    pub fn resolve(
        &self,
        generation: &RevisionRef,
        ordinal: u32,
        policy: ReadPolicy,
        denied: &HashSet<RevisionRef>,
    ) -> Result<ResolvedOccurrence> {
        let inspection = inspect(&self.db, generation)?;
        match inspection.state {
            ValidityState::Current => {}
            ValidityState::Stale if policy == ReadPolicy::AllowHistorical => {}
            state => {
                return Err(OrganError::NotReadable(format!(
                    "{} ({})",
                    state.as_str(),
                    inspection.reasons.join("; ")
                )));
            }
        }
        let passport = inspection
            .passport
            .as_ref()
            .ok_or_else(|| OrganError::NotReadable("no verified passport is available".into()))?;
        let entry = passport
            .entries
            .get(ordinal as usize)
            .filter(|entry| entry.ordinal == ordinal)
            .ok_or(OrganError::OrdinalNotFound(ordinal))?;
        if denied.contains(&entry.source) {
            return Err(OrganError::PermissionDenied);
        }
        let source = self
            .db
            .get_revision(&entry.source)
            .map_err(|error| match error {
                DatabaseError::RevisionNotFound { .. } | DatabaseError::ResourceNotFound(_) => {
                    OrganError::SourceUnavailable(format!(
                        "{}/{}",
                        entry.source.resource_id, entry.source.revision_id
                    ))
                }
                other => OrganError::Database(other),
            })?;
        if sha256(&source.payload) != source.payload_digest
            || hex(&source.payload_digest) != entry.source_payload_sha256
        {
            return Err(OrganError::Integrity(
                "source payload differs from the passport digest".into(),
            ));
        }
        let start = usize::try_from(entry.start)
            .map_err(|_| OrganError::Integrity("interval start overflows".into()))?;
        let end = usize::try_from(entry.end)
            .map_err(|_| OrganError::Integrity("interval end overflows".into()))?;
        let bytes = source.payload.get(start..end).ok_or_else(|| {
            OrganError::Integrity("interval is outside the stored payload".into())
        })?;
        let evidence = std::str::from_utf8(bytes)
            .map_err(|_| OrganError::Integrity("interval is not valid UTF-8".into()))?
            .to_owned();
        Ok(ResolvedOccurrence {
            generation: generation.clone(),
            ordinal,
            occurrence_id: entry.occurrence_id.clone(),
            kind: entry.kind.clone(),
            source: entry.source.clone(),
            start: entry.start,
            end: entry.end,
            evidence,
            evidence_sha256: hex(&sha256(bytes)),
            currentness: inspection.state,
        })
    }
}

/// Maps an engine hit to its passport entry, checking the generation-local identity.
fn entry_for<'a>(passport: &'a VectorPassport, hit: &SearchHit) -> Result<&'a PassportEntry> {
    let entry = passport.entries.get(hit.row).ok_or_else(|| {
        OrganError::Integrity(format!("engine row {} is outside the passport", hit.row))
    })?;
    if hit.subject_id != hit.row as u64 + 1 {
        return Err(OrganError::Integrity(
            "engine subject identity differs from the generation-local row".into(),
        ));
    }
    Ok(entry)
}
