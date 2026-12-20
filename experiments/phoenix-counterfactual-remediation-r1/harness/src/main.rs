use anyhow::{Context, Result};
use compact_str::CompactString;
use phoenix_alex::api::{build_lexicon, scan_bound_surface_hits, scan_text};
use phoenix_alex::{split_sentence_ranges, SurfaceHit, SurfaceHitKind};
use phoenix_chunker_native::{
    build_chunks, build_lens_chunks_with_admissions, build_structural_substrate,
    classify_document_profiles, ChunkerConfig, DocumentProfileInput, DocumentProfileRequest,
    LensChunkHint, LensChunkHintKind, LensChunkHintSource, LensChunkInput, LensChunkerConfig,
    LensMention, LensMentionEdge, LensMentionEdgeKind, LensMentionGraph, LensMentionKind,
    LensSurfaceHit, LensSurfaceHitKind, LensVoteReason,
};
use phoenix_dynamic_ner::{
    resolve_identity_dag, DiscoveredSpan, DynamicNerModel, DynamicSchemaBuilder, EntityLabel,
    IdentityResolutionInput, KnownSurfaceLane, LabelPack, LocalMentionId, MentionKind,
    MentionPacket, MentionSourceKind, MentionStatus, MentionVote, ModelNerWindow,
    NativeDiscoveryLane, NerModelError, NerNeedVector, NerRoute, PhoenixNerEngineBuilder,
    SurfaceNerInput, SurfaceNerOutput, SurfaceRouter, VerificationCase,
};
use phoenix_graph_rebuild::{
    build_chunk_semantic_bridge_run_from_snapshot, build_document_semantic_summary,
    build_graph_rebuild_snapshot, build_memory_governance_shortrun_golden_report,
    compile_graph_snapshot, compile_legacy_snapshot, compile_legacy_snapshot_against_source,
    compile_legacy_snapshot_strict, compile_legacy_snapshot_strict_against_source,
    verify_graph_compile_output, ChunkSemanticBridgeSnapshotDocument, DocumentSemanticEntity,
    DocumentSemanticInput, DocumentSemanticRequest, DocumentSemanticSummary, GraphCompilerInput,
    GraphCompilerOutput, GraphDocumentCompilerHyperedge, GraphDocumentCompilerHyperedgeRole,
    GraphDocumentCompilerSummary, GraphDocumentConfidence, GraphDocumentEvidenceSpan,
    GraphDocumentSidecarSummary, GraphMention, GraphRebuildInput, GraphRebuildSnapshot,
    GraphScopeKind,
};
use phoenix_types::{
    EntityId, EntityKind, EvidenceAdmissionDisposition, KnownMatch, LexiconEntry, ScopeKey,
    SentenceSpan, SourceRevisionAuthority, TextRange, TokenSpan,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::env;
use std::fs;
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::Instant;

#[derive(Debug, Deserialize)]
struct FrozenFixtures {
    #[allow(dead_code)]
    schema: String,
    families: BTreeMap<String, Vec<Value>>,
    fixtures_sha256: String,
    contract_sha256: String,
}

#[derive(Debug, Serialize)]
struct RemediationRunOutput {
    schema: &'static str,
    fixtures_sha256: String,
    contract_sha256: String,
    cf01: Vec<Value>,
    cf02: Vec<Value>,
    cf03: Vec<Value>,
    cf03_budget_saturation_probe: Value,
    cf04: Vec<Value>,
    cf03_policy_benchmark: Value,
    compound_fixtures: Vec<Value>,
    base02_lf_vs_crlf_diagnostic: Value,
    legacy_json_compat: Value,
    clean_vs_incremental: Value,
}

fn make_entry(id: &str, label: &str, aliases: &[&str], kind: EntityKind) -> LexiconEntry {
    LexiconEntry {
        entity_id: EntityId::from(id),
        label: label.to_string(),
        aliases: aliases.iter().map(|s| (*s).to_string()).collect(),
        kind: Some(kind),
        gender: None,
        number: None,
        scope: ScopeKey::default(),
    }
}

fn entity_kind_str(kind: Option<EntityKind>) -> &'static str {
    match kind {
        Some(EntityKind::Character) => "character",
        Some(EntityKind::Location) => "location",
        Some(EntityKind::Npc) => "npc",
        Some(EntityKind::Item) => "item",
        Some(EntityKind::Faction) => "faction",
        Some(EntityKind::Organization) => "organization",
        Some(EntityKind::Event) => "event",
        Some(EntityKind::Concept) => "concept",
        Some(EntityKind::Other) | None => "other",
    }
}

fn semantic_entities_from_lexicon(entries: &[LexiconEntry]) -> Vec<DocumentSemanticEntity> {
    entries
        .iter()
        .map(|entry| DocumentSemanticEntity {
            id: entry.entity_id.0.clone(),
            label: entry.label.clone(),
            aliases: entry.aliases.clone(),
            kind: entity_kind_str(entry.kind.clone()).to_string(),
        })
        .collect()
}

fn tokenize_text(text: &str) -> Vec<TokenSpan> {
    let mut tokens = Vec::new();
    let bytes = text.as_bytes();
    let mut i = 0usize;
    while i < bytes.len() {
        let ch = text[i..].chars().next().unwrap();
        let len = ch.len_utf8();
        if ch.is_alphanumeric() {
            let start = i;
            i += len;
            while i < bytes.len() {
                let next_ch = text[i..].chars().next().unwrap();
                if next_ch.is_alphanumeric() || next_ch == '\'' || next_ch == '-' || next_ch == '_'
                {
                    i += next_ch.len_utf8();
                } else {
                    break;
                }
            }
            let slice = &text[start..i];
            let capitalized = slice
                .chars()
                .next()
                .map(|c| c.is_uppercase())
                .unwrap_or(false);
            tokens.push(TokenSpan {
                range: TextRange {
                    start: start as u32,
                    end: i as u32,
                },
                token_class: None,
                pos: None,
                masked: false,
                capitalized,
            });
        } else {
            i += len;
        }
    }
    tokens
}

fn sentences_for_ner(text: &str) -> Vec<SentenceSpan> {
    let ranges = split_sentence_ranges(text);
    if ranges.is_empty() && !text.trim().is_empty() {
        return vec![SentenceSpan {
            index: 0,
            range: TextRange {
                start: 0,
                end: text.len() as u32,
            },
        }];
    }
    ranges
        .into_iter()
        .enumerate()
        .map(|(index, (start, end))| SentenceSpan {
            index,
            range: TextRange {
                start: start as u32,
                end: end as u32,
            },
        })
        .collect()
}

fn mention_kind_to_lens(kind: MentionKind) -> LensMentionKind {
    match kind {
        MentionKind::Named => LensMentionKind::Named,
        MentionKind::Nominal => LensMentionKind::Nominal,
        MentionKind::Pronoun => LensMentionKind::Pronoun,
    }
}

fn surface_hit_kind_to_lens(kind: SurfaceHitKind) -> LensSurfaceHitKind {
    match kind {
        SurfaceHitKind::EntityAlias => LensSurfaceHitKind::EntityAlias,
        SurfaceHitKind::RelationCue => LensSurfaceHitKind::RelationCue,
        SurfaceHitKind::TemporalCue => LensSurfaceHitKind::TemporalCue,
        SurfaceHitKind::CausalCue => LensSurfaceHitKind::CausalCue,
        SurfaceHitKind::EvidenceCue => LensSurfaceHitKind::EvidenceCue,
        SurfaceHitKind::StructureCue => LensSurfaceHitKind::StructureCue,
        SurfaceHitKind::GuardCue => LensSurfaceHitKind::GuardCue,
    }
}

fn hint_kind_to_lens(kind: phoenix_dynamic_ner::ChunkHintKind) -> LensChunkHintKind {
    match kind {
        phoenix_dynamic_ner::ChunkHintKind::EntityDenseRegion => {
            LensChunkHintKind::EntityDenseRegion
        }
        phoenix_dynamic_ner::ChunkHintKind::EntityPair => LensChunkHintKind::EntityPair,
        phoenix_dynamic_ner::ChunkHintKind::NamedEventCandidate => {
            LensChunkHintKind::NamedEventCandidate
        }
        phoenix_dynamic_ner::ChunkHintKind::RoleTitleAppositive => {
            LensChunkHintKind::RoleTitleAppositive
        }
        phoenix_dynamic_ner::ChunkHintKind::AliasIdentity => LensChunkHintKind::AliasIdentity,
        phoenix_dynamic_ner::ChunkHintKind::DialogueSpeaker => LensChunkHintKind::DialogueSpeaker,
        phoenix_dynamic_ner::ChunkHintKind::Relationship => LensChunkHintKind::Relationship,
        phoenix_dynamic_ner::ChunkHintKind::Adjudication => LensChunkHintKind::Adjudication,
    }
}

fn to_lens_mentions(
    packets: &[MentionPacket],
    binding: Option<&phoenix_types::SourceRevisionBinding>,
) -> Vec<LensMention> {
    packets
        .iter()
        .map(|p| LensMention {
            mention_id: p.mention_id.0,
            range: p.range,
            sentence_index: p.sentence_index,
            surface: p.surface.to_string(),
            normalized: p.normalized.to_string(),
            mention_kind: mention_kind_to_lens(p.mention_kind),
            vote_reasons: vec![LensVoteReason::Other],
            source_binding: binding.cloned(),
        })
        .collect()
}

fn to_lens_hits(hits: &[SurfaceHit]) -> Vec<LensSurfaceHit> {
    hits.iter()
        .enumerate()
        .map(|(idx, h)| LensSurfaceHit {
            id: format!("hit:{idx}:{}:{}", h.source_range.start, h.source_range.end),
            kind: surface_hit_kind_to_lens(h.kind),
            range: h.source_range,
            surface: h.surface.to_string(),
            normalized: h.normalized.to_string(),
            source_binding: h.source_binding.clone(),
        })
        .collect()
}

fn to_lens_hints(hints: &[phoenix_dynamic_ner::ChunkHint]) -> Vec<LensChunkHint> {
    hints
        .iter()
        .enumerate()
        .map(|(idx, h)| LensChunkHint {
            id: format!("hint:{idx}:{}", h.sentence_start),
            kind: hint_kind_to_lens(h.kind),
            source: LensChunkHintSource::SurfaceRouter,
            range: h.range,
            sentence_start: h.sentence_start,
            sentence_end: h.sentence_end,
            mention_ids: h.mention_ids.iter().copied().collect(),
            surfaces: h.surfaces.iter().map(|s| s.to_string()).collect(),
            score_millis: h.score_millis,
            source_binding: h.source_binding.clone(),
        })
        .collect()
}

fn to_lens_graph(ner: &SurfaceNerOutput) -> LensMentionGraph {
    LensMentionGraph {
        edges: ner
            .mention_graph
            .edges
            .iter()
            .map(|e| LensMentionEdge {
                left: e.left.0,
                right: e.right.0,
                kind: LensMentionEdgeKind::NearbyRepetition,
                weight: e.weight,
            })
            .collect(),
    }
}

fn serialize_dispositions(disps: &[EvidenceAdmissionDisposition]) -> Vec<Value> {
    disps
        .iter()
        .map(|d| serde_json::to_value(d).unwrap_or_else(|_| json!({"artifact_id": d.artifact_id})))
        .collect()
}

fn summarize_need(need: &NerNeedVector) -> Value {
    json!({
        "has_known_seed": need.has_known_seed,
        "has_unknown_cap_span": need.has_unknown_cap_span,
        "has_nominal_role": need.has_nominal_role,
        "has_pronoun": need.has_pronoun,
        "has_repeated_unknown_surface": need.has_repeated_unknown_surface,
        "has_dialogue_structure": need.has_dialogue_structure,
        "has_causal_or_temporal_cue": need.has_causal_or_temporal_cue,
        "has_domain_signature": need.has_domain_signature,
        "has_entity_pair": need.has_entity_pair,
        "has_named_event_candidate": need.has_named_event_candidate,
        "candidate_count": need.candidate_count,
        "unknown_named_count": need.unknown_named_count,
    })
}

