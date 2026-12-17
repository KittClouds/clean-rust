//! CF-03 & CF-07: Native Cooperative Circuits I-VI and Four Measurement Ledgers
//! (`Evidence`, `Computational`, `Integrity`, `Resource`) (`PH-05` sec 17-22, 47).

use crate::env::{resolve_verified_interval_authorized, ConfluenceEnvironment};
use crate::numerical_bridge::{NumericalAcquireOutput, NumericalWorkerSession};
use crate::types::{
    relate_coordinates, CandidateSuperset, ComposedEvidenceItem, ConfluenceWitness, DerivationStep,
    DiscoveryVirusLane, MechanismOutcome, OrganId, RankedHint, RestrictionSoundness,
};
use dragonfly_alex::ScopeKey;
use genesis_graph::TraversalBudget;
use genesis_types::PinnedQueryEnvironment;
use memory_ascent_bc1::{Database as Bc102Database, RevisionRef as Bc102RevisionRef};
use memory_ascent_bc1_03::RevisionRef;
use memory_ascent_graph::{walk, LexicalLayer, MaProvider, Universe};
use pharos_lexicon::{
    acquire_conserved_in_source, acquire_conserved_three_eyes_in_source,
    occurrences_for_identities, AcquisitionBudget, Bc1SourceProvider, CanonicalResolution,
    ConservationError, CooperationPolicy, EphemeralOccurrenceCache, IdentityAuthority, IdentityRef,
    LexicalGeneration, MultiSourceBudget, PermissionCheckStage, PharosLexicon, PopulationMode,
    ReadPolicy, ReverseInterpretation, SourceAccessContext, SourceProvider,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct EvidenceLedger {
    pub witness_count: usize,
    pub unique_revisions: usize,
    pub observed_identities: usize,
    pub canonical_identities: usize,
    pub ranked_hints: usize,
    pub composed_items: usize,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct ComputationalLedger {
    pub organ_invocations: BTreeMap<String, usize>,
    pub repeated_invocations_avoided: usize,
    pub source_reads: usize,
    pub source_bytes_read: usize,
    pub graph_edges_examined: u64,
    pub numerical_acquisitions: usize,
    pub worker_roundtrip_ns: u64,
    pub end_to_end_ns: u64,
}

impl ComputationalLedger {
    pub fn record_organ(&mut self, organ: OrganId) {
        let key = format!("{organ:?}");
        *self.organ_invocations.entry(key).or_insert(0) += 1;
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct IntegrityLedger {
    pub currentness_checks: usize,
    pub permission_checks: usize,
    pub permission_denials: usize,
    pub proposed_relations_blocked: usize,
    pub stale_or_unavailable_refusals: usize,
    pub digest_agreements_verified: usize,
    pub incomplete_executions: usize,
    pub genesis_pin_checks: usize,
    pub graph_pin_checks: usize,
    pub numerical_pin_checks: usize,
    pub final_read_set_checks: usize,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct ResourceLedger {
    pub cache_hits: u64,
    pub cache_misses: u64,
    pub cache_invalidations: u64,
    pub cache_estimated_bytes: usize,
    pub discovery_virus_lane: DiscoveryVirusLane,
}

/// Shared runtime ledgers & optional PH-04 bounded ephemeral reverse cache (`PH-05` sec 36, 47).
pub struct ConfluenceContext<'a> {
    pub env: &'a ConfluenceEnvironment,
    pub lexicon: &'a PharosLexicon,
    pub generation: &'a LexicalGeneration,
    pub provider: &'a Bc1SourceProvider<'a>,
    pub bc1_02_db: &'a Bc102Database,
    pub universe: &'a Universe,
    pub authorities: Vec<&'a dyn IdentityAuthority>,
    pub access: &'a dyn SourceAccessContext,
    pub cache: EphemeralOccurrenceCache,
    pub evidence_ledger: EvidenceLedger,
    pub comp_ledger: ComputationalLedger,
    pub integrity_ledger: IntegrityLedger,
    pub resource_ledger: ResourceLedger,
    pub genesis_used_in_run: bool,
    pub last_graph_env: Option<PinnedQueryEnvironment>,
    pub last_numerical_live: Option<(String, String, Option<String>, Option<String>)>,
}

impl<'a> ConfluenceContext<'a> {
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        env: &'a ConfluenceEnvironment,
        lexicon: &'a PharosLexicon,
        generation: &'a LexicalGeneration,
        provider: &'a Bc1SourceProvider<'a>,
        bc1_02_db: &'a Bc102Database,
        universe: &'a Universe,
        authorities: &[&'a dyn IdentityAuthority],
        access: &'a dyn SourceAccessContext,
        cache_entries: usize,
        cache_bytes: usize,
    ) -> Self {
        Self {
            env,
            lexicon,
            generation,
            provider,
            bc1_02_db,
            universe,
            authorities: authorities.to_vec(),
            access,
            cache: EphemeralOccurrenceCache::new(cache_entries, cache_bytes),
            evidence_ledger: EvidenceLedger::default(),
            comp_ledger: ComputationalLedger::default(),
            integrity_ledger: IntegrityLedger::default(),
            resource_ledger: ResourceLedger::default(),
            genesis_used_in_run: false,
            last_graph_env: None,
            last_numerical_live: None,
        }
    }

    pub fn with_cache(mut self, cache: EphemeralOccurrenceCache) -> Self {
        self.cache = cache;
        self
    }

    pub fn into_cache(self) -> EphemeralOccurrenceCache {
        self.cache
    }

    pub fn sync_cache_stats(&mut self) {
        let s = self.cache.stats();
        self.resource_ledger.cache_hits = s.hits;
        self.resource_ledger.cache_misses = s.misses;
        self.resource_ledger.cache_invalidations = s.invalidations;
        self.resource_ledger.cache_estimated_bytes = s.estimated_bytes;
    }

    /// Circuit 0 Direct Fast Path (`PH-05` sec 28): runs direct exact recognition on an
    /// authorized BC1 source without constructing GENESIS, Graph, Numerical, Thompson, or Approx.
    pub fn circuit_direct_exact(
        &mut self,
        reference: &RevisionRef,
        mode: PopulationMode,
        scope: &ScopeKey,
    ) -> Result<(Vec<ConfluenceWitness>, MechanismOutcome), ConservationError> {
        self.comp_ledger.record_organ(OrganId::PharosExact);
        self.integrity_ledger.currentness_checks += 1;
        self.integrity_ledger.permission_checks += 1;
        let acq = match acquire_conserved_in_source(
            self.lexicon,
            self.generation,
            self.provider,
            reference,
            &self.authorities,
            self.access,
            self.env.read_policy,
            mode,
            ReverseInterpretation::ObservedIdentity,
            scope,
            AcquisitionBudget::FROZEN,
        ) {
            Ok(a) => a,
            Err(ConservationError::PermissionDenied {
                stage,
                resource_id,
                reason,
            }) => {
                self.integrity_ledger.permission_denials += 1;
                return Err(ConservationError::PermissionDenied {
                    stage,
                    resource_id,
                    reason,
                });
            }
            Err(ConservationError::NotCurrent(r)) => {
                self.integrity_ledger.stale_or_unavailable_refusals += 1;
                return Err(ConservationError::NotCurrent(r));
            }
            Err(e) => return Err(e),
        };
        self.comp_ledger.source_reads += 1;
        self.comp_ledger.source_bytes_read += acq.source_bytes_read;

        let witnesses: Vec<ConfluenceWitness> = acq
            .occurrences
            .iter()
            .enumerate()
            .map(|(i, occ)| {
                ConfluenceWitness::from_pharos_occurrence(
                    format!(
                        "direct:{}:{}:{i}",
                        reference.resource_id, reference.revision_id
                    ),
                    "direct-exact",
                    None,
                    self.env.read_policy,
                    occ,
                )
            })
            .collect();
        let outcome = if !acq.complete {
            self.integrity_ledger.incomplete_executions += 1;
            MechanismOutcome::Incomplete {
                reason: format!("{:?}", acq.incomplete_reason),
            }
        } else if witnesses.is_empty() {
            MechanismOutcome::CompletedEmpty
        } else {
            MechanismOutcome::CompletedWithEvidence {
                items: witnesses.len(),
            }
        };
        self.evidence_ledger.witness_count += witnesses.len();
        Ok((witnesses, outcome))
    }

    /// Circuit I: GENESIS -> Pharos (`PH-05` sec 17).
    /// GENESIS acquires bounded ranked hints; Confluence filters permission BEFORE reading bytes
    /// and qualifies hits via Pharos (with optional structural/approx Three Eyes policy).
    pub fn circuit_genesis_to_pharos(
        &mut self,
        genesis: &LexicalLayer,
        query: &str,
        limit: usize,
        coop: Option<&CooperationPolicy>,
        scope: &ScopeKey,
    ) -> Result<(Vec<RankedHint>, Vec<ConfluenceWitness>, MechanismOutcome), ConservationError>
    {
        self.genesis_used_in_run = true;
        self.integrity_ledger.genesis_pin_checks += 1;
        if let Err(e) = self
            .env
            .verify_genesis_live_pin(self.universe, self.bc1_02_db)
        {
            self.integrity_ledger.stale_or_unavailable_refusals += 1;
            return Err(e);
        }
        self.comp_ledger.record_organ(OrganId::GenesisLexical);
        let bindings = genesis
            .search(query, limit)
            .map_err(|e| ConservationError::Lexicon(format!("genesis search: {e}")))?;
        let mut hints = Vec::new();
        let mut witnesses = Vec::new();
        let mut incomplete = false;

        for (rank, b) in bindings.into_iter().enumerate() {
            let Some(pin_rev) = self.universe.revision(genesis_types::NodeId(b.doc_id)) else {
                incomplete = true;
                continue;
            };
            let ref_bc103 = RevisionRef::new(
                &pin_rev.reference.resource_id,
                &pin_rev.reference.revision_id,
            );
            self.integrity_ledger.permission_checks += 1;

            // Enforce source access & currentness BEFORE recording hints, reading bytes, or scanning.
            if self
                .env
                .revalidate_resource_currentness(
                    self.lexicon,
                    self.generation,
                    self.provider,
                    &ref_bc103,
                    &self.authorities,
                    self.access,
                    PermissionCheckStage::BeforeRead,
                )
                .is_err()
            {
                self.integrity_ledger.permission_denials += 1;
                incomplete = true;
                continue;
            }

            hints.push(RankedHint {
                organ: OrganId::GenesisLexical,
                resource_id: ref_bc103.resource_id.clone(),
                revision_id: ref_bc103.revision_id.clone(),
                rank,
                score: None,
                soundness: RestrictionSoundness::HeuristicRecruitment,
                exhaustive: false,
            });
            self.evidence_ledger.ranked_hints += 1;

            if let Some(policy) = coop {
                self.comp_ledger.record_organ(OrganId::PharosStructural);
                let (_curr, three) = acquire_conserved_three_eyes_in_source(
                    self.lexicon,
                    self.generation,
                    self.provider,
                    &ref_bc103,
                    &self.authorities,
                    self.access,
                    self.env.read_policy,
                    policy,
                    scope,
                )?;
                self.comp_ledger.source_reads += 1;
                let rev_ver = self.provider.read_verified_revision(&ref_bc103, None)?;
                self.comp_ledger.source_bytes_read += rev_ver.text.len();

                if let Some(ev) = &three.exact {
                    for (i, c) in ev.candidates.iter().enumerate() {
                        let binding = rev_ver.durable_binding_for_interval(c.source_span)?;
                        let preview = resolve_verified_interval_authorized(
                            self.env,
                            self.lexicon,
                            self.generation,
                            self.provider,
                            &binding,
                            &self.authorities,
                            self.access,
                        )?;
                        let mut amap = BTreeMap::new();
                        for &a in &self.authorities {
                            amap.insert(a.instance().id.clone(), a);
                        }
                        let cres = self
                            .lexicon
                            .resolve_canonical_identity(&c.identity, 16, &amap);
                        let canonical_identity = match &cres {
                            CanonicalResolution::Resolved { canonical, .. } => {
                                Some(canonical.clone())
                            }
                            _ => None,
                        };
                        witnesses.push(ConfluenceWitness {
                            witness_id: format!(
                                "c1-ex:{}:{}:{i}",
                                ref_bc103.resource_id, ref_bc103.revision_id
                            ),
                            supplied_by: OrganId::PharosExact,
                            source_binding: binding,
                            observed_identity: Some(c.identity.clone()),
                            canonical_identity,
                            canonical_status: Some(cres),
                            mechanism_kind: Some(pharos_lexicon::OccurrenceMechanismKind::Exact),
                            structural_rule: None,
                            numerical_score: None,
                            approximate_distance: None,
                            excerpt_preview: Some(preview),
                            provenance: vec![DerivationStep {
                                organ: OrganId::PharosExact,
                                circuit_label: "circuit-1-genesis-to-pharos".into(),
                                recruited_by: Some(OrganId::GenesisLexical),
                                source_binding: None,
                                authority_revision: self
                                    .lexicon
                                    .authority_revision(&c.identity.authority),
                                read_policy: self.env.read_policy,
                                complete: ev.is_complete(),
                                note: "qualified GENESIS hint via Pharos".into(),
                            }],
                        });
                    }
                }
                if let Some(st) = &three.structural {
                    for (i, w) in st.witnesses.iter().enumerate() {
                        let binding = rev_ver.durable_binding_for_interval(w.source_span)?;
                        witnesses.push(ConfluenceWitness::from_structural(
                            format!(
                                "c1-st:{}:{}:{i}",
                                ref_bc103.resource_id, ref_bc103.revision_id
                            ),
                            binding,
                            w,
                            self.env.read_policy,
                            Some(OrganId::GenesisLexical),
                        ));
                    }
                }
                for aev in &three.approximate {
                    for cand in &aev.candidates {
                        if let Some(span) = aev.query_source_span {
                            let binding = rev_ver.durable_binding_for_interval(span)?;
                            witnesses.push(ConfluenceWitness {
                                witness_id: format!(
                                    "c1-ap:{}:{}:{}",
                                    ref_bc103.resource_id, ref_bc103.revision_id, cand.key
                                ),
                                supplied_by: OrganId::PharosApproximate,
                                source_binding: binding,
                                observed_identity: cand
                                    .identities
                                    .first()
                                    .map(|(id, _, _)| id.clone()),
                                canonical_identity: None,
                                canonical_status: None,
                                mechanism_kind: Some(
                                    pharos_lexicon::OccurrenceMechanismKind::Approximate,
                                ),
                                structural_rule: None,
                                numerical_score: None,
                                approximate_distance: Some(cand.distance),
                                excerpt_preview: Some(cand.key.clone()),
                                provenance: vec![DerivationStep {
                                    organ: OrganId::PharosApproximate,
                                    circuit_label: "circuit-1-structural-approx".into(),
                                    recruited_by: Some(OrganId::PharosStructural),
                                    source_binding: None,
                                    authority_revision: None,
                                    read_policy: self.env.read_policy,
                                    complete: true,
                                    note: format!("approximate candidate {}", cand.key),
                                }],
                            });
                        }
                    }
                }
            } else {
                let (mut w_vec, _) = self.circuit_direct_exact(
                    &ref_bc103,
                    PopulationMode::SelectedPopulation,
                    scope,
                )?;
                for w in &mut w_vec {
                    w.provenance[0].circuit_label = "circuit-1-genesis-to-pharos".into();
                    w.provenance[0].recruited_by = Some(OrganId::GenesisLexical);
                }
                witnesses.extend(w_vec);
            }
        }

        let outcome = if incomplete {
            self.integrity_ledger.incomplete_executions += 1;
            MechanismOutcome::Incomplete {
                reason: "ranked hint pool excluded denied/stale entries; non-exhaustive top-k"
                    .into(),
            }
        } else if witnesses.is_empty() {
            MechanismOutcome::CompletedEmpty
        } else {
            MechanismOutcome::CompletedWithEvidence {
                items: witnesses.len(),
            }
        };
        Ok((hints, witnesses, outcome))
    }

    /// Circuit II: Pharos -> GENESIS & Batched Reverse (`PH-05` sec 18).
    /// Collects registered labels/aliases without promoting approximate candidates, runs GENESIS
    /// lexical expansion, AND uses PH-04 single-pass batched reverse scan (`occurrences_for_identities`).
    #[allow(clippy::too_many_arguments)]
    pub fn circuit_pharos_to_genesis_and_reverse(
        &mut self,
        genesis: &LexicalLayer,
        requested_identities: &BTreeSet<IdentityRef>,
        query_terms: &[String],
        interpretation: ReverseInterpretation,
        mode: PopulationMode,
        scope: &ScopeKey,
        limit_per_term: usize,
    ) -> Result<
        (
            Vec<RankedHint>,
            CandidateSuperset,
            Vec<ConfluenceWitness>,
            MechanismOutcome,
        ),
        ConservationError,
    > {
        // Run batched single-pass reverse acquisition across authorized source population.
        self.comp_ledger.record_organ(OrganId::PharosReverse);
        let rev_res = occurrences_for_identities(
            self.lexicon,
            self.generation,
            self.provider,
            &self.env.population,
            requested_identities,
            &self.authorities,
            self.access,
            self.env.read_policy,
            mode,
            interpretation,
            scope,
            MultiSourceBudget::FROZEN,
            None,
            Some(&mut self.cache),
        )?;
        self.sync_cache_stats();
        if !rev_res.from_cache {
            self.comp_ledger.source_reads += rev_res.scanned_revisions.len();
            self.comp_ledger.source_bytes_read += rev_res.total_source_bytes_read;
        } else {
            self.comp_ledger.repeated_invocations_avoided += 1;
        }

        let mut candidate_resources = BTreeSet::new();
        let mut witnesses = Vec::new();
        for (i, occ) in rev_res.occurrences.iter().enumerate() {
            candidate_resources.insert(occ.source_binding.resource_id.clone());
            witnesses.push(ConfluenceWitness::from_pharos_occurrence(
                format!(
                    "c2-rev:{}:{}:{i}",
                    occ.source_binding.resource_id, occ.source_binding.revision_id
                ),
                "circuit-2-pharos-reverse",
                Some(OrganId::ConfluenceCoordinator),
                self.env.read_policy,
                occ,
            ));
        }
        let superset = CandidateSuperset {
            organ: OrganId::PharosReverse,
            candidate_resources,
            soundness: RestrictionSoundness::SoundWithinDeclaredObligation,
            prerequisites_digest: self.env.population.population_digest(),
            complete_within_authorized_set: rev_res.complete_within_authorized_population,
        };

        // Expand via GENESIS on explicit query terms derived from registered identity manifestations.
        let mut hints = Vec::new();
        if !query_terms.is_empty() {
            self.genesis_used_in_run = true;
            self.integrity_ledger.genesis_pin_checks += 1;
            if let Err(e) = self
                .env
                .verify_genesis_live_pin(self.universe, self.bc1_02_db)
            {
                self.integrity_ledger.stale_or_unavailable_refusals += 1;
                return Err(e);
            }
            self.comp_ledger.record_organ(OrganId::GenesisLexical);
            for term in query_terms {
                let bindings = genesis
                    .search(term, limit_per_term)
                    .map_err(|e| ConservationError::Lexicon(format!("genesis search: {e}")))?;
                for (rank, b) in bindings.into_iter().enumerate() {
                    if let Some(pin) = self.universe.revision(genesis_types::NodeId(b.doc_id)) {
                        if self
                            .access
                            .authorize_source(
                                self.provider.store_namespace(),
                                &pin.reference.resource_id,
                                PermissionCheckStage::BeforeEnumeration,
                            )
                            .is_ok()
                        {
                            hints.push(RankedHint {
                                organ: OrganId::GenesisLexical,
                                resource_id: pin.reference.resource_id.clone(),
                                revision_id: pin.reference.revision_id.clone(),
                                rank,
                                score: None,
                                soundness: RestrictionSoundness::HeuristicRecruitment,
                                exhaustive: false,
                            });
                        }
                    }
                }
            }
        }

        let outcome = if !rev_res.complete_within_authorized_population {
            self.integrity_ledger.incomplete_executions += 1;
            MechanismOutcome::Incomplete {
                reason: format!("{:?}", rev_res.incomplete_reasons),
            }
        } else if witnesses.is_empty() && hints.is_empty() {
            MechanismOutcome::CompletedEmpty
        } else {
            MechanismOutcome::CompletedWithEvidence {
                items: witnesses.len(),
            }
        };
        Ok((hints, superset, witnesses, outcome))
    }

    /// Circuit III: Pharos -> Graph -> Pharos (`PH-05` sec 19).
    /// Traverses registered edges from seed revisions, keeping outgoing-only limits & blocking
    /// un-registered (`Supports` / `Contradicts`) edges, then inspects reached revisions via Pharos.
    #[allow(clippy::too_many_arguments)]
    pub fn circuit_pharos_graph_to_pharos(
        &mut self,
        seed_revisions: &[RevisionRef],
        denied_resources: &BTreeSet<String>,
        allow_registered_identity_edges: bool,
        identity_overlay: &BTreeMap<genesis_types::NodeId, Vec<genesis_graph::GraphEdge>>,
        budget: TraversalBudget,
        scope: &ScopeKey,
    ) -> Result<(Vec<RevisionRef>, Vec<ConfluenceWitness>, MechanismOutcome), ConservationError>
    {
        self.comp_ledger.record_organ(OrganId::MemoryAscentGraph);
        let provider = MaProvider::new(
            self.bc1_02_db,
            self.universe,
            denied_resources,
            identity_overlay,
        )
        .map_err(|e| ConservationError::Lexicon(format!("ma_graph provider: {e}")))?;

        let live_graph_env = provider.environment();
        self.integrity_ledger.graph_pin_checks += 1;
        if let Err(e) = self.env.verify_graph_live_pin(&live_graph_env) {
            self.integrity_ledger.stale_or_unavailable_refusals += 1;
            return Err(e);
        }
        self.last_graph_env = Some(live_graph_env);

        let mut start_nodes = Vec::new();
        for s in seed_revisions {
            if self
                .access
                .authorize_source(
                    self.provider.store_namespace(),
                    &s.resource_id,
                    PermissionCheckStage::BeforeEnumeration,
                )
                .is_err()
            {
                self.integrity_ledger.permission_denials += 1;
                return Err(ConservationError::PermissionDenied {
                    stage: PermissionCheckStage::BeforeEnumeration,
                    resource_id: s.resource_id.clone(),
                    reason: "denied graph seed resource".into(),
                });
            }
            let b_ref = Bc102RevisionRef::new(&s.resource_id, &s.revision_id);
            if let Some(node) = self.universe.node_of(&b_ref) {
                start_nodes.push(node);
            }
        }

        let summary = walk(
            &provider,
            &start_nodes,
            allow_registered_identity_edges,
            budget,
        )
        .map_err(|e| {
            if matches!(
                e,
                genesis_graph::TraversalError::Provider(
                    genesis_graph::GraphProviderError::AccessDenied
                )
            ) {
                self.integrity_ledger.permission_denials += 1;
                ConservationError::PermissionDenied {
                    stage: PermissionCheckStage::BeforeRead,
                    resource_id: seed_revisions
                        .first()
                        .map(|r| r.resource_id.clone())
                        .unwrap_or_default(),
                    reason: "graph provider denied access".into(),
                }
            } else {
                ConservationError::Lexicon(format!("graph walk: {e:?}"))
            }
        })?;
        self.comp_ledger.graph_edges_examined += summary.edges_examined;

        let mut reached = Vec::new();
        let mut witnesses = Vec::new();
        for (node, depth) in &summary.visited {
            if let Some(pin) = self.universe.revision(*node) {
                let r = RevisionRef::new(&pin.reference.resource_id, &pin.reference.revision_id);
                reached.push(r.clone());
                if *depth > 0 {
                    // Check resource head cleanly via BC1 rather than inventing incoming edges!
                    let (mut w_vec, _) =
                        self.circuit_direct_exact(&r, PopulationMode::SelectedPopulation, scope)?;
                    if w_vec.is_empty() {
                        self.comp_ledger.source_reads += 1;
                        let rev_ver = self.provider.read_verified_revision(&r, None)?;
                        self.comp_ledger.source_bytes_read += rev_ver.text.len();
                        let interval = (0usize, rev_ver.text.len());
                        let binding = rev_ver.durable_binding_for_interval(interval)?;
                        let preview = resolve_verified_interval_authorized(
                            self.env,
                            self.lexicon,
                            self.generation,
                            self.provider,
                            &binding,
                            &self.authorities,
                            self.access,
                        )?;
                        let truncated: String = preview.chars().take(120).collect();
                        witnesses.push(ConfluenceWitness {
                            witness_id: format!(
                                "c3-graph:{}:{}:{depth}",
                                r.resource_id, r.revision_id
                            ),
                            supplied_by: OrganId::MemoryAscentGraph,
                            source_binding: binding.clone(),
                            observed_identity: None,
                            canonical_identity: None,
                            canonical_status: None,
                            mechanism_kind: None,
                            structural_rule: None,
                            numerical_score: None,
                            approximate_distance: None,
                            excerpt_preview: Some(truncated),
                            provenance: vec![DerivationStep {
                                organ: OrganId::MemoryAscentGraph,
                                circuit_label: format!("circuit-3-graph-depth-{depth}"),
                                recruited_by: Some(OrganId::PharosExact),
                                source_binding: Some(binding),
                                authority_revision: None,
                                read_policy: self.env.read_policy,
                                complete: matches!(
                                    summary.status,
                                    genesis_graph::SearchStatus::Exhausted
                                ),
                                note: "reached via registered outgoing traversal (no registered identity match in target source)".into(),
                            }],
                        });
                    } else {
                        for w in &mut w_vec {
                            w.provenance.push(DerivationStep {
                                organ: OrganId::MemoryAscentGraph,
                                circuit_label: format!("circuit-3-graph-depth-{depth}"),
                                recruited_by: Some(OrganId::PharosExact),
                                source_binding: Some(w.source_binding.clone()),
                                authority_revision: None,
                                read_policy: self.env.read_policy,
                                complete: matches!(
                                    summary.status,
                                    genesis_graph::SearchStatus::Exhausted
                                ),
                                note: "reached via registered outgoing traversal".into(),
                            });
                        }
                        witnesses.extend(w_vec);
                    }
                }
            }
        }

        let outcome = match summary.status {
            genesis_graph::SearchStatus::Exhausted | genesis_graph::SearchStatus::TargetFound => {
                if witnesses.is_empty() {
                    MechanismOutcome::CompletedEmpty
                } else {
                    MechanismOutcome::CompletedWithEvidence {
                        items: witnesses.len(),
                    }
                }
            }
            genesis_graph::SearchStatus::Incomplete(_) => {
                self.integrity_ledger.incomplete_executions += 1;
                MechanismOutcome::Incomplete {
                    reason: "graph traversal incomplete or target truncated/denied".into(),
                }
            }
        };
        Ok((reached, witnesses, outcome))
    }

    /// Circuit IV & V: First Breath <-> Pharos (`PH-05` sec 20-21).
    /// Checks compatible `NumericalSpaceId` BEFORE execution, enforces denied revisions inside worker
    /// AND Confluence permission gates, verifies SHA-256 bytes against BC1, and qualifies hits via Pharos.
    #[allow(clippy::too_many_arguments)]
    pub fn circuit_numerical_and_pharos_qualify(
        &mut self,
        worker: &mut NumericalWorkerSession,
        expected_space_id: &str,
        query: &[f32],
        top_k: usize,
        shortlist_depth: Option<usize>,
        scope: &ScopeKey,
    ) -> Result<
        (
            NumericalAcquireOutput,
            Vec<ConfluenceWitness>,
            MechanismOutcome,
        ),
        ConservationError,
    > {
        if let Some(pinned_space) = &self.env.numerical_space_id {
            if pinned_space != expected_space_id {
                self.integrity_ledger.stale_or_unavailable_refusals += 1;
                return Err(ConservationError::Lexicon(format!(
                    "incompatible numerical space: requested {expected_space_id}, environment pinned {pinned_space}"
                )));
            }
        }
        if self.env.read_policy == ReadPolicy::RequireCurrent {
            self.integrity_ledger.numerical_pin_checks += 1;
            let desc = worker
                .describe()
                .map_err(|e| ConservationError::Lexicon(format!("numerical describe: {e}")))?;
            let active = &desc["active"];
            if active.is_null() {
                self.integrity_ledger.stale_or_unavailable_refusals += 1;
                return Err(ConservationError::Lexicon(
                    "numerical worker has no activated generation under RequireCurrent".into(),
                ));
            }
            if active["historical"].as_bool() == Some(true) {
                self.integrity_ledger.stale_or_unavailable_refusals += 1;
                return Err(ConservationError::Lexicon(
                    "numerical worker holds historical activation under RequireCurrent".into(),
                ));
            }
            let live_space = active["space_id"].as_str().unwrap_or_default();
            let live_gen = active["generation_id"].as_str().unwrap_or_default();
            if let Err(e) = self
                .env
                .verify_numerical_live_pin(live_space, live_gen, None, None)
            {
                self.integrity_ledger.stale_or_unavailable_refusals += 1;
                return Err(e);
            }
        }
        self.comp_ledger.record_organ(OrganId::FirstBreathNumerical);
        self.comp_ledger.numerical_acquisitions += 1;

        let denied_revs: Vec<RevisionRef> = self
            .env
            .population
            .resources
            .iter()
            .filter(|res_id| {
                self.access
                    .authorize_source(
                        self.provider.store_namespace(),
                        res_id,
                        PermissionCheckStage::BeforeEnumeration,
                    )
                    .is_err()
            })
            .filter_map(|res_id| {
                self.provider
                    .inspect_head(res_id)
                    .ok()
                    .flatten()
                    .map(|h| RevisionRef::new(h.resource_id, h.current_revision_id))
            })
            .collect();

        let (eff_top_k, eff_depth) = match worker.active_rows() {
            Some(rows) if rows > 0 => {
                let k = top_k.min(rows).max(1);
                let d = shortlist_depth.map(|d| d.min(rows).max(k));
                (k, d)
            }
            _ => (top_k, shortlist_depth),
        };

        let acq = worker
            .acquire(
                expected_space_id,
                query,
                eff_top_k,
                eff_depth,
                self.env.read_policy == ReadPolicy::RequireCurrent,
                &denied_revs,
            )
            .map_err(|e| ConservationError::Lexicon(format!("numerical worker acquire: {e}")))?;
        self.comp_ledger.worker_roundtrip_ns += acq.worker_roundtrip_ns;
        self.integrity_ledger.numerical_pin_checks += 1;
        if let Err(e) = self.env.verify_numerical_live_pin(
            &acq.space_id,
            &acq.generation_id,
            Some(&acq.representation_id),
            Some(&acq.currentness_state),
        ) {
            self.integrity_ledger.stale_or_unavailable_refusals += 1;
            return Err(e);
        }
        self.last_numerical_live = Some((
            acq.space_id.clone(),
            acq.generation_id.clone(),
            Some(acq.representation_id.clone()),
            Some(acq.currentness_state.clone()),
        ));

        let mut witnesses = Vec::new();
        for hit in &acq.hits {
            let ref_hit = RevisionRef::new(&hit.resource_id, &hit.revision_id);
            self.integrity_ledger.permission_checks += 1;
            self.integrity_ledger.currentness_checks += 1;

            // Pre-return permission & currentness check before resolving evidence!
            if self
                .env
                .revalidate_resource_currentness(
                    self.lexicon,
                    self.generation,
                    self.provider,
                    &ref_hit,
                    &self.authorities,
                    self.access,
                    PermissionCheckStage::BeforeRead,
                )
                .is_err()
            {
                self.integrity_ledger.permission_denials += 1;
                continue;
            }

            let resolved_num = worker
                .resolve(
                    &acq.generation.resource_id,
                    &acq.generation.revision_id,
                    hit.ordinal,
                    self.env.read_policy == ReadPolicy::RequireCurrent,
                    &denied_revs,
                )
                .map_err(|e| ConservationError::Lexicon(format!("numerical resolve: {e}")))?;
            self.comp_ledger.worker_roundtrip_ns += resolved_num.worker_roundtrip_ns;
            if self.env.read_policy == ReadPolicy::RequireCurrent
                && !resolved_num
                    .currentness_state
                    .eq_ignore_ascii_case("current")
            {
                self.integrity_ledger.stale_or_unavailable_refusals += 1;
                return Err(ConservationError::Lexicon(format!(
                    "numerical resolve returned non-current state '{}' under RequireCurrent",
                    resolved_num.currentness_state
                )));
            }

            // Verify byte & SHA-256 agreement directly through BC1 source provider.
            let rev = self.provider.read_verified_revision(&ref_hit, None)?;
            self.comp_ledger.source_reads += 1;
            self.comp_ledger.source_bytes_read += rev.text.len();
            let interval = (hit.start as usize, hit.end as usize);
            let binding = rev.durable_binding_for_interval(interval)?;
            let bc1_slice = resolve_verified_interval_authorized(
                self.env,
                self.lexicon,
                self.generation,
                self.provider,
                &binding,
                &self.authorities,
                self.access,
            )?;
            let bc1_sha_hex: String = Sha256::digest(bc1_slice.as_bytes())
                .iter()
                .map(|b| format!("{b:02x}"))
                .collect();
            if bc1_slice != resolved_num.evidence || bc1_sha_hex != resolved_num.evidence_sha256 {
                return Err(ConservationError::Lexicon(format!(
                    "SHA-256 / byte divergence between numerical worker and BC1 on {}/{}",
                    ref_hit.resource_id, ref_hit.revision_id
                )));
            }
            self.integrity_ledger.digest_agreements_verified += 1;

            // Qualify whether this numerically neighbor interval carries a registered Pharos identity!
            let (pharos_w, _) =
                self.circuit_direct_exact(&ref_hit, PopulationMode::SelectedPopulation, scope)?;
            let matched_occ = pharos_w.into_iter().find(|pw| {
                matches!(
                    relate_coordinates(&pw.source_binding, &binding),
                    crate::types::CoordinateRelation::Equal
                        | crate::types::CoordinateRelation::Contains
                        | crate::types::CoordinateRelation::Overlaps
                )
            });

            if let Some(mut mw) = matched_occ {
                mw.numerical_score = Some(hit.score);
                mw.provenance.push(DerivationStep {
                    organ: OrganId::FirstBreathNumerical,
                    circuit_label: "circuit-4-5-numerical-to-pharos".into(),
                    recruited_by: None,
                    source_binding: Some(binding),
                    authority_revision: None,
                    read_policy: self.env.read_policy,
                    complete: true,
                    note: format!("numerical score {:.4}, identity verified", hit.score),
                });
                witnesses.push(mw);
            } else {
                // Distinguish numerical similarity without registered identity!
                witnesses.push(ConfluenceWitness {
                    witness_id: format!("c4-num-only:{}:{}", ref_hit.resource_id, hit.rank),
                    supplied_by: OrganId::FirstBreathNumerical,
                    source_binding: binding.clone(),
                    observed_identity: None,
                    canonical_identity: None,
                    canonical_status: None,
                    mechanism_kind: None,
                    structural_rule: None,
                    numerical_score: Some(hit.score),
                    approximate_distance: None,
                    excerpt_preview: Some(bc1_slice),
                    provenance: vec![DerivationStep {
                        organ: OrganId::FirstBreathNumerical,
                        circuit_label: "circuit-4-5-numerical-only".into(),
                        recruited_by: None,
                        source_binding: Some(binding),
                        authority_revision: None,
                        read_policy: self.env.read_policy,
                        complete: true,
                        note: "geometry match without registered identity (geometric similarity != identity)".into(),
                    }],
                });
            }
        }

        let outcome = if witnesses.is_empty() {
            MechanismOutcome::CompletedEmpty
        } else {
            MechanismOutcome::CompletedWithEvidence {
                items: witnesses.len(),
            }
        };
        Ok((acq, witnesses, outcome))
    }

    /// Circuit VI: Compound Evidence Composition (`PH-05` sec 22).
    /// Groups complementary cross-organ witnesses per `(resource_id, revision_id)` with exact
    /// pairwise [`CoordinateRelation`]s without score inflation.
    pub fn compose_witnesses(witnesses: Vec<ConfluenceWitness>) -> Vec<ComposedEvidenceItem> {
        let mut by_rev: BTreeMap<(String, String), Vec<ConfluenceWitness>> = BTreeMap::new();
        for w in witnesses {
            by_rev
                .entry((
                    w.source_binding.resource_id.clone(),
                    w.source_binding.revision_id.clone(),
                ))
                .or_default()
                .push(w);
        }
        by_rev
            .into_iter()
            .map(|(item_key, list)| {
                let mut relations = Vec::new();
                for i in 0..list.len() {
                    for j in (i + 1)..list.len() {
                        relations.push((
                            i,
                            j,
                            relate_coordinates(&list[i].source_binding, &list[j].source_binding),
                        ));
                    }
                }
                let mut contributing_organs = BTreeSet::new();
                let mut digest_algorithm_pins = BTreeSet::new();
                let mut derivation_complete = true;
                for w in &list {
                    contributing_organs.insert(w.supplied_by);
                    digest_algorithm_pins.insert(w.source_binding.digest_algorithm);
                    if w.provenance.iter().any(|p| !p.complete) {
                        derivation_complete = false;
                    }
                }
                ComposedEvidenceItem {
                    item_key,
                    witnesses: list,
                    relations,
                    contributing_organs,
                    derivation_complete,
                    digest_algorithm_pins,
                }
            })
            .collect()
    }
}
