use anyhow::{Context, Result};
use compact_str::CompactString;
use phoenix_alex::api::{build_lexicon, scan_surface_hits, scan_text};
use phoenix_alex::{split_sentence_ranges, SurfaceHit, SurfaceHitKind};
use phoenix_chunker_native::{
    build_chunks, build_lens_chunks, build_structural_substrate, classify_document_profiles,
    ChunkerConfig, DocumentProfileInput, DocumentProfileRequest, LensChunkHint, LensChunkHintKind,
    LensChunkHintSource, LensChunkInput, LensChunkerConfig, LensMention, LensMentionEdge,
    LensMentionEdgeKind, LensMentionGraph, LensMentionKind, LensSurfaceHit, LensSurfaceHitKind,
    LensVoteReason,
};
use phoenix_dynamic_ner::{
    resolve_identity_dag, DynamicSchemaBuilder, IdentityResolutionInput, KnownSurfaceLane,
    MentionKind, MentionPacket, MentionStatus, NativeDiscoveryLane, NerNeedVector, NerRoute,
    PhoenixNerEngineBuilder, SurfaceNerInput, SurfaceNerOutput, SurfaceRouter,
};
use phoenix_graph_rebuild::{
    build_chunk_semantic_bridge_run_from_snapshot, build_document_semantic_summary,
    build_graph_rebuild_snapshot, compile_legacy_snapshot, compile_legacy_snapshot_strict,
    verify_graph_compile_output, ChunkSemanticBridgeSnapshotDocument, DocumentSemanticEntity,
    DocumentSemanticInput, DocumentSemanticRequest, DocumentSemanticSummary, GraphCompilerOutput,
    GraphDocumentCompilerHyperedge, GraphDocumentCompilerHyperedgeRole,
    GraphDocumentCompilerSummary, GraphDocumentConfidence, GraphDocumentEvidenceSpan,
    GraphDocumentSidecarSummary, GraphRebuildInput, GraphRebuildSnapshot, GraphScopeKind,
};
use phoenix_types::{
    EntityId, EntityKind, KnownMatch, LexiconEntry, ScopeKey, SentenceSpan, TextRange, TokenSpan,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::env;
use std::fs;
use std::path::PathBuf;

#[derive(Debug, Deserialize)]
struct FrozenFixtures {
    #[allow(dead_code)]
    schema: String,
    families: BTreeMap<String, Vec<Value>>,
    fixtures_sha256: String,
    contract_sha256: String,
}

#[derive(Debug, Serialize)]
struct TraceRunOutput {
    schema: &'static str,
    fixtures_sha256: String,
    contract_sha256: String,
    cf01: Vec<Value>,
    cf02: Vec<Value>,
    cf03: Vec<Value>,
    cf03_budget_saturation_probe: Value,
    cf04: Vec<Value>,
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

fn to_lens_mentions(packets: &[MentionPacket]) -> Vec<LensMention> {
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
    text: &str,
    entries: &[LexiconEntry],
    max_model_windows: usize,
    override_surface_hits: Option<&[SurfaceHit]>,
) -> Result<Stage2Trace> {
    let lexicon = build_lexicon(entries).context("build_lexicon failed")?;
    let scope = ScopeKey::default();
    let known_matches = scan_text(&lexicon, text, &scope);
    let computed_batch = scan_surface_hits(&lexicon, text, &scope);
    let surface_hits = override_surface_hits
        .map(|slice| slice.to_vec())
        .unwrap_or_else(|| computed_batch.hits.clone());

    let sentences = sentences_for_ner(text);
    let tokens = tokenize_text(text);
    let known_cands = KnownSurfaceLane::scan(&lexicon, &scope, text, &sentences, 1);
    let known_ranges: Vec<TextRange> = known_cands.iter().map(|c| c.range).collect();
    let native_cands =
        NativeDiscoveryLane::discover(text, &tokens, &sentences, &known_ranges, 100_000);

    let router = SurfaceRouter { max_model_windows };
    let needs = router.build_need_vectors(text, &sentences, &known_cands, &native_cands, &surface_hits);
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

    let adjudications: Vec<Value> = s2
        .routes
        .iter()
        .filter_map(|r| match r {
            NerRoute::Adjudicate { cases } => Some(json!({
                "cases": cases.iter().map(|c| json!({
                    "mention_id": c.mention_id.0,
                    "surface": c.surface.as_str(),
                    "sentence_index": c.sentence_index,
                })).collect::<Vec<_>>()
            })),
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
        .surface_hits
        .iter()
        .map(|h| {
            let in_bounds = (h.source_range.end as usize) <= text.len();
            json!({
                "kind": format!("{:?}", h.kind),
                "surface": h.surface.as_str(),
                "range": [h.source_range.start, h.source_range.end],
                "in_bounds": in_bounds,
                "snapshot_id": h.snapshot_id.0,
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
        "surface_hits": hits_json,
        "needs_count": s2.needs.len(),
        "needs_tail": s2.needs.last().map(summarize_need),
        "model_discovery_windows": model_windows,
        "adjudicate_routes": adjudications,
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
) -> Value {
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
    let lens_mentions = to_lens_mentions(&s2.ner_output.mentions);
    let computed_hints = to_lens_hints(&s2.ner_output.chunk_hints);
    let computed_hits = to_lens_hits(&s2.surface_hits);
    let lens_graph = to_lens_graph(&s2.ner_output);

    let lens_chunks = build_lens_chunks(
        &LensChunkInput {
            text,
            base_chunks: &substrate.base_chunks,
            mentions: &lens_mentions,
            ner_hints: override_hints.unwrap_or(&computed_hints),
            mention_graph: &lens_graph,
            surface_hits: override_hits.unwrap_or(&computed_hits),
        },
        &LensChunkerConfig::default(),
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

    json!({
        "base_chunks_count": chunks.len(),
        "structural_sentences": substrate.sentences.len(),
        "structural_base_chunks": substrate.base_chunks.len(),
        "dominant_profile": doc_profile,
        "lens_chunk_total": lens_chunks.len(),
        "lens_counts": by_lens,
        "oob_lens_chunks": oob_count,
        "cue_hit_refs": cue_hit_refs.into_iter().collect::<Vec<_>>(),
        "source_hint_refs": hint_refs.into_iter().collect::<Vec<_>>(),
        "sample_lens_chunks": lens_chunks.iter().take(6).map(|lc| json!({
            "id": lc.id,
            "lens": format!("{:?}", lc.lens),
            "range": [lc.start, lc.end],
            "surfaces": lc.surfaces,
            "trigger_terms": lc.trigger_terms,
            "cue_hit_ids": lc.cue_hit_ids,
            "source_hint_ids": lc.source_hint_ids,
            "content_hash": lc.content_hash,
        })).collect::<Vec<_>>(),
    })
}

fn serialize_stage4a(snapshot: &GraphRebuildSnapshot) -> Value {
    json!({
        "snapshot_id": snapshot.id.as_str(),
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

    let bridge_candidates: Vec<Value> = bridge
        .candidates
        .iter()
        .map(|c| {
            json!({
                "id": c.id.as_str(),
                "bridge_type": format!("{:?}", c.bridge_type),
                "source_chunk_id": c.source_chunk_id.as_str(),
                "target_chunk_id": c.target_chunk_id.as_str(),
                "no_topology_commit": true,
            })
        })
        .collect();

    let val = json!({
        "counters": summary.counters,
        "propositions": propositions,
        "bridge_candidates_count": bridge_candidates.len(),
        "bridge_candidates": bridge_candidates,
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
        "invariant_failures": receipts.invariant_failures,
        "compile_invariant_failures": out.receipts.invariant_failures,
    })
}

fn run_stage4c(snapshot: &GraphRebuildSnapshot) -> Value {
    let strict_res = compile_legacy_snapshot_strict(snapshot)
        .map(|_| ())
        .map_err(|e| e.to_string());
    let out = compile_legacy_snapshot(snapshot);
    serialize_compiler_output(&out, strict_res)
}

fn trace_full_pipeline(
    id: &str,
    text: &str,
    entries: &[LexiconEntry],
    max_model_windows: usize,
) -> Result<(Stage2Trace, GraphRebuildSnapshot, Value)> {
    let s2 = run_stage2(id, text, entries, max_model_windows, None)?;
    let s3 = run_stage3(id, text, &s2, None, None);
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
    let s4c = run_stage4c(&snapshot);
    let stages = json!({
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

        let (v1_s2, v1_snap, v1_traces) = trace_full_pipeline(&format!("{id}_v1"), v1, &entries, 20)?;
        let (_v2_fresh_s2, _v2_fresh_snap, v2_fresh_traces) =
            trace_full_pipeline(&format!("{id}_v2_fresh"), v2, &entries, 20)?;

        // Stale sidecar propagation probes:
        // 1) Stale v1 SurfaceHit passed to Stage 2 & Stage 3 against v2 text
        let stale_s2 = run_stage2(
            &format!("{id}_v2_stale"),
            v2,
            &entries,
            20,
            Some(&v1_s2.surface_hits),
        )?;
        let v1_lens_hints = to_lens_hints(&v1_s2.ner_output.chunk_hints);
        let v1_lens_hits = to_lens_hits(&v1_s2.surface_hits);
        let stale_s3 = run_stage3(
            &format!("{id}_v2_stale"),
            v2,
            &stale_s2,
            Some(&v1_lens_hints),
            Some(&v1_lens_hits),
        );

        // 2) Stale v1 GraphRebuildSnapshot compiled alongside:
        //    (a) skipped-basis hyperedge (compilation_basis = "stale_v1_sidecar", semantic_situation_id = None), AND
        //    (b) realistic stale v1 semantic_situation_frame hyperedge (build.rs:381-387 + contracts.rs:100-106).
        let mut stale_snap_skipped_basis = v1_snap.clone();
        stale_snap_skipped_basis.note_ids = vec![CompactString::from(format!("{id}_v2_stale"))];
        stale_snap_skipped_basis.document_compiler_summary = Some(GraphDocumentCompilerSummary {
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
            }],
        });

        let stale_4c_skipped_basis = run_stage4c(&stale_snap_skipped_basis);

        let mut stale_snap_situation = v1_snap.clone();
        stale_snap_situation.note_ids = vec![CompactString::from(format!("{id}_v2_stale"))];
        let target_entry = entries.get(1).unwrap_or(&entries[0]);
        let ev_span_id = CompactString::from("evidence:span:stale:v1");
        let ev_start = v1.len().saturating_sub(12) as u32;
        let ev_end = v1.len() as u32;
        stale_snap_situation.document_sidecar_summary = Some(GraphDocumentSidecarSummary {
            evidence_spans: vec![GraphDocumentEvidenceSpan {
                id: ev_span_id.clone(),
                note_id: CompactString::from(format!("{id}_v2_stale")),
                unit_id: None,
                chunk_id: None,
                start: ev_start,
                end: ev_end,
                preview: Some(CompactString::from(&v1[ev_start as usize..ev_end as usize])),
                confidence: GraphDocumentConfidence { score: 0.95 },
            }],
            ..Default::default()
        });
        stale_snap_situation.document_compiler_summary = Some(GraphDocumentCompilerSummary {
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
            }],
        });
        let stale_4c_situation = run_stage4c(&stale_snap_situation);

        let stale_hit_survives_oob = stale_s2
            .surface_hits
            .iter()
            .any(|h| (h.source_range.end as usize) > v2.len());
        let stale_hint_survives_oob = v1_lens_hints
            .iter()
            .any(|h| (h.range.end as usize) > v2.len());
        let stale_snapshot_spans_oob = v1_snap
            .entity_anchors
            .iter()
            .any(|a| (a.source_end as usize) > v2.len());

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
                "stage3_notes": "build_lens_chunks anchors LensChunk start/end to v2 base_chunks while silently accepting OOB LensSurfaceHit and LensChunkHint refs.",
                "stage4a_inherited_v1": serialize_stage4a(&v1_snap),
                "stage4c_with_stale_hyperedge": stale_4c_skipped_basis,
                "stage4c_with_stale_situation_hyperedge": stale_4c_situation,
                "stale_hit_oob_in_v2": stale_hit_survives_oob,
                "stale_hint_oob_in_v2": stale_hint_survives_oob,
                "stale_anchor_oob_in_v2": stale_snapshot_spans_oob,
                "v1_snapshot_has_text_hash_guard": false,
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
        let (_, _, a_trace) = trace_full_pipeline(&format!("{id}_a"), a_text, &entries, 20)?;
        let (_, _, b_trace) = trace_full_pipeline(&format!("{id}_b"), b_text, &entries, 20)?;
        let c_trace = if let Some(c_text) = fix.get("c").and_then(|v| v.as_str()) {
            let (_, _, ct) = trace_full_pipeline(&format!("{id}_c"), c_text, &entries, 20)?;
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
        for name in ["Luigi", "Zanbato", "Ryan", "Gruntie", "Quicksave", "Leo Hargraves", "Mr. Wave", "Dynamis"] {
            entries.push(make_entry(
                &format!("e-{}", name.to_ascii_lowercase().replace([' ', '.'], "-")),
                name,
                &[],
                EntityKind::Character,
            ));
        }
        // Keep Dr. Vance intentionally absent from known lexicon so sentence 21 has an unknown named candidate
    } else {
        // Keep decoy entities (Captain Kaelen01..20, Officer Mara01..20, Sector01..20) unknown
        // so the 20 decoy dialogue regions qualify for model discovery, exercising MAX_MODEL_WINDOWS=20.
        entries.push(make_entry("e-mira", "Mira", &[], EntityKind::Character));
        entries.push(make_entry("e-rowan", "Rowan", &[], EntityKind::Character));
        // For cf03_controlled_21_1unknown, Dr. Vance stays unknown; Mira is known.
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

        // Regime 1: Default budget (max_model_windows = 20)
        let (_, _, default_traces) =
            trace_full_pipeline(&format!("{id}_b20"), &full_text, &entries, 20)?;
        // Regime 2: Uncapped / large budget (max_model_windows = 64)
        let (_, _, expanded_traces) =
            trace_full_pipeline(&format!("{id}_b64"), &full_text, &entries, 64)?;
        // Regime 3: Oracle-informed diagnostic tail-only selection (strictly diagnostic_only = true)
        let (_, _, oracle_tail_traces) =
            trace_full_pipeline(&format!("{id}_oracle_tail"), tail, &entries, 20)?;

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
                "note": "Non-production upper bound isolating tail-sentence handling when decoys are removed.",
                "traces": oracle_tail_traces,
            }
        }));
    }
    Ok(results)
}

fn run_cf03_budget_saturation_probe() -> Result<Value> {
    // Construct 21 disjoint qualifying decoy regions (spaced by 2 neutral sentences so windows do not merge),
    // using pure-alphabetic unknown proper names (no digits) so NativeDiscoveryLane accepts them as CapSpans,
    // followed by a lower-priority critical tail sentence containing unknown "Dr. Vance" and known "Mira".
    let tags = [
        "alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf",
        "hotel", "india", "juliet", "kilo", "lima", "mike", "november",
        "oscar", "papa", "quebec", "romeo", "sierra", "tango", "uniform",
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

    let (_, _, b20) = trace_full_pipeline("cf03_sat_probe_b20", &full_text, &entries, 20)?;
    let (_, _, b64) = trace_full_pipeline("cf03_sat_probe_b64", &full_text, &entries, 64)?;
    let (_, _, ora) = trace_full_pipeline("cf03_sat_probe_oracle", tail, &entries, 20)?;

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

        let (_, _, forward_traces) = trace_full_pipeline(
            &format!("{id}_orderA"),
            text,
            &entries_concept_first,
            20,
        )?;
        let (_, _, swapped_traces) = trace_full_pipeline(
            &format!("{id}_orderB"),
            text,
            &entries_char_first,
            20,
        )?;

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

fn main() -> Result<()> {
    let mut fixtures_path = PathBuf::from("FROZEN-FIXTURES.json");
    let mut out_path: Option<PathBuf> = None;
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
            other => anyhow::bail!("Unknown arg: {other}"),
        }
        i += 1;
    }

    let raw = fs::read_to_string(&fixtures_path)
        .with_context(|| format!("Failed to read {}", fixtures_path.display()))?;
    let frozen: FrozenFixtures = serde_json::from_str(&raw)?;

    let cf01 = run_cf01(frozen.families.get("CF-01").context("missing CF-01")?)?;
    let cf02 = run_cf02(frozen.families.get("CF-02").context("missing CF-02")?)?;
    let cf03 = run_cf03(frozen.families.get("CF-03").context("missing CF-03")?)?;
    let cf03_budget_saturation_probe = run_cf03_budget_saturation_probe()?;
    let cf04 = run_cf04(frozen.families.get("CF-04").context("missing CF-04")?)?;

    let output = TraceRunOutput {
        schema: "PHOENIX_CF_RAW_TRACES_V1",
        fixtures_sha256: frozen.fixtures_sha256,
        contract_sha256: frozen.contract_sha256,
        cf01,
        cf02,
        cf03,
        cf03_budget_saturation_probe,
        cf04,
    };

    let json_text = serde_json::to_string_pretty(&output)?;
    if let Some(path) = out_path {
        fs::write(&path, &json_text)?;
    } else {
        println!("{json_text}");
    }
    Ok(())
}
