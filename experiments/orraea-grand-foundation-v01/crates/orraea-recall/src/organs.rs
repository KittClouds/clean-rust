use std::collections::{BTreeMap, HashSet};
use std::io::{BufRead, BufReader, Write};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::time::Instant;

use hashbrown::HashMap;
use orraea_foundation::{
    Database, DatabaseContinuityExt, DatabaseMemoryExt, DatabaseRepresentationExt,
    EligibleContextQuery, FoxglovePerspectiveQuery, Lifecycle, RecordRef, RepresentationKind,
    RepresentationStatus, RequestActor, ResolutionKind, StoredContextualEntry,
};
use serde_json::{Value, json};

use crate::backend::{BackendRegistry, CompatibilityPolicy};
use crate::contract::{
    AccessPolicy, AcquiredRelationship, AcquisitionOrgan, OrganContribution, OrganExecutionStatus,
    OrganTraceEntry, OutputProfile, PreparedQuery, RecallCandidate, RecallError, RecallRequest,
};
use crate::planner::{for_each_bm25_token, tokenize_lower};
use crate::plug::{PlugConnection, exact_dot_f32_le, score_tq4_dot};

#[derive(Clone, Debug)]
pub struct PharosBridgeConfig {
    pub gateway_exe: PathBuf,
    pub organ_sha256: String,
    pub database: PathBuf,
    pub host_policy: PathBuf,
    pub identity_policy: PathBuf,
    pub authorities: Vec<String>,
    pub target_resource_id: Option<String>,
}

pub struct OrganGatherResult {
    pub candidates: Vec<RecallCandidate>,
    pub relationships: Vec<AcquiredRelationship>,
    pub trace: Vec<OrganTraceEntry>,
    pub discovered_total: usize,
    pub exposed_total: usize,
    pub capsule_loaded: Option<orraea_foundation::StoredCapsule>,
    pub warnings: Vec<String>,
}

#[allow(clippy::too_many_arguments)]
pub fn gather_all_organs(
    db: &Database,
    actor: &RequestActor,
    req: &RecallRequest,
    prepared: &PreparedQuery,
    plug: Option<&mut PlugConnection>,
    pharos: Option<&PharosBridgeConfig>,
) -> Result<OrganGatherResult, RecallError> {
    gather_all_organs_with_policy(db, actor, req, prepared, plug, pharos, None)
}

