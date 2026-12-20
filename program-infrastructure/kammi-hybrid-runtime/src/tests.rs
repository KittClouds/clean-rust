use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use kammi_link_library::LabLibrary;
use tempfile::TempDir;

use crate::corpus::{
    build_snapshot_from_candidates, sha256_hex, split_sections_ast, CandidateSourceFile,
};
use crate::embed_lifecycle::{
    build_reuse_pool_for_synthetic_test, compute_embed_reuse_key, normalize_unit_vec,
    EmbeddingContract,
};
use crate::eval_metrics::measure_fidelity;
use crate::generation::GenerationStore;
use crate::policy::{AccessPolicy, EligibilityCategory, RevocationList};
use crate::retrieval::{retrieve_packet, ExecutionMode, RetrievalBackend};

fn dummy_contract() -> EmbeddingContract {
    EmbeddingContract {
        model_id: "gemma300_q4".into(),
        family_label: "embeddinggemma-300m".into(),
        model_identity: "test-gemma-id-v1".into(),
        model_onnx_sha256: "sha256:aaa".into(),
        tokenizer_sha256: "sha256:bbb".into(),
        scheduler_contract: "PadFree".into(),
        query_prefix: "task: search result | query: ".into(),
        doc_prefix: "title: none | text: ".into(),
        pooling_contract: "mean_l2_unit_f64".into(),
        normalization_contract: "l2_unit_f64".into(),
        chunker_contract: "ast_heading_stack_v1".into(),
        ort_version: "onnxruntime-1.30.0".into(),
        dims: 64,
    }
}

fn basis_vec(dim: usize, seed: usize) -> Vec<f32> {
    let mut v = vec![0.01_f32; dim];
    v[seed % dim] = 1.0;
    v[(seed * 7 + 3) % dim] += 0.5;
    normalize_unit_vec(&v)
}

#[test]
fn test_read_only_library_interface_smoke() {
    let lib = LabLibrary::open_in_memory(vec![], None).expect("open_in_memory");
    let (count, bytes) = lib.stats().expect("stats");
    assert_eq!(count, 0);
    assert_eq!(bytes, 0);
}

#[test]
fn test_access_policy_blocks_security_sealed_and_consumed_panels() {
    let repo_dir = TempDir::new().unwrap();
    let doc_dir = repo_dir.path().join("docs");
    std::fs::create_dir_all(&doc_dir).unwrap();
    let ok_file = doc_dir.join("spec.md");
    std::fs::write(&ok_file, "# Spec\n\nSafe text.").unwrap();
    let rev = RevocationList::default();
    let pol = AccessPolicy::default();

    // 1. Custody / secret blocked
    let (c1, _) = pol.classify_library_row(
        "docs",
        "secrets/worker.token",
        ok_file.to_str().unwrap(),
        "secrets",
        "txt",
        100,
        "DEV_OPEN",
        repo_dir.path(),
        &rev,
        "art_1",
        "deadbeef",
    );
    assert_eq!(c1, EligibilityCategory::ExclSecurityAndAuthority);

    // 2. Non-DEV_OPEN blocked
    let (c2, _) = pol.classify_library_row(
        "docs",
        "docs/spec.md",
        ok_file.to_str().unwrap(),
        "docs",
        "md",
        100,
        "RESTRICTED",
        repo_dir.path(),
        &rev,
        "art_2",
        "deadbeef",
    );
    assert_eq!(c2, EligibilityCategory::ExclSecurityAndAuthority);

    // 3. Sealed / consumed panels (128-jev, BEIR, WTNS, E012, Stage-B) blocked
    for (camp, rel) in [
        ("jev-l1-stage-b", "experiments/jev-l1/panel.md"),
        ("wtns-008", "experiments/wtns-008/eval.md"),
        ("e012-cell", "experiments/e012/report.md"),
        ("beir-scidocs", "experiments/beir/qrels.md"),
    ] {
        let (c, _) = pol.classify_library_row(
            "experiments",
            rel,
            ok_file.to_str().unwrap(),
            camp,
            "md",
            500,
            "DEV_OPEN",
            repo_dir.path(),
            &rev,
            "art_x",
            "deadbeef",
        );
        assert_eq!(
            c,
            EligibilityCategory::ExclProtectedAndConsumedEval,
            "Expected exclusion for {camp} / {rel}"
        );
    }

    // 4. Raw telemetry .csv excluded from semantic index (kept for FTS5)
    let (c4, _) = pol.classify_library_row(
        "experiments",
        "experiments/metrics/table.csv",
        ok_file.to_str().unwrap(),
        "metrics",
        "csv",
        500,
        "DEV_OPEN",
        repo_dir.path(),
        &rev,
        "art_4",
        "deadbeef",
    );
    assert_eq!(c4, EligibilityCategory::ExclUnsupportedFormatTelemetry);

    // 5. Authorized markdown admitted
    let (c5, _) = pol.classify_library_row(
        "docs",
        "docs/spec.md",
        ok_file.to_str().unwrap(),
        "docs",
        "md",
        100,
        "DEV_OPEN",
        repo_dir.path(),
        &rev,
        "art_5",
        "deadbeef",
    );
    assert_eq!(c5, EligibilityCategory::AuthorizedNarrative);
}

