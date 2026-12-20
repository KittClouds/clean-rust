use genesis_core::{
    CompiledQuery, GenEngine, GenerationSpec, GenesisError, NativeIndex, PhysicalBuildOptions,
    PhysicalFormat, PhysicalOpenOptions, PhysicalProfileId, SearchBudget, SourceRevisionInput,
    V3Config, SUPPORTED_CONFIGURATION_IDS,
};
use sha2::{Digest, Sha256};

fn build_synthetic_population(docs: usize) -> Vec<SourceRevisionInput> {
    (0..docs)
        .map(|i| SourceRevisionInput {
            namespace: "cf03-profiles".into(),
            resource_id: format!("doc-{i:04}"),
            doc_id: 1000 + i as u64,
            revision_id: 1,
            title: format!("Record {i}"),
            text: if i % 5 == 0 {
                "common anchor signal beacon vector quartz".into()
            } else if i % 3 == 0 {
                "common anchor drift cobalt".into()
            } else {
                "common orbital lattice horizon".into()
            },
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect()
}

#[test]
fn closed_profile_matrix_preserves_exact_scores_and_artifact_bytes() {
    let docs = 400;
    let spec = GenerationSpec {
        generation_id: "cf03-matrix-gen-01".into(),
        configuration_id: SUPPORTED_CONFIGURATION_IDS[3].into(), // GEN-ACQ-v02
        multi_field: true,
    };

    let uncompacted = NativeIndex::build_with_options(
        spec.clone(),
        build_synthetic_population(docs),
        PhysicalBuildOptions {
            profile: PhysicalProfileId::P0Velocity,
            compact_exact_capacities: false,
        },
    )
    .unwrap();
    let compacted = NativeIndex::build_with_options(
        spec.clone(),
        build_synthetic_population(docs),
        PhysicalBuildOptions {
            profile: PhysicalProfileId::P0Velocity,
            compact_exact_capacities: true,
        },
    )
    .unwrap();

    // Exact capacity compaction shrinks runtime heap capacity without changing serialized bytes.
    assert!(compacted.describe().heap_capacity_bytes <= uncompacted.describe().heap_capacity_bytes);
    let (v1_uncomp, v1_uncomp_id) = uncompacted.encode_compiled_v1_bytes().unwrap();
    let (v1_comp, v1_comp_id) = compacted.encode_compiled_v1_bytes().unwrap();
    assert_eq!(v1_uncomp_id.artifact_sha256, v1_comp_id.artifact_sha256);
    assert_eq!(v1_uncomp, v1_comp);

    let max_bytes = 64 * 1024 * 1024;
    let (v2_uncomp, v2_uncomp_id) = uncompacted.encode_compiled_v2_bytes(max_bytes).unwrap();
    let (v2_comp, v2_comp_id) = compacted.encode_compiled_v2_bytes(max_bytes).unwrap();
    assert_eq!(v2_uncomp_id.artifact_sha256, v2_comp_id.artifact_sha256);
    assert_eq!(v2_uncomp, v2_comp);
    assert_eq!(v1_comp_id.generation_sha256, v2_comp_id.generation_sha256);

    let baseline_query = CompiledQuery::from_text("common anchor beacon");
    let mut ws0 = compacted.workspace();
    let expected_hits: Vec<(u64, u64)> = compacted
        .search(&mut ws0, &baseline_query, SearchBudget { candidate_limit: 64 })
        .unwrap()
        .hits()
        .map(|h| (h.binding.doc_id, h.score_bits))
        .collect();
    assert!(!expected_hits.is_empty());

    for profile in PhysicalProfileId::all() {
        for (format, bytes, art_sha) in [
            (PhysicalFormat::GnrfV1, &v1_comp, v1_comp_id.artifact_sha256),
            (PhysicalFormat::GnrfV2, &v2_comp, v2_comp_id.artifact_sha256),
        ] {
            let mut open_opts = PhysicalOpenOptions::v1_default(max_bytes);
            open_opts.profile = *profile;
            open_opts.format = format;
            let reopened = NativeIndex::open_compiled_with_options(
                bytes,
                &spec.generation_id,
                &spec.configuration_id,
                v2_comp_id.generation_sha256,
                art_sha,
                open_opts,
            )
            .unwrap();
            assert_eq!(reopened.describe().physical_profile, *profile);
            let mut ws = reopened.workspace();
            let got: Vec<(u64, u64)> = reopened
                .search(&mut ws, &baseline_query, SearchBudget { candidate_limit: 64 })
                .unwrap()
                .hits()
                .map(|h| (h.binding.doc_id, h.score_bits))
                .collect();
            assert_eq!(
                got, expected_hits,
                "mismatch for profile {:?} format {:?}",
                profile, format
            );
        }
    }

    // Confirm Sha256 digest of compiled bytes equals artifact_sha256
    assert_eq!(
        <[u8; 32]>::from(Sha256::digest(&v2_comp)),
        v2_comp_id.artifact_sha256
    );
}

#[test]
fn unsupported_profiles_and_window_bounds_refuse_cleanly() {
    assert_eq!(PhysicalProfileId::parse("P2_UNKNOWN_CARTESIAN"), None);
    assert_eq!(
        PhysicalProfileId::parse("p0.velocity/v1"),
        Some(PhysicalProfileId::P0Velocity)
    );

    let spec = GenerationSpec {
        generation_id: "cf03-refusal-gen".into(),
        configuration_id: SUPPORTED_CONFIGURATION_IDS[0].into(),
        multi_field: true,
    };
    let idx = NativeIndex::build_with_options(
        spec,
        build_synthetic_population(320),
        PhysicalBuildOptions {
            profile: PhysicalProfileId::P1SlipstreamW256,
            compact_exact_capacities: true,
        },
    )
    .unwrap();
    let mut ws = idx.workspace_for(Some(PhysicalProfileId::P1SlipstreamW256)).unwrap();

    // Exceeding W=256 fails closed without poisoning subsequent workspace reuse.
    let err = idx
        .search(
            &mut ws,
            &CompiledQuery::from_text("common anchor"),
            SearchBudget { candidate_limit: 257 },
        )
        .err()
        .expect("pool > window must fail");
    assert!(
        matches!(
            err,
            GenesisError::Kernel(
                "SlipstreamPoolExceedsConfiguredCap" | "SlipstreamPoolExceedsWindow"
            )
        ),
        "unexpected error for pool > window: {err}"
    );

    let ok_hits: Vec<(u64, u64)> = idx
        .search(
            &mut ws,
            &CompiledQuery::from_text("common anchor"),
            SearchBudget { candidate_limit: 128 },
        )
        .unwrap()
        .hits()
        .map(|h| (h.binding.doc_id, h.score_bits))
        .collect();
    let mut fresh_ws = idx.workspace();
    let fresh_hits: Vec<(u64, u64)> = idx
        .search(
            &mut fresh_ws,
            &CompiledQuery::from_text("common anchor"),
            SearchBudget { candidate_limit: 128 },
        )
        .unwrap()
        .hits()
        .map(|h| (h.binding.doc_id, h.score_bits))
        .collect();
    assert_eq!(ok_hits, fresh_hits);

    // Unsupported V3 entropy channel on IDX-P1 refuses cleanly.
    let mut bad_v3 = V3Config::v3_0();
    bad_v3.entropy = Some(genesis_core::entropy_math::EntropyArm::PciCoverage);
    let v3_err = GenEngine::build_v3(&[], true, bad_v3);
    assert!(v3_err.is_err());
}