#[allow(clippy::too_many_arguments)]
pub fn gather_all_organs_with_policy(
    db: &Database,
    actor: &RequestActor,
    req: &RecallRequest,
    prepared: &PreparedQuery,
    plug: Option<&mut PlugConnection>,
    pharos: Option<&PharosBridgeConfig>,
    compatibility_policy: Option<&CompatibilityPolicy>,
) -> Result<OrganGatherResult, RecallError> {
    let mut candidates = Vec::new();
    let mut relationships = Vec::new();
    let mut trace = Vec::new();
    let mut warnings = Vec::new();
    let mut discovered_total = 0usize;
    let mut exposed_total = 0usize;
    let mut capsule_loaded = None;

    // 0. Lifeboat direct lane when OutputProfile::LifeboatResume is active.
    if let OutputProfile::LifeboatResume { capsule } = &req.profile {
        let t0 = Instant::now();
        let cap = db.capsule_read(actor, capsule)?;
        let elapsed = t0.elapsed().as_micros() as u64;
        candidates.push(RecallCandidate {
            key: cap.key.clone(),
            revision_id: cap.revision_id.clone(),
            is_current: db
                .get_resource(&cap.key.physical_id())?
                .is_some_and(|r| r.current_revision_id == cap.revision_id),
            branch_id: cap.document.execution_state.active_branch.clone(),
            family: orraea_foundation::Family::Continuity,
            lifecycle: cap.lifecycle,
            resolution: ResolutionKind::Record,
            span: None,
            observation_id: None,
            organ: AcquisitionOrgan::LifeboatCapsule,
            raw_score: 1.0,
            raw_rank: 1,
            fused_rrf_score: 0.0,
            generation_id: None,
            title: cap.title.clone(),
            speaker_or_author: Some(cap.document.curator_principal_id.clone()),
            temporal_min: None,
            temporal_max: None,
            relationships: vec![],
            contributing_organs: vec![OrganContribution {
                organ: AcquisitionOrgan::LifeboatCapsule,
                raw_score: 1.0,
                raw_rank: 1,
                generation_id: None,
                note: "Direct Lifeboat capsule resume".into(),
            }],
        });
        // Add direct candidates for active capsule references when authorized.
        let mut r_idx = 2usize;
        for item in &cap.document.items {
            if item.retired {
                continue;
            }
            for rr in &item.references {
                if let Ok(stored) = db.read_record(actor, rr) {
                    candidates.push(RecallCandidate {
                        key: stored.key.clone(),
                        revision_id: stored.revision_id.clone(),
                        is_current: db
                            .get_resource(&stored.key.physical_id())?
                            .is_some_and(|r| r.current_revision_id == stored.revision_id),
                        branch_id: stored.envelope.branch_id.clone(),
                        family: stored.envelope.family_data.family(),
                        lifecycle: stored.envelope.lifecycle,
                        resolution: ResolutionKind::Record,
                        span: None,
                        observation_id: None,
                        organ: AcquisitionOrgan::DirectRecord,
                        raw_score: if item.protected { 0.95 } else { 0.85 },
                        raw_rank: r_idx,
                        fused_rrf_score: 0.0,
                        generation_id: None,
                        title: stored.envelope.title.clone(),
                        speaker_or_author: Some(stored.envelope.owner_principal_id.clone()),
                        temporal_min: None,
                        temporal_max: None,
                        relationships: vec![format!("capsule_item:{}", item.item_id)],
                        contributing_organs: vec![OrganContribution {
                            organ: AcquisitionOrgan::DirectRecord,
                            raw_score: 0.9,
                            raw_rank: r_idx,
                            generation_id: None,
                            note: format!("Referenced by capsule item {}", item.item_id),
                        }],
                    });
                    r_idx += 1;
                }
            }
        }
        capsule_loaded = Some(cap);
        discovered_total += candidates.len();
        exposed_total += candidates.len();
        trace.push(OrganTraceEntry {
            organ: AcquisitionOrgan::LifeboatCapsule,
            status: OrganExecutionStatus::Executed,
            candidate_count: candidates.len(),
            elapsed_micros: elapsed,
            detail: "Loaded Lifeboat capsule + authorized direct references".into(),
        });
        if req.query_text.as_deref().unwrap_or("").trim().is_empty() {
            return Ok(OrganGatherResult {
                candidates,
                relationships,
                trace,
                discovered_total,
                exposed_total,
                capsule_loaded,
                warnings,
            });
        }
    }

    // 1. Direct explicit references & keys path (no broad scan needed when fast path).
    if !req.exact_refs.is_empty() || !req.exact_keys.is_empty() {
        let t0 = Instant::now();
        let mut rank = 1usize;
        for rr in &req.exact_refs {
            if let Ok(rec) = db.read_record(actor, rr) {
                let is_cur = db
                    .get_resource(&rec.key.physical_id())?
                    .is_some_and(|r| r.current_revision_id == rec.revision_id);
                if req.access_policy == AccessPolicy::CurrentOnly && !is_cur {
                    continue;
                }
                discovered_total += 1;
                exposed_total += 1;
                candidates.push(candidate_from_stored(
                    &rec,
                    is_cur,
                    AcquisitionOrgan::DirectRecord,
                    1.0 / (rank as f64),
                    rank,
                    "Explicit RecordRef acquisition".into(),
                ));
                rank += 1;
            }
        }
        for key in &req.exact_keys {
            if let Ok(rec) = db.read_current(actor, key) {
                discovered_total += 1;
                exposed_total += 1;
                candidates.push(candidate_from_stored(
                    &rec,
                    true,
                    AcquisitionOrgan::DirectRecord,
                    1.0 / (rank as f64),
                    rank,
                    "Explicit RecordKey acquisition".into(),
                ));
                rank += 1;
            }
        }
        trace.push(OrganTraceEntry {
            organ: AcquisitionOrgan::DirectRecord,
            status: OrganExecutionStatus::Executed,
            candidate_count: rank - 1,
            elapsed_micros: t0.elapsed().as_micros() as u64,
            detail: "Direct ACL-verified resource resolution".into(),
        });
        if prepared.direct_fast_path && !candidates.is_empty() {
            return Ok(OrganGatherResult {
                candidates,
                relationships,
                trace,
                discovered_total,
                exposed_total,
                capsule_loaded,
                warnings,
            });
        }
    }

    // 2. Foxglove or structured temporal acquisition lane
    if req.budgets.enable_temporal {
        let t0 = Instant::now();
        let mut temp_hits = Vec::new();
        if matches!(req.profile, OutputProfile::FoxglovePerspective) {
            if let Some(branch) = req.branch_id.as_deref() {
                let recs = db.foxglove_perspective(
                    actor,
                    &FoxglovePerspectiveQuery {
                        domain_id: &req.domain_id,
                        branch_id: branch,
                        holder_id: req.temporal.holder_id.as_deref(),
                        include_world_truth: req.temporal.include_world_truth,
                        max_chapter: req.temporal.max_disclosure_ordinal,
                        limit: req.budgets.max_candidates_per_organ,
                    },
                )?;
                for (i, rec) in recs.into_iter().enumerate() {
                    temp_hits.push(candidate_from_stored(
                        &rec,
                        true,
                        AcquisitionOrgan::TemporalIndex,
                        1.0 / ((i + 1) as f64),
                        i + 1,
                        format!("Foxglove perspective ({branch})"),
                    ));
                }
            }
        } else if let Some((b0, b1)) = prepared
            .parsed_date_bounds
            .or(match (req.temporal.valid_start_unix_ms, req.temporal.valid_end_unix_ms) {
                (Some(s), Some(e)) => Some((s, e)),
                (Some(s), None) => Some((s, i64::MAX)),
                (None, Some(e)) => Some((i64::MIN, e)),
                _ => None,
            })
        {
            let q = EligibleContextQuery {
                domain_id: &req.domain_id,
                generation_id: None,
                families: &req.families,
                branch_id: req.branch_id.as_deref(),
                include_world_truth: req.temporal.include_world_truth,
                holder_id: req.temporal.holder_id.as_deref(),
                max_disclosure_ordinal: req.temporal.max_disclosure_ordinal,
                allow_non_current: req.access_policy == AccessPolicy::AllowHistorical,
                temporal_min: Some(b0),
                temporal_max: Some(b1),
                limit: req.budgets.max_candidates_per_organ,
            };
            let entries = db.query_eligible_contextual_entries(actor, &q)?;
            if !prepared.expanded_terms.is_empty() && req.budgets.enable_lexical {
                let mut scored_temp = score_bm25f(
                    &entries,
                    &prepared.expanded_terms,
                    &req.identities,
                    req.budgets.max_candidates_per_organ,
                );
                for (rank_idx, c) in scored_temp.iter_mut().enumerate() {
                    c.organ = AcquisitionOrgan::TemporalIndex;
                    c.raw_rank = rank_idx + 1;
                    if let Some(first) = c.contributing_organs.first_mut() {
                        first.organ = AcquisitionOrgan::TemporalIndex;
                        first.note = format!("Topically matched temporal interval [{b0}, {b1}]");
                    }
                }
                temp_hits = scored_temp;
            } else {
                for (i, e) in entries.into_iter().enumerate() {
                    temp_hits.push(candidate_from_contextual(
                        e,
                        AcquisitionOrgan::TemporalIndex,
                        1.0 / ((i + 1) as f64),
                        i + 1,
                        format!("Temporal interval match [{b0}, {b1}]"),
                    ));
                }
            }
        }
        discovered_total += temp_hits.len();
        exposed_total += temp_hits.len();
        trace.push(OrganTraceEntry {
            organ: AcquisitionOrgan::TemporalIndex,
            status: OrganExecutionStatus::Executed,
            candidate_count: temp_hits.len(),
            elapsed_micros: t0.elapsed().as_micros() as u64,
            detail: "Authorized temporal / perspective filter".into(),
        });
        candidates.extend(temp_hits);
    }

    // 3. Contextual Lexical BM25F + bounded raw fallback when stale or missing!
    if req.budgets.enable_lexical {
        let t0 = Instant::now();
        let gens = db.list_representation_generations(
            actor,
            &req.domain_id,
            Some(RepresentationKind::LexicalContext),
        )?;
        let active_lex = gens.iter().find(|g| g.status == RepresentationStatus::Active);
        let has_failed_or_stale = gens
            .iter()
            .any(|g| matches!(g.status, RepresentationStatus::Stale | RepresentationStatus::Failed));

        let (mut lex_hits, eligible_count) = if let Some(g) = active_lex {
            let q = EligibleContextQuery {
                domain_id: &req.domain_id,
                generation_id: Some(&g.generation_id),
                families: &req.families,
                branch_id: req.branch_id.as_deref(),
                include_world_truth: req.temporal.include_world_truth,
                holder_id: req.temporal.holder_id.as_deref(),
                max_disclosure_ordinal: req.temporal.max_disclosure_ordinal,
                allow_non_current: req.access_policy == AccessPolicy::AllowHistorical,
                temporal_min: req.temporal.valid_start_unix_ms,
                temporal_max: req.temporal.valid_end_unix_ms,
                limit: 50_000,
            };
            let outcome = crate::lexical_index::search_lexical_generation_indexed(
                db,
                actor,
                &q,
                &g.generation_id,
                g.entry_count,
                &prepared.expanded_terms,
                &req.identities,
                req.budgets.max_candidates_per_organ,
            )?;
            (outcome.candidates, outcome.eligible_scanned)
        } else {
            (Vec::new(), 0)
        };

        let mut status = if active_lex.is_some() {
            OrganExecutionStatus::Executed
        } else if has_failed_or_stale {
            OrganExecutionStatus::DegradedStale
        } else {
            OrganExecutionStatus::FallbackRaw
        };

        // Fallback to raw authoritative records if no active representation exists, OR if query
        // misses stale/partial active index (e.g. records committed after the last index rebuild).
        if (active_lex.is_none() || lex_hits.is_empty()) && req.budgets.allow_raw_fallback {
            let raw_hits = run_raw_lexical_fallback(
                db,
                actor,
                req,
                &prepared.expanded_terms,
                req.budgets.max_candidates_per_organ,
            )?;
            if active_lex.is_none() || !raw_hits.is_empty() {
                status = OrganExecutionStatus::FallbackRaw;
                if has_failed_or_stale {
                    warnings.push(
                        "Lexical index unavailable or stale; fell back to authorized raw source scan"
                            .into(),
                    );
                }
                if lex_hits.is_empty() {
                    lex_hits = raw_hits;
                }
            }
        }

        discovered_total += lex_hits.len();
        exposed_total += lex_hits.len();
        trace.push(OrganTraceEntry {
            organ: if status == OrganExecutionStatus::FallbackRaw {
                AcquisitionOrgan::RawSourceFallback
            } else {
                AcquisitionOrgan::ContextualLexical
            },
            status,
            candidate_count: lex_hits.len(),
            elapsed_micros: t0.elapsed().as_micros() as u64,
            detail: format!("Eligible entries scanned: {eligible_count}"),
        });
        candidates.extend(lex_hits);
    }

    // 4. Numerical Acquisition (`The Plug` + 4-bit quantized TQ4 + exact shortlist refinement)
    if req.budgets.enable_numerical {
        let t0 = Instant::now();
        let num_gens = db.list_representation_generations(
            actor,
            &req.domain_id,
            Some(RepresentationKind::NumericalTq4),
        )?;
        let plug_available = plug.is_some();
        if let (Some(num_gen), Some(p)) = (
            num_gens.iter().find(|g| g.status == RepresentationStatus::Active),
            plug,
        ) {
            let registry = BackendRegistry::default_registry();
            if registry.is_rejected_producer(&p.passport.producer_id) {
                let reason = format!(
                    "Refused rejected numerical query producer '{}'",
                    p.passport.producer_id
                );
                warnings.push(reason.clone());
                trace.push(OrganTraceEntry {
                    organ: AcquisitionOrgan::NumericalPlug,
                    status: OrganExecutionStatus::Unavailable,
                    candidate_count: 0,
                    elapsed_micros: t0.elapsed().as_micros() as u64,
                    detail: reason,
                });
            } else {
            let num_q = EligibleContextQuery {
                domain_id: &req.domain_id,
                generation_id: Some(&num_gen.generation_id),
                families: &req.families,
                branch_id: req.branch_id.as_deref(),
                include_world_truth: req.temporal.include_world_truth,
                holder_id: req.temporal.holder_id.as_deref(),
                max_disclosure_ordinal: req.temporal.max_disclosure_ordinal,
                allow_non_current: req.access_policy == AccessPolicy::AllowHistorical,
                temporal_min: req.temporal.valid_start_unix_ms,
                temporal_max: req.temporal.valid_end_unix_ms,
                limit: 50_000,
            };
            let mut entries = db.query_eligible_numerical_entries(
                actor,
                &num_q,
                Some(&p.space_id_hex),
            )?;
            let mut bridged_spaces = false;
            if entries.is_empty()
                && let Some(policy) = compatibility_policy
                && policy.allow_cross_backend_read
            {
                let all_entries = db.query_eligible_numerical_entries(actor, &num_q, None)?;
                entries = all_entries
                    .into_iter()
                    .filter(|e| {
                        registry
                            .evaluate_compatibility(
                                policy,
                                &p.space_id_hex,
                                &p.passport.producer_id,
                                p.passport.dimension,
                                &e.space_id,
                                &e.model_id,
                                e.dimension,
                            )
                            .compatible
                    })
                    .collect();
                bridged_spaces = !entries.is_empty();
            }
            if entries.is_empty() {
                warnings.push("No compatible space_id numerical entries in active generation".into());
                trace.push(OrganTraceEntry {
                    organ: AcquisitionOrgan::NumericalPlug,
                    status: OrganExecutionStatus::Unavailable,
                    candidate_count: 0,
                    elapsed_micros: t0.elapsed().as_micros() as u64,
                    detail: format!(
                        "No compatible space_id numerical entries in active generation (query_producer={} query_space={} bridged={bridged_spaces})",
                        p.passport.producer_id, p.space_id_hex
                    ),
                });
            } else {
                let index_space = entries[0].space_id.clone();
                let index_producer = entries[0].model_id.clone();
                let q_vec = p.embed_query(&prepared.original_query)?;
                let mut approx_scored: Vec<(usize, f32)> = entries
                    .iter()
                    .enumerate()
                    .map(|(i, e)| (i, score_tq4_dot(&q_vec, &e.tq4_codes, e.tq4_scale)))
                    .collect();
                approx_scored.sort_by(|a, b| b.1.total_cmp(&a.1));
                let shortlist_n = req.budgets.shortlist_depth.min(approx_scored.len());
                let mut refined: Vec<(usize, f32, bool)> = approx_scored[..shortlist_n]
                    .iter()
                    .map(|&(idx, tq_score)| {
                        if let Some(exact_bytes) = entries[idx].exact_f32.as_deref()
                            && let Some(exact_s) = exact_dot_f32_le(&q_vec, exact_bytes)
                        {
                            (idx, exact_s, true)
                        } else {
                            (idx, tq_score, false)
                        }
                    })
                    .collect();
                refined.sort_by(|a, b| b.1.total_cmp(&a.1));
                let top_n = req.budgets.max_candidates_per_organ.min(refined.len());
                let mut num_hits = Vec::with_capacity(top_n);
                for (rank_idx, &(idx, score, exact_backed)) in refined[..top_n].iter().enumerate() {
                    let e = &entries[idx];
                    if let Ok(rec) = db.read_record(
                        actor,
                        &RecordRef {
                            key: e.key.clone(),
                            revision_id: e.revision_id.clone(),
                        },
                    ) {
                        if !req.families.is_empty()
                            && !req.families.contains(&rec.envelope.family_data.family())
                        {
                            continue;
                        }
                        let mut cand = candidate_from_stored(
                            &rec,
                            true,
                            AcquisitionOrgan::NumericalPlug,
                            score as f64,
                            rank_idx + 1,
                            format!(
                                "The Plug TQ4 shortlist(d={shortlist_n}) exact_backed={exact_backed} query_producer={} query_space={} index_space={} bridged={bridged_spaces}",
                                p.passport.producer_id, p.space_id_hex, e.space_id
                            ),
                        );
                        cand.span = Some((e.byte_start, e.byte_end));
                        cand.generation_id = Some(e.generation_id.clone());
                        if let Some(first) = cand.contributing_organs.first_mut() {
                            first.generation_id = Some(e.generation_id.clone());
                        }
                        num_hits.push(cand);
                    }
                }
                discovered_total += num_hits.len();
                exposed_total += num_hits.len();
                trace.push(OrganTraceEntry {
                    organ: AcquisitionOrgan::NumericalPlug,
                    status: OrganExecutionStatus::Executed,
                    candidate_count: num_hits.len(),
                    elapsed_micros: t0.elapsed().as_micros() as u64,
                    detail: format!(
                        "Model={} query_space={} index_producer={} index_space={} bridged={} dim={}",
                        p.passport.producer_id,
                        p.space_id_hex,
                        index_producer,
                        index_space,
                        bridged_spaces,
                        p.passport.dimension
                    ),
                });
                candidates.extend(num_hits);
            }
            }
        } else {
            let reason = if !plug_available {
                "The Plug daemon unavailable; deterministic recall active"
            } else {
                "No active NumericalTq4 generation for domain"
            };
            warnings.push(reason.into());
            trace.push(OrganTraceEntry {
                organ: AcquisitionOrgan::NumericalPlug,
                status: OrganExecutionStatus::Unavailable,
                candidate_count: 0,
                elapsed_micros: t0.elapsed().as_micros() as u64,
                detail: reason.into(),
            });
        }
    }

    // 5. Bounded Graph-Guided Acquisition (traverse relations on top seed candidates)
    if req.budgets.enable_graph && !candidates.is_empty() && req.budgets.max_graph_hops > 0 {
        let t0 = Instant::now();
        let seeds: Vec<RecordRef> = candidates
            .iter()
            .take(8)
            .map(|c| RecordRef {
                key: c.key.clone(),
                revision_id: c.revision_id.clone(),
            })
            .collect();
        let mut visited: HashSet<(String, String)> = seeds
            .iter()
            .map(|s| (s.key.physical_id(), s.revision_id.clone()))
            .collect();
        let mut frontier = seeds;
        let mut graph_hits = Vec::new();
        let mut rank = 1usize;

        for _hop in 0..req.budgets.max_graph_hops {
            let mut next_frontier = Vec::new();
            for node in &frontier {
                let fwd = db.relations_from_record(actor, node).unwrap_or_default();
                let rev = db.relations_to_record(actor, node).unwrap_or_default();
                for r in fwd.into_iter().chain(rev) {
                    relationships.push(AcquiredRelationship {
                        relation_id: r.relation_id.clone(),
                        kind: r.relation_kind.clone(),
                        from: r.from.clone(),
                        to: r.to.clone(),
                        rationale: r.rationale.clone(),
                    });
                    let neighbor = if &r.from == node { r.to } else { r.from };
                    if visited.insert((neighbor.key.physical_id(), neighbor.revision_id.clone()))
                        && let Ok(stored) = db.read_record(actor, &neighbor)
                    {
                        if !req.families.is_empty()
                            && !req.families.contains(&stored.envelope.family_data.family())
                        {
                            continue;
                        }
                        if rank <= req.budgets.max_candidates_per_organ {
                            graph_hits.push(candidate_from_stored(
                                &stored,
                                true,
                                AcquisitionOrgan::RegisteredGraph,
                                0.5 / (rank as f64),
                                rank,
                                format!("Graph edge {} ({})", r.relation_kind, r.rationale),
                            ));
                            rank += 1;
                            next_frontier.push(neighbor);
                        }
                    }
                }
            }
            if next_frontier.is_empty() {
                break;
            }
            frontier = next_frontier;
        }
        discovered_total += graph_hits.len();
        exposed_total += graph_hits.len();
        trace.push(OrganTraceEntry {
            organ: AcquisitionOrgan::RegisteredGraph,
            status: OrganExecutionStatus::Executed,
            candidate_count: graph_hits.len(),
            elapsed_micros: t0.elapsed().as_micros() as u64,
            detail: format!("Graph hops <= {}, edges collected: {}", req.budgets.max_graph_hops, relationships.len()),
        });
        candidates.extend(graph_hits);
    }

    // 6. Optional Frozen Pharos/Reality Bridge (delegates to existing compiled organ without duplication)
    if req.budgets.enable_pharos_organ
        && let Some(cfg) = pharos
    {
        let t0 = Instant::now();
        match invoke_frozen_pharos_gateway(cfg) {
            Ok((gen_id, occ_count)) => {
                trace.push(OrganTraceEntry {
                    organ: AcquisitionOrgan::PharosExact,
                    status: OrganExecutionStatus::Executed,
                    candidate_count: occ_count,
                    elapsed_micros: t0.elapsed().as_micros() as u64,
                    detail: format!("Frozen Pharos/Reality gateway generation={gen_id}"),
                });
            }
            Err(err) => {
                warnings.push(format!("Frozen Pharos gateway unavailable: {err}"));
                trace.push(OrganTraceEntry {
                    organ: AcquisitionOrgan::PharosExact,
                    status: OrganExecutionStatus::Unavailable,
                    candidate_count: 0,
                    elapsed_micros: t0.elapsed().as_micros() as u64,
                    detail: err,
                });
            }
        }
    }

    Ok(OrganGatherResult {
        candidates,
        relationships,
        trace,
        discovered_total,
        exposed_total,
        capsule_loaded,
        warnings,
    })
}