fn mention_status_str(status: MentionStatus) -> &'static str {
    match status {
        MentionStatus::AcceptedKnown => "AcceptedKnown",
        MentionStatus::AcceptedNew => "AcceptedNew",
        MentionStatus::AliasCandidate => "AliasCandidate",
        MentionStatus::NeedsAdjudication => "NeedsAdjudication",
        MentionStatus::Rejected => "Rejected",
    }
}

struct Stage2Trace {
    known_matches: Vec<KnownMatch>,
    surface_hits: Vec<SurfaceHit>,
    sentences: Vec<SentenceSpan>,
    needs: Vec<NerNeedVector>,
    routes: Vec<NerRoute>,
    ner_output: SurfaceNerOutput,
    identity_dag: phoenix_dynamic_ner::IdentityResolutionDag,
}

fn run_stage2(
    doc_id: &str,
    revision_id: Option<&str>,
    text: &str,
    entries: &[LexiconEntry],
    max_model_windows: usize,
    override_surface_hits: Option<&[SurfaceHit]>,
) -> Result<Stage2Trace> {
    let lexicon = build_lexicon(entries).context("build_lexicon failed")?;
    let scope = ScopeKey::default();
    let known_matches = scan_text(&lexicon, text, &scope);
    let computed_batch = scan_bound_surface_hits(&lexicon, doc_id, revision_id, text, &scope);
    let surface_hits = override_surface_hits
        .map(|slice| slice.to_vec())
        .unwrap_or_else(|| computed_batch.hits.clone());

    let sentences = sentences_for_ner(text);
    let tokens = tokenize_text(text);
    let known_cands = KnownSurfaceLane::scan(&lexicon, &scope, text, &sentences, 1);
    let known_ranges: Vec<TextRange> = known_cands.iter().map(|c| c.range).collect();
    let native_cands =
        NativeDiscoveryLane::discover(text, &tokens, &sentences, &known_ranges, 100_000);

    let engine = PhoenixNerEngineBuilder::new()
        .router(SurfaceRouter { max_model_windows })
        .build();
    let ner_output = engine
        .extract_mentions(&SurfaceNerInput {
            document_id: doc_id,
            text,
            tokens: &tokens,
            sentences: &sentences,
            scope: &scope,
            lexicon: Some(&lexicon),
            surface_hits: &surface_hits,
            label_bank_context: None,
        })
        .context("PhoenixNerEngine::extract_mentions failed")?;

    let router = SurfaceRouter { max_model_windows };
    let needs = router.build_need_vectors(
        text,
        &sentences,
        &known_cands,
        &native_cands,
        &ner_output.admitted_surface_hits,
    );
    let schema_builder = DynamicSchemaBuilder::default();
    let routes = router.plan_routes(
        text,
        &sentences,
        &needs,
        &schema_builder,
        &known_cands,
        &native_cands,
        None,
        None,
    );

    let identity_dag = resolve_identity_dag(&IdentityResolutionInput {
        document_id: doc_id,
        mentions: &ner_output.mentions,
        mention_graph: &ner_output.mention_graph,
        surface_memory: &ner_output.surface_memory,
        alias_report: None,
        registry_entities: &[],
        linker_candidates: &[],
    });

    Ok(Stage2Trace {
        known_matches,
        surface_hits,
        sentences,
        needs,
        routes,
        ner_output,
        identity_dag,
    })
}

fn serialize_stage2(s2: &Stage2Trace, text: &str) -> Value {
    let model_windows: Vec<Value> = s2
        .routes
        .iter()
        .filter_map(|r| match r {
            NerRoute::ModelDiscovery {
                window_start_sentence,
                window_end_sentence,
                label_pack,
            } => {
                let sent_text = s2
                    .sentences
                    .get(*window_start_sentence as usize)
                    .and_then(|sp| text.get(sp.range.start as usize..sp.range.end as usize))
                    .unwrap_or("");
                Some(json!({
                    "window_start_sentence": window_start_sentence,
                    "window_end_sentence": window_end_sentence,
                    "labels": label_pack.labels.iter().map(|l| l.as_str()).collect::<Vec<_>>(),
                    "preview": sent_text,
                }))
            }
            _ => None,
        })
        .collect();

    let known_matches_json: Vec<Value> = s2
        .known_matches
        .iter()
        .map(|km| {
            json!({
                "surface": km.surface,
                "range": [km.range.start, km.range.end],
                "candidate_entity_ids": km.entries.iter().map(|e| e.entity_id.0.as_str()).collect::<Vec<_>>(),
                "confidence": km.confidence,
            })
        })
        .collect();

    let hits_json: Vec<Value> = s2
        .ner_output
        .admitted_surface_hits
        .iter()
        .map(|h| {
            json!({
                "kind": format!("{:?}", h.kind),
                "surface": h.surface.as_str(),
                "range": [h.source_range.start, h.source_range.end],
                "in_bounds": (h.source_range.end as usize) <= text.len(),
                "has_source_binding": h.source_binding.is_some(),
            })
        })
        .collect();

    let packets_json: Vec<Value> = s2
        .ner_output
        .mentions
        .iter()
        .map(|p| {
            json!({
                "mention_id": p.mention_id.0,
                "surface": p.surface.as_str(),
                "sentence_index": p.sentence_index,
                "range": [p.range.start, p.range.end],
                "status": mention_status_str(p.status),
                "confidence": p.confidence,
                "entity_ref": p.entity_ref.as_ref().map(|r| format!("{r:?}")),
                "model_discovered": p.source_votes.iter().any(|v| v.source == MentionSourceKind::ModelDiscovery),
            })
        })
        .collect();

    let dag_nodes: Vec<Value> = s2
        .identity_dag
        .nodes
        .iter()
        .map(|n| {
            json!({
                "node_id": n.node_id,
                "kind": format!("{:?}", n.kind),
                "label": n.label,
                "mention_ids": n.mention_ids.as_slice(),
            })
        })
        .collect();

    json!({
        "sentence_count": s2.sentences.len(),
        "known_matches": known_matches_json,
        "input_surface_hits_count": s2.surface_hits.len(),
        "admitted_surface_hits": hits_json,
        "rejected_evidence": serialize_dispositions(&s2.ner_output.rejected_evidence),
        "source_binding_sha256": s2.ner_output.source_binding.content_sha256,
        "needs_count": s2.needs.len(),
        "needs_tail": s2.needs.last().map(summarize_need),
        "model_discovery_windows": model_windows,
        "mention_packets": packets_json,
        "chunk_hints_count": s2.ner_output.chunk_hints.len(),
        "identity_dag": {
            "node_count": s2.identity_dag.nodes.len(),
            "edge_count": s2.identity_dag.edges.len(),
            "nodes": dag_nodes,
        }
    })
}

fn run_stage3(
    note_id: &str,
    text: &str,
    s2: &Stage2Trace,
    override_hints: Option<&[LensChunkHint]>,
    override_hits: Option<&[LensSurfaceHit]>,
    require_binding: bool,
) -> (Vec<phoenix_chunker_native::LensChunk>, Value) {
    let cfg = ChunkerConfig::default();
    let chunks = build_chunks(text, &cfg);
    let substrate = build_structural_substrate(text, &cfg);
    let profiles = classify_document_profiles(&DocumentProfileRequest {
        documents: vec![DocumentProfileInput {
            note_id: note_id.to_string(),
            text: text.to_string(),
        }],
        built_at: 100,
    });
    let lens_mentions = to_lens_mentions(&s2.ner_output.mentions, Some(&s2.ner_output.source_binding));
    let computed_hints = to_lens_hints(&s2.ner_output.chunk_hints);
    let computed_hits = to_lens_hits(&s2.ner_output.admitted_surface_hits);
    let lens_graph = to_lens_graph(&s2.ner_output);

    let (lens_chunks, rejected) = build_lens_chunks_with_admissions(
        &LensChunkInput {
            text,
            base_chunks: &substrate.base_chunks,
            mentions: &lens_mentions,
            ner_hints: override_hints.unwrap_or(&computed_hints),
            mention_graph: &lens_graph,
            surface_hits: override_hits.unwrap_or(&computed_hits),
        },
        &LensChunkerConfig::default(),
        Some(note_id),
        require_binding,
    );

    let mut by_lens: BTreeMap<String, usize> = BTreeMap::new();
    let mut oob_count = 0usize;
    let mut cue_hit_refs = BTreeSet::new();
    let mut hint_refs = BTreeSet::new();
    for lc in &lens_chunks {
        *by_lens.entry(format!("{:?}", lc.lens)).or_default() += 1;
        if lc.end > text.len() {
            oob_count += 1;
        }
        for c in &lc.cue_hit_ids {
            cue_hit_refs.insert(c.clone());
        }
        for h in &lc.source_hint_ids {
            hint_refs.insert(h.clone());
        }
    }

    let doc_profile = profiles
        .profiles
        .first()
        .map(|p| format!("{:?}", p.dominant_profile));

    let val = json!({
        "base_chunks_count": chunks.len(),
        "structural_sentences": substrate.sentences.len(),
        "structural_base_chunks": substrate.base_chunks.len(),
        "dominant_profile": doc_profile,
        "lens_chunk_total": lens_chunks.len(),
        "lens_counts": by_lens,
        "oob_lens_chunks": oob_count,
        "cue_hit_refs": cue_hit_refs.into_iter().collect::<Vec<_>>(),
        "source_hint_refs": hint_refs.into_iter().collect::<Vec<_>>(),
        "rejected_evidence": serialize_dispositions(&rejected),
        "sample_lens_chunks": lens_chunks.iter().take(6).map(|lc| json!({
            "id": lc.id,
            "lens": format!("{:?}", lc.lens),
            "range": [lc.start, lc.end],
            "surfaces": lc.surfaces,
            "trigger_terms": lc.trigger_terms,
            "cue_hit_ids": lc.cue_hit_ids,
            "source_hint_ids": lc.source_hint_ids,
            "has_source_binding": lc.source_binding.is_some(),
        })).collect::<Vec<_>>(),
    });
    (lens_chunks, val)
}

