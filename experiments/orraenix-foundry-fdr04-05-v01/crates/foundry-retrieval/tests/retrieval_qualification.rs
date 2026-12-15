use std::fs;
use std::sync::Arc;

use foundry_acquisition::Acquirer;
use foundry_catalog::CatalogStore;
use foundry_chrysalis::{SymbolDirectory, SymbolPosting};
use foundry_content::{ContentStore, ContentStoreConfig};
use foundry_contract::{
    ActorContext, ExclusionPolicy, PrincipalTier, ScopePermission, Digest,
};
use foundry_first_breath::{EmbeddingArm, EmbeddingUnitInput, PlugClient, SemanticCodeIndex, VectorCache};
use foundry_genesis::{Bm25FieldWeights, CodeIndexDocument, GenesisCodeIndex, GenesisExecutionMode};
use foundry_retrieval::{
    CodeSearchRequest, FoundryRetriever, PolicyArm, RegisteredWorktreeMeta, RetrievalLane,
    RevisionMode,
};
use foundry_structure::build_structural_chunks;
use foundry_syntax::{LanguageId, ParserConfig, SymbolKind, parse_and_extract};

#[test]
fn chrysalis_dragonfly_genesis_and_acl_enforcement() {
    let ws1 = tempfile::tempdir().unwrap();
    let ws2 = tempfile::tempdir().unwrap();
    let store_dir = tempfile::tempdir().unwrap();
    fs::create_dir_all(ws1.path().join("src")).unwrap();
    fs::create_dir_all(ws2.path().join("src")).unwrap();

    let rs1 = concat!(
        "/// Validates and commits graph partitions while retaining unchanged partitions.\n",
        "pub struct FastBoundaryEngine;\n",
        "impl FastBoundaryEngine {\n",
        "    pub fn publish_incremental_graph_generation(&self, part: u32) -> u32 {\n",
        "        part + 1\n",
        "    }\n",
        "}\n",
    );
    let rs2 = concat!(
        "/// Independent SIMD accelerated posting list intersection module.\n",
        "pub fn simd_posting_intersect(a: &[u32], b: &[u32]) -> usize {\n",
        "    a.len().min(b.len())\n",
        "}\n",
    );

    fs::write(ws1.path().join("src/boundary.rs"), rs1).unwrap();
    fs::write(ws2.path().join("src/simd.rs"), rs2).unwrap();

    let content = Arc::new(ContentStore::open(store_dir.path(), ContentStoreConfig::default()).unwrap());
    let catalog = Arc::new(CatalogStore::open(store_dir.path(), Arc::clone(&content)).unwrap());
    let acq = Acquirer::new(Arc::clone(&content), Arc::clone(&catalog), ExclusionPolicy::default());

    let (wt1, rep1) = acq.initial_census(ws1.path(), "root-1", "test").unwrap();
    let (wt2, _rep2) = acq.initial_census(ws2.path(), "root-2", "test").unwrap();

    // Extract via FDR-03
    let (_, ext1) = parse_and_extract(LanguageId::Rust, rs1.as_bytes(), ParserConfig::default()).unwrap();
    let (_, ext2) = parse_and_extract(LanguageId::Rust, rs2.as_bytes(), ParserConfig::default()).unwrap();
    let _c1 = build_structural_chunks("src/boundary.rs", rs1.as_bytes(), &ext1, 2400);

    let mut postings = Vec::new();
    let mut docs = Vec::new();

    for (wt_idx, rel, src, ext) in [
        (0u16, "src/boundary.rs", rs1, &ext1),
        (1u16, "src/simd.rs", rs2, &ext2),
    ] {
        let b3 = Digest(*blake3::hash(src.as_bytes()).as_bytes());
        for s in &ext.symbols {
            if !matches!(s.kind, SymbolKind::Function | SymbolKind::Method | SymbolKind::Struct) {
                continue;
            }
            let doc_id = docs.len() as u32;
            let body = &src[s.start_byte as usize..s.end_byte as usize];
            let doc_str = s
                .doc_span
                .map(|(ds, de)| src[ds as usize..de as usize].to_owned())
                .unwrap_or_default();
            postings.push(SymbolPosting {
                doc_id,
                worktree_idx: wt_idx,
                language: ext.language,
                kind: s.kind,
                flags: s.flags,
                start_byte: s.start_byte,
                end_byte: s.end_byte,
                signature_end: s.signature_end,
                content_blake3: b3,
                symbol_name: s.name.clone(),
                qualified_name: s.qualified_name.clone(),
                file_path: rel.into(),
            });
            docs.push(CodeIndexDocument {
                doc_id,
                worktree_idx: wt_idx,
                language: ext.language,
                kind: s.kind,
                flags: s.flags,
                start_byte: s.start_byte,
                end_byte: s.end_byte,
                signature_end: s.signature_end,
                content_blake3: b3,
                qualified_name: s.qualified_name.clone(),
                symbol_name: s.name.clone(),
                signature: s.signature.clone(),
                documentation: doc_str,
                file_path: rel.into(),
                body_text: body.to_owned(),
            });
        }
    }

    let directory = SymbolDirectory::build(postings).unwrap();
    let genesis = GenesisCodeIndex::build(docs, Bm25FieldWeights::default());
    let retriever = FoundryRetriever {
        directory,
        genesis,
        semantic: None,
        worktrees: vec![
            RegisteredWorktreeMeta {
                worktree_idx: 0,
                repository_id: wt1.repository_id.clone(),
                repository_name: "wt1".into(),
                worktree_id: wt1.worktree_id.clone(),
            },
            RegisteredWorktreeMeta {
                worktree_idx: 1,
                repository_id: wt2.repository_id.clone(),
                repository_name: "wt2".into(),
                worktree_id: wt2.worktree_id.clone(),
            },
        ],
        catalog: Some(Arc::clone(&catalog)),
    };

    let owner = ActorContext::owner("fdr04-05");
    // 1. Exact identifier + normalized identifier without neural model
    let r_exact = retriever
        .search(&CodeSearchRequest::new("FastBoundaryEngine", owner.clone(), PolicyArm::R7Adaptive), None)
        .unwrap();
    assert_eq!(r_exact.hits[0].symbol_name, "FastBoundaryEngine");
    assert!(!r_exact.trace.neural_executed);

    let r_snake = retriever
        .search(&CodeSearchRequest::new("fast_boundary_engine", owner.clone(), PolicyArm::R0ExactOnly), None)
        .unwrap();
    assert_eq!(r_snake.hits[0].symbol_name, "FastBoundaryEngine");

    // 2. Misspelled identifier via Dragonfly OSA radius <= 2 (`FastBoundryEngine` -> `FastBoundaryEngine`)
    let r_typo = retriever
        .search(&CodeSearchRequest::new("FastBoundryEngine", owner.clone(), PolicyArm::R7Adaptive), None)
        .unwrap();
    assert!(r_typo.trace.lanes_executed.contains(&RetrievalLane::Approximate));
    assert_eq!(r_typo.hits[0].symbol_name, "FastBoundaryEngine");

    // 3. GENESIS camel/snake lexical retrieval + RawExact vs PackedPruned parity
    let lex_raw = retriever.genesis.search("SIMD accelerated posting list", GenesisExecutionMode::RawExact, 5);
    let lex_packed = retriever.genesis.search("SIMD accelerated posting list", GenesisExecutionMode::PackedPruned, 5);
    assert_eq!(lex_raw[0].doc_id, lex_packed[0].doc_id);
    assert_eq!(retriever.genesis.docs()[lex_raw[0].doc_id as usize].symbol_name, "simd_posting_intersect");

    // 4. Absent control yields 0 exact matches
    let absent = retriever
        .search(&CodeSearchRequest::new("NonExistentPhantomSymbol999", owner.clone(), PolicyArm::R0ExactOnly), None)
        .unwrap();
    assert!(absent.hits.is_empty());

    // 5. Security & ACL live enforcement: revoke lab agent on root-1, grant ReadSource on root-2
    let lab = ActorContext {
        principal_id: "lab-agent".into(),
        tier: PrincipalTier::LabAgent,
    };
    catalog
        .set_access_scope("lab-agent", PrincipalTier::LabAgent, "root-1", ScopePermission::Denied)
        .unwrap();
    catalog
        .set_access_scope("lab-agent", PrincipalTier::LabAgent, "root-2", ScopePermission::ReadSource)
        .unwrap();
    let denied_res = retriever
        .search(&CodeSearchRequest::new("FastBoundaryEngine", lab.clone(), PolicyArm::R3ExactPlusLexical), None)
        .unwrap();
    assert!(denied_res.hits.is_empty());
    assert!(denied_res.trace.access_denied_filtered >= 1);

    // Pinned historical revision on root-2 fails if lab agent only holds ReadSource (not ReadHistorical)
    let mut hist_req = CodeSearchRequest::new("simd_posting_intersect", lab, PolicyArm::R0ExactOnly);
    hist_req.scope.revision_mode = Some(RevisionMode::Pinned(rep1.generation));
    let hist_res = retriever.search(&hist_req, None).unwrap();
    assert!(hist_res.hits.is_empty());
}