pub fn score_bm25f(
    entries: &[StoredContextualEntry],
    terms: &[String],
    identities: &[String],
    max_hits: usize,
) -> Vec<RecallCandidate> {
    if entries.is_empty() {
        return Vec::new();
    }
    let mut query_terms: Vec<String> = terms.to_vec();
    for id in identities {
        for t in tokenize_lower(id) {
            if !query_terms.contains(&t) {
                query_terms.push(t);
            }
        }
    }
    if query_terms.is_empty() {
        return entries
            .iter()
            .take(max_hits)
            .enumerate()
            .map(|(i, e)| {
                candidate_from_contextual(
                    e.clone(),
                    AcquisitionOrgan::ContextualLexical,
                    1.0 / ((i + 1) as f64),
                    i + 1,
                    "Authorized scan (empty query terms)".into(),
                )
            })
            .collect();
    }

    let n_q = query_terms.len();
    let mut df = vec![0usize; n_q];
    let q_idx_map: HashMap<&str, usize> = query_terms
        .iter()
        .enumerate()
        .map(|(i, t)| (t.as_str(), i))
        .collect();

    let mut per_entry_counts: Vec<(usize, Vec<(u32, u32)>)> = Vec::with_capacity(entries.len());
    let mut total_len = 0usize;
    for e in entries {
        let mut dl = 0usize;
        let mut counts: Vec<(u32, u32)> = vec![(0, 0); n_q];
        let mut seen_bits = vec![false; n_q];

        for_each_bm25_token(&e.title, |tok| {
            dl += 2;
            if let Some(&qi) = q_idx_map.get(tok) {
                counts[qi].0 += 1;
                seen_bits[qi] = true;
            }
        });
        for_each_bm25_token(&e.contextual_keys_text, |tok| {
            dl += 2;
            if let Some(&qi) = q_idx_map.get(tok) {
                counts[qi].0 += 1;
                seen_bits[qi] = true;
            }
        });
        for_each_bm25_token(&e.body_text, |tok| {
            dl += 1;
            if let Some(&qi) = q_idx_map.get(tok) {
                counts[qi].1 += 1;
                seen_bits[qi] = true;
            }
        });
        total_len += dl;
        for (qi, seen) in seen_bits.into_iter().enumerate() {
            if seen {
                df[qi] += 1;
            }
        }
        per_entry_counts.push((dl, counts));
    }

    let n = entries.len() as f64;
    let avg_dl = (total_len as f64 / n).max(1.0);
    const K1: f64 = 1.2;
    const B: f64 = 0.75;

    let mut scored: Vec<(usize, f64)> = Vec::new();
    for (idx, (dl, counts)) in per_entry_counts.iter().enumerate() {
        let dl_f = *dl as f64;
        let mut s = 0.0f64;
        for (qi, &(tf_ctx, tf_body)) in counts.iter().enumerate() {
            let tf = (tf_ctx as f64) * 2.0 + (tf_body as f64);
            if tf <= 0.0 {
                continue;
            }
            let doc_freq = df[qi] as f64;
            let idf = ((n - doc_freq + 0.5) / (doc_freq + 0.5) + 1.0).ln();
            let norm = tf * (K1 + 1.0) / (tf + K1 * (1.0 - B + B * dl_f / avg_dl));
            s += idf * norm;
        }
        if s > 0.0 {
            scored.push((idx, s));
        }
    }
    scored.sort_by(|a, b| {
        b.1.total_cmp(&a.1)
            .then_with(|| entries[a.0].key.local_id.cmp(&entries[b.0].key.local_id))
            .then_with(|| entries[a.0].byte_start.cmp(&entries[b.0].byte_start))
    });
    scored.truncate(max_hits);
    scored
        .into_iter()
        .enumerate()
        .map(|(rank_idx, (idx, score))| {
            candidate_from_contextual(
                entries[idx].clone(),
                AcquisitionOrgan::ContextualLexical,
                score,
                rank_idx + 1,
                format!("Contextual BM25F score={score:.4}"),
            )
        })
        .collect()
}

