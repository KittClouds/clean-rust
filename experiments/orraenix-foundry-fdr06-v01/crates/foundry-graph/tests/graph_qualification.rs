use std::fs;
use std::path::Path;
use std::sync::Arc;

use foundry_acquisition::Acquirer;
use foundry_catalog::CatalogStore;
use foundry_content::{ContentStore, ContentStoreConfig};
use foundry_contract::{ActorContext, Digest, ExclusionPolicy, GenerationId, PrincipalTier, ScopePermission};
use foundry_graph::{
    ChangeImpactClass, ComputationalGraph, FDR06_CONSUMER_ID, GraphScratch, MappedGraphPack,
    ReactiveGraphEngine, TraversalCompleteness,
};
use foundry_resolution::{
    BuildProvenanceMap, CodeEdgeKind, ComputeEnvironmentKey, extract_file_resolution_unit,
    resolve_workspace_graph,
};
use foundry_syntax::{LanguageId, ParserConfig, parse_and_extract};

#[test]
fn real_cross_language_orraenix_library_drain_and_provenance_boundary() {
    let lib_root = Path::new(r"C:\code land\clean-rust\program-infrastructure\orraenix-library-v01");
    let drain_py = lib_root.join("drain.py");
    let main_rs = lib_root.join("src/main.rs");
    let outbox_rs = lib_root.join("src/outbox.rs");
    assert!(drain_py.is_file() && main_rs.is_file() && outbox_rs.is_file());

    let ws_tmp = tempfile::tempdir().unwrap();
    let store_dir = tempfile::tempdir().unwrap();
    fs::create_dir_all(ws_tmp.path().join("src")).unwrap();
    let drain_bytes = fs::read(&drain_py).unwrap();
    let main_bytes = fs::read(&main_rs).unwrap();
    let outbox_bytes = fs::read(&outbox_rs).unwrap();

    fs::write(ws_tmp.path().join("drain.py"), &drain_bytes).unwrap();
    fs::write(ws_tmp.path().join("src/main.rs"), &main_bytes).unwrap();
    fs::write(ws_tmp.path().join("src/outbox.rs"), &outbox_bytes).unwrap();

    let content = Arc::new(ContentStore::open(store_dir.path(), ContentStoreConfig::default()).unwrap());
    let catalog = Arc::new(CatalogStore::open(store_dir.path(), Arc::clone(&content)).unwrap());
    let acq = Acquirer::new(Arc::clone(&content), Arc::clone(&catalog), ExclusionPolicy::default());
    let (wt, _rep) = acq.initial_census(ws_tmp.path(), "lib-root", "first_party").unwrap();

    let env_d = ComputeEnvironmentKey::default().digest();
    let mut units = Vec::new();
    for (rel, lang, bytes) in [
        ("drain.py", LanguageId::Python, &drain_bytes),
        ("src/main.rs", LanguageId::Rust, &main_bytes),
        ("src/outbox.rs", LanguageId::Rust, &outbox_bytes),
    ] {
        let (_, ext) = parse_and_extract(lang, bytes, ParserConfig::default()).unwrap();
        let b3 = Digest(*blake3::hash(bytes).as_bytes());
        units.push(extract_file_resolution_unit(
            &wt.worktree_id,
            "orraenix-library-v01",
            rel,
            bytes,
            &ext,
            b3,
            env_d,
        ));
    }

    // 1. WITHOUT verified build provenance: Python -> executable -> Rust CLI must stay Candidate (unverified!)
    let g_unverified = ComputationalGraph::from_resolved(
        GenerationId(1),
        None,
        env_d,
        resolve_workspace_graph(&units, &BuildProvenanceMap::default()),
    );
    let owner = ActorContext::owner("fdr06");
    let tick_node = g_unverified.definition("tick", &owner, Some(&catalog))[0];
    let drain_node = g_unverified.definition("Session::drain", &owner, Some(&catalog))[0];
    let jobs_node = g_unverified.definition("jobs", &owner, Some(&catalog))[0];
    let mut scratch = GraphScratch::new();

    // Direct Python SQLite query (`drain.py::tick` -> `jobs`) IS observable in Python alone,
    let py_jobs_path = g_unverified.bounded_paths(
        tick_node,
        jobs_node,
        2,
        512,
        &[CodeEdgeKind::AccessesStore],
        false,
        &owner,
        Some(&catalog),
        &mut scratch,
    );
    assert_eq!(py_jobs_path.completeness, TraversalCompleteness::Complete);

    // Conservative query (`include_candidates: false`) refuses to cross unverified executable->source boundary to Rust `Session::drain`!
    let conservative_path = g_unverified.bounded_paths(
        tick_node,
        drain_node,
        6,
        512,
        &[],
        false,
        &owner,
        Some(&catalog),
        &mut scratch,
    );
    assert_ne!(
        conservative_path.completeness,
        TraversalCompleteness::Complete,
        "without build provenance conservative path must NOT claim resolved executable->source link"
    );

    // 2. WITH verified build provenance mapping `orraenix-workspace.exe` -> `orraenix-library-v01`:
    let mut prov = BuildProvenanceMap::default();
    prov.binary_to_crate
        .insert("orraenix-workspace.exe".into(), "orraenix-library-v01".into());
    let g_verified = ComputationalGraph::from_resolved(
        GenerationId(2),
        Some(GenerationId(1)),
        env_d,
        resolve_workspace_graph(&units, &prov),
    );
    assert!(g_verified.verify_seal());

    // Trace from `run` / `tick` -> `orraenix-workspace.exe` -> `main` (`drain`) -> `Session::drain` -> `jobs`!
    let tick_v = g_verified.definition("tick", &owner, Some(&catalog))[0];
    let drain_v = g_verified.definition("Session::drain", &owner, Some(&catalog))[0];
    let verified_path = g_verified.bounded_paths(
        tick_v,
        drain_v,
        6,
        512,
        &[],
        false,
        &owner,
        Some(&catalog),
        &mut scratch,
    );
    assert_eq!(verified_path.completeness, TraversalCompleteness::Complete);
    assert!(verified_path.node_names.iter().any(|s| s == "orraenix-workspace.exe"));
    assert!(verified_path.node_names.iter().any(|s| s == "Session::drain"));

    // Confirm `Session::drain` also accesses SQLite `jobs` table via AccessesStore edge & witness evidence resolves via FDR-02!
    let out_drain = g_verified.traverse(
        drain_v,
        false,
        1,
        128,
        &[CodeEdgeKind::AccessesStore],
        false,
        &owner,
        Some(&catalog),
        &mut scratch,
    );
    assert!(out_drain.neighbors.iter().any(|n| n.node_name == "jobs"));
    let jobs_edge_w = out_drain.neighbors[0].witness_id;
    let (_w, ev_text) = g_verified
        .resolve_witness_evidence(jobs_edge_w, &owner, &catalog)
        .unwrap()
        .unwrap();
    assert!(ev_text.to_ascii_lowercase().contains("jobs"));

    // Write & reload compact mmap GraphPack (`FDR06GRP`) cleanly
    let pack_path = store_dir.path().join("graph-g2.bin");
    let pack_bytes = g_verified.write_mmap_pack(&pack_path).unwrap();
    assert!(pack_bytes > 0);
    let mapped = MappedGraphPack::open(&pack_path).unwrap();
    assert_eq!(mapped.header.node_count as usize, g_verified.nodes.len());
    assert_eq!(mapped.header.edge_count as usize, g_verified.outgoing_edges.len());
}