#[test]
fn test_ast_heading_stack_and_dedup_aliases() {
    let md = b"# Root\n\nIntro paragraph.\n\n## Child A\n\n### Leaf 1\n\nLeaf body.\n\n## Child B\n\nReset to h2 after h3.\n";
    let secs = split_sections_ast(md, "fallback");
    assert_eq!(secs.len(), 4);
    for s in &secs {
        if let Some(pi) = s.parent_sec_idx {
            assert!(
                secs[pi].heading_level < s.heading_level,
                "Parent level {} must be strictly < child level {}",
                secs[pi].heading_level,
                s.heading_level
            );
        }
    }
    assert_eq!(secs[3].heading, "Child B");
    assert_eq!(secs[3].parent_sec_idx, Some(0));

    let pol = AccessPolicy::default();
    let sha = sha256_hex(md);
    let cands = vec![
        CandidateSourceFile {
            artifact_id: Some("art_a".into()),
            source_priority: 0,
            source_uri: "docs/a.md".into(),
            abs_path: PathBuf::from("docs/a.md"),
            category: "lib_narrative_md_txt".into(),
            campaign: "docs".into(),
            title: "Doc A".into(),
            raw_bytes: md.to_vec(),
            source_sha256: sha.clone(),
            namespace: "campaign:docs".into(),
            authority_status: "verified_doc".into(),
            exposure_status: "DEV_OPEN".into(),
        },
        CandidateSourceFile {
            artifact_id: Some("art_b".into()),
            source_priority: 2,
            source_uri: "experiments/dup/a.md".into(),
            abs_path: PathBuf::from("experiments/dup/a.md"),
            category: "lib_narrative_md_txt".into(),
            campaign: "dup".into(),
            title: "Doc A Dup".into(),
            raw_bytes: md.to_vec(),
            source_sha256: sha,
            namespace: "campaign:dup".into(),
            authority_status: "verified_doc".into(),
            exposure_status: "DEV_OPEN".into(),
        },
    ];
    let (snap, _excl) =
        build_snapshot_from_candidates(cands, vec![], BTreeMap::new(), BTreeMap::new(), 2, &pol)
            .unwrap();
    assert_eq!(snap.documents.len(), 1);
    assert_eq!(snap.dedup_alias_count, 1);
    assert_eq!(snap.documents[0].alias_uris, vec!["experiments/dup/a.md"]);
    assert_eq!(snap.ast_hierarchy_violations, 0);
}

#[test]
fn test_incremental_reuse_interrupted_build_rollback_and_revocation() {
    let tmp = TempDir::new().unwrap();
    let store = GenerationStore::new(tmp.path());
    let pol = AccessPolicy::default();
    let contract = dummy_contract();

    let mk_cand = |aid: &str, uri: &str, text: &str| CandidateSourceFile {
        artifact_id: Some(aid.into()),
        source_priority: 0,
        source_uri: uri.into(),
        abs_path: PathBuf::from(uri),
        category: "lib_narrative_md_txt".into(),
        campaign: "docs".into(),
        title: uri.into(),
        raw_bytes: text.as_bytes().to_vec(),
        source_sha256: sha256_hex(text.as_bytes()),
        namespace: "campaign:docs".into(),
        authority_status: "verified_doc".into(),
        exposure_status: "DEV_OPEN".into(),
    };

    let t1 = "# Alpha\n\nAlpha protocol invariant K9 enforces zero custody leakage.";
    let t2 = "# Beta\n\nBeta retrieval index stores TurboQuant codes cleanly.";
    let t3 = "# Gamma\n\nGamma document destined for later deletion.";
    let (snap1, excl1) = build_snapshot_from_candidates(
        vec![
            mk_cand("art_1", "docs/alpha.md", t1),
            mk_cand("art_2", "docs/beta.md", t2),
            mk_cand("art_3", "docs/gamma.md", t3),
        ],
        vec![],
        BTreeMap::new(),
        BTreeMap::new(),
        3,
        &pol,
    )
    .unwrap();

    // Verify contract change invalidates embed_reuse_key even with identical span text
    let mut changed_contract = contract.clone();
    changed_contract.query_prefix = "different prefix: ".into();
    assert_ne!(
        compute_embed_reuse_key(&contract, t1),
        compute_embed_reuse_key(&changed_contract, t1)
    );

    let mut pairs: Vec<(&str, Vec<f32>)> = snap1
        .spans
        .iter()
        .enumerate()
        .map(|(i, s)| (s.text.as_str(), basis_vec(contract.dims, i + 1)))
        .collect();
    let t2_mod = "# Beta v2\n\nBeta revision two modified body text.";
    let t4_new = "# Delta\n\nDelta newly added subsystem spec.";
    let v_t2_mod = basis_vec(contract.dims, 21);
    let v_t4 = basis_vec(contract.dims, 22);
    pairs.push((t2_mod, v_t2_mod));
    pairs.push((t4_new, v_t4));
    let pool1 = build_reuse_pool_for_synthetic_test(&contract, &pairs);

    // Publish Gen 1
    let m1 = store
        .build_and_publish_generation("gen-001", &snap1, &excl1, &contract, None, 0.0, &pool1, false)
        .unwrap();
    assert_eq!(m1.span_count, 3);
    assert_eq!(store.read_current_pointer().unwrap().unwrap().generation_id, "gen-001");

    // Load reuse pool strictly from Gen 1 manifest + verified .phxe1 + add t2_mod/t4_new
    let mut pool2 = build_reuse_pool_for_synthetic_test(&contract, &[(t2_mod, basis_vec(contract.dims, 21)), (t4_new, basis_vec(contract.dims, 22))]);
    let loaded_from_g1 = pool2
        .insert_from_verified_generation(
            &store.generations_dir().join("gen-001"),
            &contract,
            "gemma300_q4.spans.phxe1",
            None,
        )
        .unwrap();
    assert_eq!(loaded_from_g1, 3);

    // Gen 2: keep t1 unchanged (reused!), modify t2 -> t2_mod, delete t3, add t4_new
    let (snap2, excl2) = build_snapshot_from_candidates(
        vec![
            mk_cand("art_1", "docs/alpha.md", t1),
            mk_cand("art_2", "docs/beta.md", t2_mod),
            mk_cand("art_4", "docs/delta.md", t4_new),
        ],
        vec![],
        BTreeMap::new(),
        BTreeMap::new(),
        3,
        &pol,
    )
    .unwrap();
    let m2 = store
        .build_and_publish_generation("gen-002", &snap2, &excl2, &contract, None, 0.0, &pool2, false)
        .unwrap();
    assert_eq!(m2.span_count, 3);
    assert_eq!(store.read_current_pointer().unwrap().unwrap().generation_id, "gen-002");
    assert_eq!(store.read_previous_pointer().unwrap().unwrap().generation_id, "gen-001");

    // Simulate interrupted Gen 3 -> must fail cleanly AND leave CURRENT == gen-002
    let intr = store.build_and_publish_generation(
        "gen-003-broken",
        &snap2,
        &excl2,
        &contract,
        None,
        0.0,
        &pool2,
        true,
    );
    assert!(intr.is_err());
    assert_eq!(store.read_current_pointer().unwrap().unwrap().generation_id, "gen-002");
    assert!(!store.generations_dir().join("gen-003-broken").exists());

    // Rollback Gen 2 -> Gen 1
    let rb = store.rollback_to_previous().unwrap();
    assert_eq!(rb.generation_id, "gen-001");
    let g_cur = store.open_current().unwrap();
    assert_eq!(g_cur.manifest.generation_id, "gen-001");

    // Query before revocation returns art_1
    let qv = basis_vec(contract.dims, 1);
    let mut rev = RevocationList::default();
    let pkt_before = retrieve_packet(
        &g_cur,
        RetrievalBackend::HybridRrf3WayExact,
        ExecutionMode::Concurrent,
        "Alpha protocol invariant K9",
        None,
        Some(&qv),
        &pol,
        &rev,
    )
    .unwrap();
    assert!(pkt_before.packed_evidence.iter().any(|h| h.artifact_id.as_deref() == Some("art_1")));

    // Security revocation applied AFTER rollback to older Gen 1 -> art_1 is blocked at read time!
    rev.revoked_artifact_ids.insert("art_1".into());
    let pkt_after = retrieve_packet(
        &g_cur,
        RetrievalBackend::HybridRrf3WayTq4Rerank64,
        ExecutionMode::Sequential,
        "Alpha protocol invariant K9",
        None,
        Some(&qv),
        &pol,
        &rev,
    )
    .unwrap();
    assert!(!pkt_after.packed_evidence.iter().any(|h| h.artifact_id.as_deref() == Some("art_1")));
    assert!(pkt_after.redacted_by_policy_count >= 1);

    // Check top-10 & pool-24 fidelity metric consistency
    let mut m_ex = BTreeMap::new();
    let mut m_tq = BTreeMap::new();
    m_ex.insert("q1".into(), pkt_before.clone());
    m_tq.insert(
        "q1".into(),
        retrieve_packet(
            &g_cur,
            RetrievalBackend::HybridRrf3WayTq4Rerank64,
            ExecutionMode::Sequential,
            "Alpha protocol invariant K9",
            None,
            Some(&qv),
            &pol,
            &RevocationList::default(),
        )
        .unwrap(),
    );
    let fid = measure_fidelity(&m_tq, &m_ex, "exact", 24);
    assert!(fid.exact_overlap_rate > 0.9);
    let _ = Path::new("");
}