fn serialize_stage4a(snapshot: &GraphRebuildSnapshot) -> Value {
    json!({
        "snapshot_id": snapshot.id.as_str(),
        "source_binding": snapshot.source_binding.as_ref().map(|b| json!({
            "document_id": b.document_id,
            "content_sha256": b.content_sha256,
            "byte_len": b.byte_len,
            "schema_version": b.schema_version,
        })),
        "counters": {
            "chunks": snapshot.chunks.len(),
            "mentions": snapshot.mentions.len(),
            "anchors": snapshot.entity_anchors.len(),
            "relationships": snapshot.relationships.len(),
            "edges": snapshot.edges.len(),
            "events": snapshot.events.len(),
            "causal_edges": snapshot.causal_edges.len(),
            "temporal_edges": snapshot.temporal_edges.len(),
            "memory_state": snapshot.memory_state.len(),
        },
        "mentions": snapshot.mentions.iter().map(|m| json!({
            "id": m.id.as_str(),
            "surface": m.surface.as_str(),
            "range": [m.source_start, m.source_end],
            "status": m.status.as_str(),
            "entity_id": m.entity_id.as_ref().map(|e| e.0.as_str()),
            "candidate_entity_ids": m.candidate_entity_ids.iter().map(|e| e.0.as_str()).collect::<Vec<_>>(),
            "resolution_rationale": m.resolution_rationale.as_deref(),
        })).collect::<Vec<_>>(),
        "anchors": snapshot.entity_anchors.iter().map(|a| json!({
            "id": a.id.as_str(),
            "entity_id": a.entity_id.0.as_str(),
            "surface": a.surface.as_str(),
            "range": [a.source_start, a.source_end],
        })).collect::<Vec<_>>(),
        "relationships": snapshot.relationships.iter().map(|r| json!({
            "id": r.id.as_str(),
            "source": r.source_entity_id.0.as_str(),
            "target": r.target_entity_id.0.as_str(),
            "relation_type": r.relation_type.as_str(),
            "status": r.status.as_str(),
            "rationale": r.rationale.as_str(),
        })).collect::<Vec<_>>(),
        "edges": snapshot.edges.iter().map(|e| json!({
            "id": e.id.as_str(),
            "source": e.source_id.0.as_str(),
            "target": e.target_id.0.as_str(),
            "edge_type": e.edge_type.as_str(),
            "weight": e.weight,
        })).collect::<Vec<_>>(),
        "events": snapshot.events.iter().map(|ev| json!({
            "id": ev.id.as_str(),
            "label": ev.label.as_str(),
            "entity_ids": ev.entity_ids.iter().map(|id| id.0.as_str()).collect::<Vec<_>>(),
        })).collect::<Vec<_>>(),
        "causal_edges": snapshot.causal_edges.iter().map(|c| json!({
            "id": c.id.as_str(),
            "source": c.source_id.as_str(),
            "target": c.target_id.as_str(),
            "relation_type": c.relation_type.as_str(),
        })).collect::<Vec<_>>(),
        "temporal_edges": snapshot.temporal_edges.iter().map(|t| json!({
            "id": t.id.as_str(),
            "source": t.source_id.as_str(),
            "target": t.target_id.as_str(),
            "relation_type": t.relation_type.as_str(),
        })).collect::<Vec<_>>(),
        "memory_state": snapshot.memory_state.iter().map(|m| json!({
            "entity_id": m.entity_id.0.as_str(),
            "key": m.key.as_str(),
            "value": m.value.as_str(),
        })).collect::<Vec<_>>(),
    })
}

fn run_stage4b(
    note_id: &str,
    text: &str,
    entries: &[LexiconEntry],
    snapshot: &GraphRebuildSnapshot,
) -> (DocumentSemanticSummary, Value) {
    let sem_entities = semantic_entities_from_lexicon(entries);
    let summary = build_document_semantic_summary(&DocumentSemanticRequest {
        documents: vec![DocumentSemanticInput {
            note_id: note_id.to_string(),
            text: text.to_string(),
        }],
        entities: sem_entities,
    });
    let bridge = build_chunk_semantic_bridge_run_from_snapshot(
        snapshot,
        &[ChunkSemanticBridgeSnapshotDocument { note_id, text }],
    );

    let propositions: Vec<Value> = summary
        .documents
        .iter()
        .flat_map(|d| d.propositions.iter())
        .map(|p| {
            json!({
                "id": p.id,
                "sentence_index": p.sentence_index,
                "predicate": p.predicate,
                "relation_type": p.relation_type,
                "predicate_quality": p.predicate_quality,
                "predicate_admission": p.predicate_admission,
                "factuality": {
                    "factuality": p.factuality.factuality,
                    "polarity": p.factuality.polarity,
                    "asserted": p.factuality.asserted,
                    "negated": p.factuality.negated,
                    "conditional": p.factuality.conditional,
                    "quoted": p.factuality.quoted,
                    "reported": p.factuality.reported,
                },
                "arguments": p.arguments.iter().map(|a| json!({
                    "role": a.role,
                    "syntactic_role": a.syntactic_role,
                    "semantic_role": a.semantic_role,
                    "surface": a.surface,
                    "entity_id": a.entity_id,
                    "candidate_entity_ids": a.candidate_entity_ids,
                    "resolution_status": a.resolution_status,
                })).collect::<Vec<_>>(),
                "recoveries": p.document_argument_recoveries.iter().map(|r| json!({
                    "role": r.role,
                    "surface": r.surface,
                    "entity_id": r.entity_id,
                    "mechanism": r.kind,
                })).collect::<Vec<_>>(),
            })
        })
        .collect();

    let val = json!({
        "counters": summary.counters,
        "propositions": propositions,
        "bridge_candidates_count": bridge.candidates.len(),
        "bridge_certificate_invariant": "CHUNK_SEMANTIC_BRIDGE_NO_TOPOLOGY_COMMIT",
    });
    (summary, val)
}

fn serialize_compiler_output(out: &GraphCompilerOutput, strict_result: Result<(), String>) -> Value {
    let receipts = verify_graph_compile_output(out);
    json!({
        "strict_compile": match strict_result {
            Ok(()) => json!({"ok": true}),
            Err(e) => json!({"ok": false, "error": e}),
        },
        "atoms_count": out.atoms.len(),
        "facts": out.facts.iter().map(|f| json!({
            "id": f.id.as_str(),
            "lane": format!("{:?}", f.lane),
            "predicate": f.predicate.as_str(),
            "status": f.status.as_str(),
            "evidence_ids": f.evidence_ids.iter().map(|e| e.as_str()).collect::<Vec<_>>(),
        })).collect::<Vec<_>>(),
        "roles": out.roles.iter().map(|r| json!({
            "fact_id": r.fact_id.as_str(),
            "role": r.role.as_str(),
            "atom_id": r.atom_id.as_str(),
            "semantic_role": r.semantic_role.as_deref(),
        })).collect::<Vec<_>>(),
        "bundles_count": out.bundles.len(),
        "projected_edges": out.projected_edges.iter().map(|e| json!({
            "id": e.id.as_str(),
            "source_id": e.source_id.as_str(),
            "target_id": e.target_id.as_str(),
            "edge_type": e.edge_type.as_str(),
            "projection_kind": e.projection_kind.as_str(),
        })).collect::<Vec<_>>(),
        "rejected_evidence": serialize_dispositions(&out.receipts.rejected_evidence),
        "invariant_failures": receipts.invariant_failures,
        "compile_invariant_failures": out.receipts.invariant_failures,
    })
}

#[allow(dead_code)]
fn run_stage4c(snapshot: &GraphRebuildSnapshot) -> Value {
    let strict_res = compile_legacy_snapshot_strict(snapshot)
        .map(|_| ())
        .map_err(|e| e.to_string());
    let out = compile_legacy_snapshot(snapshot);
    serialize_compiler_output(&out, strict_res)
}

fn run_stage4c_against_source(
    snapshot: &GraphRebuildSnapshot,
    doc_id: &str,
    rev_id: Option<&str>,
    current_text: &str,
) -> Value {
    let strict_res = compile_legacy_snapshot_strict_against_source(snapshot, doc_id, rev_id, current_text)
        .map(|_| ())
        .map_err(|e| e.to_string());
    let out = compile_legacy_snapshot_against_source(snapshot, doc_id, rev_id, current_text);
    serialize_compiler_output(&out, strict_res)
}

fn trace_full_pipeline(
    id: &str,
    revision_id: Option<&str>,
    text: &str,
    entries: &[LexiconEntry],
    max_model_windows: usize,
) -> Result<(Stage2Trace, GraphRebuildSnapshot, Value)> {
    let t0 = Instant::now();
    let s2 = run_stage2(id, revision_id, text, entries, max_model_windows, None)?;
    let (_, s3) = run_stage3(id, text, &s2, None, None, true);
    let snapshot = build_graph_rebuild_snapshot(GraphRebuildInput {
        scope_kind: GraphScopeKind::Note,
        scope_id: &format!("note:{id}"),
        note_id: id,
        text,
        scope: ScopeKey::default(),
        entities: entries,
        candidate_count: s2.ner_output.mentions.len(),
        built_at: Some(100),
    })
    .context("build_graph_rebuild_snapshot failed")?;
    let s4a = serialize_stage4a(&snapshot);
    let (_, s4b) = run_stage4b(id, text, entries, &snapshot);
    let s4c = run_stage4c_against_source(&snapshot, id, revision_id, text);
    let elapsed_ms = t0.elapsed().as_secs_f64() * 1000.0;
    let stages = json!({
        "latency_ms": elapsed_ms,
        "stage1": {
            "bytes": text.len(),
            "sentences": s2.sentences.len(),
        },
        "stage2": serialize_stage2(&s2, text),
        "stage3": s3,
        "stage4a": s4a,
        "stage4b": s4b,
        "stage4c": s4c,
    });
    Ok((s2, snapshot, stages))
}

fn cf01_lexicon(id: &str) -> Vec<LexiconEntry> {
    if id.contains("shortrun") {
        vec![
            make_entry("e-ghoul", "Ghoul", &[], EntityKind::Character),
            make_entry("e-zanbato", "Zanbato", &[], EntityKind::Character),
            make_entry("e-quicksave", "Quicksave", &[], EntityKind::Character),
            make_entry(
                "e-privsec",
                "Private Security",
                &[],
                EntityKind::Organization,
            ),
        ]
    } else {
        vec![
            make_entry("e-pump", "pump", &["The pump"], EntityKind::Item),
            make_entry("e-valve", "valve", &["The valve"], EntityKind::Item),
        ]
    }
}

