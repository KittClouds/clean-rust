//! CF-04 & CF-06: Selective Bounded Scheduler, Request Deduplication, Bounded Reciprocal
//! Recruitment, Comparison Arms A-E, and Sham-Hint Control (`PH-05` sec 24-28, 39, 44).

use crate::circuits::{
    ComputationalLedger, ConfluenceContext, EvidenceLedger, IntegrityLedger, ResourceLedger,
};
use crate::numerical_bridge::{NumericalAcquireOutput, NumericalWorkerSession};
use crate::types::{
    AcquisitionObligation, CandidateSuperset, ComposedEvidenceItem, ConfluenceWitness,
    MechanismOutcome, ObligationKind, ObligationStatus, OrganId, RankedHint,
};
use dragonfly_alex::ScopeKey;
use genesis_graph::TraversalBudget;
use memory_ascent_bc1_03::RevisionRef;
use memory_ascent_graph::LexicalLayer;
use pharos_lexicon::{
    ConservationError, CooperationPolicy, IdentityRef, PopulationMode, ReadPolicy,
    ReverseInterpretation,
};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Instant;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum ComparisonArm {
    /// Arm A: Individual organ isolated execution (e.g. GENESIS-only or Pharos-only).
    SingleOrgan(OrganId),
    /// Arm B: Unconditional execution & union across all enabled organs without selective routing.
    IndependentUnion,
    /// Arm C: Fixed sequential cascade (`GENESIS -> Pharos -> Graph -> Numerical -> Pharos`).
    FixedSequential,
    /// Arm D: Selective typed cooperation with deduplication and obligation-gated stopping.
    SelectiveTyped,
    /// Arm E: Strong equal-information unified orchestration sharing complete state & budgets.
    EqualInfoUnified,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum SchedulerStopReason {
    AllObligationsSatisfied,
    PopulationExhausted,
    BudgetReached,
    PolicyStopped,
    AuthorityOrPermissionUnavailable,
    Cancelled,
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct RequestDedupKey {
    pub organ: OrganId,
    pub obligation: ObligationKind,
    pub population_digest: [u8; 32],
    pub query_digest: [u8; 32],
    pub generation_digest: [u8; 32],
    pub profile_digest: [u8; 32],
    pub access_context_digest: [u8; 32],
    pub read_policy: ReadPolicy,
}

impl RequestDedupKey {
    pub fn build(
        organ: OrganId,
        obligation: ObligationKind,
        ctx: &ConfluenceContext<'_>,
        query_tag: &[u8],
    ) -> Self {
        let mut h = blake3::Hasher::new();
        h.update(b"pharos-confluence.dedup/v1\0");
        h.update(query_tag);
        Self {
            organ,
            obligation,
            population_digest: ctx.env.population.population_digest(),
            query_digest: *h.finalize().as_bytes(),
            generation_digest: ctx.env.pharos_generation_digest,
            profile_digest: ctx.env.pharos_profile_digest,
            access_context_digest: ctx.env.access_context_digest,
            read_policy: ctx.env.read_policy,
        }
    }
}

#[derive(Clone, Debug)]
pub struct SchedulerBudget {
    pub max_steps: usize,
    pub max_recursion_depth: usize,
    pub max_graph_traversal: TraversalBudget,
    pub lexical_limit: usize,
    pub numerical_top_k: usize,
    pub numerical_shortlist_depth: Option<usize>,
}

impl Default for SchedulerBudget {
    fn default() -> Self {
        Self {
            max_steps: 32,
            max_recursion_depth: 4,
            max_graph_traversal: TraversalBudget::new(10_000, 1_000, 10_000, 8),
            lexical_limit: 8,
            numerical_top_k: 4,
            numerical_shortlist_depth: Some(16),
        }
    }
}

/// Complete specification of a Confluence cooperative or baseline query (`PH-05` sec 8, 24, 44).
#[derive(Clone, Debug)]
pub struct ConfluenceRequest {
    pub arm: ComparisonArm,
    pub obligations: Vec<ObligationKind>,
    pub direct_revision: Option<RevisionRef>,
    pub lexical_query: Option<String>,
    pub target_identities: BTreeSet<IdentityRef>,
    pub alias_expansion_terms: Vec<String>,
    pub reverse_interpretation: ReverseInterpretation,
    pub population_mode: PopulationMode,
    pub three_eyes_policy: Option<CooperationPolicy>,
    pub allow_registered_graph_identity: bool,
    pub graph_identity_overlay: BTreeMap<genesis_types::NodeId, Vec<genesis_graph::GraphEdge>>,
    pub denied_resources: BTreeSet<String>,
    pub numerical_space_id: Option<String>,
    pub numerical_query: Option<Vec<f32>>,
    pub scope: ScopeKey,
    pub budget: SchedulerBudget,
    /// Ablation control: shuffles GENESIS hint order before selective recruitment (`PH-05` sec 44).
    pub sham_shuffle_hints: bool,
}

#[derive(Clone, Debug)]
pub struct ConfluenceReport {
    pub arm: ComparisonArm,
    pub obligations: Vec<AcquisitionObligation>,
    pub outcomes: BTreeMap<OrganId, MechanismOutcome>,
    pub ranked_hints: Vec<RankedHint>,
    pub candidate_superset: Option<CandidateSuperset>,
    pub graph_reached: Vec<RevisionRef>,
    pub numerical_output: Option<NumericalAcquireOutput>,
    pub raw_witnesses: Vec<ConfluenceWitness>,
    pub composed: Vec<ComposedEvidenceItem>,
    pub stop_reason: SchedulerStopReason,
    pub deduplicated_requests: usize,
    pub steps_executed: usize,
    pub evidence_ledger: EvidenceLedger,
    pub comp_ledger: ComputationalLedger,
    pub integrity_ledger: IntegrityLedger,
    pub resource_ledger: ResourceLedger,
}

/// Executes `req` under the specified comparison `arm` with request deduplication, cycle bounds,
/// and strict direct-path preservation (`PH-05` sec 24-28, 39).
pub fn execute_confluence(
    ctx: &mut ConfluenceContext<'_>,
    genesis: Option<&LexicalLayer>,
    mut worker: Option<&mut NumericalWorkerSession>,
    req: &ConfluenceRequest,
    cancel: Option<&AtomicBool>,
) -> Result<ConfluenceReport, ConservationError> {
    let wall_t0 = Instant::now();
    ctx.evidence_ledger = EvidenceLedger::default();
    ctx.comp_ledger = ComputationalLedger::default();
    ctx.integrity_ledger = IntegrityLedger::default();
    ctx.genesis_used_in_run = false;
    ctx.last_graph_env = None;
    ctx.last_numerical_live = None;

    let mut obligations: Vec<AcquisitionObligation> = req
        .obligations
        .iter()
        .enumerate()
        .map(|(i, k)| AcquisitionObligation {
            obligation_id: format!("obl-{i:02}"),
            kind: *k,
            source_population_digest: ctx.env.population.population_digest(),
            require_complete: true,
            status: ObligationStatus::Requested,
        })
        .collect();
    let mut outcomes: BTreeMap<OrganId, MechanismOutcome> = BTreeMap::new();
    let mut visited_requests: BTreeSet<RequestDedupKey> = BTreeSet::new();
    let mut dedup_count = 0usize;
    let mut steps_executed = 0usize;

    let mut ranked_hints: Vec<RankedHint> = Vec::new();
    let mut candidate_superset: Option<CandidateSuperset> = None;
    let mut graph_reached: Vec<RevisionRef> = Vec::new();
    let mut numerical_output: Option<NumericalAcquireOutput> = None;
    let mut witnesses: Vec<ConfluenceWitness> = Vec::new();
    let mut stop_reason = SchedulerStopReason::AllObligationsSatisfied;

    let has_obl = |k: ObligationKind| req.obligations.contains(&k);
    let set_obl_status =
        |list: &mut [AcquisitionObligation], k: ObligationKind, st: ObligationStatus| {
            for item in list.iter_mut().filter(|o| o.kind == k) {
                item.status = st.clone();
            }
        };

    // Check cancellation before starting.
    if cancel.is_some_and(|c| c.load(Ordering::Relaxed)) {
        for o in &mut obligations {
            o.status = ObligationStatus::NotAttempted;
        }
        return finish_report(
            ctx,
            req.arm,
            obligations,
            outcomes,
            ranked_hints,
            candidate_superset,
            graph_reached,
            numerical_output,
            witnesses,
            SchedulerStopReason::Cancelled,
            dedup_count,
            steps_executed,
            wall_t0,
        );
    }

    // Fast direct-path preservation (`PH-05` sec 28): Direct exact/identity request skips all
    // non-requested organs (GENESIS, Graph, First Breath, Structural, Approx).
    if matches!(
        req.arm,
        ComparisonArm::SelectiveTyped | ComparisonArm::SingleOrgan(OrganId::PharosExact)
    ) && !has_obl(ObligationKind::DirectLexical)
        && !has_obl(ObligationKind::NumericalNeighbor)
        && !has_obl(ObligationKind::RegisteredGraphTraversal)
        && !has_obl(ObligationKind::CompoundComposition)
        && !has_obl(ObligationKind::IdentityConditionedSources)
        && has_obl(ObligationKind::RegisteredIdentity)
    {
        if let Some(ref_target) = &req.direct_revision {
            steps_executed += 1;
            let (w_vec, outcome) =
                ctx.circuit_direct_exact(ref_target, req.population_mode, &req.scope)?;
            witnesses.extend(w_vec);
            outcomes.insert(OrganId::PharosExact, outcome);
            outcomes.insert(
                OrganId::GenesisLexical,
                MechanismOutcome::SkippedUnderPolicy {
                    reason: "direct registered identity fast path".into(),
                },
            );
            outcomes.insert(
                OrganId::MemoryAscentGraph,
                MechanismOutcome::SkippedUnderPolicy {
                    reason: "direct registered identity fast path".into(),
                },
            );
            outcomes.insert(
                OrganId::FirstBreathNumerical,
                MechanismOutcome::SkippedUnderPolicy {
                    reason: "direct registered identity fast path".into(),
                },
            );
            set_obl_status(
                &mut obligations,
                ObligationKind::RegisteredIdentity,
                ObligationStatus::Satisfied,
            );
            return finish_report(
                ctx,
                req.arm,
                obligations,
                outcomes,
                ranked_hints,
                candidate_superset,
                graph_reached,
                numerical_output,
                witnesses,
                SchedulerStopReason::AllObligationsSatisfied,
                dedup_count,
                steps_executed,
                wall_t0,
            );
        }
    }

    // Arm A: Single-organ baseline dispatch.
    if let ComparisonArm::SingleOrgan(single) = req.arm {
        match single {
            OrganId::GenesisLexical => {
                if let (Some(gen_layer), Some(q)) = (genesis, &req.lexical_query) {
                    steps_executed += 1;
                    let (hints, w_vec, out) = ctx.circuit_genesis_to_pharos(
                        gen_layer,
                        q,
                        req.budget.lexical_limit,
                        None,
                        &req.scope,
                    )?;
                    ranked_hints.extend(hints);
                    witnesses.extend(w_vec);
                    outcomes.insert(OrganId::GenesisLexical, out);
                    set_obl_status(
                        &mut obligations,
                        ObligationKind::DirectLexical,
                        ObligationStatus::Satisfied,
                    );
                }
            }
            OrganId::FirstBreathNumerical => {
                if let (Some(w), Some(space), Some(qv)) = (
                    worker.as_deref_mut(),
                    req.numerical_space_id.as_deref(),
                    req.numerical_query.as_deref(),
                ) {
                    steps_executed += 1;
                    let (acq, w_vec, out) = ctx.circuit_numerical_and_pharos_qualify(
                        w,
                        space,
                        qv,
                        req.budget.numerical_top_k,
                        req.budget.numerical_shortlist_depth,
                        &req.scope,
                    )?;
                    numerical_output = Some(acq);
                    witnesses.extend(w_vec);
                    outcomes.insert(OrganId::FirstBreathNumerical, out);
                    set_obl_status(
                        &mut obligations,
                        ObligationKind::NumericalNeighbor,
                        ObligationStatus::Satisfied,
                    );
                }
            }
            _ => {
                if !req.target_identities.is_empty() {
                    if let Some(gen_layer) = genesis {
                        steps_executed += 1;
                        let (_, sup, w_vec, out) = ctx.circuit_pharos_to_genesis_and_reverse(
                            gen_layer,
                            &req.target_identities,
                            &[],
                            req.reverse_interpretation,
                            req.population_mode,
                            &req.scope,
                            req.budget.lexical_limit,
                        )?;
                        candidate_superset = Some(sup);
                        witnesses.extend(w_vec);
                        outcomes.insert(OrganId::PharosReverse, out);
                        set_obl_status(
                            &mut obligations,
                            ObligationKind::IdentityConditionedSources,
                            ObligationStatus::Satisfied,
                        );
                    }
                }
            }
        }
        return finish_report(
            ctx,
            req.arm,
            obligations,
            outcomes,
            ranked_hints,
            candidate_superset,
            graph_reached,
            numerical_output,
            witnesses,
            SchedulerStopReason::AllObligationsSatisfied,
            dedup_count,
            steps_executed,
            wall_t0,
        );
    }

    // Cooperative & Union Arms (B, C, D, E):
    let mut seed_revisions: BTreeSet<(String, String)> = BTreeSet::new();
    let run_unconditional = matches!(req.arm, ComparisonArm::IndependentUnion);

    // Step 1: GENESIS -> Pharos (DirectLexical / Structural / Approx if configured)
    if (run_unconditional
        || has_obl(ObligationKind::DirectLexical)
        || has_obl(ObligationKind::CompoundComposition))
        && req.lexical_query.is_some()
    {
        if steps_executed >= req.budget.max_steps {
            stop_reason = SchedulerStopReason::BudgetReached;
        } else if let (Some(gen_layer), Some(q)) = (genesis, &req.lexical_query) {
            let dedup_key = RequestDedupKey::build(
                OrganId::GenesisLexical,
                ObligationKind::DirectLexical,
                ctx,
                q.as_bytes(),
            );
            if visited_requests.insert(dedup_key) {
                steps_executed += 1;
                let (mut hints, w_vec, out) = ctx.circuit_genesis_to_pharos(
                    gen_layer,
                    q,
                    req.budget.lexical_limit,
                    req.three_eyes_policy.as_ref(),
                    &req.scope,
                )?;
                if req.sham_shuffle_hints && hints.len() > 1 {
                    hints.reverse();
                }
                for h in &hints {
                    seed_revisions.insert((h.resource_id.clone(), h.revision_id.clone()));
                }
                for w in &w_vec {
                    let r = w.source_binding.revision_ref();
                    seed_revisions.insert((r.resource_id, r.revision_id));
                }
                ranked_hints.extend(hints);
                witnesses.extend(w_vec);
                let ok_status = matches!(
                    out,
                    MechanismOutcome::CompletedWithEvidence { .. }
                        | MechanismOutcome::CompletedEmpty
                );
                outcomes.insert(OrganId::GenesisLexical, out);
                set_obl_status(
                    &mut obligations,
                    ObligationKind::DirectLexical,
                    if ok_status {
                        ObligationStatus::Satisfied
                    } else {
                        ObligationStatus::PartiallySatisfied {
                            detail: "genesis incomplete/truncated".into(),
                        }
                    },
                );
            } else {
                dedup_count += 1;
                ctx.comp_ledger.repeated_invocations_avoided += 1;
            }
        }
    }

    // Step 2: Pharos -> GENESIS & Batched Reverse (IdentityConditionedSources / RegisteredIdentity)
    if (run_unconditional
        || has_obl(ObligationKind::IdentityConditionedSources)
        || has_obl(ObligationKind::CompoundComposition))
        && !req.target_identities.is_empty()
    {
        if steps_executed >= req.budget.max_steps {
            stop_reason = SchedulerStopReason::BudgetReached;
        } else if let Some(gen_layer) = genesis {
            let mut key_bytes = Vec::new();
            for id in &req.target_identities {
                key_bytes.extend_from_slice(id.encode().as_bytes());
                key_bytes.push(0);
            }
            let dedup_key = RequestDedupKey::build(
                OrganId::PharosReverse,
                ObligationKind::IdentityConditionedSources,
                ctx,
                &key_bytes,
            );
            if visited_requests.insert(dedup_key) {
                steps_executed += 1;
                // In FixedSequential Arm C or SelectiveTyped Arm D when seeds already cover direct
                // lexical hits, reverse finds alias-only and canonical matches across the population.
                let (_, sup, w_vec, out) = ctx.circuit_pharos_to_genesis_and_reverse(
                    gen_layer,
                    &req.target_identities,
                    &req.alias_expansion_terms,
                    req.reverse_interpretation,
                    req.population_mode,
                    &req.scope,
                    req.budget.lexical_limit,
                )?;
                for w in &w_vec {
                    let r = w.source_binding.revision_ref();
                    seed_revisions.insert((r.resource_id, r.revision_id));
                }
                candidate_superset = Some(sup);
                witnesses.extend(w_vec);
                let ok_status = matches!(
                    out,
                    MechanismOutcome::CompletedWithEvidence { .. }
                        | MechanismOutcome::CompletedEmpty
                );
                outcomes.insert(OrganId::PharosReverse, out);
                set_obl_status(
                    &mut obligations,
                    ObligationKind::IdentityConditionedSources,
                    if ok_status {
                        ObligationStatus::Satisfied
                    } else {
                        ObligationStatus::PartiallySatisfied {
                            detail: "reverse population incomplete".into(),
                        }
                    },
                );
            } else {
                dedup_count += 1;
                ctx.comp_ledger.repeated_invocations_avoided += 1;
            }
        }
    }

    // Step 3: Pharos -> Graph -> Pharos (RegisteredGraphTraversal)
    if (run_unconditional
        || has_obl(ObligationKind::RegisteredGraphTraversal)
        || has_obl(ObligationKind::CompoundComposition))
        && (!seed_revisions.is_empty() || run_unconditional)
    {
        if steps_executed >= req.budget.max_steps {
            stop_reason = SchedulerStopReason::BudgetReached;
        } else {
            let mut seeds: Vec<RevisionRef> = if seed_revisions.is_empty() {
                req.direct_revision.iter().cloned().collect()
            } else {
                seed_revisions
                    .iter()
                    .map(|(res, rev)| RevisionRef::new(res, rev))
                    .collect()
            };
            if req.sham_shuffle_hints && seeds.len() > 1 {
                seeds.reverse();
            }
            if !seeds.is_empty() {
                let mut seed_tag = Vec::new();
                for s in &seeds {
                    seed_tag.extend_from_slice(s.resource_id.as_bytes());
                    seed_tag.push(b'@');
                    seed_tag.extend_from_slice(s.revision_id.as_bytes());
                    seed_tag.push(0);
                }
                let dedup_key = RequestDedupKey::build(
                    OrganId::MemoryAscentGraph,
                    ObligationKind::RegisteredGraphTraversal,
                    ctx,
                    &seed_tag,
                );
                if visited_requests.insert(dedup_key) {
                    steps_executed += 1;
                    let (reached, w_vec, out) = ctx.circuit_pharos_graph_to_pharos(
                        &seeds,
                        &req.denied_resources,
                        req.allow_registered_graph_identity,
                        &req.graph_identity_overlay,
                        req.budget.max_graph_traversal,
                        &req.scope,
                    )?;
                    graph_reached.extend(reached);
                    witnesses.extend(w_vec);
                    let st = match &out {
                        MechanismOutcome::CompletedWithEvidence { .. }
                        | MechanismOutcome::CompletedEmpty => ObligationStatus::Satisfied,
                        MechanismOutcome::Incomplete { reason } => {
                            ObligationStatus::PartiallySatisfied {
                                detail: reason.clone(),
                            }
                        }
                        MechanismOutcome::Refused { code, reason } => ObligationStatus::Refused {
                            code: code.clone(),
                            reason: reason.clone(),
                        },
                        _ => ObligationStatus::Remaining,
                    };
                    outcomes.insert(OrganId::MemoryAscentGraph, out);
                    set_obl_status(
                        &mut obligations,
                        ObligationKind::RegisteredGraphTraversal,
                        st,
                    );
                } else {
                    dedup_count += 1;
                    ctx.comp_ledger.repeated_invocations_avoided += 1;
                }
            }
        }
    }

    // Step 4: Selective Numerical Recruitment -> Pharos Qualification (NumericalNeighbor)
    if (run_unconditional
        || has_obl(ObligationKind::NumericalNeighbor)
        || has_obl(ObligationKind::CompoundComposition))
        && req.numerical_query.is_some()
        && req.numerical_space_id.is_some()
    {
        if steps_executed >= req.budget.max_steps {
            stop_reason = SchedulerStopReason::BudgetReached;
        } else if let (Some(w), Some(space), Some(qv)) = (
            worker,
            req.numerical_space_id.as_deref(),
            req.numerical_query.as_deref(),
        ) {
            let mut qbytes = space.as_bytes().to_vec();
            for v in qv {
                qbytes.extend_from_slice(&v.to_le_bytes());
            }
            let dedup_key = RequestDedupKey::build(
                OrganId::FirstBreathNumerical,
                ObligationKind::NumericalNeighbor,
                ctx,
                &qbytes,
            );
            if visited_requests.insert(dedup_key) {
                steps_executed += 1;
                match ctx.circuit_numerical_and_pharos_qualify(
                    w,
                    space,
                    qv,
                    req.budget.numerical_top_k,
                    req.budget.numerical_shortlist_depth,
                    &req.scope,
                ) {
                    Ok((acq, w_vec, out)) => {
                        numerical_output = Some(acq);
                        witnesses.extend(w_vec);
                        outcomes.insert(OrganId::FirstBreathNumerical, out);
                        set_obl_status(
                            &mut obligations,
                            ObligationKind::NumericalNeighbor,
                            ObligationStatus::Satisfied,
                        );
                    }
                    Err(e) => {
                        let msg = e.to_string();
                        outcomes.insert(
                            OrganId::FirstBreathNumerical,
                            MechanismOutcome::Refused {
                                code: "NUMERICAL_REFUSED".into(),
                                reason: msg.clone(),
                            },
                        );
                        set_obl_status(
                            &mut obligations,
                            ObligationKind::NumericalNeighbor,
                            ObligationStatus::Refused {
                                code: "NUMERICAL_REFUSED".into(),
                                reason: msg,
                            },
                        );
                        return finish_report(
                            ctx,
                            req.arm,
                            obligations,
                            outcomes,
                            ranked_hints,
                            candidate_superset,
                            graph_reached,
                            numerical_output,
                            witnesses,
                            SchedulerStopReason::PolicyStopped,
                            dedup_count,
                            steps_executed,
                            wall_t0,
                        );
                    }
                }
            } else {
                dedup_count += 1;
                ctx.comp_ledger.repeated_invocations_avoided += 1;
            }
        }
    }

    if has_obl(ObligationKind::CompoundComposition) {
        let all_parts_done = !witnesses.is_empty();
        set_obl_status(
            &mut obligations,
            ObligationKind::CompoundComposition,
            if all_parts_done {
                ObligationStatus::Satisfied
            } else {
                ObligationStatus::PartiallySatisfied {
                    detail: "no composed witnesses produced".into(),
                }
            },
        );
    }

    finish_report(
        ctx,
        req.arm,
        obligations,
        outcomes,
        ranked_hints,
        candidate_superset,
        graph_reached,
        numerical_output,
        witnesses,
        stop_reason,
        dedup_count,
        steps_executed,
        wall_t0,
    )
}

#[allow(clippy::too_many_arguments)]
fn finish_report(
    ctx: &mut ConfluenceContext<'_>,
    arm: ComparisonArm,
    obligations: Vec<AcquisitionObligation>,
    outcomes: BTreeMap<OrganId, MechanismOutcome>,
    ranked_hints: Vec<RankedHint>,
    candidate_superset: Option<CandidateSuperset>,
    graph_reached: Vec<RevisionRef>,
    numerical_output: Option<NumericalAcquireOutput>,
    raw_witnesses: Vec<ConfluenceWitness>,
    stop_reason: SchedulerStopReason,
    deduplicated_requests: usize,
    steps_executed: usize,
    wall_t0: Instant,
) -> Result<ConfluenceReport, ConservationError> {
    if ctx.env.read_policy == ReadPolicy::RequireCurrent
        && !matches!(
            stop_reason,
            SchedulerStopReason::Cancelled | SchedulerStopReason::PolicyStopped
        )
    {
        let mut read_set: BTreeSet<(String, String)> = BTreeSet::new();
        for w in &raw_witnesses {
            read_set.insert((
                w.source_binding.resource_id.clone(),
                w.source_binding.revision_id.clone(),
            ));
        }
        for r in &graph_reached {
            read_set.insert((r.resource_id.clone(), r.revision_id.clone()));
        }
        for h in &ranked_hints {
            read_set.insert((h.resource_id.clone(), h.revision_id.clone()));
        }
        let num_tuple = ctx
            .last_numerical_live
            .as_ref()
            .map(|(s, g, r, c)| (s.as_str(), g.as_str(), r.as_deref(), c.as_deref()));
        let checked = ctx.env.revalidate_final_read_set(
            ctx.lexicon,
            ctx.generation,
            ctx.provider,
            &read_set,
            &ctx.authorities,
            ctx.access,
            ctx.genesis_used_in_run,
            ctx.universe,
            ctx.bc1_02_db,
            ctx.last_graph_env.as_ref(),
            num_tuple,
        )?;
        ctx.integrity_ledger.final_read_set_checks += checked;
    }

    let composed = ConfluenceContext::compose_witnesses(raw_witnesses.clone());
    let unique_revs: BTreeSet<(String, String)> =
        composed.iter().map(|c| c.item_key.clone()).collect();
    let observed: BTreeSet<&IdentityRef> = raw_witnesses
        .iter()
        .filter_map(|w| w.observed_identity.as_ref())
        .collect();
    let canonical: BTreeSet<&IdentityRef> = raw_witnesses
        .iter()
        .filter_map(|w| w.canonical_identity.as_ref())
        .collect();

    ctx.evidence_ledger.unique_revisions = unique_revs.len();
    ctx.evidence_ledger.observed_identities = observed.len();
    ctx.evidence_ledger.canonical_identities = canonical.len();
    ctx.evidence_ledger.composed_items = composed.len();
    ctx.comp_ledger.end_to_end_ns = wall_t0.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64;
    ctx.sync_cache_stats();

    Ok(ConfluenceReport {
        arm,
        obligations,
        outcomes,
        ranked_hints,
        candidate_superset,
        graph_reached,
        numerical_output,
        raw_witnesses,
        composed,
        stop_reason,
        deduplicated_requests,
        steps_executed,
        evidence_ledger: ctx.evidence_ledger.clone(),
        comp_ledger: ctx.comp_ledger.clone(),
        integrity_ledger: ctx.integrity_ledger.clone(),
        resource_ledger: ctx.resource_ledger.clone(),
    })
}
