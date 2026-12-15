//! FIC-05 · Forge producer session behind the existing Phoenix producer
//! contract (`phoenix.native.document-analysis/v1` + structural substrate +
//! producer coordinator).
//!
//! Extraction policy differs from the production bridge by design:
//! full-coverage region-window GLiNER NER (no 20-window budget), no NLI.
//! Output stays candidate evidence: no promotion, no canonical bindings.
//! Mention ids are Forge persistent ids (stable across revisions within a
//! session); entity ids are candidate-group keys (document identity + label +
//! normalised surface), never document-content hashes.

use crate::cache::ContentCache;
use crate::identity::{candidate_entity_key, genesis, reconcile, Id, IdentityState, ReconcileReport};
use crate::keys::{ner_dependency, NerConfig, NerDependency};
use crate::ner::{incremental, PassStats};
use crate::pins::{self, RuntimePins};
use crate::pool::{ExtractConfig, ModelPool};
use crate::revision::build_revision;
use crate::util::elapsed_micros;
use anyhow::{bail, ensure, Context, Result};
use phoenix_analysis_contract::{
    capability, AnalysisChunkRecord, AnalysisEntity, AnalysisEntityKind, AnalysisMention,
    AnalysisModelIdentity, AnalysisSentenceRecord, AnalysisSpanRecord, AnalysisStageReceipt,
    DocumentAnalysisBinding, PhoenixAnalysisRequestV1, PhoenixDocumentAnalysisV1,
    PhoenixNerArtifactV1, PhoenixNliArtifactV1, PhoenixProducerCoordinatorV1,
    PhoenixStructuralSubstrateV1, ProducerRunState, SemanticProduct, StructuralDialogueHint,
    StructuralSentenceQuality, StructuralSpanKind, ANALYSIS_CONTRACT, NO_STRUCTURAL_PARENT,
    PRODUCER_COORDINATOR_CONTRACT, PRODUCER_QUEUE_CAPACITY, STRUCTURAL_SUBSTRATE_CONTRACT,
};
use phoenix_chunker_native::{build_structural_substrate, ChunkerConfig};
use serde::Serialize;
use std::{
    collections::{BTreeMap, HashMap, HashSet},
    path::{Path, PathBuf},
    sync::Arc,
    time::Instant,
};

pub const PRODUCER_ID: &str = "forge-producer/fic05-v1";
pub const WORKERS: usize = 2;
pub const THREADS: usize = 4;