fn run_raw_lexical_fallback(
    db: &Database,
    actor: &RequestActor,
    req: &RecallRequest,
    terms: &[String],
    max_hits: usize,
) -> Result<Vec<RecallCandidate>, RecallError> {
    let summaries = db.list_record_revisions_for_recall(
        actor,
        &req.domain_id,
        &req.families,
        req.branch_id.as_deref(),
        2_000,
    )?;
    let mut scored: Vec<(orraea_foundation::StoredRecord, bool, f64)> = Vec::new();
    for s in summaries {
        let revs = if req.access_policy == AccessPolicy::AllowHistorical {
            db.history(actor, &s.key)
                .unwrap_or_else(|_| vec![s.revision_id.clone()])
        } else {
            vec![s.revision_id.clone()]
        };
        for rev_id in revs {
            let is_cur = rev_id == s.revision_id;
            if let Ok(rec) = db.read_record(
                actor,
                &RecordRef {
                    key: s.key.clone(),
                    revision_id: rev_id,
                },
            ) {
                if req.access_policy == AccessPolicy::CurrentOnly
                    && rec.envelope.lifecycle == orraea_foundation::Lifecycle::Withdrawn
                {
                    continue;
                }
                let text = String::from_utf8_lossy(&rec.payload).to_lowercase();
                let title = rec.envelope.title.to_lowercase();
                let mut hits = 0.0f64;
                for t in terms {
                    if title.contains(t) {
                        hits += 2.0;
                    }
                    if text.contains(t) {
                        hits += 1.0;
                    }
                }
                if hits > 0.0 || terms.is_empty() {
                    scored.push((rec, is_cur, hits.max(0.1)));
                }
            }
        }
    }
    scored.sort_by(|a, b| {
        b.2.total_cmp(&a.2)
            .then_with(|| a.0.key.local_id.cmp(&b.0.key.local_id))
    });
    scored.truncate(max_hits);
    Ok(scored
        .into_iter()
        .enumerate()
        .map(|(i, (rec, is_cur, sc))| {
            candidate_from_stored(
                &rec,
                is_cur,
                AcquisitionOrgan::RawSourceFallback,
                sc,
                i + 1,
                "Raw authoritative scan fallback".into(),
            )
        })
        .collect())
}