#[test]
fn test_b2_binary_persistence_revision_v2_containment_and_lazy_service() {
    use crate::corpus::normalize_revision_stem_v2;
    use crate::eval_metrics::check_packet_containment;
    use crate::generation::RUNTIME_VERSION;
    use crate::service::{HybridSearchRequest, LazyHybridRuntime};

    let _ = RUNTIME_VERSION;
    // 1. Verify v2 revision stem normalizer handles dotted -v1.1 / -v1.3 cleanly
    let (g1, o1) = normalize_revision_stem_v2("bonsai-05-osg", "experiments/bonsai-05-osg/01-SCIENTIFIC-QUESTION-AND-HYPOTHESES.md");
    let (g2, o2) = normalize_revision_stem_v2("bonsai-05-osg", "experiments/bonsai-05-osg/01-SCIENTIFIC-QUESTION-AND-HYPOTHESES-v1.1.md");
    assert_eq!(g1, g2);
    assert_eq!(o1, None);
    assert_eq!(o2, Some(101));

    // 2. Verify binary persistence flags & containment on synthetic store
    let tmp = TempDir::new().unwrap();
    let store_dir = tmp.path().join("store");
    let contract = dummy_contract();
    let pol = AccessPolicy::default();
    let c1 = CandidateSourceFile {
        artifact_id: Some("art_b2_1".into()),
        source_priority: 0,
        source_uri: "docs/b2/alpha.md".into(),
        abs_path: tmp.path().join("alpha.md"),
        category: "lib_narrative_md_txt".into(),
        campaign: "b2".into(),
        title: "B2 Alpha".into(),
        raw_bytes: b"# B2\n\nAlpha protocol invariant K9 verified under Stage B2.".to_vec(),
        source_sha256: sha256_hex(b"b2_1"),
        namespace: "campaign:docs".into(),
        authority_status: "verified_doc".into(),
        exposure_status: "DEV_OPEN".into(),
    };
    let (snap, excl) = build_snapshot_from_candidates(
        vec![c1],
        Vec::new(),
        BTreeMap::new(),
        BTreeMap::new(),
        1,
        &pol,
    )
    .unwrap();
    let pair_storage: Vec<(&str, Vec<f32>)> = snap
        .spans
        .iter()
        .map(|sp| (sp.text.as_str(), basis_vec(contract.dims, sp.numeric_id as usize)))
        .collect();
    let pool = build_reuse_pool_for_synthetic_test(&contract, &pair_storage);
    let store = GenerationStore::new(&store_dir);
    let m = store
        .build_and_publish_generation("gen-b2-test", &snap, &excl, &contract, None, 0.0, &pool, false)
        .unwrap();
    assert!(m.file_hashes.contains_key("corpus_spans.phxsp"));
    assert!(m.file_hashes.contains_key("qps_feed.phxqps"));
    assert!(m.file_hashes.contains_key("wild02_graph.phxw2"));

    let loaded = store.open_current().unwrap();
    assert!(loaded.open_timings.used_binary_persistence);
    let pkt = retrieve_packet(
        &loaded,
        RetrievalBackend::HybridRrf3WayTq4Rerank64,
        ExecutionMode::Concurrent,
        "Alpha protocol invariant K9",
        None,
        Some(&basis_vec(contract.dims, 1)),
        &pol,
        &RevocationList::default(),
    )
    .unwrap();
    let (ok, _, _, _) = check_packet_containment(&pkt);
    assert!(ok, "Expected per-invocation containment check to pass");

    // 3. Disabled LazyHybridRuntime never loads and returns explicit HYBRID_RUNTIME_DISABLED
    let svc_off = LazyHybridRuntime::new(
        false,
        store_dir.clone(),
        tmp.path().join("missing.sqlite"),
        tmp.path().join("off.jsonl"),
        tmp.path().join("missing-model"),
    );
    assert!(!svc_off.is_enabled());
    assert!(!svc_off.is_loaded());
    let off_out = svc_off.search(&HybridSearchRequest {
        query: "Alpha protocol".into(),
        limit: 5,
        backend: "hybrid_rrf_3way_tq4_rerank64".into(),
        packing_mode: "revised".into(),
        fallback_fts5: false,
        shadow_verify: false,
    });
    assert_eq!(off_out.status, "HYBRID_RUNTIME_DISABLED");
    assert!(!off_out.hybrid_active);
    assert_eq!(off_out.actual_backend_used, "none");
    assert!(!svc_off.is_loaded());
    assert!(!tmp.path().join("off.jsonl").exists());
}