pub struct AnalysisOutput {
    pub analysis: PhoenixDocumentAnalysisV1,
    pub structural: PhoenixStructuralSubstrateV1,
    pub coordinator: PhoenixProducerCoordinatorV1,
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct RunDiagnostics {
    pub document_known_to_session: bool,
    pub regions: usize,
    pub ner: PassStats,
    pub identity: Option<ReconcileReport>,
    pub substrate_micros: u64,
    pub assemble_micros: u64,
    pub total_micros: u64,
}

struct Document {
    key: Id,
    identity: IdentityState,
}

pub struct ProducerSession {
    pub ner_root: PathBuf,
    pub nli_root: PathBuf,
    pub runtime: RuntimePins,
    pub load_micros: u64,
    dependency: NerDependency,
    labels: Arc<[String]>,
    pool: ModelPool,
    cache: ContentCache,
    generation: u64,
    documents: HashMap<String, Document>,
    identities: (AnalysisModelIdentity, AnalysisModelIdentity, AnalysisModelIdentity),
    binary_hash: [u8; 32],
}

fn hex32(hex: &str) -> Result<[u8; 32]> {
    ensure!(hex.len() == 64, "expected a 32-byte hex digest");
    let mut out = [0u8; 32];
    for (i, byte) in out.iter_mut().enumerate() {
        *byte = u8::from_str_radix(&hex[2 * i..2 * i + 2], 16)?;
    }
    Ok(out)
}

fn config_hash(text: &str) -> [u8; 32] {
    *blake3::hash(text.as_bytes()).as_bytes()
}

impl ProducerSession {
    pub fn load(ner_root: &Path, nli_root: &Path) -> Result<Self> {
        let started = Instant::now();
        let ort = std::env::var_os("ORT_DYLIB_PATH").map(PathBuf::from).context("ORT_DYLIB_PATH must name the pinned CPU runtime")?;
        let runtime = pins::verify_model_runtime(ner_root, &ort)?;
        let config = NerConfig::reference(THREADS);
        let labels: Arc<[String]> = Arc::from(config.labels.clone());
        let dependency = ner_dependency(&runtime, &config);
        let pool = ModelPool::start(
            WORKERS,
            THREADS,
            ner_root.to_path_buf(),
            ExtractConfig { labels: Arc::clone(&labels), chunk_words: pins::CHUNK_WORDS, overlap_words: pins::OVERLAP_WORDS, threshold: pins::THRESHOLD },
        )?;
        let binary_hash = hex32(&crate::util::hash_file(&std::env::current_exe()?)?)?;
        let chunker = AnalysisModelIdentity {
            model_id: "phoenix-chunker/structural-v1".into(),
            artifact_hash: binary_hash,
            config_hash: config_hash("ChunkerConfig::default;sentence_ranges;structural_substrate"),
            runtime_id: "rust-native".into(),
        };
        let ner = AnalysisModelIdentity {
            model_id: format!("forge:{}:full-coverage-region-windows", pins::MODEL_REVISION),
            artifact_hash: hex32(&runtime.model_manifest_sha256)?,
            config_hash: dependency.digest,
            runtime_id: format!("ort-{}-cpu-fp32", pins::ORT_VERSION),
        };
        let nli = AnalysisModelIdentity {
            model_id: "none:forge-nli-not-run".into(),
            artifact_hash: config_hash("forge-producer: NLI is not run; zero candidates are produced"),
            config_hash: config_hash("nli=not-run"),
            runtime_id: "none".into(),
        };
        Ok(Self {
            ner_root: ner_root.to_path_buf(),
            nli_root: nli_root.to_path_buf(),
            runtime,
            load_micros: elapsed_micros(started),
            dependency,
            labels,
            pool,
            cache: ContentCache::default(),
            generation: 0,
            documents: HashMap::new(),
            identities: (chunker, ner, nli),
            binary_hash,
        })
    }