#[test]
fn gap1_witness_uniqueness_gap3_env_isolation_acl_cycles_and_reactive_parity() {
    let ws1 = tempfile::tempdir().unwrap();
    let ws2 = tempfile::tempdir().unwrap();
    let store_dir = tempfile::tempdir().unwrap();
    fs::create_dir_all(ws1.path().join("src")).unwrap();
    fs::create_dir_all(ws2.path().join("src")).unwrap();

    let rs_a = concat!(
        "pub struct Worker;\n",
        "impl Worker {\n",
        "    pub fn step(&self) {}\n",
        "    pub fn run_thrice(&self) {\n",
        "        self.step();\n",
        "        self.step();\n",
        "        self.step();\n",
        "    }\n",
        "}\n",
        "pub fn cyc_a() { cyc_b(); }\n",
        "pub fn cyc_b() { cyc_a(); }\n",
    );
    let rs_b = "pub fn helper_b() -> u32 { 1 }\n";

    fs::write(ws1.path().join("src/worker.rs"), rs_a).unwrap();
    fs::write(ws2.path().join("src/helper.rs"), rs_b).unwrap();

    let content = Arc::new(ContentStore::open(store_dir.path(), ContentStoreConfig::default()).unwrap());
    let catalog = Arc::new(CatalogStore::open(store_dir.path(), Arc::clone(&content)).unwrap());
    let acq = Acquirer::new(Arc::clone(&content), Arc::clone(&catalog), ExclusionPolicy::default());
    let (wt1, rep1) = acq.initial_census(ws1.path(), "r1", "test").unwrap();
    let (wt2, rep2) = acq.initial_census(ws2.path(), "r2", "test").unwrap();

    let env1 = ComputeEnvironmentKey::default().digest();
    let mut env2_k = ComputeEnvironmentKey::default();
    env2_k.features.push("experimental".into());
    let env2 = env2_k.digest();
    assert_ne!(env1, env2);

    let extract = |wt: &foundry_contract::WorktreeId, rname: &str, rel: &str, bytes: &[u8], env: Digest| {
        let (_, ext) = parse_and_extract(LanguageId::Rust, bytes, ParserConfig::default()).unwrap();
        let b3 = Digest(*blake3::hash(bytes).as_bytes());
        extract_file_resolution_unit(wt, rname, rel, bytes, &ext, b3, env)
    };

    let u1 = extract(&wt1.worktree_id, "r1", "src/worker.rs", rs_a.as_bytes(), env1);
    let u2 = extract(&wt2.worktree_id, "r2", "src/helper.rs", rs_b.as_bytes(), env1);

    let mut engine = ReactiveGraphEngine::build_initial(
        env1,
        BuildProvenanceMap::default(),
        vec![u1, u2.clone()],
        rep2.generation,
        Some(&catalog),
    )
    .unwrap();
    let wm = catalog.get_consumer_watermark(FDR06_CONSUMER_ID).unwrap().unwrap();
    assert_eq!(wm.last_generation, rep2.generation);

    // Gap 1: 3 calls to `self.step()` inside `run_thrice` -> 3 distinct outgoing edges & 3 distinct byte witnesses!
    let owner = ActorContext::owner("fdr06");
    let run_thrice = engine.active_graph.definition("Worker::run_thrice", &owner, Some(&catalog))[0];
    let mut scratch = GraphScratch::new();
    let calls = engine.active_graph.traverse(
        run_thrice,
        false,
        1,
        64,
        &[CodeEdgeKind::Calls],
        false,
        &owner,
        Some(&catalog),
        &mut scratch,
    );
    assert_eq!(calls.neighbors.len(), 3);
    let w_starts: Vec<u32> = calls
        .neighbors
        .iter()
        .map(|n| engine.active_graph.witnesses[n.witness_id as usize].start_byte)
        .collect();
    assert!(w_starts[0] < w_starts[1] && w_starts[1] < w_starts[2]);

    // Cycles detection
    let ca = engine.active_graph.definition("cyc_a", &owner, Some(&catalog))[0];
    let cycles = engine.active_graph.detect_cycles(ca, 4, false, &owner, Some(&catalog));
    assert!(!cycles.is_empty());

    // Live ACL check: deny lab agent on r1 -> `run_thrice` and `cyc_a` return 0 authorized nodes!
    let lab = ActorContext {
        principal_id: "lab".into(),
        tier: PrincipalTier::LabAgent,
    };
    catalog
        .set_access_scope("lab", PrincipalTier::LabAgent, "r1", ScopePermission::Denied)
        .unwrap();
    assert!(engine.active_graph.definition("Worker::run_thrice", &lab, Some(&catalog)).is_empty());

    // Reactive incremental body edit vs full cold rebuild -> ZERO disagreements!
    let rs_a_edited = rs_a.replace("self.step();\n        self.step();\n        self.step();", "self.step();");
    let u1_edit = extract(&wt1.worktree_id, "r1", "src/worker.rs", rs_a_edited.as_bytes(), env1);
    let rec_body = engine
        .apply_file_update(&wt1.worktree_id, "src/worker.rs", Some(u1_edit.clone()), rep1.generation, Some(&catalog))
        .unwrap();
    assert_eq!(rec_body.impact_class, ChangeImpactClass::BodyChanged);

    let cold_graph = ComputationalGraph::from_resolved(
        rec_body.new_generation,
        None,
        env1,
        resolve_workspace_graph(&[u1_edit, u2], &BuildProvenanceMap::default()),
    );
    assert_eq!(engine.active_graph.seal, cold_graph.seal);
    assert_eq!(engine.active_graph.outgoing_edges, cold_graph.outgoing_edges);

    // Delete file test
    let rec_del = engine
        .apply_file_update(&wt2.worktree_id, "src/helper.rs", None, rep2.generation, Some(&catalog))
        .unwrap();
    assert_eq!(rec_del.impact_class, ChangeImpactClass::FileDeleted);
    assert!(engine.active_graph.definition("helper_b", &owner, Some(&catalog)).is_empty());
}