#[test]
fn test_b3_revision_identity_and_witness_packing() {
    use crate::b3_intelligence::{
        apply_b3_revision_repair, pack_evidence_witness_aware, parse_revision_identity_b3,
    };

    // 1. Directory scoping separates identical stems across different directories (no cross-dir merges)
    let a = parse_revision_identity_b3("experiments/exp-a/RESULTS.md", None);
    let b = parse_revision_identity_b3("experiments/exp-b/RESULTS.md", None);
    assert_ne!(a.revision_group_id, b.revision_group_id);

    // 2. Day 07 early/late temporal pair recovered and ordered early < late
    let d_early = parse_revision_identity_b3("docs/DAY-07-RESEARCH-STATE-2026-09-26-EARLY.md", None);
    let d_late = parse_revision_identity_b3("docs/DAY-07-RESEARCH-STATE-2026-09-26-LATE.md", None);
    assert_eq!(d_early.revision_group_id, d_late.revision_group_id);
    assert!(d_early.revision_ordinal < d_late.revision_ordinal);

    // 3. Dotted-version families preserved cleanly (bonsai-05-osg style)
    let v1 = parse_revision_identity_b3("experiments/bonsai-05-osg/01-QUESTION-v1.md", None);
    let v11 = parse_revision_identity_b3("experiments/bonsai-05-osg/01-QUESTION-v1.1.md", None);
    assert_eq!(v1.revision_group_id, v11.revision_group_id);
    assert!(v1.revision_ordinal < v11.revision_ordinal);

    // 4. Date+version priority: 20261112 < v2 (no date) when normalized -> WAIT let's check both
    let h_date = parse_revision_identity_b3("docs/handoff-20261112.md", None);
    let h_v2 = parse_revision_identity_b3("docs/handoff-20261113-v2.md", None);
    let h_v3 = parse_revision_identity_b3("docs/handoff-20261113-v3.md", None);
    assert_eq!(h_date.revision_group_id, h_v2.revision_group_id);
    assert!(h_date.revision_ordinal < h_v2.revision_ordinal && h_v2.revision_ordinal < h_v3.revision_ordinal);

    // 5. Conflict detection on tied same-dir family and precision/recall = 1.0 on synthetic repair
    let tmp = TempDir::new().unwrap();
    let pol = AccessPolicy::default();
    let mk = |uri: &str, txt: &str| CandidateSourceFile {
        artifact_id: Some(format!("art_{}", sha256_hex(uri.as_bytes()))),
        source_priority: 0,
        source_uri: uri.into(),
        abs_path: tmp.path().join("x.md"),
        category: "lib_narrative_md_txt".into(),
        campaign: "b3".into(),
        title: uri.into(),
        raw_bytes: txt.as_bytes().to_vec(),
        source_sha256: sha256_hex(txt.as_bytes()),
        namespace: "campaign:docs".into(),
        authority_status: "verified_doc".into(),
        exposure_status: "DEV_OPEN".into(),
    };
    let (snap, _) = build_snapshot_from_candidates(
        vec![
            mk("docs/a/RESULTS.md", "A result"),
            mk("docs/b/RESULTS.md", "B result"),
            mk("docs/DAY-07-RESEARCH-STATE-2026-09-26-EARLY.md", "Day 07 early"),
            mk("docs/DAY-07-RESEARCH-STATE-2026-09-26-LATE.md", "Day 07 late"),
        ],
        Vec::new(),
        BTreeMap::new(),
        BTreeMap::new(),
        1,
        &pol,
    )
    .unwrap();
    let (_repaired, audit) = apply_b3_revision_repair(&snap, &BTreeMap::new());
    assert_eq!(audit.cross_directory_false_merges, 0);
    assert!(audit.recovered_day07_early_late_pair);
    assert!((audit.family_membership_precision - 1.0).abs() < 1e-6);
    assert!((audit.family_membership_recall - 1.0).abs() < 1e-6);

    let (snap_conflict, _) = build_snapshot_from_candidates(
        vec![
            mk("docs/conflict-note-r1.md", "Revision 1 variant A"),
            mk("docs/conflict-note-v1.md", "Revision 1 variant B (same ordinal tie)"),
        ],
        Vec::new(),
        BTreeMap::new(),
        BTreeMap::new(),
        1,
        &pol,
    )
    .unwrap();
    let (_rep_c, audit_c) = apply_b3_revision_repair(&snap_conflict, &BTreeMap::new());
    assert_eq!(audit_c.conflicting_families.len(), 1);

    // 6. Witness-aware packing covers distinct query clauses rather than redundant duplicate spans
    let pkt_stub = |nid: u64, doc: &str, sc: f64, txt: &str| crate::retrieval::EvidenceSpanHit {
        rank: nid as usize,
        numeric_id: nid,
        artifact_id: None,
        doc_id: doc.into(),
        span_id: format!("span:{nid}"),
        source_uri: format!("docs/{doc}.md"),
        heading_path: doc.into(),
        start_byte: 0,
        end_byte: txt.len(),
        source_sha256: "0".into(),
        content_sha256: "0".into(),
        revision_group_id: None,
        temporal_status: "active".into(),
        final_score: sc,
        estimated_tokens: 18,
        admitted_in_budget: false,
        provenance_classification: "authorized_corpus_span".into(),
        authoritative_claim_status: "non_promoted_retrieval_evidence".into(),
        channel_traces: Vec::new(),
        text: txt.into(),
    };
    let pool = vec![
        pkt_stub(1, "alpha", 1.0, "Alpha benchmark reports latency 12ms in module alpha."),
        pkt_stub(2, "alpha", 0.99, "Alpha benchmark summary repeats latency 12ms in module alpha."),
        pkt_stub(3, "beta", 0.85, "Beta security gate enforces fail-closed revocation check."),
    ];
    let (packed, _) = pack_evidence_witness_aware(
        "Compare Alpha benchmark latency and Beta security gate revocation",
        &pool,
        40,
    );
    let ids: Vec<u64> = packed.iter().map(|h| h.numeric_id).collect();
    assert!(ids.contains(&1) && ids.contains(&3), "Expected clause-diverse packing {ids:?}");
}

