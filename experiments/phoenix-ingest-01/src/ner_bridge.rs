use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;
use std::time::Instant;

use anyhow::{Context, Result};
use compact_str::CompactString;
use phoenix_alex::api as alex;
use phoenix_chunker_native::{
    build_lens_chunks, build_structural_substrate, ChunkerConfig, LensChunkInput,
    LensChunkerConfig, LensMention, LensMentionGraph, LensMentionKind,
};
use phoenix_dynamic_ner::{
    DiscoveredSpan, DynamicNerModel, DynamicSchemaBuilder, EntityLabel, LabelPack,
    LocalMentionId, MentionKind, MentionVote, ModelNerRequest, ModelNerWindow, NerModelError,
    PhoenixNerEngine, PhoenixNerEngineBuilder, SurfaceNerInput, SurfaceRouter, VerificationCase,
};
use phoenix_graph_rebuild::{build_graph_rebuild_snapshot, GraphRebuildInput, GraphScopeKind};
use phoenix_rel_post::{
    GlinerBiModel, GlinerBiOverlapPolicy, GlinerBiPredictOptions, GlinerBiPrediction,
};
use phoenix_types::{
    EntityId, EntityKind, LexiconEntry, PosTag, ScopeKey, SentenceSpan, TextRange, TokenClass,
    TokenSpan,
};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ExtractedMention {
    pub start: usize,
    pub end: usize,
    pub surface: String,
    pub label: String,
    pub confidence: f32,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DocNerArtifacts {
    pub doc_id: String,
    pub source_uri: String,
    pub source_sha256: String,
    pub chunk_count_substrate: usize,
    pub sentence_count: usize,
    pub mentions: Vec<ExtractedMention>,
    pub unique_entities: Vec<(String, String)>, // (surface_canonical, label)
    pub cf03_legacy_entities: usize,
    pub cf03_legacy_edges: usize,
    pub bridged_graph_nodes: usize,
    pub bridged_graph_edges: usize,
    pub bridged_lens_chunks: usize,
    pub candidate_edge_pairs: Vec<(String, String, u32)>,
    pub extract_ms: f64,
}

struct RealBiBackend {
    model: GlinerBiModel,
    threshold: f32,
}

fn push_aliases(labels: &mut Vec<String>, label: &str) {
    let norm = label.trim().to_ascii_lowercase();
    let aliases: &[&str] = match norm.as_str() {
        "character" | "npc" | "person" | "speaker" | "executive" | "researcher" | "party" => {
            &["Person"]
        }
        "organization" | "organisation" | "faction" | "alliance" | "department" | "institution" => {
            &["Organization"]
        }
        "location" | "place" | "region" | "landmark" | "city" | "country" => {
            &["Location", "Place", "Region"]
        }
        "artifact" | "item" | "object" | "product" | "dataset" => &["Artifact", "Item", "Object"],
        "concept" | "theory" | "method" | "metric" | "initiative" | "risk" | "algorithm"
        | "state" | "goal" | "relationship" => &["Concept"],
        "event" | "ruling" | "claim" | "error" | "benchmark" => &["Event"],
        _ => &[],
    };
    if aliases.is_empty() {
        let t = label.trim();
        if !t.is_empty() && !labels.iter().any(|e| e == t) {
            labels.push(t.to_owned());
        }
    } else {
        for a in aliases {
            if !labels.iter().any(|e| e == a) {
                labels.push((*a).to_owned());
            }
        }
    }
}

fn pack_to_labels(lp: &LabelPack) -> Vec<String> {
    let mut out = Vec::new();
    for l in &lp.labels {
        push_aliases(&mut out, l.as_str());
    }
    out
}

fn insert_pred(by_key: &mut BTreeMap<(u32, u32, String), DiscoveredSpan>, p: GlinerBiPrediction) {
    let start = p.span_start as u32;
    let end = p.span_end as u32;
    let lbl = p.label.clone();
    let span = DiscoveredSpan {
        window_relative_range: TextRange { start, end },
        surface: CompactString::new(p.text),
        label: EntityLabel::new(&lbl),
        confidence: p.score,
    };
    by_key
        .entry((start, end, lbl))
        .and_modify(|cur| {
            if span.confidence > cur.confidence {
                *cur = span.clone();
            }
        })
        .or_insert(span);
}

impl DynamicNerModel for RealBiBackend {
    fn discover(
        &self,
        window: &ModelNerWindow<'_>,
        label_pack: &LabelPack,
    ) -> std::result::Result<Vec<DiscoveredSpan>, NerModelError> {
        let labels = pack_to_labels(label_pack);
        if labels.is_empty() {
            return Ok(Vec::new());
        }
        let preds = self
            .model
            .predict_with_options(
                window.text,
                &labels,
                &GlinerBiPredictOptions {
                    threshold: self.threshold,
                    overlap_policy: GlinerBiOverlapPolicy::default(),
                },
            )
            .map_err(|e| NerModelError::Inference(e.to_string()))?;
        let mut by_key = BTreeMap::new();
        for p in preds {
            insert_pred(&mut by_key, p);
        }
        Ok(by_key.into_values().collect())
    }

    fn discover_batch(
        &self,
        requests: &[ModelNerRequest<'_>],
    ) -> std::result::Result<Vec<Vec<DiscoveredSpan>>, NerModelError> {
        let opts = GlinerBiPredictOptions {
            threshold: self.threshold,
            overlap_policy: GlinerBiOverlapPolicy::default(),
        };
        let mut per_req: Vec<BTreeMap<(u32, u32, String), DiscoveredSpan>> =
            (0..requests.len()).map(|_| BTreeMap::new()).collect();
        let mut groups: BTreeMap<Vec<String>, Vec<(usize, &str)>> = BTreeMap::new();
        for (idx, req) in requests.iter().enumerate() {
            let labels = pack_to_labels(req.label_pack);
            if !labels.is_empty() {
                groups.entry(labels).or_default().push((idx, req.window.text));
            }
        }
        for (labels, items) in groups {
            let texts: Vec<&str> = items.iter().map(|(_, t)| *t).collect();
            let preds = self
                .model
                .predict_texts_with_options_batched(&texts, &labels, &opts, 2)
                .map_err(|e| NerModelError::Inference(e.to_string()))?;
            for p in preds {
                if let Some((req_idx, _)) = items.get(p.sequence) {
                    insert_pred(
                        &mut per_req[*req_idx],
                        GlinerBiPrediction {
                            text: p.text,
                            label: p.label,
                            span_start: p.span_start,
                            span_end: p.span_end,
                            score: p.score,
                        },
                    );
                }
            }
        }
        Ok(per_req.into_iter().map(|m| m.into_values().collect()).collect())
    }

    fn verify(
        &self,
        _cases: &[VerificationCase],
    ) -> std::result::Result<Vec<(LocalMentionId, MentionVote)>, NerModelError> {
        Ok(Vec::new())
    }
}

pub struct LivePhoenixNerPipeline {
    engine: PhoenixNerEngine,
    pub model_load_ms: f64,
}

impl LivePhoenixNerPipeline {
    pub fn load(gliner_bi_dir: &Path) -> Result<Self> {
        let t0 = Instant::now();
        let (model, _info) = GlinerBiModel::load_with_ort_info(gliner_bi_dir)
            .with_context(|| format!("load GlinerBiModel from {}", gliner_bi_dir.display()))?;
        let engine = PhoenixNerEngineBuilder::new()
            .router(SurfaceRouter {
                max_model_windows: 4,
            })
            .schema(DynamicSchemaBuilder {
                max_labels: 14,
                ..Default::default()
            })
            .model(Box::new(RealBiBackend {
                model,
                threshold: 0.35,
            }))
            .build();
        Ok(Self {
            engine,
            model_load_ms: t0.elapsed().as_secs_f64() * 1000.0,
        })
    }

    pub fn analyze_document(
        &self,
        doc_id: &str,
        source_uri: &str,
        source_sha256: &str,
        text: &str,
    ) -> Result<DocNerArtifacts> {
        let t0 = Instant::now();
        // Bounded to 16 KB per document so dense tables/logs stay bounded while keeping full corpus coverage
        let scan_text = if text.len() > 16_384 {
            let mut e = 16_384;
            while e > 0 && !text.is_char_boundary(e) {
                e -= 1;
            }
            &text[..e]
        } else {
            text
        };

        let substrate = build_structural_substrate(scan_text, &ChunkerConfig::default());
        let (tokens, sentences) = tokenize_for_ner(scan_text);
        let scope = ScopeKey::default();
        let (ner_out, _metrics) = self
            .engine
            .extract_mentions_with_metrics(&SurfaceNerInput {
                document_id: doc_id,
                text: scan_text,
                tokens: &tokens,
                sentences: &sentences,
                scope: &scope,
                lexicon: None,
                surface_hits: &[],
                label_bank_context: None,
            })
            .context("extract_mentions_with_metrics")?;

        let mut mentions = Vec::new();
        let mut uniq_map: BTreeMap<String, (String, String)> = BTreeMap::new();
        for pkt in &ner_out.mentions {
            if !pkt.is_exportable() || pkt.mention_kind == MentionKind::Pronoun {
                continue;
            }
            let surf = pkt.surface.trim();
            if surf.len() < 2 {
                continue;
            }
            let lbl = pkt
                .label_distribution
                .iter()
                .max_by(|a, b| a.1.total_cmp(&b.1))
                .map(|(l, _)| l.as_str().to_string())
                .unwrap_or_else(|| "Concept".to_string());
            mentions.push(ExtractedMention {
                start: pkt.range.start as usize,
                end: pkt.range.end as usize,
                surface: surf.to_string(),
                label: lbl.clone(),
                confidence: pkt.confidence,
            });
            let canon = surf.to_ascii_lowercase();
            uniq_map
                .entry(canon)
                .or_insert_with(|| (surf.to_string(), lbl));
        }

        // Legacy CF-03 baseline probe: calling build_graph_rebuild_snapshot with entities=&[] produces 0 entities/edges!
        let legacy_snap = build_graph_rebuild_snapshot(GraphRebuildInput {
            scope_kind: GraphScopeKind::Note,
            scope_id: doc_id,
            note_id: doc_id,
            text: scan_text,
            scope: scope.clone(),
            entities: &[],
            candidate_count: 0,
            built_at: Some(1),
        })?;

        // CF-03 Bridge: convert Stage 2 SurfaceNerOutput -> LexiconEntry -> alex scan -> graph rebuild!
        let mut lex_entries = Vec::new();
        let mut id_to_label = BTreeMap::new();
        for (ei, (_canon, (surf, lbl))) in uniq_map.iter().take(48).enumerate() {
            let eid = EntityId(format!("ent_{}_{}", doc_id, ei));
            id_to_label.insert(eid.0.clone(), surf.clone());
            lex_entries.push(LexiconEntry {
                entity_id: eid,
                label: surf.clone(),
                aliases: Vec::new(),
                kind: Some(match lbl.to_ascii_lowercase().as_str() {
                    "character" | "person" => EntityKind::Character,
                    "organization" | "faction" => EntityKind::Organization,
                    "location" => EntityKind::Location,
                    "event" => EntityKind::Event,
                    _ => EntityKind::Concept,
                }),
                gender: None,
                number: None,
                scope: scope.clone(),
            });
        }

        let bridged_snap = build_graph_rebuild_snapshot(GraphRebuildInput {
            scope_kind: GraphScopeKind::Note,
            scope_id: doc_id,
            note_id: doc_id,
            text: scan_text,
            scope: scope.clone(),
            entities: &lex_entries,
            candidate_count: lex_entries.len(),
            built_at: Some(1),
        })?;

        let bridged_lex = alex::build_lexicon(&lex_entries)?;
        let _alex_hits = alex::scan_text(&bridged_lex, scan_text, &scope);
        let lens_mentions: Vec<LensMention> = mentions
            .iter()
            .enumerate()
            .map(|(mi, m)| LensMention {
                mention_id: (mi + 1) as u64,
                range: TextRange {
                    start: m.start as u32,
                    end: m.end as u32,
                },
                sentence_index: 0,
                surface: m.surface.clone(),
                normalized: m.surface.to_ascii_lowercase(),
                mention_kind: LensMentionKind::Named,
                vote_reasons: Vec::new(),
            })
            .collect();
        let lens_chunks = build_lens_chunks(
            &LensChunkInput {
                text: scan_text,
                base_chunks: &substrate.base_chunks,
                mentions: &lens_mentions,
                ner_hints: &[],
                mention_graph: &LensMentionGraph::default(),
                surface_hits: &[],
            },
            &LensChunkerConfig::default(),
        );

        let mut pair_edges: Vec<(String, String, u32)> = Vec::new();
        let mut seen_pairs = BTreeSet::new();
        for e in &bridged_snap.edges {
            let a = id_to_label
                .get(&e.source_id.0)
                .cloned()
                .unwrap_or_else(|| e.source_id.0.clone());
            let b = id_to_label
                .get(&e.target_id.0)
                .cloned()
                .unwrap_or_else(|| e.target_id.0.clone());
            let key = if a <= b { (a.clone(), b.clone()) } else { (b.clone(), a.clone()) };
            if seen_pairs.insert(key.clone()) {
                pair_edges.push((key.0, key.1, e.weight));
            }
        }

        Ok(DocNerArtifacts {
            doc_id: doc_id.to_string(),
            source_uri: source_uri.to_string(),
            source_sha256: source_sha256.to_string(),
            chunk_count_substrate: substrate.base_chunks.len(),
            sentence_count: sentences.len(),
            mentions,
            unique_entities: uniq_map.into_values().collect(),
            cf03_legacy_entities: legacy_snap.nodes.len(),
            cf03_legacy_edges: legacy_snap.edges.len(),
            bridged_graph_nodes: bridged_snap.nodes.len(),
            bridged_graph_edges: bridged_snap.edges.len(),
            bridged_lens_chunks: lens_chunks.len(),
            candidate_edge_pairs: pair_edges,
            extract_ms: t0.elapsed().as_secs_f64() * 1000.0,
        })
    }
}

fn tokenize_for_ner(text: &str) -> (Vec<TokenSpan>, Vec<SentenceSpan>) {
    let mut tokens = Vec::new();
    let mut start = None;
    for (idx, ch) in text.char_indices() {
        if ch.is_alphanumeric() || ch == '\'' || ch == '-' {
            start.get_or_insert(idx);
        } else if let Some(s) = start.take() {
            tokens.push(make_tok(text, s, idx));
        }
    }
    if let Some(s) = start {
        tokens.push(make_tok(text, s, text.len()));
    }
    let sentences = phoenix_chunker_native::api::sentence_ranges(text)
        .into_iter()
        .enumerate()
        .map(|(index, (s, e))| SentenceSpan {
            index,
            range: TextRange {
                start: s as u32,
                end: e as u32,
            },
        })
        .collect();
    (tokens, sentences)
}

fn make_tok(text: &str, start: usize, end: usize) -> TokenSpan {
    let surf = &text[start..end];
    let low = surf.to_ascii_lowercase();
    TokenSpan {
        range: TextRange {
            start: start as u32,
            end: end as u32,
        },
        capitalized: surf.starts_with(char::is_uppercase),
        pos: matches!(
            low.as_str(),
            "he" | "him" | "his" | "she" | "her" | "hers" | "they" | "them" | "their"
        )
        .then_some(PosTag::Pronoun),
        token_class: Some(TokenClass::Word),
        masked: false,
    }
}