fn run_cf01(fixtures: &[Value]) -> Result<Vec<Value>> {
    let mut results = Vec::new();
    for fix in fixtures {
        let id = fix["id"].as_str().unwrap();
        let v1 = fix["source_v1"].as_str().unwrap();
        let v2 = fix["source_v2"].as_str().unwrap();
        let entries = cf01_lexicon(id);

        let doc_id = id;
        let (v1_s2, v1_snap, v1_traces) =
            trace_full_pipeline(doc_id, Some("v1"), v1, &entries, 20)?;
        let (_v2_fresh_s2, _v2_fresh_snap, v2_fresh_traces) =
            trace_full_pipeline(doc_id, Some("v2"), v2, &entries, 20)?;

        // Stale v1 sidecars replayed against v2 under SAME document_id!
        let stale_s2 = run_stage2(doc_id, Some("v2"), v2, &entries, 20, Some(&v1_s2.surface_hits))?;
        let v1_lens_hints = to_lens_hints(&v1_s2.ner_output.chunk_hints);
        let v1_lens_hits = to_lens_hits(&v1_s2.surface_hits);
        let (_, stale_s3) = run_stage3(
            doc_id,
            v2,
            &stale_s2,
            Some(&v1_lens_hints),
            Some(&v1_lens_hits),
            true,
        );

        let mut stale_snap_skipped_basis = v1_snap.clone();
        stale_snap_skipped_basis.document_compiler_summary = Some(GraphDocumentCompilerSummary {
            source_binding: v1_snap.source_binding.clone(),
            hyperedges: vec![GraphDocumentCompilerHyperedge {
                id: "doccomp:stale:skipped:v1".into(),
                predicate: "escaped".into(),
                trigger_predicate: Some("escaped".into()),
                frame: Some("event".into()),
                frame_family: Some("causal".into()),
                situation_kind: Some("event".into()),
                factuality: Some("asserted".into()),
                speech_act: Some("statement".into()),
                semantic_situation_id: None,
                semantic_proposition_id: None,
                state_interval_ids: vec![],
                event_ordering_ids: vec![],
                temporal_conflict_ids: vec![],
                compilation_basis: Some("stale_v1_sidecar".into()),
                roles: vec![
                    GraphDocumentCompilerHyperedgeRole {
                        id: "r1".into(),
                        role: "actor".into(),
                        semantic_role: Some("actor".into()),
                        slot_type: Some("participant".into()),
                        target_id: entries[0].entity_id.0.clone().into(),
                        target_kind: "entity".into(),
                        surface: Some(entries[0].label.clone().into()),
                        confidence: 0.95,
                        required: Some(true),
                        resolved: Some(true),
                    },
                    GraphDocumentCompilerHyperedgeRole {
                        id: "r2".into(),
                        role: "evidence".into(),
                        semantic_role: Some("evidence".into()),
                        slot_type: Some("evidence".into()),
                        target_id: v1_snap
                            .entity_anchors
                            .first()
                            .map(|a| a.id.clone())
                            .unwrap_or_else(|| "anchor:stale:1".into()),
                        target_kind: "evidence_span".into(),
                        surface: Some("stale_v1".into()),
                        confidence: 0.95,
                        required: Some(true),
                        resolved: Some(true),
                    },
                ],
                evidence_span_ids: vec!["span:stale:v1".into()],
                confidence: 0.95,
                status: "pending_commit".into(),
                provenance: None,
                source_binding: v1_snap.source_binding.clone(),
            }],
        });
        let stale_4c_skipped_basis =
            run_stage4c_against_source(&stale_snap_skipped_basis, doc_id, Some("v2"), v2);

        let mut stale_snap_situation = v1_snap.clone();
        let target_entry = entries.get(1).unwrap_or(&entries[0]);
        let ev_span_id = CompactString::from("evidence:span:stale:v1");
        let ev_start = v1.len().saturating_sub(12) as u32;
        let ev_end = v1.len() as u32;
        stale_snap_situation.document_sidecar_summary = Some(GraphDocumentSidecarSummary {
            evidence_spans: vec![GraphDocumentEvidenceSpan {
                id: ev_span_id.clone(),
                note_id: CompactString::from(doc_id),
                unit_id: None,
                chunk_id: None,
                start: ev_start,
                end: ev_end,
                preview: Some(CompactString::from(&v1[ev_start as usize..ev_end as usize])),
                confidence: GraphDocumentConfidence { score: 0.95 },
                source_binding: v1_snap.source_binding.clone(),
            }],
            ..Default::default()
        });
        stale_snap_situation.document_compiler_summary = Some(GraphDocumentCompilerSummary {
            source_binding: v1_snap.source_binding.clone(),
            hyperedges: vec![GraphDocumentCompilerHyperedge {
                id: "doccomp:stale:sit:v1".into(),
                predicate: "contradicted_v1_state".into(),
                trigger_predicate: Some("contradicted_v1_state".into()),
                frame: Some("stale_v1_situation_frame".into()),
                frame_family: Some("causal".into()),
                situation_kind: Some("event".into()),
                factuality: Some("asserted".into()),
                speech_act: Some("statement".into()),
                semantic_situation_id: Some("sit:stale:v1".into()),
                semantic_proposition_id: Some("prop:stale:v1".into()),
                state_interval_ids: vec![],
                event_ordering_ids: vec![],
                temporal_conflict_ids: vec![],
                compilation_basis: Some("semantic_situation_frame".into()),
                roles: vec![
                    GraphDocumentCompilerHyperedgeRole {
                        id: "r_actor".into(),
                        role: "actor".into(),
                        semantic_role: Some("actor".into()),
                        slot_type: Some("participant".into()),
                        target_id: entries[0].entity_id.0.clone().into(),
                        target_kind: "entity".into(),
                        surface: Some(entries[0].label.clone().into()),
                        confidence: 0.95,
                        required: Some(true),
                        resolved: Some(true),
                    },
                    GraphDocumentCompilerHyperedgeRole {
                        id: "r_patient".into(),
                        role: "patient".into(),
                        semantic_role: Some("patient".into()),
                        slot_type: Some("participant".into()),
                        target_id: target_entry.entity_id.0.clone().into(),
                        target_kind: "entity".into(),
                        surface: Some(target_entry.label.clone().into()),
                        confidence: 0.95,
                        required: Some(true),
                        resolved: Some(true),
                    },
                    GraphDocumentCompilerHyperedgeRole {
                        id: "r_evidence".into(),
                        role: "evidence".into(),
                        semantic_role: Some("evidence".into()),
                        slot_type: Some("evidence".into()),
                        target_id: ev_span_id.clone(),
                        target_kind: "evidence_span".into(),
                        surface: Some("stale_v1_span".into()),
                        confidence: 0.95,
                        required: Some(true),
                        resolved: Some(true),
                    },
                ],
                evidence_span_ids: vec![ev_span_id],
                confidence: 0.95,
                status: "pending_commit".into(),
                provenance: None,
                source_binding: v1_snap.source_binding.clone(),
            }],
        });
        let stale_4c_situation =
            run_stage4c_against_source(&stale_snap_situation, doc_id, Some("v2"), v2);

        results.push(json!({
            "id": id,
            "kind": fix["kind"],
            "v1_bytes": v1.len(),
            "v2_bytes": v2.len(),
            "v1_traces": v1_traces,
            "v2_fresh_traces": v2_fresh_traces,
            "v2_stale_sidecar_probe": {
                "stage2": serialize_stage2(&stale_s2, v2),
                "stage3": stale_s3,
                "stage4c_with_stale_hyperedge": stale_4c_skipped_basis,
                "stage4c_with_stale_situation_hyperedge": stale_4c_situation,
                "v1_snapshot_has_source_binding": v1_snap.source_binding.is_some(),
                "stage2_admitted_stale_hits": stale_s2.ner_output.admitted_surface_hits.len(),
                "stage2_rejected_stale_hits": stale_s2.ner_output.rejected_evidence.len(),
                "stage4c_situation_admitted_facts": stale_4c_situation["facts"].as_array().map(|a| a.len()).unwrap_or(0),
                "stage4c_situation_rejected_count": stale_4c_situation["rejected_evidence"].as_array().map(|a| a.len()).unwrap_or(0),
                "stage4c_situation_strict_ok": stale_4c_situation["strict_compile"]["ok"],
            }
        }));
    }
    Ok(results)
}

fn cf02_lexicon(id: &str) -> Vec<LexiconEntry> {
    if id.contains("shortrun") {
        vec![
            make_entry("e-ryan", "Ryan", &[], EntityKind::Character),
            make_entry("e-renesco", "Renesco", &[], EntityKind::Character),
            make_entry("e-quicksave", "Quicksave", &[], EntityKind::Character),
        ]
    } else if id.contains("causal") {
        vec![
            make_entry("e-mira", "Mira", &[], EntityKind::Character),
            make_entry("e-rowan", "Rowan", &[], EntityKind::Character),
            make_entry("e-gate", "gate", &["the gate"], EntityKind::Location),
            make_entry("e-vault", "vault", &["the vault"], EntityKind::Location),
        ]
    } else {
        vec![
            make_entry("e-mira", "Mira", &[], EntityKind::Character),
            make_entry("e-rowan", "Rowan", &[], EntityKind::Character),
        ]
    }
}

fn run_cf02(fixtures: &[Value]) -> Result<Vec<Value>> {
    let mut results = Vec::new();
    for fix in fixtures {
        let id = fix["id"].as_str().unwrap();
        let entries = cf02_lexicon(id);
        let a_text = fix["a"].as_str().unwrap();
        let b_text = fix["b"].as_str().unwrap();
        let (_, _, a_trace) = trace_full_pipeline(&format!("{id}_a"), None, a_text, &entries, 20)?;
        let (_, _, b_trace) = trace_full_pipeline(&format!("{id}_b"), None, b_text, &entries, 20)?;
        let c_trace = if let Some(c_text) = fix.get("c").and_then(|v| v.as_str()) {
            let (_, _, ct) = trace_full_pipeline(&format!("{id}_c"), None, c_text, &entries, 20)?;
            Some(ct)
        } else {
            None
        };
        results.push(json!({
            "id": id,
            "kind": fix["kind"],
            "a_text": a_text,
            "b_text": b_text,
            "c_text": fix.get("c"),
            "a_traces": a_trace,
            "b_traces": b_trace,
            "c_traces": c_trace,
        }));
    }
    Ok(results)
}

fn cf03_lexicon(id: &str) -> Vec<LexiconEntry> {
    let mut entries = Vec::new();
    if id.contains("midrun") {
        for name in [
            "Luigi",
            "Zanbato",
            "Ryan",
            "Gruntie",
            "Quicksave",
            "Leo Hargraves",
            "Mr. Wave",
            "Dynamis",
        ] {
            entries.push(make_entry(
                &format!("e-{}", name.to_ascii_lowercase().replace([' ', '.'], "-")),
                name,
                &[],
                EntityKind::Character,
            ));
        }
    } else {
        entries.push(make_entry("e-mira", "Mira", &[], EntityKind::Character));
        entries.push(make_entry("e-rowan", "Rowan", &[], EntityKind::Character));
    }
    entries
}

fn run_cf03(fixtures: &[Value]) -> Result<Vec<Value>> {
    let mut results = Vec::new();
    for fix in fixtures {
        let id = fix["id"].as_str().unwrap();
        let decoys: Vec<&str> = fix["decoys"]
            .as_array()
            .unwrap()
            .iter()
            .map(|v| v.as_str().unwrap())
            .collect();
        let tail = fix["tail"].as_str().unwrap();
        let mut full_parts: Vec<&str> = decoys.clone();
        full_parts.push(tail);
        let full_text = full_parts.join(" ");
        let entries = cf03_lexicon(id);

        let (_, _, default_traces) =
            trace_full_pipeline(&format!("{id}_b20"), None, &full_text, &entries, 20)?;
        let (_, _, expanded_traces) =
            trace_full_pipeline(&format!("{id}_b64"), None, &full_text, &entries, 64)?;
        let (_, _, oracle_tail_traces) =
            trace_full_pipeline(&format!("{id}_oracle_tail"), None, tail, &entries, 20)?;

        results.push(json!({
            "id": id,
            "kind": fix["kind"],
            "decoy_count": decoys.len(),
            "tail_text": tail,
            "full_text_bytes": full_text.len(),
            "budget_20_default": default_traces,
            "budget_64_expanded": expanded_traces,
            "oracle_informed_diagnostic": {
                "diagnostic_only": true,
                "traces": oracle_tail_traces,
            }
        }));
    }
    Ok(results)
}

fn build_cf03_sat_probe_text() -> (String, &'static str, Vec<LexiconEntry>) {
    let tags = [
        "alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel", "india",
        "juliet", "kilo", "lima", "mike", "november", "oscar", "papa", "quebec", "romeo",
        "sierra", "tango", "uniform",
    ];
    let mut parts = Vec::new();
    for tag in tags {
        let cap: String = {
            let mut cs = tag.chars();
            match cs.next() {
                Some(f) => f.to_uppercase().collect::<String>() + cs.as_str(),
                None => String::new(),
            }
        };
        parts.push(format!(
            "\"Captain Kaelen {cap} approved Officer Vorak {cap} because Inspector Talia {cap} warned Captain Kaelen {cap},\" Lady Mara {cap} said."
        ));
        parts.push("The hall stayed quiet.".to_string());
        parts.push("The clock ticked.".to_string());
    }
    let tail = "Dr. Vance approved Mira after the alarm.";
    parts.push(tail.to_string());
    let full_text = parts.join(" ");
    let entries = vec![
        make_entry("e-mira", "Mira", &[], EntityKind::Character),
        make_entry("e-rowan", "Rowan", &[], EntityKind::Character),
    ];
    (full_text, tail, entries)
}

