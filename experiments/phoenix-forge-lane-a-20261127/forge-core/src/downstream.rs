//! FIC-03 · Downstream semantic compilation over a revision's NER evidence.
//!
//! Reuses the Phoenix components unchanged, wired exactly as the qualified
//! F04–F06 integration probe: ALEX surface scan → structural substrate →
//! Dynamic Chunking (meaning frames) → graph compilation. Each stage is
//! timed and fingerprinted separately so incremental work can be targeted
//! only where measurement shows it pays.
//!
//! The ALEX lexicon is a *versioned input* (dictionary revision), not derived
//! from the revision being compiled, so a text edit does not silently change
//! the dictionary.

use crate::util::elapsed_micros;
use anyhow::{ensure, Context, Result};
use compact_str_graph::CompactString as GraphCompactString;
use phoenix_alex::{api, SurfaceHit, SurfaceHitKind};
use phoenix_chunker_native::{
    build_lens_chunks, build_structural_substrate, ChunkerConfig, LensChunkHint, LensChunkHintKind,
    LensChunkHintSource, LensChunkInput, LensChunkerConfig, LensMention, LensMentionEdge,
    LensMentionEdgeKind, LensMentionGraph, LensMentionKind, LensSurfaceHit, LensSurfaceHitKind,
    LensVoteReason,
};
use phoenix_gliner25::features::RawMention;
use phoenix_graph_rebuild::{
    assert_graph_compile_invariants, compile_graph_snapshot, GraphChunk, GraphCompilerInput,
    GraphMention, GraphScopeKind,
};
use phoenix_types::{EntityId, EntityKind, LexiconEntry, ScopeKey, TextRange};
use serde::Serialize;
use std::{collections::BTreeMap, time::Instant};

pub const DOWNSTREAM_SCHEMA: &str = "forge.fic.downstream-f04-wiring/v1";

/// A frozen dictionary revision for ALEX.
pub struct Dictionary {
    pub entries: Vec<LexiconEntry>,
    pub sha256: String,
    lexicon: phoenix_alex::Lexicon,
}

impl Dictionary {
    pub fn new(entries: Vec<LexiconEntry>) -> Result<Self> {
        let mut canonical = Vec::new();
        for e in &entries {
            canonical.extend_from_slice(e.entity_id.0.as_bytes());
            canonical.push(0);
            canonical.extend_from_slice(e.label.as_bytes());
            canonical.push(0);
            canonical.extend_from_slice(format!("{:?}", e.kind).as_bytes());
            canonical.push(b'\n');
        }
        let lexicon = api::build_lexicon(&entries)?;
        Ok(Self { sha256: crate::util::sha256_hex(&canonical), entries, lexicon })
    }

    /// Dictionary revision induced once from a reference NER output
    /// (first 80% of regions), then held fixed across text revisions.
    pub fn induce(mentions: &[RawMention], region_bounds: &[(usize, usize)]) -> Result<Self> {
        let train = region_bounds.len() * 4 / 5;
        let mut unique = BTreeMap::<(String, String), LexiconEntry>::new();
        for m in mentions {
            let index = region_bounds.partition_point(|r| r.1 <= m.char_start);
            if index >= train {
                continue;
            }
            let (start, end) = region_bounds[index];
            if m.char_start < start || m.char_end > end {
                continue;
            }
            let normalized = phoenix_alex::normalize_raw(&m.text);
            if normalized.chars().count() < 2 {
                continue;
            }
            unique.entry((m.field.clone(), normalized.clone())).or_insert_with(|| {
                let h = blake3::hash(normalized.as_bytes()).to_hex();
                LexiconEntry {
                    entity_id: EntityId(format!("surface-seed:{}:{}", m.field.replace(' ', "_"), &h[..20])),
                    label: m.text.clone(),
                    aliases: Vec::new(),
                    kind: Some(entity_kind(&m.field)),
                    gender: None,
                    number: None,
                    scope: ScopeKey::default(),
                }
            });
        }
        ensure!(!unique.is_empty(), "dictionary induction produced no entries");
        Self::new(unique.into_values().collect())
    }
}

