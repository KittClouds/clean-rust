use std::path::Path;

use genesis_types::{Blake3Digest, SourceBinding, SourceByteSpan};

use crate::artifact::{map_verified, write_artifact};
use crate::direct_runtime::W1Counters;
use crate::error::GenesisError;
use crate::pack_eval::PassageRecord;
use crate::pipeline::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, QueryPlan, QueryWorkspace as KernelWorkspace,
};
use crate::profile::FrozenProfile;
use crate::telemetry::TelemetryOff;
use crate::{DocumentInput, PositionalProfile};

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct CompiledQuery {
    text: String,
}

impl CompiledQuery {
    /// Captures the exact UTF-8 query. Tokenization and expansion remain in the frozen kernel.
    pub fn from_text(text: impl Into<String>) -> Self {
        Self { text: text.into() }
    }

    pub fn as_str(&self) -> &str {
        &self.text
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct SearchBudget {
    pub candidate_limit: usize,
}

impl Default for SearchBudget {
    fn default() -> Self {
        Self {
            candidate_limit: 150,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum WinnerRetention {
    HighWaterActiveWidth,
    ReclaimOnWidthChange,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ScoredCandidate {
    pub source: SourceBinding,
    /// The exact IEEE-754 bits emitted by the frozen kernel.
    pub score_bits: u64,
}

impl ScoredCandidate {
    pub fn score(self) -> f64 {
        f64::from_bits(self.score_bits)
    }
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct CoverageObservability {
    pub candidate_count_before_cap: usize,
    pub candidate_count_returned: usize,
    pub candidate_limit: usize,
    pub truncated_by_candidate_limit: bool,
    pub missing_source_binding_count: usize,
}

#[derive(Clone, Debug, PartialEq)]
pub struct SearchResponse {
    pub generation_sha256: [u8; 32],
    pub positional_profile: PositionalProfile,
    pub winner_retention: WinnerRetention,
    pub hits: Vec<ScoredCandidate>,
    pub coverage: CoverageObservability,
}

pub struct QueryWorkspace {
    kernel: KernelWorkspace,
    raw_hits: Vec<(u64, f64)>,
    response_hits: Vec<ScoredCandidate>,
}

impl QueryWorkspace {
    pub fn new(index: &Index) -> Self {
        Self {
            kernel: index.engine.workspace(),
            raw_hits: Vec::with_capacity(150),
            response_hits: Vec::with_capacity(150),
        }
    }

    pub fn raw_capacity(&self) -> usize {
        self.raw_hits.capacity()
    }

    pub fn w1_counters(&self) -> W1Counters {
        self.kernel.w1_counters()
    }
}

pub struct Index {
    engine: GenEngine,
    sources: Vec<SourceBinding>,
    generation_sha256: [u8; 32],
    positional_profile: PositionalProfile,
}

impl Index {
    #[cfg(feature = "idx_p1")]
    pub(crate) fn engine(&self) -> &GenEngine {
        &self.engine
    }

    #[cfg(feature = "idx_p1")]
    pub(crate) fn compact_exact_capacities(&mut self) {
        self.engine.compact_exact_capacities();
    }

    #[cfg(feature = "slipstream")]
    pub(crate) fn new_windowed_workspace(
        &self,
        window_docs: usize,
    ) -> Result<QueryWorkspace, GenesisError> {
        self.engine
            .windowed_workspace(window_docs)
            .map(|kernel| QueryWorkspace {
                kernel,
                raw_hits: Vec::with_capacity(150),
                response_hits: Vec::with_capacity(150),
            })
            .map_err(GenesisError::Kernel)
    }

    #[cfg(feature = "idx_p1")]
    pub(crate) fn from_owned_passages(
        mut passages: Vec<(PassageRecord, u64)>,
        multi_field: bool,
        configuration_id: &str,
        generation_sha256: [u8; 32],
    ) -> Result<Self, GenesisError> {
        let build = crate::refinery_config::resolve(configuration_id).ok_or(
            GenesisError::CompiledIdentityMismatch("unsupported configuration"),
        )?;
        passages.sort_unstable_by_key(|(passage, _)| passage.id);
        for pair in passages.windows(2) {
            if pair[0].0.id == pair[1].0.id {
                return Err(GenesisError::DuplicateDocumentId(pair[0].0.id));
            }
        }
        let mut sources = Vec::with_capacity(passages.len());
        for (passage, revision_id) in &passages {
            let source_len = passage.text.len();
            if source_len > u32::MAX as usize {
                return Err(GenesisError::SourceTooLarge {
                    doc_id: passage.id,
                    bytes: source_len,
                });
            }
            sources.push(SourceBinding {
                doc_id: passage.id,
                revision_id: *revision_id,
                content_blake3: Blake3Digest(*blake3::hash(passage.text.as_bytes()).as_bytes()),
                span: SourceByteSpan::new(0, source_len as u32)
                    .ok_or(GenesisError::InvalidArtifact("invalid source span"))?,
            });
        }
        let engine_passages: Vec<PassageRecord> =
            passages.into_iter().map(|(passage, _)| passage).collect();
        let engine = if let Some(acq) = build.acq {
            GenEngine::build_acq(&engine_passages, multi_field, acq)
                .map_err(GenesisError::InvalidArtifact)?
        } else {
            GenEngine::build(&engine_passages, multi_field, build.profile)
        };
        Ok(Self {
            engine,
            sources,
            generation_sha256,
            positional_profile: PositionalProfile::IdxP1SpanCodec,
        })
    }

    #[cfg(feature = "idx_p1")]
    pub(crate) fn refinery_state_bytes(&self) -> Result<Vec<u8>, GenesisError> {
        self.engine.to_refinery_state()
    }

    #[cfg(feature = "idx_p1")]
    pub(crate) fn refinery_state_binary_v2_bytes(&self) -> Result<Vec<u8>, GenesisError> {
        self.engine.to_refinery_binary_state_v2()
    }

    #[cfg(feature = "idx_p1")]
    pub(crate) fn from_refinery_state(
        state: &[u8],
        sources: Vec<SourceBinding>,
        generation_sha256: [u8; 32],
        configuration_id: &str,
    ) -> Result<Self, GenesisError> {
        if sources
            .windows(2)
            .any(|pair| pair[0].doc_id >= pair[1].doc_id)
        {
            return Err(GenesisError::InvalidArtifact(
                "source bindings are not strictly ordered by document id",
            ));
        }
        let engine = GenEngine::from_refinery_state(state, configuration_id)?;
        if engine.document_count() != sources.len() {
            return Err(GenesisError::InvalidArtifact(
                "compiled source bindings and query index have different document counts",
            ));
        }
        if engine
            .refinery_document_ids()
            .iter()
            .zip(&sources)
            .any(|(engine_id, source)| *engine_id != source.doc_id)
        {
            return Err(GenesisError::InvalidArtifact(
                "compiled source bindings do not match query-index document ids",
            ));
        }
        if engine
            .refinery_document_text_bytes()
            .iter()
            .zip(&sources)
            .any(|(text_bytes, source)| *text_bytes != source.span.end_byte as usize)
        {
            return Err(GenesisError::InvalidArtifact(
                "compiled source lengths do not match query-index source lengths",
            ));
        }
        Ok(Self {
            engine,
            sources,
            generation_sha256,
            positional_profile: PositionalProfile::IdxP1SpanCodec,
        })
    }

    #[cfg(feature = "idx_p1")]
    pub(crate) fn from_refinery_binary_v2_state(
        state: &[u8],
        sources: Vec<SourceBinding>,
        generation_sha256: [u8; 32],
        configuration_id: &str,
        budget: &mut crate::compiled_format::v2::DecodeBudget,
    ) -> Result<Self, GenesisError> {
        if sources
            .windows(2)
            .any(|pair| pair[0].doc_id >= pair[1].doc_id)
        {
            return Err(GenesisError::InvalidArtifact(
                "source bindings are not strictly ordered by document id",
            ));
        }
        let engine = GenEngine::from_refinery_binary_state_v2(state, configuration_id, budget)?;
        if engine.document_count() != sources.len() {
            return Err(GenesisError::InvalidArtifact(
                "compiled source bindings and query index have different document counts",
            ));
        }
        if engine
            .refinery_document_ids()
            .iter()
            .zip(&sources)
            .any(|(engine_id, source)| *engine_id != source.doc_id)
        {
            return Err(GenesisError::InvalidArtifact(
                "compiled source bindings do not match query-index document ids",
            ));
        }
        if engine
            .refinery_document_text_bytes()
            .iter()
            .zip(&sources)
            .any(|(text_bytes, source)| *text_bytes != source.span.end_byte as usize)
        {
            return Err(GenesisError::InvalidArtifact(
                "compiled source lengths do not match query-index source lengths",
            ));
        }
        Ok(Self {
            engine,
            sources,
            generation_sha256,
            positional_profile: PositionalProfile::IdxP1SpanCodec,
        })
    }

    /// Writes a versioned source bundle without overwriting an existing artifact path.
    pub fn write_artifact(
        path: &Path,
        documents: &[DocumentInput],
        multi_field: bool,
    ) -> Result<(), GenesisError> {
        write_artifact(path, documents, multi_field)
    }

    /// Opens an index only after verifying its versioned artifact framing and digests.
    /// The current v1 artifact is a source bundle; serving data is materialized in memory.
    pub fn open(path: &Path) -> Result<Self, GenesisError> {
        Self::open_verified(path)
    }

    /// Verifies framing and both payload digests before building the frozen IDX-P1/W1 kernel.
    /// This compatibility loader maps the input for checked reads but currently materializes the
    /// serving index in owned arrays. A true mmap-backed serving generation is a separate format.
    pub fn open_verified(path: &Path) -> Result<Self, GenesisError> {
        let mapped = map_verified(path)?;
        let multi_field = mapped.body.multi_field();
        let document_count = mapped.body.document_count();
        let mut passages = Vec::with_capacity(document_count);
        let mut sources = Vec::with_capacity(document_count);
        let mut previous_doc_id = None;
        for document in mapped.body.into_documents() {
            if previous_doc_id.is_some_and(|previous| previous >= document.doc_id) {
                return Err(GenesisError::InvalidArtifact(
                    "documents are not strictly ordered by doc_id",
                ));
            }
            previous_doc_id = Some(document.doc_id);
            let source_len = document.text.len();
            if source_len > u32::MAX as usize {
                return Err(GenesisError::SourceTooLarge {
                    doc_id: document.doc_id,
                    bytes: source_len,
                });
            }
            let digest = *blake3::hash(document.text.as_bytes()).as_bytes();
            if digest != document.content_blake3 {
                return Err(GenesisError::IntegrityMismatch("document content BLAKE3"));
            }
            sources.push(SourceBinding {
                doc_id: document.doc_id,
                revision_id: document.revision_id,
                content_blake3: Blake3Digest(digest),
                span: SourceByteSpan::new(0, source_len as u32)
                    .ok_or(GenesisError::InvalidArtifact("invalid source span"))?,
            });
            passages.push(PassageRecord {
                id: document.doc_id,
                title: document.title,
                text: document.text,
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: false,
            });
        }
        let engine = GenEngine::build(&passages, multi_field, FrozenProfile::Gen);
        Ok(Self {
            engine,
            sources,
            generation_sha256: mapped.sha256,
            positional_profile: PositionalProfile::IdxP1SpanCodec,
        })
    }

    pub fn query(
        &self,
        workspace: &mut QueryWorkspace,
        query: &CompiledQuery,
        budget: SearchBudget,
    ) -> Result<SearchResponse, GenesisError> {
        let coverage = self.query_into_workspace(workspace, query, budget)?;
        Ok(SearchResponse {
            generation_sha256: self.generation_sha256,
            positional_profile: self.positional_profile,
            winner_retention: current_winner_retention(),
            hits: workspace.response_hits.clone(),
            coverage,
        })
    }

    pub(crate) fn query_into_workspace(
        &self,
        workspace: &mut QueryWorkspace,
        query: &CompiledQuery,
        budget: SearchBudget,
    ) -> Result<CoverageObservability, GenesisError> {
        if budget.candidate_limit == 0 {
            return Err(GenesisError::EmptyCandidateBudget);
        }
        let plan = QueryPlan {
            query: query.as_str(),
            pool: CandidatePoolPolicy::ExactLimit(budget.candidate_limit),
            menu_depth: 0,
            budget: DeliveryBudget::default(),
        };
        let mut telemetry = TelemetryOff;
        let scored = self
            .engine
            .acquire_score(plan, &mut workspace.kernel, &mut telemetry)
            .map_err(GenesisError::Kernel)?;
        let before_cap = scored.pre_cap_candidate_count();
        scored.candidate_snapshot_into(&mut workspace.raw_hits);
        drop(scored);

        workspace.response_hits.clear();
        workspace.response_hits.reserve(workspace.raw_hits.len());
        let mut missing = 0;
        for &(doc_id, score) in &workspace.raw_hits {
            match self
                .sources
                .binary_search_by_key(&doc_id, |source| source.doc_id)
            {
                Ok(source_index) => workspace.response_hits.push(ScoredCandidate {
                    source: self.sources[source_index],
                    score_bits: score.to_bits(),
                }),
                Err(_) => missing += 1,
            }
        }
        Ok(CoverageObservability {
            candidate_count_before_cap: before_cap,
            candidate_count_returned: workspace.response_hits.len(),
            candidate_limit: budget.candidate_limit,
            truncated_by_candidate_limit: before_cap > budget.candidate_limit,
            missing_source_binding_count: missing,
        })
    }

    pub(crate) fn workspace_hits<'a>(
        &self,
        workspace: &'a QueryWorkspace,
    ) -> &'a [ScoredCandidate] {
        &workspace.response_hits
    }

    #[cfg(feature = "idx_p1")]
    pub(crate) fn set_generation_sha256(&mut self, digest: [u8; 32]) {
        self.generation_sha256 = digest;
    }

    #[cfg(feature = "idx_p1")]
    pub(crate) fn source_build_count() -> u64 {
        crate::direct_runtime::refinery_source_build_count()
    }

    #[cfg(feature = "idx_p1")]
    pub(crate) fn source_bindings(&self) -> &[SourceBinding] {
        &self.sources
    }

    pub fn document_count(&self) -> usize {
        self.sources.len()
    }

    pub fn positional_profile(&self) -> PositionalProfile {
        self.positional_profile
    }

    pub fn winner_retention(&self) -> WinnerRetention {
        current_winner_retention()
    }
}

fn current_winner_retention() -> WinnerRetention {
    if cfg!(feature = "w1_e") {
        WinnerRetention::ReclaimOnWidthChange
    } else {
        WinnerRetention::HighWaterActiveWidth
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn frozen_runtime_policy_is_explicit() {
        assert_eq!(
            current_winner_retention(),
            if cfg!(feature = "w1_e") {
                WinnerRetention::ReclaimOnWidthChange
            } else {
                WinnerRetention::HighWaterActiveWidth
            }
        );
    }
}