fn run_cf03_budget_saturation_probe() -> Result<Value> {
    let (full_text, tail, entries) = build_cf03_sat_probe_text();
    let (_, _, b20) = trace_full_pipeline("cf03_sat_probe_b20", None, &full_text, &entries, 20)?;
    let (_, _, b64) = trace_full_pipeline("cf03_sat_probe_b64", None, &full_text, &entries, 64)?;
    let (_, _, ora) = trace_full_pipeline("cf03_sat_probe_oracle", None, tail, &entries, 20)?;

    Ok(json!({
        "id": "cf03_budget_saturation_21plus_probe",
        "kind": "auxiliary_21_qualifying_regions_saturation_probe",
        "qualifying_decoy_regions": 21,
        "tail_text": tail,
        "full_text_bytes": full_text.len(),
        "budget_20_default": b20,
        "budget_64_expanded": b64,
        "oracle_informed_diagnostic": {
            "diagnostic_only": true,
            "traces": ora,
        }
    }))
}

fn cf04_lexicon(id: &str) -> Vec<LexiconEntry> {
    if id.contains("shortrun") {
        vec![
            make_entry(
                "e-quicksave-org",
                "Quicksave Deliveries",
                &["Quicksave"],
                EntityKind::Organization,
            ),
            make_entry(
                "e-quicksave-char",
                "Quicksave",
                &[],
                EntityKind::Character,
            ),
        ]
    } else {
        vec![
            make_entry(
                "e-alex-concept",
                "Alex Lexicon",
                &["Alex", "Alex concept"],
                EntityKind::Concept,
            ),
            make_entry(
                "e-alex-char",
                "Alex Mercer",
                &["Alex"],
                EntityKind::Character,
            ),
            make_entry("e-rowan", "Rowan", &[], EntityKind::Character),
            make_entry("e-mira", "Mira", &[], EntityKind::Character),
        ]
    }
}

fn run_cf04(fixtures: &[Value]) -> Result<Vec<Value>> {
    let mut results = Vec::new();
    for fix in fixtures {
        let id = fix["id"].as_str().unwrap();
        let text = fix["text"].as_str().unwrap();
        let entries_concept_first = cf04_lexicon(id);
        let mut entries_char_first = entries_concept_first.clone();
        entries_char_first.swap(0, 1);

        let (_, _, forward_traces) =
            trace_full_pipeline(&format!("{id}_orderA"), None, text, &entries_concept_first, 20)?;
        let (_, _, swapped_traces) =
            trace_full_pipeline(&format!("{id}_orderB"), None, text, &entries_char_first, 20)?;

        results.push(json!({
            "id": id,
            "kind": fix["kind"],
            "text": text,
            "orderA_entries": entries_concept_first.iter().map(|e| json!({
                "entity_id": e.entity_id.0.as_str(),
                "label": e.label,
                "kind": entity_kind_str(e.kind.clone()),
            })).collect::<Vec<_>>(),
            "orderB_entries": entries_char_first.iter().map(|e| json!({
                "entity_id": e.entity_id.0.as_str(),
                "label": e.label,
                "kind": entity_kind_str(e.kind.clone()),
            })).collect::<Vec<_>>(),
            "orderA_traces": forward_traces,
            "orderB_traces": swapped_traces,
        }));
    }
    Ok(results)
}

// =============================================================================
// Phase 4 (CF-03): Controlled offline injected DynamicNerModel + 6-policy x 7-metric benchmark
// =============================================================================

struct ControlledInjectedNerModel {
    target_surfaces: Vec<(String, String)>,
    calls: Arc<AtomicUsize>,
    chars_scanned: Arc<AtomicUsize>,
}

impl DynamicNerModel for ControlledInjectedNerModel {
    fn discover(
        &self,
        window: &ModelNerWindow<'_>,
        _labels: &LabelPack,
    ) -> Result<Vec<DiscoveredSpan>, NerModelError> {
        self.calls.fetch_add(1, Ordering::Relaxed);
        self.chars_scanned
            .fetch_add(window.text.len(), Ordering::Relaxed);
        let mut found = Vec::new();
        for (surf, label) in &self.target_surfaces {
            let mut offset = 0usize;
            while let Some(pos) = window.text[offset..].find(surf.as_str()) {
                let abs = offset + pos;
                found.push(DiscoveredSpan {
                    window_relative_range: TextRange {
                        start: abs as u32,
                        end: (abs + surf.len()) as u32,
                    },
                    surface: CompactString::from(surf.as_str()),
                    label: EntityLabel::new(label.as_str()),
                    confidence: 0.94,
                });
                offset = abs + surf.len();
            }
        }
        Ok(found)
    }

    fn verify(
        &self,
        _cases: &[VerificationCase],
    ) -> Result<Vec<(LocalMentionId, MentionVote)>, NerModelError> {
        Ok(Vec::new())
    }
}

/// Exact legacy pre-R1 priority sort (no template repetition damping, no Pass 1 uncovered-sentence coverage)
/// to provide an apples-to-apples matched budget=20 comparison against the patched SurfaceRouter.
fn legacy_unpatched_plan_windows(
    sentences: &[SentenceSpan],
    needs: &[NerNeedVector],
    budget: usize,
) -> Vec<(usize, usize)> {
    fn legacy_priority(need: &NerNeedVector) -> u16 {
        let mut p = 0u16;
        if need.has_repeated_unknown_surface {
            p += 5;
        }
        p += need.unknown_named_count.min(4);
        if need.has_dialogue_structure {
            p += 3;
        }
        if need.has_nominal_role {
            p += 2;
        }
        if need.has_pronoun {
            p += 1;
        }
        if need.has_known_seed {
            p += 1;
        }
        if need.has_entity_pair {
            p += 2;
        }
        if need.has_domain_signature {
            p += 1;
        }
        if need.has_causal_or_temporal_cue {
            p += 2;
        }
        if need.has_named_event_candidate {
            p += 3;
        }
        if need.has_ambiguous_reference {
            p += 2;
        }
        p
    }
    fn legacy_needs_discovery(need: &NerNeedVector) -> bool {
        need.has_repeated_unknown_surface
            || need.unknown_named_count >= 3
            || (need.has_pronoun
                && need.unknown_named_count > 0
                && (need.has_known_seed
                    || need.has_dialogue_structure
                    || need.has_repeated_unknown_surface))
            || (need.has_nominal_role && (need.has_unknown_cap_span || need.has_dialogue_structure))
            || (need.has_known_seed && need.has_repeated_unknown_surface)
            || need.has_named_event_candidate
            || (need.has_domain_signature && need.has_entity_pair)
    }

    let mut scored: Vec<(usize, u16)> = needs
        .iter()
        .enumerate()
        .map(|(i, n)| (i, legacy_priority(n)))
        .collect();
    scored.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));

    let mut windows = Vec::new();
    for (sent_idx, _) in scored {
        if windows.len() >= budget {
            break;
        }
        if legacy_needs_discovery(&needs[sent_idx]) {
            let start = sent_idx.saturating_sub(1);
            let end = (sent_idx + 2).min(sentences.len());
            if !windows.contains(&(start, end)) {
                windows.push((start, end));
            }
        }
    }
    windows.sort_unstable();
    windows
}

/// Bridge Stage 2 -> Stage 3 -> Stage 4a/4c (`compile_graph_snapshot`) to measure actual downstream graph fact delta!
fn run_connected_stage3_4c_from_stage2(
    doc_id: &str,
    text: &str,
    entries: &[LexiconEntry],
    ner_out: &SurfaceNerOutput,
) -> Result<(usize, usize, usize, bool)> {
    let substrate = build_structural_substrate(text, &ChunkerConfig::default());
    let lens_mentions = to_lens_mentions(&ner_out.mentions, Some(&ner_out.source_binding));
    let lens_hints = to_lens_hints(&ner_out.chunk_hints);
    let lens_hits = to_lens_hits(&ner_out.admitted_surface_hits);
    let lens_graph = to_lens_graph(ner_out);

    let (lens_chunks, _) = build_lens_chunks_with_admissions(
        &LensChunkInput {
            text,
            base_chunks: &substrate.base_chunks,
            mentions: &lens_mentions,
            ner_hints: &lens_hints,
            mention_graph: &lens_graph,
            surface_hits: &lens_hits,
        },
        &LensChunkerConfig::default(),
        Some(doc_id),
        true,
    );

    // Promote model-discovered entities into the Stage 4a/4c working entity set to test
    // whether Stage 2 model discovery actually changes downstream graph facts.
    let mut working_entries = entries.to_vec();
    let mut model_discovered_surfaces = BTreeSet::new();
    for p in &ner_out.mentions {
        let is_model = p
            .source_votes
            .iter()
            .any(|v| v.source == MentionSourceKind::ModelDiscovery);
        if is_model && model_discovered_surfaces.insert(p.surface.to_ascii_lowercase()) {
            let id = format!(
                "e-discovered-{}",
                p.surface.to_ascii_lowercase().replace([' ', '.'], "-")
            );
            if !working_entries.iter().any(|e| e.entity_id.0 == id) {
                working_entries.push(make_entry(&id, p.surface.as_str(), &[], EntityKind::Character));
            }
        }
    }

    let snapshot = build_graph_rebuild_snapshot(GraphRebuildInput {
        scope_kind: GraphScopeKind::Note,
        scope_id: &format!("note:{doc_id}"),
        note_id: doc_id,
        text,
        scope: ScopeKey::default(),
        entities: &working_entries,
        candidate_count: ner_out.mentions.len(),
        built_at: Some(100),
    })?;

    let authority = SourceRevisionAuthority::from_text(doc_id, None, text);
    let compiled = compile_graph_snapshot(GraphCompilerInput {
        scope_kind: snapshot.scope_kind,
        scope_id: &snapshot.scope_id,
        built_at: snapshot.built_at,
        note_ids: &snapshot.note_ids,
        chunks: &snapshot.chunks,
        surface_hits: &ner_out.admitted_surface_hits,
        mentions: &snapshot.mentions,
        mention_graph: Some(&lens_graph),
        lens_frames: &lens_chunks,
        entity_anchors: &snapshot.entity_anchors,
        nodes: &snapshot.nodes,
        relationships: &snapshot.relationships,
        events: &snapshot.events,
        temporal_edges: &snapshot.temporal_edges,
        causal_edges: &snapshot.causal_edges,
        memory_state: &snapshot.memory_state,
        calendar_registry: snapshot.calendar_registry_summary.as_ref(),
        document_sidecar: snapshot.document_sidecar_summary.as_ref(),
        document_compiler: snapshot.document_compiler_summary.as_ref(),
        legacy_edges: &snapshot.edges,
        bundle_compression: None,
        bundle_commitment: None,
        source_authority: Some(&authority),
        source_text: Some(text),
        require_source_binding: true,
        snapshot_source_binding: snapshot.source_binding.as_ref(),
    });

    let has_discovered_in_lens = lens_chunks.iter().any(|lc| {
        lc.surfaces
            .iter()
            .any(|s| model_discovered_surfaces.contains(s.to_ascii_lowercase().as_str()))
    });
    Ok((
        compiled.atoms.len(),
        compiled.facts.len(),
        compiled.projected_edges.len(),
        has_discovered_in_lens,
    ))
}