#[test]
fn test_p3_i5_boundaries_explicit_version_and_pack_dedup() {
    use crate::b3_intelligence::{classify_temporal_mode, parse_revision_identity_b3};
    use crate::p3_convergence::{
        adjudicate_packet_p3, build_i5_compact_snapshot, extract_explicit_version_constraints,
        measure_boundary_cleanliness, pack_evidence_p3, revision_multiplier_p3,
    };
    use std::collections::HashSet;

    let tmp = TempDir::new().unwrap();
    let docs_dir = tmp.path().join("docs");
    std::fs::create_dir_all(&docs_dir).unwrap();
    let sample_v04 = "# Title Section v04\n\nFirst sentence explains initialization invariants clearly under v04. Second sentence adds detailed calibration threshold metrics across twenty developmental benchmarks. Third sentence documents storage limits cleanly.\n\n## Second Section\n\nAnother distinct section sentence tests that AST-constrained splitting never crosses heading boundaries even when small.\n";
    let sample_v05 = "# Title Section v05\n\nFirst sentence explains initialization invariants clearly under v05. Second sentence adds updated calibration threshold metrics for the v05 release.\n\n## Second Section\n\nAnother distinct section sentence in v05 confirms AST boundaries stay intact.\n";
    std::fs::write(docs_dir.join("ENG-v04.md"), sample_v04).unwrap();
    std::fs::write(docs_dir.join("ENG-v05.md"), sample_v05).unwrap();

    let pol = AccessPolicy::default();
    let (mut snap, _) = build_snapshot_from_candidates(
        vec![
            CandidateSourceFile {
                artifact_id: Some("art_v04".into()),
                source_priority: 0,
                source_uri: "docs/ENG-v04.md".into(),
                abs_path: docs_dir.join("ENG-v04.md"),
                category: "lib_narrative_md_txt".into(),
                campaign: "docs".into(),
                title: "ENG v04".into(),
                raw_bytes: sample_v04.as_bytes().to_vec(),
                source_sha256: sha256_hex(sample_v04.as_bytes()),
                namespace: "campaign:docs".into(),
                authority_status: "verified_doc".into(),
                exposure_status: "DEV_OPEN".into(),
            },
            CandidateSourceFile {
                artifact_id: Some("art_v05".into()),
                source_priority: 0,
                source_uri: "docs/ENG-v05.md".into(),
                abs_path: docs_dir.join("ENG-v05.md"),
                category: "lib_narrative_md_txt".into(),
                campaign: "docs".into(),
                title: "ENG v05".into(),
                raw_bytes: sample_v05.as_bytes().to_vec(),
                source_sha256: sha256_hex(sample_v05.as_bytes()),
                namespace: "campaign:docs".into(),
                authority_status: "verified_doc".into(),
                exposure_status: "DEV_OPEN".into(),
            },
        ],
        Vec::new(),
        BTreeMap::new(),
        BTreeMap::new(),
        1,
        &pol,
    )
    .unwrap();
    let (repaired, _) = crate::b3_intelligence::apply_b3_revision_repair(&snap, &BTreeMap::new());
    snap = repaired;

    let (i5_snap, links, raw_texts) = build_i5_compact_snapshot(&snap, tmp.path()).unwrap();
    assert!(!i5_snap.spans.is_empty());
    assert_eq!(i5_snap.spans.len(), links.len());
    let clean = measure_boundary_cleanliness("I5_test", &i5_snap.spans, &raw_texts);
    assert_eq!(clean.cross_heading_splits, 0);
    assert_eq!(clean.mid_sentence_splits, 0);
    assert!(clean.overlap_duplication_ratio < 1e-9);

    // Explicit version constraint rejects wrong sibling (v05) when v04 is requested
    let q = "Under ENG-v04 specifically, what calibration metric was fixed?";
    let mode = classify_temporal_mode(q, Some("explicit_version"), None);
    let cons = extract_explicit_version_constraints(q);
    let mut fams = HashSet::new();
    fams.insert("docs::eng".into());
    let sp04 = i5_snap.spans.iter().find(|s| s.source_uri.contains("v04")).unwrap();
    let sp05 = i5_snap.spans.iter().find(|s| s.source_uri.contains("v05")).unwrap();
    let (m04, _) = revision_multiplier_p3(sp04, &parse_revision_identity_b3(&sp04.source_uri, None), None, &mode, &cons, &fams);
    let (m05, _) = revision_multiplier_p3(sp05, &parse_revision_identity_b3(&sp05.source_uri, None), None, &mode, &cons, &fams);
    assert!(m04 > 1.5 && m05 < 0.3, "Expected v04 boosted ({m04}) and sibling v05 suppressed ({m05})");

    // Source byte-range dedup prevents overlapping hits from consuming budget twice
    let mk_hit = |nid: u64, sb: usize, eb: usize, sc: f64, txt: &str| crate::retrieval::EvidenceSpanHit {
        rank: nid as usize,
        numeric_id: nid,
        artifact_id: None,
        doc_id: "doc1".into(),
        span_id: format!("span:{nid}"),
        source_uri: "docs/a.md".into(),
        heading_path: "A".into(),
        start_byte: sb,
        end_byte: eb,
        source_sha256: "0".into(),
        content_sha256: "0".into(),
        revision_group_id: None,
        temporal_status: "active".into(),
        final_score: sc,
        estimated_tokens: 20,
        admitted_in_budget: false,
        provenance_classification: "authorized_corpus_span".into(),
        authoritative_claim_status: "non_promoted_retrieval_evidence".into(),
        channel_traces: Vec::new(),
        text: txt.into(),
    };
    let dup_pool = vec![
        mk_hit(1, 0, 100, 1.0, "Alpha clause metric one value 42."),
        mk_hit(2, 10, 110, 0.9, "Alpha clause metric one value 42 repeated."),
        mk_hit(3, 120, 220, 0.8, "Beta clause second verification passed."),
    ];
    let (pk, _) = pack_evidence_p3("Compare Alpha clause metric and Beta clause verification", &dup_pool, 1500);
    let pk_ids: Vec<u64> = pk.iter().map(|h| h.numeric_id).collect();
    assert_eq!(pk_ids, vec![1, 3]);

    // Subject-conditioned adjudicator does NOT trigger defeater on unrelated high-contradiction decoy
    let off_topic_decoy = vec![mk_hit(9, 0, 50, 0.5, "Unrelated topic X was retired in 2020.")];
    let adj = adjudicate_packet_p3("What did BANK-06 v1.3 report on DEFECT-02?", &off_topic_decoy, &[(0.02, 0.95)]);
    assert!(!adj.defeater_flagged);
    assert!(!adj.predicted_sufficient);
}

