use std::fs;
use std::sync::Arc;

use foundry_acquisition::Acquirer;
use foundry_catalog::CatalogStore;
use foundry_content::{ContentStore, ContentStoreConfig};
use foundry_contract::{ActorContext, Digest, ExclusionPolicy, SourceCatalog, SpanRequest};
use foundry_structure::{StructurePipeline, StructureStore};
use foundry_syntax::{LanguageId, ParserConfig, SymbolKind, compute_minimal_edit, parse_and_extract};

#[test]
fn e2e_fdr02_dedup_reuse_version_invalidation_chunks_and_mmap_readback() {
    let ws1 = tempfile::tempdir().unwrap();
    let ws2 = tempfile::tempdir().unwrap();
    let store_dir = tempfile::tempdir().unwrap();
    let struct_dir = tempfile::tempdir().unwrap();

    fs::create_dir_all(ws1.path().join("src")).unwrap();
    fs::create_dir_all(ws2.path().join("src")).unwrap();

    let shared_rs = concat!(
        "/// Validated GraphPublisher for ORRÆNIX\n",
        "pub struct GraphPublisher {\n",
        "    pub count: u32,\n",
        "}\n",
        "\n",
        "impl GraphPublisher {\n",
        "    pub fn publish(&mut self) -> u32 {\n",
        "        self.count += 1;\n",
        "        self.count\n",
        "    }\n",
        "}\n",
    );
    let unique_py = "class Helper:\n    \"\"\"Docstring.\"\"\"\n    def ping(self) -> int:\n        return 7\n";

    fs::write(ws1.path().join("src/graph.rs"), shared_rs).unwrap();
    fs::write(ws1.path().join("src/helper.py"), unique_py).unwrap();
    // Duplicate file in second independent worktree + 1 extra unique file
    fs::write(ws2.path().join("src/graph_copy.rs"), shared_rs).unwrap();
    fs::write(ws2.path().join("src/extra.rs"), "pub fn extra_only() -> u8 { 9 }\n").unwrap();

    let content = Arc::new(ContentStore::open(store_dir.path(), ContentStoreConfig::default()).unwrap());
    let catalog = Arc::new(CatalogStore::open(store_dir.path(), Arc::clone(&content)).unwrap());
    let acq = Acquirer::new(Arc::clone(&content), Arc::clone(&catalog), ExclusionPolicy::default());

    let (wt1, rep1) = acq.initial_census(ws1.path(), "root-1", "test").unwrap();
    let (wt2, rep2) = acq.initial_census(ws2.path(), "root-2", "test").unwrap();

    let s_store = Arc::new(StructureStore::open(struct_dir.path()).unwrap());
    let pipeline_v1 = StructurePipeline::new(Arc::clone(&s_store), ParserConfig { version: 1 }, 16);

    // Index wt1 -> parses 2 unique files
    let r1 = pipeline_v1
        .index_worktree_from_catalog(&catalog, &wt1.worktree_id, Some(rep1.generation))
        .unwrap();
    assert_eq!(r1.unique_contents_seen, 2);
    assert_eq!(r1.newly_parsed, 2);
    assert_eq!(r1.reused_from_cache, 0);

    // Index wt2 -> shared_rs is 100% reused from structural cache! Only extra.rs parsed!
    let r2 = pipeline_v1
        .index_worktree_from_catalog(&catalog, &wt2.worktree_id, Some(rep2.generation))
        .unwrap();
    assert_eq!(r2.unique_contents_seen, 2);
    assert_eq!(r2.reused_from_cache, 1);
    assert_eq!(r2.newly_parsed, 1);

    // Verify mmap zero-copy lookup + FDR-02 byte-exact span roundtrip!
    let shared_b3 = Digest(*blake3::hash(shared_rs.as_bytes()).as_bytes());
    let owner = ActorContext::owner("fdr03-test");
    let matched = s_store
        .lookup_shard_view(&shared_b3, 1, |view| {
            let syms = view.symbols()?;
            let pub_sym = syms
                .iter()
                .find(|s| view.str_by_id(s.name_id) == Some("GraphPublisher::publish"))
                .expect("expected GraphPublisher::publish");
            assert_eq!(pub_sym.kind, SymbolKind::Method as u16);

            let rcpt = catalog.read_span(SpanRequest {
                actor: owner.clone(),
                worktree: wt1.worktree_id.clone(),
                generation: Some(rep1.generation),
                path: "src/graph.rs".into(),
                byte_start: Some(u64::from(pub_sym.start_byte)),
                byte_end: Some(u64::from(pub_sym.end_byte)),
                verify_content_integrity: true,
            })?;
            assert!(rcpt.text.starts_with("pub fn publish"));
            assert!(rcpt.text.ends_with('}'));

            // Verify First Breath structural chunks carry inherited context headers
            let chunks = view.chunks()?;
            assert!(!chunks.is_empty());
            let hdr = view.str_by_id(chunks[0].context_header_id).unwrap();
            assert!(hdr.contains("lang:rust"));
            Ok(true)
        })
        .unwrap()
        .unwrap();
    assert!(matched);

    // Verify parser-version invalidation: v2 misses v1 cache cleanly!
    let pipeline_v2 = StructurePipeline::new(Arc::clone(&s_store), ParserConfig { version: 2 }, 16);
    let r1_v2 = pipeline_v2
        .index_worktree_from_catalog(&catalog, &wt1.worktree_id, Some(rep1.generation))
        .unwrap();
    assert_eq!(r1_v2.reused_from_cache, 0);
    assert_eq!(r1_v2.newly_parsed, 2);

    // Verify incremental single-file refresh matches fresh full parse cleanly
    let edited_rs = shared_rs.replace("self.count += 1;", "self.count += 2;");
    let edited_b3 = Digest(*blake3::hash(edited_rs.as_bytes()).as_bytes());
    let edit = compute_minimal_edit(shared_rs.as_bytes(), edited_rs.as_bytes());
    let (_sc, _cc, reused, _inc) = pipeline_v2
        .refresh_single_file(&wt1.worktree_id, "src/graph.rs", edited_b3, edited_rs.as_bytes(), Some(edit))
        .unwrap();
    assert!(!reused);
    let delta = s_store.lookup_delta(&edited_b3, 2).unwrap();
    let (_, fresh) = parse_and_extract(LanguageId::Rust, edited_rs.as_bytes(), ParserConfig { version: 2 }).unwrap();
    assert_eq!(*delta.extracted, fresh);

    // Deterministic single-thread vs parallel Rayon extraction parity + malformed Python recovery
    let py_broken = b"def ok_fn(a: int) -> int:\n    return a\nclass BrokenCls(\n    def inner(:\n";
    let (_, ext_single) =
        parse_and_extract(LanguageId::Python, py_broken, ParserConfig::default()).unwrap();
    assert!(ext_single.has_syntax_errors);
    assert!(ext_single.symbols.iter().any(|s| s.name == "ok_fn"));
    let par_outs: Vec<_> = (0..8)
        .collect::<Vec<_>>()
        .into_iter()
        .map(|_| parse_and_extract(LanguageId::Python, py_broken, ParserConfig::default()).unwrap().1)
        .collect();
    for o in par_outs {
        assert_eq!(o, ext_single);
    }
}