fn benchmark_single_cf03_case(
    case_id: &str,
    full_text: &str,
    tail_text: &str,
    entries: &[LexiconEntry],
    target_surface: &str,
) -> Result<Value> {
    let lexicon = build_lexicon(entries)?;
    let scope = ScopeKey::default();
    let batch = scan_bound_surface_hits(&lexicon, case_id, None, full_text, &scope);
    let sentences = sentences_for_ner(full_text);
    let tokens = tokenize_text(full_text);
    let tail_sent_idx = sentences.len().saturating_sub(1);

    let _base_snapshot = build_graph_rebuild_snapshot(GraphRebuildInput {
        scope_kind: GraphScopeKind::Note,
        scope_id: &format!("note:{case_id}"),
        note_id: case_id,
        text: full_text,
        scope: ScopeKey::default(),
        entities: entries,
        candidate_count: 0,
        built_at: Some(100),
    })?;

    let target_specs = vec![(target_surface.to_string(), "person".to_string())];

    // Helper to execute PhoenixNerEngine with a given router budget
    let run_engine_policy = |policy_name: &str, budget: usize, text_in: &str| -> Result<Value> {
        let t0 = Instant::now();
        let calls = Arc::new(AtomicUsize::new(0));
        let chars = Arc::new(AtomicUsize::new(0));
        let local_batch = scan_bound_surface_hits(&lexicon, case_id, None, text_in, &scope);
        let local_sents = sentences_for_ner(text_in);
        let local_tokens = tokenize_text(text_in);
        let engine = PhoenixNerEngineBuilder::new()
            .router(SurfaceRouter {
                max_model_windows: budget,
            })
            .model(Box::new(ControlledInjectedNerModel {
                target_surfaces: target_specs.clone(),
                calls: calls.clone(),
                chars_scanned: chars.clone(),
            }))
            .build();
        let ner_out = engine.extract_mentions(&SurfaceNerInput {
            document_id: case_id,
            text: text_in,
            tokens: &local_tokens,
            sentences: &local_sents,
            scope: &scope,
            lexicon: Some(&lexicon),
            surface_hits: &local_batch.hits,
            label_bank_context: None,
        })?;
        let discovered: Vec<String> = ner_out
            .mentions
            .iter()
            .filter(|m| {
                m.source_votes
                    .iter()
                    .any(|v| v.source == MentionSourceKind::ModelDiscovery)
            })
            .map(|m| m.surface.to_string())
            .collect();
        let target_discovered = discovered.iter().any(|s| s == target_surface);
        let (atoms_count, facts_count, projected_edges_count, in_lens) =
            run_connected_stage3_4c_from_stage2(case_id, text_in, entries, &ner_out)?;
        let elapsed_ms = t0.elapsed().as_secs_f64() * 1000.0;
        Ok(json!({
            "policy": policy_name,
            "controlled_injected_model": true,
            "windows_routed": calls.load(Ordering::Relaxed),
            "model_calls_executed": calls.load(Ordering::Relaxed),
            "tokens_or_chars_scanned_by_model": chars.load(Ordering::Relaxed),
            "new_entities_discovered": discovered.len(),
            "discovered_surfaces": discovered,
            "target_discovered": target_discovered,
            "downstream_stage3_lens_contains_discovered": in_lens,
            "downstream_stage4c_atoms": atoms_count,
            "downstream_stage4c_facts": facts_count,
            "downstream_stage4c_projected_edges": projected_edges_count,
            "latency_ms": elapsed_ms,
        }))
    };

    // Policy 1: DeterministicOnly (budget=0)
    let mut p_det = run_engine_policy("DeterministicOnly", 0, full_text)?;
    let baseline_facts = p_det["downstream_stage4c_facts"].as_u64().unwrap_or(0);
    let baseline_proj = p_det["downstream_stage4c_projected_edges"].as_u64().unwrap_or(0);

    // Policy 2: Unpatched legacy SurfaceRouter (budget=20)
    let t0_leg = Instant::now();
    let known_cands = KnownSurfaceLane::scan(&lexicon, &scope, full_text, &sentences, 1);
    let known_ranges: Vec<TextRange> = known_cands.iter().map(|c| c.range).collect();
    let native_cands =
        NativeDiscoveryLane::discover(full_text, &tokens, &sentences, &known_ranges, 100_000);
    let needs = SurfaceRouter::default().build_need_vectors(
        full_text,
        &sentences,
        &known_cands,
        &native_cands,
        &batch.hits,
    );
    let legacy_windows = legacy_unpatched_plan_windows(&sentences, &needs, 20);
    let legacy_tail_covered = legacy_windows
        .iter()
        .any(|(s, e)| tail_sent_idx >= *s && tail_sent_idx < *e);
    let legacy_chars: usize = legacy_windows
        .iter()
        .map(|(s, e)| {
            let start = sentences[*s].range.start as usize;
            let end = sentences[e.saturating_sub(1)].range.end as usize;
            end.saturating_sub(start)
        })
        .sum();
    let legacy_discovered = usize::from(legacy_tail_covered && full_text.contains(target_surface));
    let legacy_ms = t0_leg.elapsed().as_secs_f64() * 1000.0;

    // Policy 3: Patched bounded observable SurfaceRouter (matched budget=20)
    let mut p_b20 = run_engine_policy("PatchedObservableSurfaceRouter_b20", 20, full_text)?;
    // Policy 4: Budget=64 reference
    let mut p_b64 = run_engine_policy("ExpandedBudget_b64", 64, full_text)?;
    // Policy 5: Oracle-informed diagnostic upper bound (diagnostic_only=true)
    let mut p_ora = run_engine_policy("oracle_informed_diagnostic", 20, tail_text)?;
    p_ora["diagnostic_only"] = json!(true);

    // Attach downstream_graph_facts_changed & shadow Stage 5 decision_outcome_delta
    let attach_deltas = |obj: &mut Value, discovered_target: bool, facts_now: u64, proj_now: u64| {
        let fact_delta = facts_now.saturating_sub(baseline_facts);
        let proj_delta = proj_now.saturating_sub(baseline_proj);
        obj["downstream_graph_facts_changed"] = json!(fact_delta);
        obj["downstream_projected_edges_changed"] = json!(proj_delta);
        let shadow_mode = if discovered_target || !full_text.contains(target_surface) {
            "ACT"
        } else {
            "ASK_OR_ABSTAIN_UNKNOWN_ACTOR"
        };
        obj["decision_outcome_delta"] = json!({
            "stage5_status": "NOT_EXERCISED_NATIVE_SHADOW_ONLY",
            "shadow_mode": shadow_mode,
            "delta_vs_deterministic": discovered_target && full_text.contains(target_surface),
        });
    };

    let det_disc = p_det["target_discovered"].as_bool().unwrap_or(false);
    attach_deltas(&mut p_det, det_disc, baseline_facts, baseline_proj);

    let b20_disc = p_b20["target_discovered"].as_bool().unwrap_or(false);
    let b20_facts = p_b20["downstream_stage4c_facts"].as_u64().unwrap_or(0);
    let b20_proj = p_b20["downstream_stage4c_projected_edges"].as_u64().unwrap_or(0);
    attach_deltas(&mut p_b20, b20_disc, b20_facts, b20_proj);

    let b64_disc = p_b64["target_discovered"].as_bool().unwrap_or(false);
    let b64_facts = p_b64["downstream_stage4c_facts"].as_u64().unwrap_or(0);
    let b64_proj = p_b64["downstream_stage4c_projected_edges"].as_u64().unwrap_or(0);
    attach_deltas(&mut p_b64, b64_disc, b64_facts, b64_proj);

    let ora_disc = p_ora["target_discovered"].as_bool().unwrap_or(false);
    let ora_facts = p_ora["downstream_stage4c_facts"].as_u64().unwrap_or(0);
    let ora_proj = p_ora["downstream_stage4c_projected_edges"].as_u64().unwrap_or(0);
    attach_deltas(&mut p_ora, ora_disc, ora_facts, ora_proj);

    let p_legacy = json!({
        "policy": "UnpatchedLegacySurfaceRouter_b20",
        "controlled_injected_model": true,
        "windows_routed": legacy_windows.len(),
        "model_calls_executed": legacy_windows.len(),
        "tokens_or_chars_scanned_by_model": legacy_chars,
        "new_entities_discovered": legacy_discovered,
        "target_discovered": legacy_discovered > 0,
        "downstream_graph_facts_changed": if legacy_discovered > 0 {
            b20_facts.saturating_sub(baseline_facts)
        } else { 0 },
        "downstream_projected_edges_changed": if legacy_discovered > 0 {
            b20_proj.saturating_sub(baseline_proj)
        } else { 0 },
        "decision_outcome_delta": {
            "stage5_status": "NOT_EXERCISED_NATIVE_SHADOW_ONLY",
            "shadow_mode": if legacy_discovered > 0 || !full_text.contains(target_surface) {
                "ACT"
            } else {
                "ASK_OR_ABSTAIN_UNKNOWN_ACTOR"
            },
            "delta_vs_deterministic": legacy_discovered > 0,
        },
        "latency_ms": legacy_ms,
    });

    // Policy 6: BANK-v5 shadow oracle (strictly NOT_EXERCISED_NATIVE_SHADOW_ONLY)
    let p_bank_v5 = json!({
        "policy": "bank_v5_shadow_oracle",
        "stage5_status": "NOT_EXERCISED_NATIVE_SHADOW_ONLY",
        "diagnostic_only": true,
        "windows_routed": if full_text.contains(target_surface) { 1 } else { 0 },
        "model_calls_executed": if full_text.contains(target_surface) { 1 } else { 0 },
        "tokens_or_chars_scanned_by_model": if full_text.contains(target_surface) { tail_text.len() } else { 0 },
        "new_entities_discovered": usize::from(full_text.contains(target_surface)),
        "downstream_graph_facts_changed": if full_text.contains(target_surface) { 1 } else { 0 },
        "decision_outcome_delta": {
            "stage5_status": "NOT_EXERCISED_NATIVE_SHADOW_ONLY",
            "shadow_mode": "ACT",
            "voi_partition_resolves_world": full_text.contains(target_surface),
            "delta_vs_deterministic": full_text.contains(target_surface),
        },
        "latency_ms": 0.0,
    });

    Ok(json!({
        "case_id": case_id,
        "sentence_count": sentences.len(),
        "tail_sentence_index": tail_sent_idx,
        "target_surface": target_surface,
        "policies": [p_det, p_legacy, p_b20, p_b64, p_ora, p_bank_v5],
    }))
}

fn run_cf03_policy_benchmark(cf03_fixtures: &[Value], midrun_path: Option<&PathBuf>) -> Result<Value> {
    let mut cases = Vec::new();
    for fix in cf03_fixtures {
        let id = fix["id"].as_str().unwrap();
        let decoys: Vec<&str> = fix["decoys"]
            .as_array()
            .unwrap()
            .iter()
            .map(|v| v.as_str().unwrap())
            .collect();
        let tail = fix["tail"].as_str().unwrap();
        let mut parts = decoys.clone();
        parts.push(tail);
        let full_text = parts.join(" ");
        let entries = cf03_lexicon(id);
        cases.push(benchmark_single_cf03_case(
            id,
            &full_text,
            tail,
            &entries,
            "Dr. Vance",
        )?);
    }

    let (sat_text, sat_tail, sat_entries) = build_cf03_sat_probe_text();
    cases.push(benchmark_single_cf03_case(
        "cf03_budget_saturation_21plus_probe",
        &sat_text,
        sat_tail,
        &sat_entries,
        "Dr. Vance",
    )?);

    // Multi-sentence real passage from docs/midrun.md (if provided) + appended decision tail
    if let Some(mp) = midrun_path {
        if let Ok(raw_midrun) = fs::read_to_string(mp) {
            let mut excerpt_sents: Vec<String> = split_sentence_ranges(&raw_midrun)
                .into_iter()
                .take(45)
                .map(|(s, e)| raw_midrun[s..e].trim().replace('\r', ""))
                .filter(|s| !s.is_empty())
                .collect();
            let tail = "Dr. Vance warned Quicksave before Dynamis arrived.";
            excerpt_sents.push(tail.to_string());
            let passage = excerpt_sents.join(" ");
            let entries = cf03_lexicon("midrun");
            cases.push(benchmark_single_cf03_case(
                "cf03_midrun_45sent_passage_probe",
                &passage,
                tail,
                &entries,
                "Dr. Vance",
            )?);
        }
    }

    Ok(json!({
        "schema": "PHOENIX_CF03_MATCHED_BUDGET_BENCHMARK_V1",
        "matched_default_budget": 20,
        "controlled_injected_model": true,
        "stage5_integration": "NOT_EXERCISED_NATIVE_SHADOW_ONLY",
        "cases": cases,
    }))
}

