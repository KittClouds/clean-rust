//! Opt-in Phoenix QPS RevC Integration Adapter wrapping unchanged `phoenix-lexical-qps` V2.01.
//!
//! - Default mode (`RetrievalMode::IncumbentL0`): disabled by default; executes unchanged QPS V2.01
//!   literal retrieval with zero alternate-query or guard overhead.
//! - Opt-in mode (`RetrievalMode::OptInRevC`): executes the exact HELD_OUT-confirmed frozen
//!   `It3_RevC_FastLazy_StrictRevC_T4IdfCov085` pipeline (`A123_Combined_CPU`,
//!   `l0_len < 10 || top1_idf_cov < 0.85`, `M1_LockTopP(k_lock=8, scale=0.50)`, repaired
//!   `rev_c_safety` + `OrigCovMode::RewriteCredit`, `FastDocGuardIndex + BoundedLazyMerge`).
//! - Downstream boundary: returns candidate IDs, ranks, original-source byte-offset provenance,
//!   and retrieval metadata ONLY. Does NOT establish proposition truth, entailment, governing
//!   authority, or documentary completeness.

use std::collections::{HashMap, HashSet};
use std::mem::size_of;
use std::time::Instant;

use anyhow::Result;
use phoenix_lexical_qps::{
    DocumentInput, FieldConfig, IndexStats, QpsBuilder, QpsConfig, QpsIndex, SearchHit,
    SearchScratch, MAXIMUM_QUERY_GROUPS,
};
use qps_alt_eval::{
    build_inflection_buckets, qps_tokenize_plain, run_alternates_for_query, run_literal_query,
    tokenize_literal_tokens, DatasetLexicon, FROZEN_K_LOCK, FROZEN_SCALE, TOP_K,
};
use qps_it3_revc::rev_c_safety::{
    analyze_query_protection, gen_a123_combined_rev_b, merge_m1_lock_top_p_rev_b, OrigCovMode,
    QueryRewriteCoverageMap, RevBGuardMode, RevBGuardTelemetry,
};
use qps_it3_revc::{
    compute_trigger_features, literal_query_tokens_for_trigger, merge_m1_indexed_bounded_lazy,
    FastDocGuardIndex, FastQueryGuardPlan, REVC_PRIMARY_TRIGGER,
};
use serde::{Deserialize, Serialize};

use crate::chunker::{chunk_source_document, ChunkProvenance, ChunkingConfig, SourceDocument};

pub const ADAPTER_SCHEMA_VERSION: &str = "phoenix.qps_revc_adapter.response/v1";
pub const CONFIRMED_REVC_CANDIDATE_ID: &str = "It3_RevC_FastLazy_StrictRevC_T4IdfCov085";
pub const INCUMBENT_CANDIDATE_ID: &str = "QPS_V2.01_L0_Incumbent";

/// Explicit opt-in feature flag. `IncumbentL0` is ALWAYS the default.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum RetrievalMode {
    /// Default incumbent QPS V2.01 literal retrieval (RevC disabled).
    #[default]
    IncumbentL0,
    /// Opt-in HELD_OUT-confirmed `It3_RevC` bounded alternate-query retrieval.
    OptInRevC,
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
pub struct PhoenixRetrievalConfig {
    /// Default: `RetrievalMode::IncumbentL0` (disabled by default).
    pub mode: RetrievalMode,
    /// Output ranking cutoff (`<= 100`, default `100` for full confirmed parity).
    pub output_k: usize,
    /// Monolithic document chunking limits protecting incumbent `QpsBuilder`'s `u16` segment cap.
    pub chunking: ChunkingConfig,
}

