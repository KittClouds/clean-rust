use std::sync::Arc;
use std::time::Instant;

use foundry_catalog::CatalogStore;
use foundry_contract::{
    ActorContext, ContentId, Digest, FileQuery, GenerationId, SourceCatalog, SourceError,
    SpanRequest, WorktreeId,
};
use foundry_syntax::{
    ExtractedFile, LanguageId, ParserConfig, SourceEdit, SyntaxTreeCache, TreeCacheKey,
    parse_and_extract,
};
use hashbrown::HashMap;
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

use crate::chunks::{StructuralChunk, build_structural_chunks};
use crate::storage::{PackStats, StructurePackBuilder, StructureStore};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CorpusIndexReport {
    pub files_considered: usize,
    pub unique_contents_seen: usize,
    pub reused_from_cache: usize,
    pub newly_parsed: usize,
    pub total_source_bytes: u64,
    pub unique_source_bytes: u64,
    pub total_symbols: usize,
    pub total_references: usize,
    pub total_relations: usize,
    pub total_chunks: usize,
    pub syntax_error_files: usize,
    pub elapsed_ms: f64,
    pub parse_only_ms: f64,
    pub pack_disk_bytes: u64,
    pub interned_strings: usize,
    pub string_bytes: usize,
}

pub struct ContentTask {
    pub content_id: ContentId,
    pub rel_path: String,
    pub language: LanguageId,
}

pub struct StructurePipeline {
    pub config: ParserConfig,
    pub store: Arc<StructureStore>,
    pub tree_cache: Arc<SyntaxTreeCache>,
}

impl StructurePipeline {
    pub fn new(store: Arc<StructureStore>, config: ParserConfig, tree_cache_cap: usize) -> Self {
        Self {
            config,
            store,
            tree_cache: Arc::new(SyntaxTreeCache::new(tree_cache_cap)),
        }
    }

    /// Indexes all unique uncached `.rs` / `.py` contents present in a worktree at `generation`
    /// through FDR-02's frozen `SourceCatalog` contract, deduplicating by `(ContentId.blake3, ParserConfig.version)`.
    pub fn index_worktree_from_catalog(
        &self,
        catalog: &CatalogStore,
        worktree: &WorktreeId,
        generation: Option<GenerationId>,
    ) -> Result<CorpusIndexReport, SourceError> {
        let owner = ActorContext::owner("fdr03");
        let mut offset = 0usize;
        let mut files_considered = 0usize;
        let mut total_source_bytes = 0u64;
        let mut unique_map: HashMap<Digest, ContentTask> = HashMap::new();

        loop {
            let page = catalog.list_files(FileQuery {
                actor: owner.clone(),
                worktree: worktree.clone(),
                generation,
                path_prefix: None,
                offset,
                limit: 20_000,
            })?;
            for f in &page.files {
                if let Some(lang) = LanguageId::from_path(&f.path) {
                    files_considered += 1;
                    total_source_bytes += f.content_id.byte_len;
                    unique_map.entry(f.content_id.blake3).or_insert_with(|| ContentTask {
                        content_id: f.content_id,
                        rel_path: f.path.clone(),
                        language: lang,
                    });
                }
            }
            if let Some(n) = page.next_offset {
                offset = n;
            } else {
                break;
            }
        }

        let unique_vec: Vec<ContentTask> = unique_map.into_values().collect();
        let path_by_b3: HashMap<Digest, String> = unique_vec
            .iter()
            .map(|t| (t.content_id.blake3, t.rel_path.clone()))
            .collect();
        self.index_unique_tasks(
            files_considered,
            total_source_bytes,
            &unique_vec,
            |cid| {
                let p = path_by_b3
                    .get(&cid.blake3)
                    .ok_or_else(|| SourceError::NotFound("missing path for content".into()))?;
                let rcpt = catalog.read_span(SpanRequest {
                    actor: owner.clone(),
                    worktree: worktree.clone(),
                    generation,
                    path: p.clone(),
                    byte_start: None,
                    byte_end: None,
                    verify_content_integrity: true,
                })?;
                Ok(rcpt.text.into_bytes())
            },
        )
    }