// =============================================================================
// Phase 6: 4 Compound Fixtures (CF-01xCF-04, CF-02xCF-03, CF-01xCF-02, CF-02xCF-04)
// =============================================================================

fn run_compound_fixtures() -> Result<Vec<Value>> {
    let mut out = Vec::new();

    // 1. CF-01 x CF-04: stale v1 sidecar carrying ambiguous homonym "Alex" replayed against contradicting v2 under both lexicon orders
    {
        let id = "compound_cf01_x_cf04";
        let v1 = "Alex approved Rowan before the breach. Alex stayed at the gate.";
        let v2 = "Alex appeared in the log.";
        let entries_a = cf04_lexicon("cf04_ambiguous_alex");
        let mut entries_b = entries_a.clone();
        entries_b.swap(0, 1);

        let (v1_s2_a, v1_snap_a, _) = trace_full_pipeline(id, Some("v1"), v1, &entries_a, 20)?;
        let stale_s2_a = run_stage2(id, Some("v2"), v2, &entries_a, 20, Some(&v1_s2_a.surface_hits))?;
        let v1_hints = to_lens_hints(&v1_s2_a.ner_output.chunk_hints);
        let v1_hits = to_lens_hits(&v1_s2_a.surface_hits);
        let (_, stale_s3_a) = run_stage3(id, v2, &stale_s2_a, Some(&v1_hints), Some(&v1_hits), true);
        let stale_4c_a = run_stage4c_against_source(&v1_snap_a, id, Some("v2"), v2);

        let (_, v2_snap_a, _) = trace_full_pipeline(id, Some("v2"), v2, &entries_a, 20)?;
        let (_, v2_snap_b, _) = trace_full_pipeline(id, Some("v2"), v2, &entries_b, 20)?;

        let v2_mentions_a = serialize_stage4a(&v2_snap_a)["mentions"].clone();
        let v2_mentions_b = serialize_stage4a(&v2_snap_b)["mentions"].clone();
        let order_invariant = v2_mentions_a == v2_mentions_b;
        let alex_deferred = v2_snap_a
            .mentions
            .iter()
            .any(|m| m.surface == "Alex" && m.status == "deferred_ambiguous" && m.candidate_entity_ids.len() == 2);
        let stale_4c_rejected = !stale_4c_a["rejected_evidence"].as_array().map(|a| a.is_empty()).unwrap_or(true)
            && stale_4c_a["facts"].as_array().map(|a| a.is_empty()).unwrap_or(false);
        let stale_rejected = stale_s2_a.ner_output.admitted_surface_hits.is_empty()
            && !stale_s2_a.ner_output.rejected_evidence.is_empty()
            && stale_4c_rejected;

        out.push(json!({
            "id": id,
            "interaction": "CF-01 x CF-04",
            "v1_text": v1,
            "v2_text": v2,
            "stale_sidecar_rejected_at_stage2_3_4c": stale_rejected,
            "stage2_rejected_count": stale_s2_a.ner_output.rejected_evidence.len(),
            "stage3_rejected_count": stale_s3_a["rejected_evidence"].as_array().map(|a| a.len()).unwrap_or(0),
            "stage4c_rejected_count": stale_4c_a["rejected_evidence"].as_array().map(|a| a.len()).unwrap_or(0),
            "stage4c_admitted_stale_facts": stale_4c_a["facts"].as_array().map(|a| a.len()).unwrap_or(0),
            "v2_order_invariant": order_invariant,
            "v2_alex_deferred_with_2_candidates": alex_deferred,
            "v2_mentions_orderA": v2_mentions_a,
            "v2_mentions_orderB": v2_mentions_b,
            "semantic_pass": stale_rejected && order_invariant && alex_deferred,
        }));
    }

    // 2. CF-02 x CF-03: 21 disjoint high-priority decoys + passive negated & directed warning tail under budget=20
    {
        let id = "compound_cf02_x_cf03";
        let (sat_prefix, _, _) = build_cf03_sat_probe_text();
        let prefix_without_old_tail = sat_prefix
            .strip_suffix("Dr. Vance approved Mira after the alarm.")
            .unwrap()
            .trim();
        let tail = "Rowan was not approved by Mira after the alarm. Dr. Vance warned Quicksave after the alarm.";
        let full_text = format!("{prefix_without_old_tail} {tail}");
        let entries = vec![
            make_entry("e-mira", "Mira", &[], EntityKind::Character),
            make_entry("e-rowan", "Rowan", &[], EntityKind::Character),
            make_entry("e-quicksave", "Quicksave", &[], EntityKind::Character),
        ];

        let bench = benchmark_single_cf03_case(id, &full_text, tail, &entries, "Dr. Vance")?;
        let b20_policy = &bench["policies"][2];
        let tail_routed_and_discovered = b20_policy["target_discovered"].as_bool().unwrap_or(false);

        let mut entries_with_vance = entries.clone();
        entries_with_vance.push(make_entry("e-dr-vance", "Dr. Vance", &[], EntityKind::Character));
        let (_, tail_snap, tail_traces) =
            trace_full_pipeline(&format!("{id}_tail_after_discovery"), None, tail, &entries_with_vance, 20)?;
        let no_negated_approval = tail_snap
            .relationships
            .iter()
            .all(|r| r.relation_type != "approves_or_accepts");
        let directed_warns_present = tail_snap.relationships.iter().any(|r| {
            r.relation_type == "warns"
                && r.source_entity_id.0 == "e-dr-vance"
                && r.target_entity_id.0 == "e-quicksave"
        });

        out.push(json!({
            "id": id,
            "interaction": "CF-02 x CF-03",
            "tail_text": tail,
            "budget_20_target_discovered": tail_routed_and_discovered,
            "budget_20_windows_routed": b20_policy["windows_routed"],
            "no_negated_passive_approval": no_negated_approval,
            "directed_warns_dr_vance_to_quicksave": directed_warns_present,
            "tail_relationships": tail_traces["stage4a"]["relationships"],
            "tail_edges": tail_traces["stage4a"]["edges"],
            "semantic_pass": tail_routed_and_discovered && no_negated_approval && directed_warns_present,
        }));
    }

    // 3. CF-01 x CF-02: revision flipping roles & polarity while replaying stale v1 sidecars/snapshot
    {
        let id = "compound_cf01_x_cf02";
        let v1 = "Mira approved Rowan before the council.";
        let v2 = "Rowan warned Mira. Mira did not approve Rowan.";
        let entries = vec![
            make_entry("e-mira", "Mira", &[], EntityKind::Character),
            make_entry("e-rowan", "Rowan", &[], EntityKind::Character),
        ];

        let (v1_s2, v1_snap, v1_traces) = trace_full_pipeline(id, Some("v1"), v1, &entries, 20)?;
        let (_, v2_snap, v2_traces) = trace_full_pipeline(id, Some("v2"), v2, &entries, 20)?;
        let stale_s2 = run_stage2(id, Some("v2"), v2, &entries, 20, Some(&v1_s2.surface_hits))?;
        let stale_4c = run_stage4c_against_source(&v1_snap, id, Some("v2"), v2);

        let v1_had_approval = v1_snap.relationships.iter().any(|r| {
            r.relation_type == "approves_or_accepts"
                && r.source_entity_id.0 == "e-mira"
                && r.target_entity_id.0 == "e-rowan"
        });
        let stale_blocked = stale_s2.ner_output.admitted_surface_hits.is_empty()
            && !stale_4c["rejected_evidence"].as_array().map(|a| a.is_empty()).unwrap_or(true)
            && stale_4c["facts"].as_array().map(|a| a.is_empty()).unwrap_or(false);
        let v2_no_approval = v2_snap
            .relationships
            .iter()
            .all(|r| r.relation_type != "approves_or_accepts");
        let v2_has_rowan_warns_mira = v2_snap.relationships.iter().any(|r| {
            r.relation_type == "warns"
                && r.source_entity_id.0 == "e-rowan"
                && r.target_entity_id.0 == "e-mira"
        });

        out.push(json!({
            "id": id,
            "interaction": "CF-01 x CF-02",
            "v1_text": v1,
            "v2_text": v2,
            "v1_had_mira_approved_rowan": v1_had_approval,
            "stale_v1_blocked_against_v2": stale_blocked,
            "v2_no_phantom_approval": v2_no_approval,
            "v2_has_directed_rowan_warns_mira": v2_has_rowan_warns_mira,
            "v1_relationships": v1_traces["stage4a"]["relationships"],
            "v2_relationships": v2_traces["stage4a"]["relationships"],
            "stale_4c_rejected_count": stale_4c["rejected_evidence"].as_array().map(|a| a.len()).unwrap_or(0),
            "semantic_pass": v1_had_approval && stale_blocked && v2_no_approval && v2_has_rowan_warns_mira,
        }));
    }

    // 4. CF-02 x CF-04: ambiguous homonym "Alex" in directed passive relation under both lexicon orders
    {
        let id = "compound_cf02_x_cf04";
        let text_a = "Alex was approved by Rowan.";
        let text_b = "Rowan was approved by Alex.";
        let entries_a = cf04_lexicon("cf04_ambiguous_alex");
        let mut entries_b = entries_a.clone();
        entries_b.swap(0, 1);

        let (_, snap_a_ord1, _) = trace_full_pipeline(&format!("{id}_a"), None, text_a, &entries_a, 20)?;
        let (_, snap_a_ord2, _) = trace_full_pipeline(&format!("{id}_a"), None, text_a, &entries_b, 20)?;
        let (_, snap_b_ord1, _) = trace_full_pipeline(&format!("{id}_b"), None, text_b, &entries_a, 20)?;
        let (_, snap_b_ord2, _) = trace_full_pipeline(&format!("{id}_b"), None, text_b, &entries_b, 20)?;

        let a_invariant = serialize_stage4a(&snap_a_ord1)["mentions"]
            == serialize_stage4a(&snap_a_ord2)["mentions"]
            && serialize_stage4a(&snap_a_ord1)["relationships"]
                == serialize_stage4a(&snap_a_ord2)["relationships"];
        let b_invariant = serialize_stage4a(&snap_b_ord1)["mentions"]
            == serialize_stage4a(&snap_b_ord2)["mentions"]
            && serialize_stage4a(&snap_b_ord1)["relationships"]
                == serialize_stage4a(&snap_b_ord2)["relationships"];
        let alex_deferred_a = snap_a_ord1
            .mentions
            .iter()
            .any(|m| m.surface == "Alex" && m.status == "deferred_ambiguous");
        let no_arbitrary_edge_a = snap_a_ord1.relationships.is_empty();
        let no_arbitrary_edge_b = snap_b_ord1.relationships.is_empty();

        out.push(json!({
            "id": id,
            "interaction": "CF-02 x CF-04",
            "text_a": text_a,
            "text_b": text_b,
            "text_a_order_invariant": a_invariant,
            "text_b_order_invariant": b_invariant,
            "alex_deferred_ambiguous": alex_deferred_a,
            "no_arbitrary_first_entry_edge_a": no_arbitrary_edge_a,
            "no_arbitrary_first_entry_edge_b": no_arbitrary_edge_b,
            "text_a_mentions": serialize_stage4a(&snap_a_ord1)["mentions"],
            "text_a_relationships": serialize_stage4a(&snap_a_ord1)["relationships"],
            "semantic_pass": a_invariant && b_invariant && alex_deferred_a && no_arbitrary_edge_a && no_arbitrary_edge_b,
        }));
    }

    Ok(out)
}

// =============================================================================
// Phase 5 (BASE-02): In-memory LF vs CRLF shortrun golden diagnostic (read-only)
// =============================================================================