#[test]
fn test_p4_comparative_preservation_and_fast_packing_parity() {
    use crate::b3_intelligence::{classify_temporal_mode, parse_revision_identity_b3};
    use crate::p3_convergence::{extract_explicit_version_constraints, serialized_token_cost};
    use crate::p4_readiness::{
        extract_comparative_spec, infer_requested_revision_families_p4, pack_evidence_p4,
        revision_multiplier_p4, serialized_token_cost_fast,
    };
    use std::collections::HashSet;

    // 1. Exact serialized token cost parity across edge cases (zero `format!` allocation)
    for (hp, tx) in [
        ("", "short body"),
        ("Root", "Word one two three."),
        (" Doc Title > Section ", " Trailing and leading spaces "),
        ("Title > Sub > Leaf", "Longer unicode check αβγ δ ΔH_real 1234567890"),
    ] {
        assert_eq!(
            serialized_token_cost_fast(hp, tx),
            serialized_token_cost(hp, tx),
            "Mismatch for ({hp:?}, {tx:?})"
        );
    }

    // 2. Comparative revision preservation (original/unversioned + named v1.3)
    let tmp = TempDir::new().unwrap();
    let pol = AccessPolicy::default();
    let mk_doc = |aid: &str, uri: &str, text: &str| CandidateSourceFile {
        artifact_id: Some(aid.into()),
        source_priority: 0,
        source_uri: uri.into(),
        abs_path: tmp.path().join("d.md"),
        category: "lib_narrative_md_txt".into(),
        campaign: "b6".into(),
        title: uri.into(),
        raw_bytes: text.as_bytes().to_vec(),
        source_sha256: sha256_hex(text.as_bytes()),
        namespace: "campaign:b6".into(),
        authority_status: "verified_doc".into(),
        exposure_status: "DEV_OPEN".into(),
    };
    let (mut snap, _) = build_snapshot_from_candidates(
        vec![
            mk_doc(
                "art_orig",
                "experiments/b6/DEMO-DEV-REPORT.md",
                "# Demo\n\nTable 1 E_PubBayes_Floor expected NLL 0.412 on DEV.",
            ),
            mk_doc(
                "art_v13",
                "experiments/b6/DEMO-DEV-REPORT-v1.3.md",
                "# Demo v1.3\n\nDEFECT-02 non-crossing interval pinball coverage on DEV is 0.91.",
            ),
            mk_doc(
                "art_v12",
                "experiments/b6/DEMO-DEV-REPORT-v1.2.md",
                "# Demo v1.2\n\nIntermediate v1.2 tie issue.",
            ),
        ],
        Vec::new(),
        BTreeMap::new(),
        BTreeMap::new(),
        1,
        &pol,
    )
    .unwrap();
    let (repaired, _) = crate::b3_intelligence::apply_b3_revision_repair(&snap, &BTreeMap::new());
    snap = repaired;

    let q = "Contrast the original DEMO-DEV-REPORT Table 1 E_PubBayes_Floor expected NLL against the DEMO-DEV-REPORT-v1.3 DEFECT-02 non-crossing interval pinball coverage.";
    let t_mode = classify_temporal_mode(q, Some("explicit_version"), None);
    let cons = extract_explicit_version_constraints(q);
    let comp = extract_comparative_spec(q);
    assert!(comp.is_comparative_revision);
    assert_eq!(comp.operands.len(), 2);
    assert!(comp.operands[0].wants_unversioned_base);
    assert_eq!(comp.operands[1].version_tuple, Some((1, 3)));

    let fams: HashSet<String> = infer_requested_revision_families_p4(q, &snap.documents);
    let sp_orig = snap.spans.iter().find(|s| s.artifact_id.as_deref() == Some("art_orig")).unwrap();
    let sp_v13 = snap.spans.iter().find(|s| s.artifact_id.as_deref() == Some("art_v13")).unwrap();
    let sp_v12 = snap.spans.iter().find(|s| s.artifact_id.as_deref() == Some("art_v12")).unwrap();

    let (m_orig, _) = revision_multiplier_p4(sp_orig, &parse_revision_identity_b3(&sp_orig.source_uri, None), None, &t_mode, &cons, &comp, &fams);
    let (m_v13, _) = revision_multiplier_p4(sp_v13, &parse_revision_identity_b3(&sp_v13.source_uri, None), None, &t_mode, &cons, &comp, &fams);
    let (m_v12, _) = revision_multiplier_p4(sp_v12, &parse_revision_identity_b3(&sp_v12.source_uri, None), None, &t_mode, &cons, &comp, &fams);
    assert!(m_orig > 1.5 && m_v13 > 1.5 && m_v12 < 0.3, "orig={m_orig} v13={m_v13} v12={m_v12}");

    // 3. Allocate evidence to BOTH operands even when one side fills high ranks
    let mk_rev_hit = |nid: u64, doc: &str, uri: &str, sc: f64, txt: &str| crate::retrieval::EvidenceSpanHit {
        rank: nid as usize,
        numeric_id: nid,
        artifact_id: Some(format!("art_{doc}")),
        doc_id: doc.into(),
        span_id: format!("span:{nid}"),
        source_uri: uri.into(),
        heading_path: "Section".into(),
        start_byte: 0,
        end_byte: txt.len(),
        source_sha256: "0".into(),
        content_sha256: "0".into(),
        revision_group_id: Some("experiments/b6::demo-dev-report".into()),
        temporal_status: "active".into(),
        final_score: sc,
        estimated_tokens: serialized_token_cost_fast("Section", txt),
        admitted_in_budget: false,
        provenance_classification: "authorized_corpus_span".into(),
        authoritative_claim_status: "non_promoted_retrieval_evidence".into(),
        channel_traces: Vec::new(),
        text: txt.into(),
    };
    let big_pad = "DEFECT-02 interval coverage note repeated filler words ".repeat(14);
    let pool = vec![
        mk_rev_hit(1, "d_v13", "experiments/b6/DEMO-DEV-REPORT-v1.3.md", 0.99, &format!("v1.3 DEFECT-02 main line {big_pad}")),
        mk_rev_hit(2, "d_v13b", "experiments/b6/OTHER-v1.3.md", 0.95, &format!("v1.3 secondary note {big_pad}")),
        mk_rev_hit(3, "d_v13c", "experiments/b6/THIRD-v1.3.md", 0.91, &format!("v1.3 third note {big_pad}")),
        mk_rev_hit(4, "d_orig", "experiments/b6/DEMO-DEV-REPORT.md", 0.55, "Table 1 E_PubBayes_Floor expected NLL 0.412 on DEV."),
    ];
    let (packed, used) = pack_evidence_p4(q, &pool, 420);
    assert!(used <= 420);
    let packed_ids: Vec<u64> = packed.iter().map(|h| h.numeric_id).collect();
    assert!(packed_ids.contains(&1) && packed_ids.contains(&4), "Expected both operands packed, got {packed_ids:?}");
}