impl Default for PhoenixRetrievalConfig {
    fn default() -> Self {
        Self {
            mode: RetrievalMode::IncumbentL0,
            output_k: TOP_K,
            chunking: ChunkingConfig::default(),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum CandidateOriginRoute {
    L0Incumbent,
    L0Locked,
    L0Tail,
    AltAdmitted,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DownstreamBoundaryContract {
    pub role: &'static str,
    pub establishes_proposition_truth: bool,
    pub establishes_entailment: bool,
    pub establishes_governing_authority: bool,
    pub establishes_documentary_completeness: bool,
    pub intended_downstream_consumers: [&'static str; 3],
}

impl Default for DownstreamBoundaryContract {
    fn default() -> Self {
        Self {
            role: "CANDIDATE_DISCOVERY_ONLY",
            establishes_proposition_truth: false,
            establishes_entailment: false,
            establishes_governing_authority: false,
            establishes_documentary_completeness: false,
            intended_downstream_consumers: [
                "phoenix-ui-and-review",
                "witness-provenance-verifier",
                "kammi-custody-consumer",
            ],
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RetrievedCandidate {
    pub candidate_chunk_id: u64,
    pub rank: usize,
    pub l0_rank: Option<usize>,
    pub l0_score: Option<f32>,
    pub origin_route: CandidateOriginRoute,
    pub source_provenance: ChunkProvenance,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct TriggerDiagnostics {
    pub trigger_evaluated: bool,
    pub triggered: bool,
    pub l0_len: usize,
    pub l0_top1: f32,
    pub top1_idf_cov: f32,
    pub alternates_generated: Vec<String>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct GuardDiagnostics {
    pub candidates_checked: usize,
    pub rejected_total: usize,
    pub rejected_by_prot_id: usize,
    pub rejected_by_orig_cov: usize,
    pub streaming_fallback_calls: usize,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct LatencyDiagnosticsUs {
    pub total_us: f64,
    pub l0_search_us: f64,
    pub stage1_gen_us: f64,
    pub stage2_alt_search_us: f64,
    pub stage3_guard_merge_us: f64,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct SourceDiversityTelemetry {
    /// Corpus/chunking concentration health metric in top-8 (`k_lock=8`).
    /// Mathematically identical between `IncumbentL0` and `OptInRevC` whenever `|L0| >= 8`.
    pub unique_sources_in_top8: usize,
    pub unique_sources_in_top10: usize,
    pub max_single_source_slots_in_top8: usize,
    /// Baseline `IncumbentL0` unique sources in top-8 for the same query.
    pub l0_unique_sources_in_top8: usize,
    /// Baseline `IncumbentL0` unique sources in top-10 for the same query.
    pub l0_unique_sources_in_top10: usize,
    /// `unique_sources_in_top8 - l0_unique_sources_in_top8` (always `0` when `|L0| >= 8`).
    pub delta_unique_sources_in_top8: isize,
    /// RevC-specific source diversity diagnostic (`unique_sources_in_top10 - l0_unique_sources_in_top10`),
    /// capturing diversity changes in unlocked slots 9..=10 (or `< 8`-hit queries).
    pub delta_unique_sources_in_top10: isize,
}

fn compute_source_diversity(
    candidates: &[RetrievedCandidate],
    l0_hits: &[(u64, f32)],
    provenance: &[ChunkProvenance],
) -> SourceDiversityTelemetry {
    let mut counts8: HashMap<&str, usize> = HashMap::with_capacity(8);
    let mut set10: HashSet<&str> = HashSet::with_capacity(10);
    for (idx, c) in candidates.iter().take(10).enumerate() {
        let key = c.source_provenance.source_id.as_str();
        set10.insert(key);
        if idx < 8 {
            *counts8.entry(key).or_insert(0) += 1;
        }
    }
    let max8 = counts8.values().copied().max().unwrap_or(0);

    let mut l0_set8: HashSet<&str> = HashSet::with_capacity(8);
    let mut l0_set10: HashSet<&str> = HashSet::with_capacity(10);
    for (idx, &(doc_id, _)) in l0_hits.iter().take(10).enumerate() {
        let key = provenance[doc_id as usize].source_id.as_str();
        l0_set10.insert(key);
        if idx < 8 {
            l0_set8.insert(key);
        }
    }

    let u8 = counts8.len();
    let u10 = set10.len();
    let l0_u8 = l0_set8.len();
    let l0_u10 = l0_set10.len();

    SourceDiversityTelemetry {
        unique_sources_in_top8: u8,
        unique_sources_in_top10: u10,
        max_single_source_slots_in_top8: max8,
        l0_unique_sources_in_top8: l0_u8,
        l0_unique_sources_in_top10: l0_u10,
        delta_unique_sources_in_top8: (u8 as isize) - (l0_u8 as isize),
        delta_unique_sources_in_top10: (u10 as isize) - (l0_u10 as isize),
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PhoenixRetrievalResponse {
    pub schema_version: &'static str,
    pub mode_requested: RetrievalMode,
    pub mode_executed: RetrievalMode,
    pub candidate_id: &'static str,
    pub downstream_boundary: DownstreamBoundaryContract,
    pub trigger: TriggerDiagnostics,
    pub guard: GuardDiagnostics,
    pub source_diversity: SourceDiversityTelemetry,
    pub latency_us: LatencyDiagnosticsUs,
    pub candidates: Vec<RetrievedCandidate>,
}

#[derive(Clone, Debug, Serialize)]
pub struct AdapterBuildEconomics {
    pub source_documents_ingested: usize,
    pub source_documents_chunked: usize,
    pub indexed_chunks_total: usize,
    pub total_raw_bytes: usize,
    pub chunking_sec: f64,
    pub qps_index_build_sec: f64,
    pub guard_index_build_sec: f64,
    pub lexicon_build_sec: f64,
    pub qps_index_stats_bytes: usize,
    pub qps_index_terms: usize,
    pub guard_index_ram_bytes: usize,
    pub lexicon_ram_bytes: usize,
    pub provenance_table_ram_bytes: usize,
    pub adapter_incremental_ram_bytes: usize,
}

/// Caller-owned per-thread scratch space enabling zero-lock concurrent reads across threads.
pub struct AdapterSearchScratch {
    pub qps_scratch: SearchScratch,
    pub hits_buf: Vec<SearchHit>,
}

impl AdapterSearchScratch {
    pub fn for_adapter(adapter: &PhoenixQpsRevCAdapter) -> Self {
        Self {
            qps_scratch: SearchScratch::with_document_capacity(
                adapter.chunk_count(),
                MAXIMUM_QUERY_GROUPS,
            ),
            hits_buf: Vec::with_capacity(TOP_K),
        }
    }
}

/// Immutable, thread-safe (`Send + Sync`) Phoenix QPS V2.01 + opt-in `It3_RevC` adapter.
pub struct PhoenixQpsRevCAdapter {
    qps_index: QpsIndex,
    guard_index: FastDocGuardIndex,
    lexicon: DatasetLexicon,
    chunk_texts: Vec<(String, String)>,
    chunk_provenance: Vec<ChunkProvenance>,
    build_economics: AdapterBuildEconomics,
}

// Compile-time guarantee that `PhoenixQpsRevCAdapter` is safe to share via `Arc` across reader threads.
const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<PhoenixQpsRevCAdapter>();
};

impl PhoenixQpsRevCAdapter {
    /// Build an immutable `PhoenixQpsRevCAdapter` from source documents, chunking monolithic
    /// inputs cleanly before indexing into unchanged `QpsBuilder` V2.01.
    pub fn build(sources: &[SourceDocument], chunk_cfg: ChunkingConfig) -> Result<Self> {
        let t_chunk = Instant::now();
        let mut next_ext_id = 0u64;
        let mut chunks = Vec::with_capacity(sources.len());
        let mut docs_chunked = 0usize;
        let mut total_raw_bytes = 0usize;

        for src in sources {
            total_raw_bytes += src.title.len() + src.body.len();
            let doc_chunks = chunk_source_document(src, chunk_cfg, &mut next_ext_id);
            if doc_chunks.len() > 1 {
                docs_chunked += 1;
            }
            chunks.extend(doc_chunks);
        }
        let chunking_sec = t_chunk.elapsed().as_secs_f64();

        let t_qps = Instant::now();
        let fields = [
            FieldConfig::new("title", 2.0, 0.35, 0.35),
            FieldConfig::new("body", 1.0, 0.75, 0.10),
        ];
        let qps_cfg = QpsConfig {
            maximum_query_groups: MAXIMUM_QUERY_GROUPS,
            ..QpsConfig::default()
        };
        let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), qps_cfg)?;
        let mut chunk_texts = Vec::with_capacity(chunks.len());
        let mut chunk_provenance = Vec::with_capacity(chunks.len());

        for c in chunks {
            builder.insert(DocumentInput {
                external_id: c.external_id,
                fields: &[c.title.as_str(), c.body.as_str()],
            })?;
            chunk_texts.push((c.title, c.body));
            chunk_provenance.push(c.provenance);
        }
        let qps_index = builder.build()?;
        let qps_build_sec = t_qps.elapsed().as_secs_f64();
        let qps_stats: IndexStats = qps_index.stats();

        let t_guard = Instant::now();
        let guard_index = FastDocGuardIndex::build(&chunk_texts);
        let guard_build_sec = t_guard.elapsed().as_secs_f64();

        let t_lex = Instant::now();
        let lexicon = build_lexicon_from_chunks(&chunk_texts);
        let lexicon_build_sec = t_lex.elapsed().as_secs_f64();

        let guard_ram_bytes = estimate_guard_ram_bytes(&guard_index);
        let lexicon_ram_bytes = estimate_lexicon_ram_bytes(&lexicon);
        let prov_ram_bytes = estimate_provenance_ram_bytes(&chunk_provenance);

        let build_economics = AdapterBuildEconomics {
            source_documents_ingested: sources.len(),
            source_documents_chunked: docs_chunked,
            indexed_chunks_total: chunk_texts.len(),
            total_raw_bytes,
            chunking_sec,
            qps_index_build_sec: qps_build_sec,
            guard_index_build_sec: guard_build_sec,
            lexicon_build_sec,
            qps_index_stats_bytes: qps_stats.estimated_bytes,
            qps_index_terms: qps_stats.terms,
            guard_index_ram_bytes: guard_ram_bytes,
            lexicon_ram_bytes,
            provenance_table_ram_bytes: prov_ram_bytes,
            adapter_incremental_ram_bytes: guard_ram_bytes + lexicon_ram_bytes + prov_ram_bytes,
        };

        Ok(Self {
            qps_index,
            guard_index,
            lexicon,
            chunk_texts,
            chunk_provenance,
            build_economics,
        })
    }

    pub fn chunk_count(&self) -> usize {
        self.chunk_texts.len()
    }

    pub fn build_economics(&self) -> &AdapterBuildEconomics {
        &self.build_economics
    }

    pub fn guard_index(&self) -> &FastDocGuardIndex {
        &self.guard_index
    }

    pub fn chunk_texts(&self) -> &[(String, String)] {
        &self.chunk_texts
    }

    pub fn chunk_provenance(&self) -> &[ChunkProvenance] {
        &self.chunk_provenance
    }

    pub fn lexicon(&self) -> &DatasetLexicon {
        &self.lexicon
    }

    /// Search using explicit `cfg.mode` (`RetrievalMode::IncumbentL0` by default).
    pub fn search(
        &self,
        query_text: &str,
        cfg: &PhoenixRetrievalConfig,
        scratch: &mut AdapterSearchScratch,
    ) -> Result<PhoenixRetrievalResponse> {
        let t_total = Instant::now();
        let output_k = cfg.output_k.min(TOP_K);

        let t_l0 = Instant::now();
        let l0_tokens = tokenize_literal_tokens(query_text);
        let l0_hits = run_literal_query(
            &self.qps_index,
            &l0_tokens,
            &mut scratch.qps_scratch,
            &mut scratch.hits_buf,
        )?;
        let l0_search_us = t_l0.elapsed().as_secs_f64() * 1e6;

        let mut l0_rank_map: HashMap<u64, (usize, f32)> = HashMap::with_capacity(l0_hits.len());
        for (i, &(doc_id, score)) in l0_hits.iter().enumerate() {
            l0_rank_map.insert(doc_id, (i + 1, score));
        }

        // Default path: Incumbent QPS V2.01 literal retrieval ONLY (zero RevC work!)
        if cfg.mode == RetrievalMode::IncumbentL0 {
            let candidates: Vec<RetrievedCandidate> = l0_hits
                .iter()
                .take(output_k)
                .enumerate()
                .map(|(idx, &(doc_id, score))| RetrievedCandidate {
                    candidate_chunk_id: doc_id,
                    rank: idx + 1,
                    l0_rank: Some(idx + 1),
                    l0_score: Some(score),
                    origin_route: CandidateOriginRoute::L0Incumbent,
                    source_provenance: self.chunk_provenance[doc_id as usize].clone(),
                })
                .collect();
            let source_diversity =
                compute_source_diversity(&candidates, &l0_hits, &self.chunk_provenance);

            return Ok(PhoenixRetrievalResponse {
                schema_version: ADAPTER_SCHEMA_VERSION,
                mode_requested: cfg.mode,
                mode_executed: RetrievalMode::IncumbentL0,
                candidate_id: INCUMBENT_CANDIDATE_ID,
                downstream_boundary: DownstreamBoundaryContract::default(),
                trigger: TriggerDiagnostics {
                    trigger_evaluated: false,
                    triggered: false,
                    l0_len: l0_hits.len(),
                    l0_top1: l0_hits.first().map(|x| x.1).unwrap_or(0.0),
                    top1_idf_cov: 0.0,
                    alternates_generated: Vec::new(),
                },
                guard: GuardDiagnostics::default(),
                source_diversity,
                latency_us: LatencyDiagnosticsUs {
                    total_us: t_total.elapsed().as_secs_f64() * 1e6,
                    l0_search_us,
                    stage1_gen_us: 0.0,
                    stage2_alt_search_us: 0.0,
                    stage3_guard_merge_us: 0.0,
                },
                candidates,
            });
        }

        // Opt-in confirmed `It3_RevC` path: T4 trigger (`l0_len < 10 || top1_idf_cov < 0.85`)
        let orig_toks = literal_query_tokens_for_trigger(query_text);
        let tfeats =
            compute_trigger_features(&orig_toks, &l0_hits, &self.lexicon, &self.guard_index);
        let triggered = REVC_PRIMARY_TRIGGER.should_trigger(&tfeats);

        if !triggered {
            let candidates: Vec<RetrievedCandidate> = l0_hits
                .iter()
                .take(output_k)
                .enumerate()
                .map(|(idx, &(doc_id, score))| RetrievedCandidate {
                    candidate_chunk_id: doc_id,
                    rank: idx + 1,
                    l0_rank: Some(idx + 1),
                    l0_score: Some(score),
                    origin_route: CandidateOriginRoute::L0Incumbent,
                    source_provenance: self.chunk_provenance[doc_id as usize].clone(),
                })
                .collect();
            let source_diversity =
                compute_source_diversity(&candidates, &l0_hits, &self.chunk_provenance);

            return Ok(PhoenixRetrievalResponse {
                schema_version: ADAPTER_SCHEMA_VERSION,
                mode_requested: cfg.mode,
                mode_executed: RetrievalMode::OptInRevC,
                candidate_id: CONFIRMED_REVC_CANDIDATE_ID,
                downstream_boundary: DownstreamBoundaryContract::default(),
                trigger: TriggerDiagnostics {
                    trigger_evaluated: true,
                    triggered: false,
                    l0_len: tfeats.l0_len,
                    l0_top1: tfeats.l0_top1,
                    top1_idf_cov: tfeats.top1_idf_cov,
                    alternates_generated: Vec::new(),
                },
                guard: GuardDiagnostics::default(),
                source_diversity,
                latency_us: LatencyDiagnosticsUs {
                    total_us: t_total.elapsed().as_secs_f64() * 1e6,
                    l0_search_us,
                    stage1_gen_us: 0.0,
                    stage2_alt_search_us: 0.0,
                    stage3_guard_merge_us: 0.0,
                },
                candidates,
            });
        }

        // Stage 1: Deterministic A123_Combined_CPU + RevC protection profile
        let t_gen = Instant::now();
        let prof = analyze_query_protection(query_text);
        let alts = gen_a123_combined_rev_b(query_text, &self.lexicon);
        let cmap = QueryRewriteCoverageMap::build(&prof, &alts);
        let stage1_gen_us = t_gen.elapsed().as_secs_f64() * 1e6;

        // Stage 2: Bounded alternate QPS retrieval
        let t_alt = Instant::now();
        let (alt_hits, _) = if !alts.is_empty() {
            run_alternates_for_query(
                &self.qps_index,
                &alts,
                &mut scratch.qps_scratch,
                &mut scratch.hits_buf,
            )?
        } else {
            (Vec::new(), 0)
        };
        let stage2_alt_search_us = t_alt.elapsed().as_secs_f64() * 1e6;

        // Stage 3: FastDocGuardIndex + FastQueryGuardPlan + BoundedLazyMerge
        let t_s3 = Instant::now();
        let plan =
            FastQueryGuardPlan::compile(&self.guard_index, &prof, &cmap, RevBGuardMode::StrictRevB);
        let mut tel = RevBGuardTelemetry::default();
        let mut fallback_calls = 0usize;
        let merged_ids = merge_m1_indexed_bounded_lazy(
            &self.guard_index,
            &l0_hits,
            &alt_hits,
            FROZEN_K_LOCK,
            FROZEN_SCALE,
            output_k,
            &plan,
            RevBGuardMode::StrictRevB,
            OrigCovMode::RewriteCredit,
            |d| {
                fallback_calls += 1;
                (
                    self.chunk_texts[d as usize].0.as_str(),
                    self.chunk_texts[d as usize].1.as_str(),
                )
            },
            &mut tel,
        );
        let stage3_guard_merge_us = t_s3.elapsed().as_secs_f64() * 1e6;

        let candidates: Vec<RetrievedCandidate> = merged_ids
            .iter()
            .enumerate()
            .map(|(idx, &doc_id)| {
                let l0_info = l0_rank_map.get(&doc_id).copied();
                let route = match l0_info {
                    Some((r, _)) if r <= FROZEN_K_LOCK => CandidateOriginRoute::L0Locked,
                    Some(_) => CandidateOriginRoute::L0Tail,
                    None => CandidateOriginRoute::AltAdmitted,
                };
                RetrievedCandidate {
                    candidate_chunk_id: doc_id,
                    rank: idx + 1,
                    l0_rank: l0_info.map(|x| x.0),
                    l0_score: l0_info.map(|x| x.1),
                    origin_route: route,
                    source_provenance: self.chunk_provenance[doc_id as usize].clone(),
                }
            })
            .collect();
        let source_diversity =
            compute_source_diversity(&candidates, &l0_hits, &self.chunk_provenance);

        Ok(PhoenixRetrievalResponse {
            schema_version: ADAPTER_SCHEMA_VERSION,
            mode_requested: cfg.mode,
            mode_executed: RetrievalMode::OptInRevC,
            candidate_id: CONFIRMED_REVC_CANDIDATE_ID,
            downstream_boundary: DownstreamBoundaryContract::default(),
            trigger: TriggerDiagnostics {
                trigger_evaluated: true,
                triggered: true,
                l0_len: tfeats.l0_len,
                l0_top1: tfeats.l0_top1,
                top1_idf_cov: tfeats.top1_idf_cov,
                alternates_generated: alts,
            },
            guard: GuardDiagnostics {
                candidates_checked: tel.alt_candidates_checked,
                rejected_total: tel.alt_candidates_rejected_total,
                rejected_by_prot_id: tel.alt_candidates_rejected_by_prot_id,
                rejected_by_orig_cov: tel.alt_candidates_rejected_by_orig_cov,
                streaming_fallback_calls: fallback_calls,
            },
            source_diversity,
            latency_us: LatencyDiagnosticsUs {
                total_us: t_total.elapsed().as_secs_f64() * 1e6,
                l0_search_us,
                stage1_gen_us,
                stage2_alt_search_us,
                stage3_guard_merge_us,
            },
            candidates,
        })
    }

    /// Reference naive RevC verification helper used ONLY by staging parity tests.
    pub fn search_revc_naive_reference_ids(
        &self,
        query_text: &str,
        output_k: usize,
        scratch: &mut AdapterSearchScratch,
    ) -> Result<Vec<u64>> {
        let l0_hits = run_literal_query(
            &self.qps_index,
            &tokenize_literal_tokens(query_text),
            &mut scratch.qps_scratch,
            &mut scratch.hits_buf,
        )?;
        let orig_toks = literal_query_tokens_for_trigger(query_text);
        let tfeats =
            compute_trigger_features(&orig_toks, &l0_hits, &self.lexicon, &self.guard_index);
        if !REVC_PRIMARY_TRIGGER.should_trigger(&tfeats) {
            return Ok(l0_hits.iter().take(output_k).map(|x| x.0).collect());
        }
        let prof = analyze_query_protection(query_text);
        let alts = gen_a123_combined_rev_b(query_text, &self.lexicon);
        let cmap = QueryRewriteCoverageMap::build(&prof, &alts);
        let (alt_hits, _) = if !alts.is_empty() {
            run_alternates_for_query(
                &self.qps_index,
                &alts,
                &mut scratch.qps_scratch,
                &mut scratch.hits_buf,
            )?
        } else {
            (Vec::new(), 0)
        };
        let mut tel = RevBGuardTelemetry::default();
        let mut merged = merge_m1_lock_top_p_rev_b(
            &l0_hits,
            &alt_hits,
            FROZEN_K_LOCK,
            FROZEN_SCALE,
            &prof,
            &cmap,
            RevBGuardMode::StrictRevB,
            OrigCovMode::RewriteCredit,
            |d| {
                (
                    self.chunk_texts[d as usize].0.as_str(),
                    self.chunk_texts[d as usize].1.as_str(),
                )
            },
            &mut tel,
        );
        merged.truncate(output_k);
        Ok(merged)
    }
}

fn build_lexicon_from_chunks(chunks: &[(String, String)]) -> DatasetLexicon {
    let n_docs = chunks.len();
    let mut df: HashMap<String, u64> = HashMap::with_capacity(32_768);
    let mut seen: HashSet<String> = HashSet::with_capacity(256);
    for (title, body) in chunks {
        seen.clear();
        for tok in qps_tokenize_plain(title)
            .into_iter()
            .chain(qps_tokenize_plain(body))
        {
            if seen.insert(tok.clone()) {
                *df.entry(tok).or_insert(0) += 1;
            }
        }
    }
    let idf: HashMap<String, f64> = df
        .iter()
        .map(|(k, &v)| {
            (
                k.clone(),
                (((n_docs as f64) + 1.0) / ((v as f64) + 1.0)).ln() + 1.0,
            )
        })
        .collect();
    let stems = build_inflection_buckets(&df);
    DatasetLexicon {
        n_docs,
        df,
        idf,
        stems,
    }
}

fn estimate_guard_ram_bytes(g: &FastDocGuardIndex) -> usize {
    let vocab: usize = g
        .vocab
        .keys()
        .map(|k| k.capacity() + size_of::<String>() + 16)
        .sum();
    let csr = (g.exact_terms_offsets.len()
        + g.exact_terms_data.len()
        + g.sub_terms_offsets.len()
        + g.sub_terms_data.len())
        * size_of::<u32>()
        + g.doc_has_explicit_bio.len()
        + g.doc_non_bio_overlap_bits.len() * size_of::<u16>();
    vocab + csr
}

fn estimate_lexicon_ram_bytes(lex: &DatasetLexicon) -> usize {
    let df_b: usize = lex
        .df
        .keys()
        .map(|k| k.capacity() + size_of::<String>() + size_of::<u64>() + 8)
        .sum();
    let idf_b: usize = lex
        .idf
        .keys()
        .map(|k| k.capacity() + size_of::<String>() + size_of::<f64>() + 8)
        .sum();
    let stem_b: usize = lex
        .stems
        .iter()
        .map(|(k, v)| {
            k.capacity()
                + size_of::<String>()
                + v.iter()
                    .map(|(s, _)| s.capacity() + size_of::<String>() + size_of::<u64>())
                    .sum::<usize>()
                + 24
        })
        .sum();
    df_b + idf_b + stem_b
}

fn estimate_provenance_ram_bytes(provs: &[ChunkProvenance]) -> usize {
    provs
        .iter()
        .map(|p| {
            size_of::<ChunkProvenance>()
                + p.source_id.capacity()
                + p.source_uri.capacity()
                + p.source_sha256.capacity()
        })
        .sum()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Arc;
    use std::thread;

    #[test]
    fn default_config_disables_revc_and_preserves_incumbent_behavior() {
        let cfg = PhoenixRetrievalConfig::default();
        assert_eq!(cfg.mode, RetrievalMode::IncumbentL0);

        let sources = vec![
            SourceDocument {
                source_id: "doc-0".into(),
                source_uri: "docs/oom.md".into(),
                source_sha256: "aaa".into(),
                title: "Compaction Incident".into(),
                body: "Worker checkpoint_seal_v3 exited with OOM during shard flush.".into(),
            },
            SourceDocument {
                source_id: "doc-1".into(),
                source_uri: "docs/wrong.md".into(),
                source_sha256: "bbb".into(),
                title: "Other Module".into(),
                body: "Module checkpoint-init-v3 verified seal integrity on another host.".into(),
            },
        ];
        let adapter = PhoenixQpsRevCAdapter::build(&sources, cfg.chunking).unwrap();
        let mut scratch = AdapterSearchScratch::for_adapter(&adapter);

        let q = "Why did checkpoint-seal-v3 run out of memory during flush?";
        let inc = adapter.search(q, &cfg, &mut scratch).unwrap();
        assert_eq!(inc.mode_executed, RetrievalMode::IncumbentL0);
        assert!(!inc.trigger.trigger_evaluated);
        assert_eq!(inc.candidate_id, INCUMBENT_CANDIDATE_ID);
        assert!(!inc.downstream_boundary.establishes_proposition_truth);
        assert!(!inc.downstream_boundary.establishes_governing_authority);

        let opt_cfg = PhoenixRetrievalConfig {
            mode: RetrievalMode::OptInRevC,
            ..cfg
        };
        let revc = adapter.search(q, &opt_cfg, &mut scratch).unwrap();
        assert_eq!(revc.mode_executed, RetrievalMode::OptInRevC);
        assert!(revc.trigger.triggered);
        assert_eq!(revc.candidate_id, CONFIRMED_REVC_CANDIDATE_ID);
        let ids: Vec<u64> = revc
            .candidates
            .iter()
            .map(|c| c.candidate_chunk_id)
            .collect();
        let naive = adapter
            .search_revc_naive_reference_ids(q, opt_cfg.output_k, &mut scratch)
            .unwrap();
        assert_eq!(ids, naive);
        // Positive equivalent form (`checkpoint_seal_v3 + OOM`, doc-0) must be retrieved with exact provenance!
        assert!(ids.contains(&0));
        let doc0_hit = revc
            .candidates
            .iter()
            .find(|c| c.candidate_chunk_id == 0)
            .expect("doc-0 must be present in RevC candidates");
        assert_eq!(doc0_hit.source_provenance.source_uri, "docs/oom.md");
        assert_eq!(doc0_hit.source_provenance.byte_start, 0);
        assert_eq!(doc0_hit.source_provenance.byte_end, sources[0].body.len());
    }

    #[test]
    fn concurrent_readers_produce_bit_identical_results() {
        let sources: Vec<SourceDocument> = (0..40)
            .map(|i| SourceDocument {
                source_id: format!("src-{i}"),
                source_uri: format!("docs/note_{i}.md"),
                source_sha256: format!("sha-{i:04}"),
                title: format!("Phoenix Note {i}"),
                body: format!(
                    "Shard compaction worker_{i} checkpoint_seal_v3 OOM flush latency metric {i}."
                ),
            })
            .collect();
        let adapter =
            Arc::new(PhoenixQpsRevCAdapter::build(&sources, ChunkingConfig::default()).unwrap());
        let opt_cfg = PhoenixRetrievalConfig {
            mode: RetrievalMode::OptInRevC,
            ..Default::default()
        };
        let mut s0 = AdapterSearchScratch::for_adapter(&adapter);
        let expected: Vec<u64> = adapter
            .search(
                "which workers in checkpoint-seal-v3 ran out of memory?",
                &opt_cfg,
                &mut s0,
            )
            .unwrap()
            .candidates
            .into_iter()
            .map(|c| c.candidate_chunk_id)
            .collect();

        let mut handles = Vec::new();
        for _ in 0..4 {
            let ad = Arc::clone(&adapter);
            let exp = expected.clone();
            handles.push(thread::spawn(move || {
                let mut sc = AdapterSearchScratch::for_adapter(&ad);
                for _ in 0..25 {
                    let resp = ad
                        .search(
                            "which workers in checkpoint-seal-v3 ran out of memory?",
                            &opt_cfg,
                            &mut sc,
                        )
                        .unwrap();
                    let got: Vec<u64> = resp
                        .candidates
                        .iter()
                        .map(|c| c.candidate_chunk_id)
                        .collect();
                    assert_eq!(got, exp);
                }
            }));
        }
        for h in handles {
            h.join().unwrap();
        }
    }
}
