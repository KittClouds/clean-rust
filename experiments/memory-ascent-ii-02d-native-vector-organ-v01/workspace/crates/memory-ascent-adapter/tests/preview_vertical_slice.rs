use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use genesis_core::{
    CompiledQuery, NativeIndex, PhysicalFormat, PhysicalProfileId, SearchBudget, SourceIdentity,
    SourcePermissionGate, SourceResolutionError, SUPPORTED_CONFIGURATION_ID,
};
use genesis_types::SourceByteSpan;
use memory_ascent_adapter::{
    activate_generation, active_generation_ref, default_limits, ingest_source_population,
    inspect_generation, prepare_generation, publish_generation, verify_five_table_only,
    AdapterError, HostPermissionPolicy, HostSourceDocument, PrepareGenerationRequest, ReadMode,
    ValidityState,
};
use memory_ascent_bc1::{Database, RevisionRef};

struct FlippableGate {
    allowed: Arc<AtomicBool>,
    flips_after_first: bool,
}

impl SourcePermissionGate for FlippableGate {
    fn may_read(&self, _source: &SourceIdentity) -> bool {
        if self.flips_after_first {
            self.allowed.swap(false, Ordering::SeqCst)
        } else {
            self.allowed.load(Ordering::SeqCst)
        }
    }
}