#[test]
fn test_fail_closed_revocations_startup_bom_corruption_and_persistence() {
    use crate::service::{HybridSearchRequest, LazyHybridRuntime};

    let tmp = TempDir::new().unwrap();
    let store_dir = tmp.path().join("store");
    let rev_path = store_dir.join("revocations.json");
    let pol = AccessPolicy::default();
    let contract = dummy_contract();

    let mk = |aid: &str, uri: &str, txt: &str| CandidateSourceFile {
        artifact_id: Some(aid.into()),
        source_priority: 0,
        source_uri: uri.into(),
        abs_path: tmp.path().join("f.md"),
        category: "lib_narrative_md_txt".into(),
        campaign: "docs".into(),
        title: uri.into(),
        raw_bytes: txt.as_bytes().to_vec(),
        source_sha256: sha256_hex(txt.as_bytes()),
        namespace: "campaign:docs".into(),
        authority_status: "verified_doc".into(),
        exposure_status: "DEV_OPEN".into(),
    };
    let (snap1, excl1) = build_snapshot_from_candidates(
        vec![mk("art_k1", "docs/k1.md", "# K1\n\nFail-closed policy test one.")],
        vec![],
        BTreeMap::new(),
        BTreeMap::new(),
        1,
        &pol,
    )
    .unwrap();
    let (snap2, excl2) = build_snapshot_from_candidates(
        vec![
            mk("art_k1", "docs/k1.md", "# K1\n\nFail-closed policy test one."),
            mk("art_k2", "docs/k2.md", "# K2\n\nGeneration replacement span two."),
        ],
        vec![],
        BTreeMap::new(),
        BTreeMap::new(),
        1,
        &pol,
    )
    .unwrap();
    let pair_storage: Vec<(&str, Vec<f32>)> = snap2
        .spans
        .iter()
        .map(|s| (s.text.as_str(), basis_vec(contract.dims, s.numeric_id as usize)))
        .collect();
    let pool = build_reuse_pool_for_synthetic_test(&contract, &pair_storage);
    let store = GenerationStore::new(&store_dir);
    store
        .build_and_publish_generation("gen-fc-1", &snap1, &excl1, &contract, None, 0.0, &pool, false)
        .unwrap();

    // 1. Valid UTF-8 BOM revocation file parses cleanly
    let valid_json = format!(
        "{{\"policy_revision\":\"{}\",\"revoked_artifact_ids\":[\"art_k1\"]}}",
        crate::policy::ACCESS_POLICY_REVISION
    );
    let mut bom_bytes = vec![0xEF, 0xBB, 0xBF];
    bom_bytes.extend_from_slice(valid_json.as_bytes());
    std::fs::write(&rev_path, &bom_bytes).unwrap();
    let loaded_bom = RevocationList::load_or_empty(&rev_path).unwrap();
    assert!(loaded_bom.revoked_artifact_ids.contains("art_k1"));

    // 2. Startup validation & generation persistence across replacement + rollback
    let svc_ok = LazyHybridRuntime::new(
        true,
        store_dir.clone(),
        tmp.path().join("missing.sqlite"),
        tmp.path().join("tel.jsonl"),
        tmp.path().join("missing-model"),
    );
    assert!(svc_ok.validate_policy_at_startup().is_ok());

    store
        .build_and_publish_generation("gen-fc-2", &snap2, &excl2, &contract, None, 0.0, &pool, false)
        .unwrap();
    assert!(store.load_revocations().unwrap().revoked_artifact_ids.contains("art_k1"));
    store.rollback_to_previous().unwrap();
    assert!(store.load_revocations().unwrap().revoked_artifact_ids.contains("art_k1"));

    // 3. Corrupt / truncated / empty / unknown-key / wrong-type / directory files MUST ALL FAIL CLOSED
    for bad in [
        b"{bad json".as_slice(),
        b"{\"policy_revision\":\"fob01".as_slice(),
        b"".as_slice(),
        b"{}".as_slice(),
        b"[]".as_slice(),
        b"{\"revoked_art_ids\":[\"art_k1\"]}".as_slice(),
        b"{\"revoked_artifact_ids\":123}".as_slice(),
    ] {
        std::fs::write(&rev_path, bad).unwrap();
        assert!(RevocationList::load_or_empty(&rev_path).is_err(), "Expected err on {:?}", String::from_utf8_lossy(bad));
        assert!(svc_ok.validate_policy_at_startup().is_err());
        let out = svc_ok.search(&HybridSearchRequest {
            query: "Fail-closed policy test".into(),
            limit: 5,
            backend: "hybrid_rrf_3way_tq4_rerank64".into(),
            packing_mode: "revised".into(),
            fallback_fts5: true,
            shadow_verify: false,
        });
        assert_eq!(out.status, "REVOCATION_POLICY_INVALID");
        assert!(!out.hybrid_active);
        assert!(out.hits.is_empty());
        assert!(out.fallback_fts5_hits.is_empty());
    }

    // Directory occupying `revocations.json` path also fails closed
    std::fs::remove_file(&rev_path).unwrap();
    std::fs::create_dir_all(&rev_path).unwrap();
    assert!(RevocationList::load_or_empty(&rev_path).is_err());
    assert!(svc_ok.validate_policy_at_startup().is_err());
    std::fs::remove_dir_all(&rev_path).unwrap();

    // Restoring valid UTF-8 BOM policy recovers cleanly without returning GenerationUnavailable as policy error
    std::fs::write(&rev_path, &bom_bytes).unwrap();
    assert!(svc_ok.validate_policy_at_startup().is_ok());
    assert!(store.load_revocations().unwrap().revoked_artifact_ids.contains("art_k1"));
}