fn entity_kind(label: &str) -> EntityKind {
    match label {
        "person" => EntityKind::Character,
        "place" => EntityKind::Location,
        "people group" => EntityKind::Organization,
        "event" => EntityKind::Event,
        "religious text" => EntityKind::Concept,
        _ => EntityKind::Other,
    }
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct StageTimes {
    pub alex_scan_micros: u64,
    pub substrate_micros: u64,
    pub mention_binding_micros: u64,
    pub lens_micros: u64,
    pub graph_input_micros: u64,
    pub graph_compile_micros: u64,
    pub total_micros: u64,
}

#[derive(Clone, Debug, Default, Serialize, PartialEq, Eq)]
pub struct StageFingerprints {
    pub alex_hits: String,
    pub substrate: String,
    pub mentions_bound: String,
    pub lens_frames: String,
    pub graph: String,
}

#[derive(Clone, Debug, Default, Serialize, PartialEq, Eq)]
pub struct StageCounts {
    pub alex_surface_hits: usize,
    pub alex_entity_hits: usize,
    pub sentences: usize,
    pub base_chunks: usize,
    pub bound_mentions: usize,
    pub cross_sentence_mentions: usize,
    pub same_surface_edges: usize,
    pub dense_hints: usize,
    pub meaning_frames: usize,
    pub atoms: usize,
    pub evidence_anchors: usize,
    pub bundles: usize,
    pub facts: usize,
    pub roles: usize,
    pub projected_edges: usize,
    pub invariant_failures: usize,
}

/// Span-level element lists (transient; never serialised) used to measure
/// where an edit's effects land.
#[derive(Clone, Debug, Default)]
pub struct Details {
    pub alex_hits: Vec<(usize, usize, u64)>,
    pub sentences: Vec<(usize, usize)>,
    pub base_chunks: Vec<(usize, usize)>,
    pub same_surface_edges: Vec<((usize, usize), (usize, usize))>,
    pub frames: Vec<(usize, usize, String)>,
}

#[derive(Clone, Debug, Serialize)]
pub struct DownstreamOutput {
    pub times: StageTimes,
    pub fingerprints: StageFingerprints,
    pub counts: StageCounts,
    #[serde(skip)]
    pub details: Details,
}

fn fp<T: Serialize + ?Sized>(context: &str, value: &T) -> Result<String> {
    let mut hasher = blake3::Hasher::new_derive_key(context);
    hasher.update(&serde_json::to_vec(value)?);
    Ok(hasher.finalize().to_hex().to_string())
}

/// Full downstream reconstruction for one revision.
pub fn compile(source: &str, mentions: &[RawMention], dictionary: &Dictionary) -> Result<DownstreamOutput> {
    let total = Instant::now();
    let mut times = StageTimes::default();
    let mut counts = StageCounts::default();
    let scope = ScopeKey::default();

    let started = Instant::now();
    let alex = api::scan_surface_hits(&dictionary.lexicon, source, &scope);
    times.alex_scan_micros = elapsed_micros(started);
    ensure!(
        alex.hits.iter().all(|h| source.get(h.source_range.start as usize..h.source_range.end as usize) == Some(h.surface.as_str())),
        "ALEX emitted an invalid source-backed span"
    );
    counts.alex_surface_hits = alex.hits.len();
    counts.alex_entity_hits = alex.hits.iter().filter(|h| h.kind == SurfaceHitKind::EntityAlias).count();

    let started = Instant::now();
    let substrate = build_structural_substrate(source, &ChunkerConfig::default());
    times.substrate_micros = elapsed_micros(started);
    ensure!(!substrate.sentences.is_empty() && !substrate.base_chunks.is_empty(), "empty substrate");
    counts.sentences = substrate.sentences.len();
    counts.base_chunks = substrate.base_chunks.len();

    let started = Instant::now();
    let mut lens_mentions = Vec::with_capacity(mentions.len());
    for (index, raw) in mentions.iter().enumerate() {
        ensure!(source.get(raw.char_start..raw.char_end) == Some(raw.text.as_str()), "invalid GLiNER coordinates");
        let si = substrate.sentences.partition_point(|s| s.end <= raw.char_start);
        let sentence = substrate.sentences.get(si).context("mention has no source sentence")?;
        ensure!(raw.char_start >= sentence.start, "mention begins before its sentence");
        counts.cross_sentence_mentions += usize::from(raw.char_end > sentence.end);
        lens_mentions.push(LensMention {
            mention_id: u64::try_from(index + 1)?,
            range: TextRange { start: u32::try_from(raw.char_start)?, end: u32::try_from(raw.char_end)? },
            sentence_index: u32::try_from(si)?,
            surface: raw.text.clone(),
            normalized: raw.text.to_ascii_lowercase(),
            mention_kind: LensMentionKind::Named,
            vote_reasons: vec![LensVoteReason::ModelSpan, LensVoteReason::ModelLabel],
        });
    }
    let surface_hits: Vec<LensSurfaceHit> = alex.hits.iter().map(to_lens_surface_hit).collect();
    let mention_graph = same_surface_graph(&lens_mentions);
    counts.same_surface_edges = mention_graph.edges.len();
    let hints = dense_hints(source, &substrate.sentences, &lens_mentions)?;
    counts.dense_hints = hints.len();
    counts.bound_mentions = lens_mentions.len();
    times.mention_binding_micros = elapsed_micros(started);

    let started = Instant::now();
    let frames = build_lens_chunks(
        &LensChunkInput {
            text: source,
            base_chunks: &substrate.base_chunks,
            mentions: &lens_mentions,
            ner_hints: &hints,
            mention_graph: &mention_graph,
            surface_hits: &surface_hits,
        },
        &LensChunkerConfig::default(),
    );
    times.lens_micros = elapsed_micros(started);
    counts.meaning_frames = frames.len();
    ensure!(
        frames.iter().all(|f| f.start <= f.end && source.get(f.start..f.end).is_some()),
        "Dynamic Chunking emitted invalid source spans"
    );

    let started = Instant::now();
    let note_id = GraphCompactString::from("forge-document-local");
    let chunks = substrate
        .base_chunks
        .iter()
        .enumerate()
        .map(|(ordinal, c)| -> Result<GraphChunk> {
            Ok(GraphChunk {
                id: format!("forge:base:{ordinal}").into(),
                note_id: note_id.clone(),
                start: u32::try_from(c.start)?,
                end: u32::try_from(c.end)?,
                ordinal: u32::try_from(ordinal)?,
                source: GraphCompactString::from("phoenix-chunker-structural"),
            })
        })
        .collect::<Result<Vec<_>>>()?;
    let graph_mentions = mentions
        .iter()
        .enumerate()
        .map(|(ordinal, m)| -> Result<GraphMention> {
            let (start, end) = (u32::try_from(m.char_start)?, u32::try_from(m.char_end)?);
            // Same first-containing-chunk rule as the qualified F04 wiring.
            let chunk_id = chunks.iter().find(|c| c.start <= start && end <= c.end).map(|c| c.id.clone());
            Ok(GraphMention {
                id: format!("forge-mention:{ordinal}:{start}:{end}").into(),
                note_id: note_id.clone(),
                chunk_id,
                surface: GraphCompactString::default(),
                source_start: start,
                source_end: end,
                source: format!("gliner-candidate:{}", m.field).into(),
                confidence: m.score,
                entity_id: None,
                status: GraphCompactString::from("unresolved_candidate"),
            })
        })
        .collect::<Result<Vec<_>>>()?;
    times.graph_input_micros = elapsed_micros(started);

    let started = Instant::now();
    let note_ids = [note_id.clone()];
    let graph = compile_graph_snapshot(GraphCompilerInput {
        scope_kind: GraphScopeKind::Note,
        scope_id: &note_id,
        built_at: 0,
        note_ids: &note_ids,
        chunks: &chunks,
        surface_hits: &alex.hits,
        mentions: &graph_mentions,
        mention_graph: Some(&mention_graph),
        lens_frames: &frames,
        entity_anchors: &[],
        nodes: &[],
        relationships: &[],
        events: &[],
        temporal_edges: &[],
        causal_edges: &[],
        memory_state: &[],
        calendar_registry: None,
        document_sidecar: None,
        document_compiler: None,
        legacy_edges: &[],
        bundle_compression: None,
        bundle_commitment: None,
    });
    times.graph_compile_micros = elapsed_micros(started);
    assert_graph_compile_invariants(&graph).map_err(|e| anyhow::anyhow!(e.to_string()))?;
    ensure!(graph.facts.is_empty() && graph.roles.is_empty(), "unresolved evidence promoted to facts/roles");
    counts.atoms = graph.atoms.len();
    counts.evidence_anchors = graph.evidence_anchors.len();
    counts.bundles = graph.bundles.len();
    counts.facts = graph.facts.len();
    counts.roles = graph.roles.len();
    counts.projected_edges = graph.projected_edges.len();
    counts.invariant_failures = graph.receipts.invariant_failures.len();

    let fingerprints = StageFingerprints {
        alex_hits: fp("phoenix-forge/fic/alex-hits/v1", &alex.hits)?,
        substrate: fp("phoenix-forge/fic/substrate/v1", &(
            substrate.sentences.iter().map(|s| (s.start, s.end)).collect::<Vec<_>>(),
            substrate.base_chunks.iter().map(|c| (c.start, c.end)).collect::<Vec<_>>(),
        ))?,
        mentions_bound: fp("phoenix-forge/fic/mentions-bound/v1", &(
            lens_mentions.iter().map(|m| (m.mention_id, m.range.start, m.range.end, m.sentence_index)).collect::<Vec<_>>(),
            mention_graph.edges.iter().map(|e| (e.left, e.right)).collect::<Vec<_>>(),
            hints.iter().map(|h| (h.range.start, h.range.end, h.mention_ids.clone())).collect::<Vec<_>>(),
        ))?,
        lens_frames: fp("phoenix-forge/fic/lens-frames/v1", &frames)?,
        graph: fp("phoenix-forge/fic/graph/v1", &graph)?,
    };
    times.total_micros = elapsed_micros(total);
    let range_of: BTreeMap<u64, (usize, usize)> = lens_mentions
        .iter()
        .map(|m| (m.mention_id, (m.range.start as usize, m.range.end as usize)))
        .collect();
    let details = Details {
        alex_hits: alex.hits.iter().map(|h| (h.source_range.start as usize, h.source_range.end as usize, h.pattern_id.0 as u64)).collect(),
        sentences: substrate.sentences.iter().map(|s| (s.start, s.end)).collect(),
        base_chunks: substrate.base_chunks.iter().map(|c| (c.start, c.end)).collect(),
        same_surface_edges: mention_graph.edges.iter().map(|e| (range_of[&e.left], range_of[&e.right])).collect(),
        frames: frames.iter().map(|f| (f.start, f.end, format!("{:?}", f.lens))).collect(),
    };
    Ok(DownstreamOutput { times, fingerprints, counts, details })
}

fn to_lens_surface_hit(hit: &SurfaceHit) -> LensSurfaceHit {
    let kind = match hit.kind {
        SurfaceHitKind::EntityAlias => LensSurfaceHitKind::EntityAlias,
        SurfaceHitKind::RelationCue => LensSurfaceHitKind::RelationCue,
        SurfaceHitKind::TemporalCue => LensSurfaceHitKind::TemporalCue,
        SurfaceHitKind::CausalCue => LensSurfaceHitKind::CausalCue,
        SurfaceHitKind::EvidenceCue => LensSurfaceHitKind::EvidenceCue,
        SurfaceHitKind::StructureCue => LensSurfaceHitKind::StructureCue,
        SurfaceHitKind::GuardCue => LensSurfaceHitKind::GuardCue,
    };
    LensSurfaceHit {
        id: format!("alex:{}:{}:{}", hit.pattern_id.0, hit.source_range.start, hit.source_range.end),
        kind,
        range: hit.source_range,
        surface: hit.surface.to_string(),
        normalized: hit.normalized.to_string(),
    }
}

fn same_surface_graph(mentions: &[LensMention]) -> LensMentionGraph {
    let mut previous = BTreeMap::<String, u64>::new();
    let mut edges = Vec::new();
    for m in mentions {
        if let Some(left) = previous.insert(m.normalized.clone(), m.mention_id) {
            edges.push(LensMentionEdge { left, right: m.mention_id, kind: LensMentionEdgeKind::SameNormalizedSurface, weight: 1.0 });
        }
    }
    LensMentionGraph { edges }
}

fn dense_hints(
    source: &str,
    sentences: &[phoenix_chunker_native::SentenceSpan],
    mentions: &[LensMention],
) -> Result<Vec<LensChunkHint>> {
    let mut members = BTreeMap::<usize, Vec<&LensMention>>::new();
    for m in mentions {
        members.entry(m.sentence_index as usize).or_default().push(m);
    }
    let mut hints = Vec::new();
    for (si, ms) in members {
        if ms.len() < 2 {
            continue;
        }
        let s = sentences.get(si).context("dense hint sentence missing")?;
        ensure!(source.get(s.start..s.end).is_some_and(|t| !t.is_empty()), "invalid dense hint sentence");
        hints.push(LensChunkHint {
            id: format!("forge-entity-dense:{si}"),
            kind: LensChunkHintKind::EntityDenseRegion,
            source: LensChunkHintSource::ModelDiscovery,
            range: TextRange { start: u32::try_from(s.start)?, end: u32::try_from(s.end)? },
            sentence_start: u32::try_from(si)?,
            sentence_end: u32::try_from(si + 1)?,
            mention_ids: ms.iter().map(|m| m.mention_id).collect(),
            surfaces: ms.iter().map(|m| m.surface.clone()).collect(),
            score_millis: 0,
        });
    }
    Ok(hints)
}