    /// Reusable batch indexer for any deduplicated `(ContentId, rel_path, LanguageId)` stream.
    pub fn index_unique_tasks<F>(
        &self,
        files_considered: usize,
        total_source_bytes: u64,
        unique_tasks: &[ContentTask],
        read_bytes: F,
    ) -> Result<CorpusIndexReport, SourceError>
    where
        F: Fn(&ContentId) -> Result<Vec<u8>, SourceError> + Sync,
    {
        let t0 = Instant::now();
        let mut reused = 0usize;
        let mut to_parse = Vec::new();
        let mut unique_source_bytes = 0u64;

        for task in unique_tasks {
            unique_source_bytes += task.content_id.byte_len;
            if self
                .store
                .contains_compatible(&task.content_id.blake3, self.config.version)?
            {
                reused += 1;
            } else {
                to_parse.push(task);
            }
        }

        let t_parse = Instant::now();
        let parsed: Vec<Result<(Digest, String, Vec<u8>, ExtractedFile, Vec<StructuralChunk>), SourceError>> =
            to_parse
                .par_iter()
                .map(|task| {
                    let bytes = read_bytes(&task.content_id)?;
                    let Some((_tree, extracted)) =
                        parse_and_extract(task.language, &bytes, self.config)
                    else {
                        return Err(SourceError::IntegrityFailure(format!(
                            "tree-sitter returned None for {}",
                            task.rel_path
                        )));
                    };
                    // Tree drops immediately here — "parse once, release syntax tree".
                    let chunks = build_structural_chunks(&task.rel_path, &bytes, &extracted, 2400);
                    Ok((task.content_id.blake3, task.rel_path.clone(), bytes, extracted, chunks))
                })
                .collect();
        let parse_only_ms = t_parse.elapsed().as_secs_f64() * 1000.0;

        let mut total_symbols = 0usize;
        let mut total_references = 0usize;
        let mut total_relations = 0usize;
        let mut total_chunks = 0usize;
        let mut syntax_error_files = 0usize;
        let mut newly_parsed = 0usize;

        let mut pack_disk_bytes = 0u64;
        let mut interned_strings = 0usize;
        let mut string_bytes = 0usize;

        if !parsed.is_empty() {
            let mut builder = StructurePackBuilder::new(self.config.version);
            for item in parsed {
                let (b3, rel, bytes, extracted, chunks) = item?;
                newly_parsed += 1;
                if extracted.has_syntax_errors {
                    syntax_error_files += 1;
                }
                total_symbols += extracted.symbols.len();
                total_references += extracted.references.len();
                total_relations += extracted.relations.len();
                total_chunks += chunks.len();
                builder.add_content(b3, &rel, &bytes, &extracted, &chunks);
            }
            let stats: PackStats = self.store.commit_pack_builder(builder)?;
            pack_disk_bytes = stats.disk_bytes;
            interned_strings = stats.interned_strings;
            string_bytes = stats.string_bytes;
        }

        Ok(CorpusIndexReport {
            files_considered,
            unique_contents_seen: unique_tasks.len(),
            reused_from_cache: reused,
            newly_parsed,
            total_source_bytes,
            unique_source_bytes,
            total_symbols,
            total_references,
            total_relations,
            total_chunks,
            syntax_error_files,
            elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
            parse_only_ms,
            pack_disk_bytes,
            interned_strings,
            string_bytes,
        })
    }

    /// Refreshes a single changed file using cached reuse -> incremental parse -> fresh parse,
    /// returning `(symbols, chunks, used_cache_reuse, used_incremental_tree)`.
    pub fn refresh_single_file(
        &self,
        worktree: &WorktreeId,
        rel_path: &str,
        new_content_blake3: Digest,
        new_bytes: &[u8],
        explicit_edit: Option<SourceEdit>,
    ) -> Result<(usize, usize, bool, bool), SourceError> {
        let Some(lang) = LanguageId::from_path(rel_path) else {
            return Ok((0, 0, false, false));
        };

        // 1. Exact content cache reuse (no parsing at all)
        if let Some((syms, _refs, chunks, _)) =
            self.store.lookup_summary(&new_content_blake3, self.config.version)?
        {
            return Ok((syms, chunks, true, false));
        }

        // 2. Incremental Tree-sitter parse (if cached tree exists in bounded active-edit cache) or single-file parse
        let key = TreeCacheKey {
            worktree: worktree.clone(),
            relative_path: rel_path.to_owned(),
        };
        let Some((extracted, used_inc)) = self.tree_cache.parse_incrementally_or_full(
            key,
            lang,
            new_content_blake3,
            new_bytes,
            explicit_edit,
            self.config,
        ) else {
            return Err(SourceError::IntegrityFailure(format!(
                "tree-sitter failed single-file refresh for {rel_path}"
            )));
        };

        let sym_count = extracted.symbols.len();
        let chunk_count = self
            .store
            .upsert_delta(new_content_blake3, rel_path, new_bytes, extracted)?;
        Ok((sym_count, chunk_count, false, used_inc))
    }
}