fn invoke_frozen_pharos_gateway(cfg: &PharosBridgeConfig) -> Result<(String, usize), String> {
    let mut gw = Command::new(&cfg.gateway_exe)
        .args([
            "--database",
            cfg.database.to_str().unwrap_or_default(),
            "--host-policy",
            cfg.host_policy.to_str().unwrap_or_default(),
            "--identity-policy",
            cfg.identity_policy.to_str().unwrap_or_default(),
            "--organ-sha256",
            &cfg.organ_sha256,
            "--reality",
        ])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("spawn gateway: {e}"))?;
    let mut stdin = gw.stdin.take().ok_or("no stdin")?;
    let mut stdout = BufReader::new(gw.stdout.take().ok_or("no stdout")?);
    let send = |stdin: &mut std::process::ChildStdin, v: Value| -> Result<(), String> {
        writeln!(stdin, "{}", serde_json::to_string(&v).map_err(|e| e.to_string())?)
            .map_err(|e| e.to_string())?;
        stdin.flush().map_err(|e| e.to_string())
    };
    let read = |stdout: &mut BufReader<std::process::ChildStdout>| -> Result<Value, String> {
        let mut line = String::new();
        if stdout.read_line(&mut line).map_err(|e| e.to_string())? == 0 {
            return Err("gateway EOF".into());
        }
        serde_json::from_str(&line).map_err(|e| e.to_string())
    };
    send(
        &mut stdin,
        json!({"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"orraea-recall","version":"2.0"}}}),
    )?;
    let _ = read(&mut stdout)?;
    send(
        &mut stdin,
        json!({"jsonrpc":"2.0","method":"notifications/initialized"}),
    )?;
    send(
        &mut stdin,
        json!({"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"pharos_activate","arguments":{"profile":"v3","authorities":cfg.authorities,"structural":true}}}),
    )?;
    let _ = read(&mut stdout)?;
    let res_id = cfg
        .target_resource_id
        .as_deref()
        .unwrap_or("jn-harbor");
    send(
        &mut stdin,
        json!({"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"reality_build","arguments":{"resource_id":res_id,"mode":"composed","neural_mode":"deterministic_only"}}}),
    )?;
    let build = read(&mut stdout)?;
    send(
        &mut stdin,
        json!({"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"pharos_acquire","arguments":{"resources":[res_id],"mode":"exact"}}}),
    )?;
    let acq = read(&mut stdout)?;
    drop(stdin);
    let _ = gw.wait();
    let gen_id = build
        .pointer("/result/structuredContent/data/manifest/graph_generation_id")
        .and_then(Value::as_str)
        .unwrap_or("unknown")
        .to_owned();
    let occs = acq
        .pointer("/result/structuredContent/data/sources/0/occurrences")
        .and_then(Value::as_array)
        .map(Vec::len)
        .unwrap_or(0);
    Ok((gen_id, occs))
}

pub(crate) fn candidate_from_contextual(
    e: StoredContextualEntry,
    organ: AcquisitionOrgan,
    score: f64,
    rank: usize,
    note: String,
) -> RecallCandidate {
    let gen_id = e.generation_id.clone();
    RecallCandidate {
        key: e.key,
        revision_id: e.revision_id,
        is_current: e.is_current,
        branch_id: e.branch_id,
        family: e.family,
        lifecycle: e.lifecycle,
        resolution: e.resolution,
        span: Some((e.byte_start, e.byte_end)),
        observation_id: Some(e.entry_id),
        organ,
        raw_score: score,
        raw_rank: rank,
        fused_rrf_score: 0.0,
        generation_id: Some(gen_id.clone()),
        title: e.title,
        speaker_or_author: e.speaker_id.or(Some(e.owner_principal_id)),
        temporal_min: e.temporal_min,
        temporal_max: e.temporal_max,
        relationships: e.relationships,
        contributing_organs: vec![OrganContribution {
            organ,
            raw_score: score,
            raw_rank: rank,
            generation_id: Some(gen_id),
            note,
        }],
    }
}

fn candidate_from_stored(
    rec: &orraea_foundation::StoredRecord,
    is_current: bool,
    organ: AcquisitionOrgan,
    score: f64,
    rank: usize,
    note: String,
) -> RecallCandidate {
    let tmin = rec.temporal_coordinates.iter().filter_map(|t| t.lower_bound).min();
    let tmax = rec.temporal_coordinates.iter().filter_map(|t| t.upper_bound).max();
    RecallCandidate {
        key: rec.key.clone(),
        revision_id: rec.revision_id.clone(),
        is_current,
        branch_id: rec.envelope.branch_id.clone(),
        family: rec.envelope.family_data.family(),
        lifecycle: rec.envelope.lifecycle,
        resolution: ResolutionKind::Record,
        span: Some((0, rec.payload.len() as u64)),
        observation_id: None,
        organ,
        raw_score: score,
        raw_rank: rank,
        fused_rrf_score: 0.0,
        generation_id: None,
        title: rec.envelope.title.clone(),
        speaker_or_author: Some(rec.envelope.owner_principal_id.clone()),
        temporal_min: tmin,
        temporal_max: tmax,
        relationships: vec![],
        contributing_organs: vec![OrganContribution {
            organ,
            raw_score: score,
            raw_rank: rank,
            generation_id: None,
            note,
        }],
    }
}

/// Keeps helper for checking non-retracted status cleanly across callers.
#[allow(dead_code)]
pub(crate) fn is_withdrawn(lifecycle: Lifecycle) -> bool {
    matches!(lifecycle, Lifecycle::Withdrawn | Lifecycle::Rejected)
}

#[allow(dead_code)]
pub(crate) fn group_by_resource_order(cands: &[RecallCandidate]) -> BTreeMap<(String, String), Vec<usize>> {
    let mut map: BTreeMap<(String, String), Vec<usize>> = BTreeMap::new();
    for (i, c) in cands.iter().enumerate() {
        map.entry((c.key.domain_id.clone(), c.key.local_id.clone()))
            .or_default()
            .push(i);
    }
    map
}