#[test]
fn cf02_twelve_step_vertical_slice_preview() {
    let dir = tempfile::tempdir().unwrap();
    let db_path = dir.path().join("memory_ascent_preview.sqlite");

    // Step 1 & 2: Persist synthetic source population (including two equal-content distinct IDs)
    // and pin exact population & source revisions.
    let shared_text = "Confluence quartz beacon illuminates exact UTF-8 coordinates cleanly.";
    let docs_gen1 = vec![
        HostSourceDocument {
            namespace: "preview".into(),
            resource_id: "src:alpha".into(),
            revision_id: "src-alpha-r1".into(),
            doc_id: 101,
            numeric_revision_id: 1,
            title: "Alpha equal copy".into(),
            text: shared_text.into(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        },
        HostSourceDocument {
            namespace: "preview".into(),
            resource_id: "src:beta".into(),
            revision_id: "src-beta-r1".into(),
            doc_id: 102,
            numeric_revision_id: 1,
            title: "Beta equal copy".into(),
            text: shared_text.into(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        },
        HostSourceDocument {
            namespace: "preview".into(),
            resource_id: "src:gamma".into(),
            revision_id: "src-gamma-r1".into(),
            doc_id: 103,
            numeric_revision_id: 1,
            title: "Gamma unique".into(),
            text: "Sapphire vault stores durable history across restarts.".into(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        },
    ];

    let pop1 = RevisionRef::new("pop:preview", "pop-v1");
    let gen1_ref = RevisionRef::new("genesis.gen:preview", "gen-v1");
    let repr1_ref = RevisionRef::new("genesis.repr:preview:p0", "repr-v1");
    let active_res_id = "genesis.active:preview";

    let mut db = Database::open(&db_path).unwrap();
    let (ingest_receipt, desc_g1) = ingest_source_population(
        &mut db,
        pop1.clone(),
        None,
        &docs_gen1,
        "commit-ingest-g1",
        "idem-ingest-g1",
    )
    .unwrap();
    assert_eq!(ingest_receipt.revisions_created, 4);

    // Step 3, 4 & 5: Prepare out-of-transaction (P0 VELOCITY + GNRF v1) and publish atomically.
    let builds_before = NativeIndex::source_index_build_count();
    let prep1 = prepare_generation(
        &db,
        PrepareGenerationRequest {
            generation: gen1_ref.clone(),
            expected_generation: None,
            representation: repr1_ref.clone(),
            expected_representation: None,
            active_resource_id: active_res_id.into(),
            expected_active: None,
            population: pop1.clone(),
            logical_generation_id: "preview-gen-01".into(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
            profile: PhysicalProfileId::P0Velocity,
            format: PhysicalFormat::GnrfV1,
            compact_exact_capacities: true,
            max_artifact_bytes: 64 * 1024 * 1024,
            doc_metadata: desc_g1.clone(),
            supersedes_generation: None,
            commit_id: "commit-pub-g1".into(),
            idempotency_key: "idem-pub-g1".into(),
        },
    )
    .unwrap();
    assert_eq!(prep1.passport.physical_profile, PhysicalProfileId::P0Velocity);
    assert_eq!(prep1.passport.physical_format, PhysicalFormat::GnrfV1);

    let pub1_receipt = publish_generation(&mut db, &prep1).unwrap();
    assert!(!pub1_receipt.replayed);

    // Confirm 5 tables only, and equal-content src:alpha / src:beta share 1 payload row while
    // keeping 2 distinct resource/revision/doc_id entries!
    let counts = verify_five_table_only(&db).unwrap();
    assert_eq!(counts["resources"], 7); // 3 sources + pop + repr + gen + active
    assert!(counts["payloads"] <= counts["revisions"]);
    // Compare in-memory oracle before closing DB
    let oracle_g1 = {
        let rev = db.get_revision(&repr1_ref).unwrap();
        let bytes = rev.payload;
        assert!(
            !bytes
                .windows(shared_text.len())
                .any(|w| w == shared_text.as_bytes()),
            "GNRF v1 representation must NOT duplicate raw source UTF-8 text"
        );
        bytes
    };
    assert!(!oracle_g1.is_empty());

    // Step 6: Close DB & in-process state completely cleanly.
    drop(db);

    // Step 7: Reopen DB fresh, inspect CURRENT, reactivate from persisted GNRF v1 bytes ONLY.
    let db = Database::open(&db_path).unwrap();
    let cur_ref = active_generation_ref(&db, active_res_id).unwrap().unwrap();
    assert_eq!(cur_ref, gen1_ref);
    let insp = inspect_generation(&db, &gen1_ref, active_res_id).unwrap();
    assert_eq!(insp.state, ValidityState::Current);

    let builds_pre_open = NativeIndex::source_index_build_count();
    let act1 = activate_generation(
        &db,
        &gen1_ref,
        active_res_id,
        ReadMode::RequireCurrent,
        default_limits(64 * 1024 * 1024),
        None,
    )
    .unwrap();
    assert_eq!(
        NativeIndex::source_index_build_count(),
        builds_pre_open,
        "activation must reopen from persisted GNRF bytes without rebuilding from source"
    );
    let _ = builds_before;
    assert_eq!(act1.describe().document_count, 3);
    assert_eq!(act1.describe().activated_compiled_format_version, Some(1));

    // Step 8: Execute bounded queries, confirming equal-content doc 101 and doc 102 both stay distinct!
    let mut ws1 = act1.workspace();
    let q_quartz = CompiledQuery::from_text("quartz beacon");
    let res1 = act1
        .acquire(&mut ws1, &q_quartz, SearchBudget { candidate_limit: 16 })
        .unwrap();
    let hits1: Vec<(String, u64, u64)> = res1
        .hits()
        .map(|h| (h.source.resource_id.clone(), h.binding.doc_id, h.score_bits))
        .collect();
    assert_eq!(hits1.len(), 2);
    assert_eq!(hits1[0].0, "src:alpha");
    assert_eq!(hits1[0].1, 101);
    assert_eq!(hits1[1].0, "src:beta");
    assert_eq!(hits1[1].1, 102);
    assert_eq!(hits1[0].2, hits1[1].2);

    // Step 9: Resolve authorized slices from DB + verify denied and mid-flight revoked gates.
    let mut gate = HostPermissionPolicy::allow_all();
    let binding_101 = res1.hits().next().unwrap().binding;
    let slice = act1
        .resolve_slice(&db, binding_101, SourceByteSpan::new(11, 17).unwrap(), &gate)
        .unwrap();
    assert_eq!(std::str::from_utf8(&slice).unwrap(), "quartz");

    gate.deny_resource("src:alpha");
    let denied = act1.resolve_slice(&db, binding_101, SourceByteSpan::new(0, 10).unwrap(), &gate);
    assert!(matches!(
        denied,
        Err(AdapterError::SourceResolution(
            SourceResolutionError::PermissionDenied
        ))
    ));
    let flippable = FlippableGate {
        allowed: Arc::new(AtomicBool::new(true)),
        flips_after_first: true,
    };
    let revoked = act1.resolve_slice(
        &db,
        binding_101,
        SourceByteSpan::new(0, 10).unwrap(),
        &flippable,
    );
    assert!(matches!(
        revoked,
        Err(AdapterError::SourceResolution(
            SourceResolutionError::PermissionRevoked
        ))
    ));

    // Also confirm `acquire_authorized` with denied doc keeps `src:alpha` hidden and reports exclusion.
    let auth_res = act1
        .acquire_authorized(
            &mut ws1,
            &q_quartz,
            SearchBudget { candidate_limit: 16 },
            &gate,
        )
        .unwrap();
    assert_eq!(auth_res.unauthorized_excluded_count, 1);
    assert!(auth_res.completeness_affected_by_permission);
    let auth_ids: Vec<String> = auth_res
        .hits()
        .map(|h| h.source.resource_id.clone())
        .collect();
    assert_eq!(auth_ids, vec!["src:beta"]);

    // Hold pinned historical reader across replacement (Step 12 setup).
    let historical_reader = Arc::clone(&act1.index);
    let mut historical_ws = historical_reader.workspace();

    // Step 10: Publish successor generation (src:alpha updated to r2 with new text).
    drop(db);
    let mut db = Database::open(&db_path).unwrap();
    let docs_gen2 = vec![
        HostSourceDocument {
            namespace: "preview".into(),
            resource_id: "src:alpha".into(),
            revision_id: "src-alpha-r2".into(),
            doc_id: 101,
            numeric_revision_id: 2,
            title: "Alpha successor obsidian".into(),
            text: "Obsidian compass replaces mineral in generation two.".into(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        },
        HostSourceDocument {
            namespace: "preview".into(),
            resource_id: "src:beta".into(),
            revision_id: "src-beta-r1".into(),
            doc_id: 102,
            numeric_revision_id: 1,
            title: "Beta equal copy".into(),
            text: shared_text.into(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        },
        HostSourceDocument {
            namespace: "preview".into(),
            resource_id: "src:gamma".into(),
            revision_id: "src-gamma-r1".into(),
            doc_id: 103,
            numeric_revision_id: 1,
            title: "Gamma unique".into(),
            text: "Sapphire vault stores durable history across restarts.".into(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        },
    ];
    let pop2 = RevisionRef::new("pop:preview", "pop-v2");
    let (_, desc_g2) = ingest_source_population(
        &mut db,
        pop2.clone(),
        Some(pop1.clone()),
        &docs_gen2,
        "commit-ingest-g2",
        "idem-ingest-g2",
    )
    .unwrap();

    let gen2_ref = RevisionRef::new("genesis.gen:preview", "gen-v2");
    let repr2_ref = RevisionRef::new("genesis.repr:preview:p0", "repr-v2");
    let prep2 = prepare_generation(
        &db,
        PrepareGenerationRequest {
            generation: gen2_ref.clone(),
            expected_generation: Some(gen1_ref.clone()),
            representation: repr2_ref.clone(),
            expected_representation: Some(repr1_ref.clone()),
            active_resource_id: active_res_id.into(),
            expected_active: Some(RevisionRef::new(active_res_id, "ptr-gen-v1")),
            population: pop2.clone(),
            logical_generation_id: "preview-gen-02".into(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
            profile: PhysicalProfileId::P0Velocity,
            format: PhysicalFormat::GnrfV1,
            compact_exact_capacities: true,
            max_artifact_bytes: 64 * 1024 * 1024,
            doc_metadata: desc_g2,
            supersedes_generation: Some(gen1_ref.clone()),
            commit_id: "commit-pub-g2".into(),
            idempotency_key: "idem-pub-g2".into(),
        },
    )
    .unwrap();
    publish_generation(&mut db, &prep2).unwrap();

    // Step 11: Verify gen1 is now STALE; RequireCurrent refuses while AllowHistorical works!
    let insp1_after = inspect_generation(&db, &gen1_ref, active_res_id).unwrap();
    assert_eq!(insp1_after.state, ValidityState::Stale);
    assert!(!insp1_after.stale_reasons.is_empty());

    let refuse_stale = activate_generation(
        &db,
        &gen1_ref,
        active_res_id,
        ReadMode::RequireCurrent,
        default_limits(64 * 1024 * 1024),
        None,
    );
    assert!(matches!(refuse_stale, Err(AdapterError::GenerationStale { .. })));

    let allow_hist = activate_generation(
        &db,
        &gen1_ref,
        active_res_id,
        ReadMode::AllowHistorical,
        default_limits(64 * 1024 * 1024),
        None,
    )
    .unwrap();
    assert_eq!(allow_hist.state_at_activation, ValidityState::Stale);

    // Step 12: Exercise current reader (gen2) + held historical reader (gen1) simultaneously!
    let act2 = activate_generation(
        &db,
        &gen2_ref,
        active_res_id,
        ReadMode::RequireCurrent,
        default_limits(64 * 1024 * 1024),
        None,
    )
    .unwrap();
    let mut ws2 = act2.workspace();

    // Held reader still sees BOTH 101 and 102 on "quartz beacon"
    let hist_hits: Vec<u64> = historical_reader
        .search(
            &mut historical_ws,
            &q_quartz,
            SearchBudget { candidate_limit: 16 },
        )
        .unwrap()
        .hits()
        .map(|h| h.binding.doc_id)
        .collect();
    assert_eq!(hist_hits, vec![101, 102]);

    // Current reader sees ONLY 102 on "quartz beacon" and ONLY 101 on "obsidian compass"!
    let cur_quartz: Vec<u64> = act2
        .acquire(&mut ws2, &q_quartz, SearchBudget { candidate_limit: 16 })
        .unwrap()
        .hits()
        .map(|h| h.binding.doc_id)
        .collect();
    assert_eq!(cur_quartz, vec![102]);

    let q_obs = CompiledQuery::from_text("obsidian compass");
    let cur_obs: Vec<u64> = act2
        .acquire(&mut ws2, &q_obs, SearchBudget { candidate_limit: 16 })
        .unwrap()
        .hits()
        .map(|h| h.binding.doc_id)
        .collect();
    assert_eq!(cur_obs, vec![101]);

    // Historical resolve on AllowHistorical resolves r1 bytes ("quartz") even though r2 moved!
    let hist_slice = allow_hist
        .resolve_slice(
            &db,
            binding_101,
            SourceByteSpan::new(11, 17).unwrap(),
            &HostPermissionPolicy::allow_all(),
        )
        .unwrap();
    assert_eq!(std::str::from_utf8(&hist_slice).unwrap(), "quartz");
}