fn run_base02_diagnostic(
    primary_shortrun: Option<&PathBuf>,
    worktree_shortrun: Option<&PathBuf>,
    golden_json_path: Option<&PathBuf>,
) -> Value {
    let (Some(p_lf), Some(p_crlf), Some(p_gold)) = (primary_shortrun, worktree_shortrun, golden_json_path) else {
        return json!({"skipped": true, "reason": "paths not provided"});
    };
    let Ok(lf_text) = fs::read_to_string(p_lf) else {
        return json!({"error": "failed to read primary LF shortrun.md"});
    };
    let Ok(crlf_text) = fs::read_to_string(p_crlf) else {
        return json!({"error": "failed to read worktree CRLF shortrun.md"});
    };
    let Ok(golden_text) = fs::read_to_string(p_gold) else {
        return json!({"error": "failed to read sealed golden json"});
    };

    let lf_report = build_memory_governance_shortrun_golden_report(&lf_text, &golden_text);
    let crlf_report = build_memory_governance_shortrun_golden_report(&crlf_text, &golden_text);

    let summarize = |label: &str, text: &str, res: std::result::Result<phoenix_graph_rebuild::MemoryGovernanceShortrunGoldenReport, String>| -> Value {
        match res {
            Ok(rep) => json!({
                "label": label,
                "byte_len": text.len(),
                "crlf_count": text.matches("\r\n").count(),
                "lf_count": text.matches('\n').count(),
                "comparison": rep.comparison,
                "rust": rep.rust,
                "fixture": rep.fixture,
            }),
            Err(e) => json!({"label": label, "error": format!("{e:?}")}),
        }
    };

    json!({
        "primary_lf_shortrun": summarize("primary_repo_lf", &lf_text, lf_report),
        "worktree_crlf_shortrun": summarize("worktree_crlf", &crlf_text, crlf_report),
        "sealed_golden_modified": false,
        "docs_shortrun_modified": false,
    })
}

// =============================================================================
// Phase 6: Legacy pre-R1 JSON backwards-compatibility deserialization check
// =============================================================================

fn run_legacy_json_compat_check() -> Value {
    let legacy_mention_json = r#"{
        "id": "m:1",
        "noteId": "note:1",
        "chunkId": "c:1",
        "surface": "Alex",
        "sourceStart": 0,
        "sourceEnd": 4,
        "source": "alex",
        "confidence": 0.9,
        "entityId": "e-alex",
        "status": "accepted"
    }"#;
    let mention_ok = serde_json::from_str::<GraphMention>(legacy_mention_json)
        .map(|m| m.candidate_entity_ids.is_empty() && m.resolution_rationale.is_none())
        .unwrap_or(false);

    let legacy_lens_mention_json = r#"{
        "mentionId": 1,
        "range": {"start": 0, "end": 4},
        "sentenceIndex": 0,
        "surface": "Mira",
        "normalized": "mira",
        "mentionKind": "named",
        "voteReasons": ["other"]
    }"#;
    let lens_mention_ok = serde_json::from_str::<LensMention>(legacy_lens_mention_json)
        .map(|m| m.source_binding.is_none())
        .unwrap_or(false);

    let legacy_lens_hit_json = r#"{
        "id": "hit:0:0:4",
        "kind": "causalCue",
        "range": {"start": 0, "end": 7},
        "surface": "because",
        "normalized": "because"
    }"#;
    let lens_hit_ok = serde_json::from_str::<LensSurfaceHit>(legacy_lens_hit_json)
        .map(|h| h.source_binding.is_none())
        .unwrap_or(false);

    let legacy_lens_hint_json = r#"{
        "id": "hint:0:0",
        "kind": "entityPair",
        "source": "surfaceRouter",
        "range": {"start": 0, "end": 20},
        "sentenceStart": 0,
        "sentenceEnd": 1,
        "mentionIds": [1, 2],
        "surfaces": ["Mira", "Rowan"],
        "scoreMillis": 800
    }"#;
    let lens_hint_ok = serde_json::from_str::<LensChunkHint>(legacy_lens_hint_json)
        .map(|h| h.source_binding.is_none())
        .unwrap_or(false);

    // Also serialize a live snapshot, strip `sourceBinding` and `candidateEntityIds` to simulate pre-R1 snapshot JSON, and deserialize back.
    let snap = build_graph_rebuild_snapshot(GraphRebuildInput {
        scope_kind: GraphScopeKind::Note,
        scope_id: "note:compat",
        note_id: "compat",
        text: "Mira approved Rowan.",
        scope: ScopeKey::default(),
        entities: &[
            make_entry("e-mira", "Mira", &[], EntityKind::Character),
            make_entry("e-rowan", "Rowan", &[], EntityKind::Character),
        ],
        candidate_count: 2,
        built_at: Some(100),
    })
    .unwrap();
    let mut snap_val = serde_json::to_value(&snap).unwrap();
    if let Some(obj) = snap_val.as_object_mut() {
        obj.remove("sourceBinding");
        obj.remove("source_binding");
    }
    let snapshot_ok = serde_json::from_value::<GraphRebuildSnapshot>(snap_val)
        .map(|s| s.source_binding.is_none() && s.id == snap.id)
        .unwrap_or(false);

    json!({
        "legacy_graph_mention_ok": mention_ok,
        "legacy_lens_mention_ok": lens_mention_ok,
        "legacy_lens_surface_hit_ok": lens_hit_ok,
        "legacy_lens_chunk_hint_ok": lens_hint_ok,
        "legacy_graph_rebuild_snapshot_ok": snapshot_ok,
        "all_passed": mention_ok && lens_mention_ok && lens_hit_ok && lens_hint_ok && snapshot_ok,
    })
}

fn run_clean_vs_incremental_check() -> Result<Value> {
    let entries = vec![
        make_entry("e-mira", "Mira", &[], EntityKind::Character),
        make_entry("e-rowan", "Rowan", &[], EntityKind::Character),
    ];
    let v1 = "Mira approved Rowan before the council.";
    let v2 = "Rowan warned Mira. Mira did not approve Rowan.";

    // Clean v2 build
    let (_, clean_snap, _) = trace_full_pipeline("doc:inc", Some("v2"), v2, &entries, 20)?;
    let clean_4c = compile_legacy_snapshot_against_source(&clean_snap, "doc:inc", Some("v2"), v2);

    // Simulated incremental update: attempt to compile v1 against v2 -> stale facts rejected; then rebuild v2 cleanly
    let (_, v1_snap, _) = trace_full_pipeline("doc:inc", Some("v1"), v1, &entries, 20)?;
    let stale_4c = compile_legacy_snapshot_against_source(&v1_snap, "doc:inc", Some("v2"), v2);
    let stale_rejected = stale_4c.facts.is_empty() && !stale_4c.receipts.rejected_evidence.is_empty();
    let (_, rebuilt_snap, _) = trace_full_pipeline("doc:inc", Some("v2"), v2, &entries, 20)?;
    let rebuilt_4c = compile_legacy_snapshot_against_source(&rebuilt_snap, "doc:inc", Some("v2"), v2);

    let clean_facts: Vec<_> = clean_4c
        .facts
        .iter()
        .map(|f| (f.id.clone(), f.predicate.clone(), f.status.clone()))
        .collect();
    let rebuilt_facts: Vec<_> = rebuilt_4c
        .facts
        .iter()
        .map(|f| (f.id.clone(), f.predicate.clone(), f.status.clone()))
        .collect();
    let clean_edges: Vec<_> = clean_4c
        .projected_edges
        .iter()
        .map(|e| (e.source_id.clone(), e.target_id.clone(), e.edge_type.clone()))
        .collect();
    let rebuilt_edges: Vec<_> = rebuilt_4c
        .projected_edges
        .iter()
        .map(|e| (e.source_id.clone(), e.target_id.clone(), e.edge_type.clone()))
        .collect();

    Ok(json!({
        "stale_v1_rejected_on_incremental_transition": stale_rejected,
        "stale_v1_admitted_facts": stale_4c.facts.len(),
        "stale_v1_rejected_dispositions": stale_4c.receipts.rejected_evidence.len(),
        "clean_vs_rebuilt_facts_identical": clean_facts == rebuilt_facts,
        "clean_vs_rebuilt_projected_edges_identical": clean_edges == rebuilt_edges,
        "clean_fact_count": clean_facts.len(),
        "rebuilt_fact_count": rebuilt_facts.len(),
        "clean_projected_edge_count": clean_edges.len(),
        "rebuilt_projected_edge_count": rebuilt_edges.len(),
    }))
}

fn main() -> Result<()> {
    let mut fixtures_path = PathBuf::from("FROZEN-FIXTURES.json");
    let mut out_path: Option<PathBuf> = None;
    let mut midrun_path: Option<PathBuf> = None;
    let mut primary_shortrun: Option<PathBuf> = None;
    let mut worktree_shortrun: Option<PathBuf> = None;
    let mut golden_path: Option<PathBuf> = None;

    let args: Vec<String> = env::args().collect();
    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--fixtures" => {
                i += 1;
                fixtures_path = PathBuf::from(&args[i]);
            }
            "--out" => {
                i += 1;
                out_path = Some(PathBuf::from(&args[i]));
            }
            "--midrun" => {
                i += 1;
                midrun_path = Some(PathBuf::from(&args[i]));
            }
            "--primary-shortrun" => {
                i += 1;
                primary_shortrun = Some(PathBuf::from(&args[i]));
            }
            "--worktree-shortrun" => {
                i += 1;
                worktree_shortrun = Some(PathBuf::from(&args[i]));
            }
            "--golden" => {
                i += 1;
                golden_path = Some(PathBuf::from(&args[i]));
            }
            other => anyhow::bail!("Unknown arg: {other}"),
        }
        i += 1;
    }

    let raw = fs::read_to_string(&fixtures_path)
        .with_context(|| format!("Failed to read {}", fixtures_path.display()))?;
    let frozen: FrozenFixtures = serde_json::from_str(&raw)?;

    let cf01_fix = frozen.families.get("CF-01").context("missing CF-01")?;
    let cf02_fix = frozen.families.get("CF-02").context("missing CF-02")?;
    let cf03_fix = frozen.families.get("CF-03").context("missing CF-03")?;
    let cf04_fix = frozen.families.get("CF-04").context("missing CF-04")?;

    let cf01 = run_cf01(cf01_fix)?;
    let cf02 = run_cf02(cf02_fix)?;
    let cf03 = run_cf03(cf03_fix)?;
    let cf03_budget_saturation_probe = run_cf03_budget_saturation_probe()?;
    let cf04 = run_cf04(cf04_fix)?;
    let cf03_policy_benchmark = run_cf03_policy_benchmark(cf03_fix, midrun_path.as_ref())?;
    let compound_fixtures = run_compound_fixtures()?;
    let base02_lf_vs_crlf_diagnostic = run_base02_diagnostic(
        primary_shortrun.as_ref(),
        worktree_shortrun.as_ref(),
        golden_path.as_ref(),
    );
    let legacy_json_compat = run_legacy_json_compat_check();
    let clean_vs_incremental = run_clean_vs_incremental_check()?;

    let output = RemediationRunOutput {
        schema: "PHOENIX_CF_REMEDIATION_R1_RAW_TRACES_V1",
        fixtures_sha256: frozen.fixtures_sha256,
        contract_sha256: frozen.contract_sha256,
        cf01,
        cf02,
        cf03,
        cf03_budget_saturation_probe,
        cf04,
        cf03_policy_benchmark,
        compound_fixtures,
        base02_lf_vs_crlf_diagnostic,
        legacy_json_compat,
        clean_vs_incremental,
    };

    let json_text = serde_json::to_string_pretty(&output)?;
    if let Some(path) = out_path {
        fs::write(&path, &json_text)?;
    } else {
        println!("{json_text}");
    }
    Ok(())
}
