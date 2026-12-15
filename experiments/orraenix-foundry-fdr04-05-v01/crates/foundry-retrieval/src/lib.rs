use std::collections::{BTreeMap, BTreeSet};
use std::time::Instant;

use foundry_catalog::CatalogStore;
use foundry_chrysalis::{ChrysalisMatchKind, SymbolDirectory};
use foundry_contract::{
    ActorContext, Digest, GenerationId, ReceiptCompleteness, RepositoryId, RevisionRequest,
    SourceCatalog, SourceError, SpanRequest, WorkingState, WorktreeId,
};
use foundry_first_breath::{PlugClient, SemanticCodeIndex};
use foundry_genesis::{CodeIndexDocument, GenesisCodeIndex, GenesisExecutionMode, tokenize_code};
use foundry_syntax::{LanguageId, SymbolKind};
use hashbrown::HashMap;
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RetrievalLane {
    Exact,
    Approximate,
    Lexical,
    Semantic,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum PolicyArm {
    R0ExactOnly,
    R1LexicalOnly,
    R2SemanticOnly,
    R3ExactPlusLexical,
    R4LexicalPlusSemantic,
    R5ExactLexicalSemantic,
    R6AllWithApprox,
    R7Adaptive,
    R8NativeRrf,
}

impl PolicyArm {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::R0ExactOnly => "R0_exact",
            Self::R1LexicalOnly => "R1_lexical",
            Self::R2SemanticOnly => "R2_semantic",
            Self::R3ExactPlusLexical => "R3_exact_lexical",
            Self::R4LexicalPlusSemantic => "R4_lexical_semantic",
            Self::R5ExactLexicalSemantic => "R5_exact_lexical_semantic",
            Self::R6AllWithApprox => "R6_all_with_approx",
            Self::R7Adaptive => "R7_adaptive",
            Self::R8NativeRrf => "R8_native_rrf",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RevisionMode {
    Current,
    Pinned(GenerationId),
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct SearchScope {
    pub repositories: Vec<String>,
    pub worktrees: Vec<WorktreeId>,
    pub languages: Vec<LanguageId>,
    pub include_uncommitted: bool,
    pub revision_mode: Option<RevisionMode>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CodeSearchRequest {
    pub query: String,
    pub actor: ActorContext,
    pub scope: SearchScope,
    pub lanes: Option<Vec<RetrievalLane>>,
    pub policy: PolicyArm,
    pub symbol_kinds: Vec<SymbolKind>,
    pub limit: usize,
    pub max_bytes: usize,
    pub include_trace: bool,
}

impl CodeSearchRequest {
    pub fn new(query: impl Into<String>, actor: ActorContext, policy: PolicyArm) -> Self {
        Self {
            query: query.into(),
            actor,
            scope: SearchScope::default(),
            lanes: None,
            policy,
            symbol_kinds: Vec::new(),
            limit: 10,
            max_bytes: 8192,
            include_trace: true,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RegisteredWorktreeMeta {
    pub worktree_idx: u16,
    pub repository_id: RepositoryId,
    pub repository_name: String,
    pub worktree_id: WorktreeId,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CodeSearchHit {
    pub doc_id: u32,
    pub repository_id: RepositoryId,
    pub repository_name: String,
    pub worktree_id: WorktreeId,
    pub revision_id: String,
    pub generation_id: GenerationId,
    pub file_path: String,
    pub symbol_name: String,
    pub qualified_name: String,
    pub kind: SymbolKind,
    pub signature: String,
    pub start_byte: u32,
    pub end_byte: u32,
    pub line_start: u32,
    pub line_end: u32,
    pub content_blake3: Digest,
    pub working_state: WorkingState,
    pub contributing_lanes: Vec<RetrievalLane>,
    pub lane_scores: BTreeMap<String, f64>,
    pub fused_score: f64,
    pub freshness: String,
    pub completeness: ReceiptCompleteness,
    pub snippet: String,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct RetrievalTrace {
    pub query_class: String,
    pub lanes_executed: Vec<RetrievalLane>,
    pub neural_executed: bool,
    pub exact_candidates: usize,
    pub approx_candidates: usize,
    pub lexical_candidates: usize,
    pub semantic_candidates: usize,
    pub access_denied_filtered: usize,
    pub scope_filtered: usize,
    pub total_ms: f64,
    pub neural_encode_ms: f64,
    pub used_bytes: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CodeSearchResponse {
    pub hits: Vec<CodeSearchHit>,
    pub trace: RetrievalTrace,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AdaptiveQueryClass {
    ExactIdentifier,
    QualifiedPath,
    PartialOrSnake,
    NaturalLanguage,
}

pub fn classify_query(query: &str) -> AdaptiveQueryClass {
    let q = query.trim();
    if q.contains("::") {
        return AdaptiveQueryClass::QualifiedPath;
    }
    let word_count = q.split_whitespace().count();
    let has_upper_camel =
        q.chars().any(char::is_uppercase) && q.chars().any(char::is_lowercase) && word_count == 1;
    let has_snake = q.contains('_') && word_count <= 2;
    let ends_q = q.ends_with('?') || word_count >= 5;
    if ends_q {
        AdaptiveQueryClass::NaturalLanguage
    } else if word_count == 1 && (has_upper_camel || has_snake || q.len() >= 4) {
        AdaptiveQueryClass::ExactIdentifier
    } else if word_count <= 3 {
        AdaptiveQueryClass::PartialOrSnake
    } else {
        AdaptiveQueryClass::NaturalLanguage
    }
}

pub struct FoundryRetriever {
    pub directory: SymbolDirectory,
    pub genesis: GenesisCodeIndex,
    pub semantic: Option<SemanticCodeIndex>,
    pub worktrees: Vec<RegisteredWorktreeMeta>,
    pub catalog: Option<std::sync::Arc<CatalogStore>>,
}

impl FoundryRetriever {
    pub fn search(
        &self,
        req: &CodeSearchRequest,
        mut plug: Option<&mut PlugClient>,
    ) -> Result<CodeSearchResponse, SourceError> {
        let t0 = Instant::now();
        let mut trace = RetrievalTrace::default();
        let q_class = classify_query(&req.query);
        trace.query_class = format!("{q_class:?}");

        let target_lanes = match &req.lanes {
            Some(explicit) => explicit.clone(),
            None => match req.policy {
                PolicyArm::R0ExactOnly => vec![RetrievalLane::Exact],
                PolicyArm::R1LexicalOnly => vec![RetrievalLane::Lexical],
                PolicyArm::R2SemanticOnly => vec![RetrievalLane::Semantic],
                PolicyArm::R3ExactPlusLexical => {
                    vec![RetrievalLane::Exact, RetrievalLane::Lexical]
                }
                PolicyArm::R4LexicalPlusSemantic => {
                    vec![RetrievalLane::Lexical, RetrievalLane::Semantic]
                }
                PolicyArm::R5ExactLexicalSemantic | PolicyArm::R8NativeRrf => vec![
                    RetrievalLane::Exact,
                    RetrievalLane::Lexical,
                    RetrievalLane::Semantic,
                ],
                PolicyArm::R6AllWithApprox => vec![
                    RetrievalLane::Exact,
                    RetrievalLane::Approximate,
                    RetrievalLane::Lexical,
                    RetrievalLane::Semantic,
                ],
                PolicyArm::R7Adaptive => match q_class {
                    AdaptiveQueryClass::ExactIdentifier | AdaptiveQueryClass::QualifiedPath => {
                        vec![RetrievalLane::Exact]
                    }
                    AdaptiveQueryClass::PartialOrSnake => {
                        vec![RetrievalLane::Exact, RetrievalLane::Lexical]
                    }
                    AdaptiveQueryClass::NaturalLanguage => {
                        vec![RetrievalLane::Lexical, RetrievalLane::Semantic]
                    }
                },
            },
        };

        let docs = self.genesis.docs();
        let mut candidates: HashMap<u32, (Vec<RetrievalLane>, BTreeMap<String, f64>, f64)> =
            HashMap::new();
        let k_rrf = 60.0f64;

        let mut add_hit = |doc_id: u32, lane: RetrievalLane, rank: usize, raw_sc: f64, weight: f64| {
            let rrf = weight / (k_rrf + (rank as f64) + 1.0);
            let entry = candidates
                .entry(doc_id)
                .or_insert_with(|| (Vec::new(), BTreeMap::new(), 0.0));
            if !entry.0.contains(&lane) {
                entry.0.push(lane);
            }
            let lane_key = format!("{lane:?}");
            entry.1.insert(lane_key, raw_sc);
            entry.2 += rrf;
        };

        let k_cand = req.limit.max(10) * 5;

        // Lane 1: Chrysalis Exact / Normalized / Prefix
        let mut exact_hit_found = false;
        if target_lanes.contains(&RetrievalLane::Exact) {
            trace.lanes_executed.push(RetrievalLane::Exact);
            let mut exact_hits = self.directory.lookup_exact_or_normalized(&req.query, k_cand);
            if exact_hits.is_empty() && req.query.split_whitespace().count() == 1 {
                exact_hits = self.directory.complete_prefix(&req.query, k_cand);
            }
            trace.exact_candidates = exact_hits.len();
            exact_hit_found = exact_hits
                .iter()
                .any(|h| matches!(h.match_kind, ChrysalisMatchKind::ExactQualified | ChrysalisMatchKind::ExactName | ChrysalisMatchKind::CaseNormalized));
            let postings = self.directory.postings();
            for (rank, h) in exact_hits.into_iter().enumerate() {
                let p = &postings[h.posting_idx as usize];
                let w = match h.match_kind {
                    ChrysalisMatchKind::ExactQualified => 180.0,
                    ChrysalisMatchKind::ExactName => 160.0,
                    ChrysalisMatchKind::CaseNormalized => 120.0,
                    ChrysalisMatchKind::Prefix => 40.0,
                    ChrysalisMatchKind::Approximate => 25.0,
                };
                add_hit(p.doc_id, RetrievalLane::Exact, rank, h.score, w);
            }
        }

        // Adaptive escalation: if Exact missed on ExactIdentifier/QualifiedPath -> run Dragonfly Approximate + GENESIS
        let mut adaptive_approx = false;
        let mut adaptive_lexical = false;
        let mut adaptive_semantic = false;
        if req.policy == PolicyArm::R7Adaptive && req.lanes.is_none() && !exact_hit_found {
            if matches!(
                q_class,
                AdaptiveQueryClass::ExactIdentifier | AdaptiveQueryClass::QualifiedPath
            ) {
                adaptive_approx = true;
                adaptive_lexical = true;
            }
        }

        // Lane 2: Dragonfly Approximate Levenshtein / OSA over Chrysalis
        if target_lanes.contains(&RetrievalLane::Approximate) || adaptive_approx {
            trace.lanes_executed.push(RetrievalLane::Approximate);
            if let Ok((approx_hits, _meta)) = self.directory.search_approximate(&req.query, 2, k_cand) {
                trace.approx_candidates = approx_hits.len();
                let postings = self.directory.postings();
                for (rank, h) in approx_hits.into_iter().enumerate() {
                    let p = &postings[h.posting_idx as usize];
                    let w = if h.edit_distance <= 1 { 80.0 } else { 45.0 };
                    add_hit(p.doc_id, RetrievalLane::Approximate, rank, h.score, w);
                }
            }
        }

        // Lane 3: GENESIS Lexical Code Retrieval
        let mut top_lex_score = 0.0f64;
        if target_lanes.contains(&RetrievalLane::Lexical) || adaptive_lexical {
            trace.lanes_executed.push(RetrievalLane::Lexical);
            let mode = if docs.len() > 20_000 {
                GenesisExecutionMode::PackedPruned
            } else {
                GenesisExecutionMode::RawExact
            };
            let lex_hits = self.genesis.search(&req.query, mode, k_cand);
            trace.lexical_candidates = lex_hits.len();
            if let Some(first) = lex_hits.first() {
                top_lex_score = first.score;
            }
            for (rank, h) in lex_hits.into_iter().enumerate() {
                add_hit(h.doc_id, RetrievalLane::Lexical, rank, h.score, 20.0);
            }
            if req.policy == PolicyArm::R7Adaptive
                && req.lanes.is_none()
                && !exact_hit_found
                && top_lex_score < 6.0
                && self.semantic.is_some()
            {
                adaptive_semantic = true;
            }
        }

        // Lane 4: First Breath Semantic Retrieval (lazy: skipped unless scheduled + Plug connected)
        if (target_lanes.contains(&RetrievalLane::Semantic) || adaptive_semantic)
            && let Some(sem_idx) = &self.semantic
            && let Some(pc) = plug.as_deref_mut()
        {
            trace.lanes_executed.push(RetrievalLane::Semantic);
            trace.neural_executed = true;
            let te = Instant::now();
            if let Ok(q_vec) = pc.embed_query(&req.query) {
                trace.neural_encode_ms = te.elapsed().as_secs_f64() * 1000.0;
                let sem_hits = sem_idx.search_with_query_vec(&q_vec, true, k_cand);
                trace.semantic_candidates = sem_hits.len();
                for (rank, h) in sem_hits.into_iter().enumerate() {
                    add_hit(h.doc_id, RetrievalLane::Semantic, rank, h.score, 18.0);
                }
            }
        }

        // Rank candidates deterministically
        let mut sorted: Vec<(u32, Vec<RetrievalLane>, BTreeMap<String, f64>, f64)> = candidates
            .into_iter()
            .map(|(doc_id, (lanes, lscores, fused))| (doc_id, lanes, lscores, fused))
            .collect();
        sorted.sort_by(|a, b| b.3.total_cmp(&a.3).then_with(|| a.0.cmp(&b.0)));

        // Reconcile against FDR-02 authorization + scope + revision coherence & assemble Weaver snippets
        let q_tokens = tokenize_code(&req.query);
        let max_bytes = req.max_bytes.max(256);
        let mut used_bytes = 0usize;
        let mut hits = Vec::new();
        let mut seen_provenance: BTreeSet<(String, String, u32)> = BTreeSet::new();

        for (doc_id, lanes, lane_scores, fused_score) in sorted {
            if hits.len() >= req.limit.max(1) {
                break;
            }
            let doc: &CodeIndexDocument = &docs[doc_id as usize];
            let wt_meta = &self.worktrees[doc.worktree_idx as usize];

            // Scope filter
            if !req.scope.repositories.is_empty()
                && !req
                    .scope
                    .repositories
                    .iter()
                    .any(|r| r == &wt_meta.repository_name || r == &wt_meta.repository_id.0)
            {
                trace.scope_filtered += 1;
                continue;
            }
            if !req.scope.worktrees.is_empty() && !req.scope.worktrees.contains(&wt_meta.worktree_id) {
                trace.scope_filtered += 1;
                continue;
            }
            if !req.scope.languages.is_empty() && !req.scope.languages.contains(&doc.language) {
                trace.scope_filtered += 1;
                continue;
            }
            if !req.symbol_kinds.is_empty() && !req.symbol_kinds.contains(&doc.kind) {
                trace.scope_filtered += 1;
                continue;
            }

            let target_gen = match &req.scope.revision_mode {
                Some(RevisionMode::Pinned(g)) => Some(*g),
                _ => None,
            };

            let (rev_id, gen_id, working_state, completeness, snippet_text) = if let Some(cat) = &self.catalog {
                let rh = match cat.resolve_revision(RevisionRequest {
                    actor: req.actor.clone(),
                    worktree: wt_meta.worktree_id.clone(),
                    generation: target_gen,
                    git_commit: None,
                }) {
                    Ok(h) => h,
                    Err(SourceError::AccessDenied { .. } | SourceError::AccessRevoked { .. }) => {
                        trace.access_denied_filtered += 1;
                        continue;
                    }
                    Err(SourceError::NotFound(_)) => {
                        trace.scope_filtered += 1;
                        continue;
                    }
                    Err(e) => return Err(e),
                };
                match cat.read_span(SpanRequest {
                    actor: req.actor.clone(),
                    worktree: wt_meta.worktree_id.clone(),
                    generation: Some(rh.generation),
                    path: doc.file_path.clone(),
                    byte_start: Some(u64::from(doc.start_byte)),
                    byte_end: Some(u64::from(doc.end_byte)),
                    verify_content_integrity: true,
                }) {
                    Ok(rcpt) => {
                        if !req.scope.include_uncommitted && matches!(rcpt.working_state, WorkingState::Untracked) {
                            // Uncommitted filtering if explicitly disabled
                        }
                        let bounded = weave_snippet(&rcpt.text, &doc.signature, &q_tokens, 512);
                        (
                            rh.revision.0,
                            rh.generation,
                            rcpt.working_state,
                            rcpt.completeness,
                            bounded,
                        )
                    }
                    Err(SourceError::AccessDenied { .. } | SourceError::AccessRevoked { .. }) => {
                        trace.access_denied_filtered += 1;
                        continue;
                    }
                    Err(SourceError::Unavailable(_) | SourceError::NotFound(_)) => {
                        let bounded = weave_snippet(&doc.body_text, &doc.signature, &q_tokens, 512);
                        (
                            rh.revision.0,
                            rh.generation,
                            WorkingState::Committed,
                            ReceiptCompleteness::UnavailableOffline,
                            bounded,
                        )
                    }
                    Err(e) => return Err(e),
                }
            } else {
                let bounded = weave_snippet(&doc.body_text, &doc.signature, &q_tokens, 512);
                (
                    format!("rev:local-wt{}", wt_meta.worktree_idx),
                    GenerationId(1),
                    WorkingState::Committed,
                    ReceiptCompleteness::Exact,
                    bounded,
                )
            };

            if !seen_provenance.insert((wt_meta.worktree_id.0.clone(), doc.file_path.clone(), doc.start_byte)) {
                continue;
            }
            if !hits.is_empty() && used_bytes + snippet_text.len() + 160 > max_bytes {
                break;
            }
            used_bytes += snippet_text.len() + 160;

            let ls = doc.body_text.lines().count().max(1) as u32;
            hits.push(CodeSearchHit {
                doc_id,
                repository_id: wt_meta.repository_id.clone(),
                repository_name: wt_meta.repository_name.clone(),
                worktree_id: wt_meta.worktree_id.clone(),
                revision_id: rev_id,
                generation_id: gen_id,
                file_path: doc.file_path.clone(),
                symbol_name: doc.symbol_name.clone(),
                qualified_name: doc.qualified_name.clone(),
                kind: doc.kind,
                signature: doc.signature.clone(),
                start_byte: doc.start_byte,
                end_byte: doc.end_byte,
                line_start: 1,
                line_end: ls,
                content_blake3: doc.content_blake3,
                working_state,
                contributing_lanes: lanes,
                lane_scores,
                fused_score,
                freshness: match target_gen {
                    Some(_) => "pinned".into(),
                    None => "current".into(),
                },
                completeness,
                snippet: snippet_text,
            });
        }

        trace.used_bytes = used_bytes;
        trace.total_ms = t0.elapsed().as_secs_f64() * 1000.0;
        Ok(CodeSearchResponse { hits, trace })
    }
}

fn weave_snippet(source: &str, signature: &str, query_tokens: &[String], cap_bytes: usize) -> String {
    if source.len() <= cap_bytes {
        return source.to_owned();
    }
    let lines: Vec<&str> = source.lines().collect();
    if lines.is_empty() {
        return signature.to_owned();
    }
    let mut best_line = 0usize;
    let mut best_hits = 0usize;
    for (idx, line) in lines.iter().enumerate() {
        let low = line.to_ascii_lowercase();
        let h = query_tokens.iter().filter(|t| low.contains(t.as_str())).count();
        if h > best_hits {
            best_hits = h;
            best_line = idx;
        }
    }
    let start = best_line.saturating_sub(2);
    let mut out = String::from(signature);
    out.push('\n');
    for line in lines.iter().skip(start).take(12) {
        if out.len() + line.len() + 1 > cap_bytes {
            break;
        }
        out.push_str(line);
        out.push('\n');
    }
    out
}