#[test]
fn live_plug_jina_semantic_smoke_and_cache_reuse() {
    let Ok(mut plug) = PlugClient::connect(foundry_first_breath::DEFAULT_PLUG_PIPE, 768, 500) else {
        // Skip only if optional external daemon not running in isolated CI; in live session it IS running.
        eprintln!("Plug daemon offline; skipping live pipe test");
        return;
    };
    let tmp = tempfile::tempdir().unwrap();
    let vcache = VectorCache::open(tmp.path().join("vec.db")).unwrap();

    let unit = EmbeddingUnitInput {
        doc_id: 0,
        language: LanguageId::Rust,
        kind: SymbolKind::Function,
        file_path: "src/graph.rs".into(),
        qualified_name: "GraphEngine::publish_incremental".into(),
        symbol_name: "publish_incremental".into(),
        container: "GraphEngine".into(),
        signature: "pub fn publish_incremental(&mut self)".into(),
        documentation: "Publish changed partitions while reusing unchanged graph partitions.".into(),
        source_body: "pub fn publish_incremental(&mut self) { self.reuse_unchanged(); }".into(),
    };
    // Build twice to assert 100% cache reuse on pass 2!
    let (_idx1, st1) = SemanticCodeIndex::build(
        EmbeddingArm::E3EnclosingContextAndSource,
        std::slice::from_ref(&unit),
        &mut plug,
        &vcache,
    )
    .unwrap();
    assert_eq!(st1.newly_encoded, 1);

    let (idx2, st2) = SemanticCodeIndex::build(
        EmbeddingArm::E3EnclosingContextAndSource,
        std::slice::from_ref(&unit),
        &mut plug,
        &vcache,
    )
    .unwrap();
    assert_eq!(st2.cache_hits, 1);
    assert_eq!(st2.newly_encoded, 0);

    let qv = plug.embed_query("Where do we reuse unchanged graph partitions?").unwrap();
    let hits = idx2.search_with_query_vec(&qv, true, 1);
    assert_eq!(hits.len(), 1);
    assert!(hits[0].score > 0.35);
}