#[test]
fn test_operational_policy_and_lifecycle_isolation() {
    let tmp = tempfile::tempdir().unwrap();
    let repo_dir = tmp.path().join("repo");
    let fob_file = repo_dir.join("docs/fob-01/PACKAGE_04_OPERATIONAL_READINESS_REPORT.md");
    let query_file = repo_dir.join("experiments/phoenix-hybrid-01/queries/dev_queries_h0.json");
    let corpus_file = repo_dir.join("experiments/phoenix-hybrid-01/corpus/authorized_corpus.json");
    std::fs::create_dir_all(fob_file.parent().unwrap()).unwrap();
    std::fs::create_dir_all(query_file.parent().unwrap()).unwrap();
    std::fs::create_dir_all(corpus_file.parent().unwrap()).unwrap();
    std::fs::write(&fob_file, "# Package 04\nPacking speedup verified.\n").unwrap();
    std::fs::write(&query_file, "{}").unwrap();
    std::fs::write(&corpus_file, "{}").unwrap();

    let rev = RevocationList::default();
    let frozen_pol = AccessPolicy::default();
    let (cat_fob_frozen, _) = frozen_pol.classify_library_row(
        "docs",
        "fob-01/PACKAGE_04_OPERATIONAL_READINESS_REPORT.md",
        fob_file.to_str().unwrap(),
        "fob-01",
        "md",
        40,
        "DEV_OPEN",
        &repo_dir,
        &rev,
        "art_fob01p4",
        "deadbeef",
    );
    assert!(!cat_fob_frozen.is_included());

    let ops_pol = AccessPolicy {
        policy_revision: crate::policy::ACCESS_POLICY_REVISION.into(),
        exclude_self_experiment: false,
    };
    let (cat_fob_ops, _) = ops_pol.classify_library_row(
        "docs",
        "fob-01/PACKAGE_04_OPERATIONAL_READINESS_REPORT.md",
        fob_file.to_str().unwrap(),
        "fob-01",
        "md",
        40,
        "DEV_OPEN",
        &repo_dir,
        &rev,
        "art_fob01p4",
        "deadbeef",
    );
    assert!(cat_fob_ops.is_included());

    let (cat_q_ops, _) = ops_pol.classify_library_row(
        "experiments",
        "phoenix-hybrid-01/queries/dev_queries_h0.json",
        query_file.to_str().unwrap(),
        "phoenix-hybrid-01",
        "json",
        2,
        "DEV_OPEN",
        &repo_dir,
        &rev,
        "art_q0",
        "deadbeef",
    );
    assert!(!cat_q_ops.is_included());

    let (cat_c_ops, _) = ops_pol.classify_library_row(
        "experiments",
        "phoenix-hybrid-01/corpus/authorized_corpus.json",
        corpus_file.to_str().unwrap(),
        "phoenix-hybrid-01",
        "json",
        2,
        "DEV_OPEN",
        &repo_dir,
        &rev,
        "art_c0",
        "deadbeef",
    );
    assert!(!cat_c_ops.is_included());
}