    pub fn analyze(&mut self, request: &PhoenixAnalysisRequestV1) -> Result<(AnalysisOutput, RunDiagnostics)> {
        let total = Instant::now();
        if Path::new(&request.ner_model_root) != self.ner_root || Path::new(&request.nli_model_root) != self.nli_root {
            bail!("analysis request model roots do not match the resident runtime");
        }
        self.generation += 1;
        let generation = self.generation;
        let revision = build_revision(Arc::from(request.text.as_str()), &self.dependency, pins::CHUNK_WORDS, pins::OVERLAP_WORDS)?;
        let (mentions, ner_stats) = incremental(&mut self.pool, &mut self.cache, &revision, &self.labels, generation)?;
        let payloads = revision
            .regions
            .iter()
            .map(|r| self.cache.get(&r.compute_key, generation).context("payload missing"))
            .collect::<Result<Vec<_>>>()?;
        let doc_id = request.binding.source_document_id.clone();
        let mut diagnostics = RunDiagnostics { regions: revision.regions.len(), ner: ner_stats, ..Default::default() };
        let (key, identity) = match self.documents.get(&doc_id) {
            Some(doc) => {
                diagnostics.document_known_to_session = true;
                let (state, report) = reconcile(&doc.identity, &revision, &payloads);
                diagnostics.identity = Some(report);
                (doc.key, state)
            }
            None => {
                let mut key = [0u8; 16];
                key.copy_from_slice(&blake3::derive_key("phoenix-forge/fic/document-key/v1", doc_id.as_bytes())[..16]);
                (key, genesis(key, &revision, &payloads))
            }
        };

        let started = Instant::now();
        let substrate = build_structural_substrate(&request.text, &ChunkerConfig::default());
        diagnostics.substrate_micros = elapsed_micros(started);

        let started = Instant::now();
        // Mentions in identity-ledger order with absolute coordinates.
        struct Row { id: u64, entity: u64, start: u32, end: u32, label: usize, score: f32, surface: String }
        let mut rows = Vec::with_capacity(mentions.len());
        let mut seen_ids = HashSet::new();
        for (region, (records, payload)) in revision.regions.iter().zip(identity.mentions.iter().zip(&payloads)) {
            for (record, local) in records.iter().zip(payload.mentions.iter()) {
                let start = region.start + local.char_start as usize;
                let end = region.start + local.char_end as usize;
                let surface = request.text.get(start..end).context("mention not on UTF-8 boundaries")?.to_owned();
                let label = &self.labels[local.label_index as usize];
                let id = u64::from_le_bytes(record.id[..8].try_into().unwrap()).max(1);
                ensure!(seen_ids.insert(id), "published mention id collision; refusing publication");
                let entity_key = candidate_entity_key(&key, label, &surface);
                rows.push(Row {
                    id,
                    entity: u64::from_le_bytes(entity_key[..8].try_into().unwrap()).max(1),
                    start: u32::try_from(start)?,
                    end: u32::try_from(end)?,
                    label: local.label_index as usize,
                    score: local.score,
                    surface,
                });
            }
        }
        rows.sort_by(|a, b| (a.start, a.end, a.label).cmp(&(b.start, b.end, b.label)));
        let mut groups = BTreeMap::<u64, (String, usize, u32, f32)>::new();
        for row in &rows {
            let g = groups.entry(row.entity).or_insert((row.surface.clone(), row.label, 0, -1.0));
            ensure!(g.1 == row.label, "candidate entity key collision across labels; refusing publication");
            g.2 += 1;
            if row.score > g.3 {
                g.3 = row.score;
                g.0 = row.surface.clone();
            }
        }
        let entities = groups
            .iter()
            .map(|(id, (label, kind, count, _))| {
                let (kind, custom) = entity_kind(&self.labels[*kind]);
                AnalysisEntity { stable_id: *id, label: label.clone(), kind, custom_kind: custom, mention_count: *count }
            })
            .collect::<Vec<_>>();
        let analysis_mentions = rows
            .iter()
            .map(|r| AnalysisMention {
                mention_id: r.id,
                entity_id: r.entity,
                start: r.start,
                end: r.end,
                sentence_index: substrate.sentences.partition_point(|s| s.end <= r.start as usize).min(substrate.sentences.len().saturating_sub(1)) as u32,
                confidence: r.score.clamp(0.0, 1.0),
                accepted: false,
            })
            .collect::<Vec<_>>();

        let (chunker, ner, nli) = self.identities.clone();
        let binding = DocumentAnalysisBinding {
            source_document_id: request.binding.source_document_id.clone(),
            native_document_id: request.binding.native_document_id,
            document_revision: request.binding.document_revision,
            content_hash: request.binding.content_hash,
            analysis_generation: request.binding.analysis_generation,
            source_registry_revision: request.binding.source_registry_revision,
            target_registry_revision: request.binding.target_registry_revision,
            producer_binary_hash: self.binary_hash,
            chunker,
            dynamic_ner: ner,
            nli,
        };
        let receipt = AnalysisStageReceipt {
            chunk_count: substrate.base_chunks.len() as u32,
            sentence_count: substrate.sentences.len() as u32,
            mention_count: analysis_mentions.len() as u32,
            entity_count: entities.len() as u32,
            nli_candidate_count: 0,
            nli_adjudication_count: 0,
            chunker_micros: diagnostics.substrate_micros,
            dynamic_ner_micros: diagnostics.ner.elapsed_micros,
            nli_load_micros: 0,
            nli_adjudication_micros: 0,
            promotion_count: 0,
        };
        let structural = convert_structural(&request.text, binding.clone(), &substrate)?;
        let analysis = PhoenixDocumentAnalysisV1 {
            schema: ANALYSIS_CONTRACT.to_owned(),
            ner: PhoenixNerArtifactV1 {
                binding: binding.clone(),
                ner_revision: request.binding.analysis_generation,
                entities,
                mentions: analysis_mentions,
                receipt,
            },
            nli: PhoenixNliArtifactV1 { binding, nli_candidates: Vec::new(), nli_adjudications: Vec::new(), promotion_count: 0 },
        };
        let coordinator = PhoenixProducerCoordinatorV1 {
            schema: PRODUCER_COORDINATOR_CONTRACT.to_owned(),
            binding: analysis.ner.binding.clone(),
            queue_capacity: PRODUCER_QUEUE_CAPACITY,
            queue_high_water: 1,
            cancellation_observed: false,
            promotion_count: 0,
            capabilities: vec![
                capability(SemanticProduct::DocumentStructure, "phoenix-chunker/structural-v1", ProducerRunState::Produced,
                    Some((structural.sentences.len() + structural.spans.len()) as u32)),
                capability(SemanticProduct::DynamicChunksAndSpans, "phoenix-chunker/structural-v1", ProducerRunState::Produced,
                    Some(structural.chunks.len() as u32)),
                capability(SemanticProduct::MentionsAndEvidence, PRODUCER_ID, ProducerRunState::Produced,
                    Some(analysis.ner.mentions.len() as u32)),
                capability(SemanticProduct::CanonicalEntityBindings, "phoenix-native-atlas-registry", ProducerRunState::NotRun, None),
                capability(SemanticProduct::IdentityAliasCoreference, "forge-producer/nli-not-run", ProducerRunState::Produced, Some(0)),
                capability(SemanticProduct::GenericRelatedEvidence, "forge-producer/nli-not-run", ProducerRunState::Produced, Some(0)),
                capability(SemanticProduct::TypedRelationships, "none", ProducerRunState::Unsupported, None),
                capability(SemanticProduct::EventsTimeline, "none", ProducerRunState::Unsupported, None),
                capability(SemanticProduct::Causality, "none", ProducerRunState::Unsupported, None),
                capability(SemanticProduct::MemoryState, "none", ProducerRunState::Unsupported, None),
                capability(SemanticProduct::ContextualCoOccurrence, "phoenix-scene-compiler/contextual-cooccurrence-v1", ProducerRunState::NotRun, None),
            ],
            evidence_bindings: Vec::new(),
            contextual_evidence_bindings: Vec::new(),
        };
        analysis.validate().map_err(anyhow::Error::msg)?;
        structural.validate().map_err(anyhow::Error::msg)?;
        coordinator.validate_preliminary(&analysis, &structural).map_err(anyhow::Error::msg)?;
        diagnostics.assemble_micros = elapsed_micros(started);
        // Commit identity history only after a fully valid publication.
        self.documents.insert(doc_id, Document { key, identity });
        diagnostics.total_micros = elapsed_micros(total);
        Ok((AnalysisOutput { analysis, structural, coordinator }, diagnostics))
    }
}

fn entity_kind(label: &str) -> (AnalysisEntityKind, Option<String>) {
    match label {
        "person" => (AnalysisEntityKind::Character, None),
        "place" => (AnalysisEntityKind::Location, None),
        "people group" => (AnalysisEntityKind::Faction, None),
        "event" => (AnalysisEntityKind::Event, None),
        "religious text" => (AnalysisEntityKind::Concept, None),
        other => (AnalysisEntityKind::Custom, Some(other.to_uppercase())),
    }
}

fn checked(value: usize, name: &'static str) -> Result<u32> {
    u32::try_from(value).with_context(|| format!("{name} exceeds the v1 u32 bound"))
}

fn dialogue(value: phoenix_chunker_native::DialogueBoundaryHint) -> StructuralDialogueHint {
    use phoenix_chunker_native::DialogueBoundaryHint as H;
    match value {
        H::None => StructuralDialogueHint::None,
        H::OpensQuote => StructuralDialogueHint::OpensQuote,
        H::ClosesQuote => StructuralDialogueHint::ClosesQuote,
        H::QuotedSentence => StructuralDialogueHint::QuotedSentence,
        H::DialogueLine => StructuralDialogueHint::DialogueLine,
    }
}

fn quality(value: phoenix_chunker_native::SentenceQuality) -> StructuralSentenceQuality {
    use phoenix_chunker_native::SentenceQuality as Q;
    match value {
        Q::Empty => StructuralSentenceQuality::Empty,
        Q::Fragment => StructuralSentenceQuality::Fragment,
        Q::Complete => StructuralSentenceQuality::Complete,
        Q::RunOn => StructuralSentenceQuality::RunOn,
        Q::NoTerminalPunctuation => StructuralSentenceQuality::NoTerminalPunctuation,
    }
}

/// Same record conversion as the production bridge (exact chunker records).
fn convert_structural(
    text: &str,
    binding: DocumentAnalysisBinding,
    source: &phoenix_chunker_native::StructuralSubstrate,
) -> Result<PhoenixStructuralSubstrateV1> {
    let chunks = source
        .base_chunks
        .iter()
        .map(|r| {
            Ok(AnalysisChunkRecord {
                start: checked(r.start, "chunk start")?,
                end: checked(r.end, "chunk end")?,
                sentence_start: checked(r.sentence_start, "chunk sentence start")?,
                sentence_end: checked(r.sentence_end, "chunk sentence end")?,
                paragraph_start: checked(r.paragraph_start, "chunk paragraph start")?,
                paragraph_end: checked(r.paragraph_end, "chunk paragraph end")?,
                chapter_index: r.chapter_index.map(|v| checked(v, "chunk chapter")).transpose()?.unwrap_or(NO_STRUCTURAL_PARENT),
                token_count: checked(r.token_count, "chunk token count")?,
                content_hash: r.content_hash,
                dialogue_hint: dialogue(r.dialogue_hint),
            })
        })
        .collect::<Result<Vec<_>>>()?;
    let sentences = source
        .sentences
        .iter()
        .map(|r| {
            Ok(AnalysisSentenceRecord {
                start: checked(r.start, "sentence start")?,
                end: checked(r.end, "sentence end")?,
                paragraph_index: checked(r.paragraph_index, "sentence paragraph")?,
                chapter_index: checked(r.chapter_index, "sentence chapter")?,
                token_count: checked(r.token_count, "sentence token count")?,
                content_hash: r.content_hash,
                quality: quality(r.quality),
                dialogue_hint: dialogue(r.dialogue_hint),
            })
        })
        .collect::<Result<Vec<_>>>()?;
    let mut spans = Vec::with_capacity(source.paragraphs.len() + source.chapters.len());
    for r in &source.paragraphs {
        spans.push(AnalysisSpanRecord {
            kind: StructuralSpanKind::Paragraph,
            start: checked(r.start, "paragraph start")?,
            end: checked(r.end, "paragraph end")?,
            parent_index: checked(r.chapter_index, "paragraph chapter")?,
            child_start: checked(r.sentence_start, "paragraph sentence start")?,
            child_end: checked(r.sentence_end, "paragraph sentence end")?,
            token_count: checked(r.token_count, "paragraph token count")?,
            content_hash: r.content_hash,
            label: String::new(),
            dialogue_hint: dialogue(r.dialogue_hint),
        });
    }
    for r in &source.chapters {
        spans.push(AnalysisSpanRecord {
            kind: StructuralSpanKind::Chapter,
            start: checked(r.start, "chapter start")?,
            end: checked(r.end, "chapter end")?,
            parent_index: NO_STRUCTURAL_PARENT,
            child_start: checked(r.paragraph_start, "chapter paragraph start")?,
            child_end: checked(r.paragraph_end, "chapter paragraph end")?,
            token_count: checked(r.token_count, "chapter token count")?,
            content_hash: r.content_hash,
            label: r.title.clone(),
            dialogue_hint: StructuralDialogueHint::None,
        });
    }
    Ok(PhoenixStructuralSubstrateV1 {
        schema: STRUCTURAL_SUBSTRATE_CONTRACT.to_owned(),
        binding,
        source_len: checked(text.len(), "source length")?,
        chunks,
        sentences,
        spans,
    })
}
