use genesis_types::{Blake3Digest, SourceBinding, SourceByteSpan};
use sha2::Digest;
use std::cell::Cell;

use crate::{
    CompiledAdmissionLimits, GenerationSpec, GenesisError, NativeIndex, SearchBudget,
    SourcePermissionGate, SourceResolutionError, SourceRevisionInput, SourceRevisionProvider,
    SUPPORTED_CONFIGURATION_ID,
};

fn fixture() -> Vec<SourceRevisionInput> {
    let text = "Aster café 🌌 repeats repeated repeated; multibyte boundaries matter.";
    vec![
        SourceRevisionInput {
            namespace: "phoenix-synthetic".into(),
            resource_id: "resource-6".into(),
            doc_id: 6,
            revision_id: 1,
            title: "Aster notes".into(),
            text: text.into(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        },
        SourceRevisionInput {
            namespace: "phoenix-synthetic".into(),
            resource_id: "resource-7".into(),
            doc_id: 7,
            revision_id: 1,
            title: "Aster notes".into(),
            text: text.into(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        },
        SourceRevisionInput {
            namespace: "phoenix-synthetic".into(),
            resource_id: "resource-8-empty".into(),
            doc_id: 8,
            revision_id: 3,
            title: String::new(),
            text: String::new(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        },
    ]
}

fn spec() -> GenerationSpec {
    GenerationSpec {
        generation_id: "refinery-test-generation-01".into(),
        configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
        multi_field: true,
    }
}

fn query_hits(index: &NativeIndex, query: &str) -> Result<Vec<(String, u64, u64, u64)>, String> {
    let mut workspace = index.workspace();
    let result = index
        .search(
            &mut workspace,
            &crate::CompiledQuery::from_text(query),
            SearchBudget {
                candidate_limit: 64,
            },
        )
        .map_err(|error| error.to_string())?;
    Ok(result
        .hits()
        .map(|hit| {
            (
                hit.source.resource_id.clone(),
                hit.binding.doc_id,
                hit.binding.revision_id,
                hit.score_bits,
            )
        })
        .collect())
}

#[test]
fn compiled_reopen_preserves_order_score_bits_and_source_identity_without_building() {
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("generation.gnr");
    let built = NativeIndex::build(spec(), fixture()).unwrap();
    assert_eq!(built.source_identities().len(), 3);
    assert_eq!(
        built.source_identities()[0].content_blake3,
        built.source_identities()[1].content_blake3
    );
    assert_ne!(
        built.source_identities()[0].resource_id,
        built.source_identities()[1].resource_id
    );
    built.write_compiled(&path).unwrap();

    let pinned = built.identity().clone();
    let before = NativeIndex::source_index_build_count();
    let reopened = NativeIndex::open_compiled(
        &path,
        &pinned.generation_id,
        &pinned.configuration_id,
        pinned.generation_sha256,
    )
    .unwrap();
    assert_eq!(NativeIndex::source_index_build_count(), before);
    assert_eq!(reopened.identity(), &pinned);
    for query in ["repeated", "Aster café", "missing term", "🌌"] {
        assert_eq!(
            query_hits(&built, query),
            query_hits(&reopened, query),
            "query={query}"
        );
    }

    let bytes = std::fs::read(path).unwrap();
    assert!(!bytes
        .windows("Aster café 🌌 repeats repeated repeated; multibyte boundaries matter.".len())
        .any(|window| window
            == "Aster café 🌌 repeats repeated repeated; multibyte boundaries matter.".as_bytes()));
}

#[test]
fn gnrf_v2_round_trips_exact_queries_and_fails_closed_on_bad_identity_or_limits() {
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("generation-v2.gnrf");
    let repeated_path = temp.path().join("generation-v2-repeat.gnrf");
    let built = NativeIndex::build(spec(), fixture()).unwrap();
    let pinned = built.identity().clone();
    let limits = CompiledAdmissionLimits {
        max_artifact_bytes: 16 * 1024 * 1024,
        max_section_bytes: 8 * 1024 * 1024,
        max_decoded_state_bytes: 32 * 1024 * 1024,
        max_records: 1_000_000,
        max_string_bytes: 1024 * 1024,
    };
    let before = NativeIndex::source_index_build_count();
    let written = built.write_compiled_v2(&path, limits.max_artifact_bytes).unwrap();
    let repeated = built
        .write_compiled_v2(&repeated_path, limits.max_artifact_bytes)
        .unwrap();
    assert_eq!(NativeIndex::source_index_build_count(), before);
    assert_eq!(written.format_version, 2);
    assert_eq!(written.generation_sha256, pinned.generation_sha256);
    assert_eq!(written.artifact_sha256, repeated.artifact_sha256);
    assert_eq!(written.artifact_bytes, std::fs::metadata(&path).unwrap().len());
    assert_eq!(NativeIndex::supported_compiled_format_versions(), &[1, 2]);

    let bytes = std::fs::read(&path).unwrap();
    assert_eq!(&bytes[..8], b"GNRF0002");
    assert!(!bytes
        .windows("Aster café 🌌 repeats repeated repeated; multibyte boundaries matter.".len())
        .any(|window| window
            == "Aster café 🌌 repeats repeated repeated; multibyte boundaries matter.".as_bytes()));
    let reopened = NativeIndex::open_compiled_v2(
        &path,
        &pinned.generation_id,
        &pinned.configuration_id,
        pinned.generation_sha256,
        written.artifact_sha256,
        limits,
    )
    .unwrap();
    assert_eq!(NativeIndex::source_index_build_count(), before);
    assert_eq!(reopened.identity(), &pinned);
    for query in ["repeated", "Aster café", "missing term", "🌌"] {
        assert_eq!(query_hits(&built, query), query_hits(&reopened, query));
    }

    let mut wrong_root = bytes.clone();
    wrong_root[0] ^= 1;
    assert!(NativeIndex::open_compiled_v2_bytes(
        &wrong_root,
        &pinned.generation_id,
        &pinned.configuration_id,
        pinned.generation_sha256,
        written.artifact_sha256,
        limits,
    )
    .is_err());
    let mut unsupported = bytes.clone();
    unsupported[8..12].copy_from_slice(&99u32.to_le_bytes());
    let unsupported_sha: [u8; 32] = sha2::Sha256::digest(&unsupported).into();
    assert!(NativeIndex::open_compiled_v2_bytes(
        &unsupported,
        &pinned.generation_id,
        &pinned.configuration_id,
        pinned.generation_sha256,
        unsupported_sha,
        limits,
    )
    .is_err());
    let truncated = &bytes[..bytes.len() - 1];
    let truncated_sha: [u8; 32] = sha2::Sha256::digest(truncated).into();
    assert!(NativeIndex::open_compiled_v2_bytes(
        truncated,
        &pinned.generation_id,
        &pinned.configuration_id,
        pinned.generation_sha256,
        truncated_sha,
        limits,
    )
    .is_err());
    let small_artifact_limit = CompiledAdmissionLimits {
        max_artifact_bytes: 1,
        ..limits
    };
    assert!(NativeIndex::open_compiled_v2_bytes(
        &bytes,
        &pinned.generation_id,
        &pinned.configuration_id,
        pinned.generation_sha256,
        written.artifact_sha256,
        small_artifact_limit,
    )
    .is_err());
    let small_decode_limit = CompiledAdmissionLimits {
        max_decoded_state_bytes: 1,
        ..limits
    };
    assert!(NativeIndex::open_compiled_v2_bytes(
        &bytes,
        &pinned.generation_id,
        &pinned.configuration_id,
        pinned.generation_sha256,
        written.artifact_sha256,
        small_decode_limit,
    )
    .is_err());
    let small_record_limit = CompiledAdmissionLimits {
        max_records: 1,
        ..limits
    };
    assert!(NativeIndex::open_compiled_v2_bytes(
        &bytes,
        &pinned.generation_id,
        &pinned.configuration_id,
        pinned.generation_sha256,
        written.artifact_sha256,
        small_record_limit,
    )
    .is_err());
}

#[test]
fn gnrf_v2_rejects_rehashed_structural_and_identity_defects() {
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("generation-v2-defects.gnrf");
    let built = NativeIndex::build(spec(), fixture()).unwrap();
    let pinned = built.identity().clone();
    let limits = CompiledAdmissionLimits {
        max_artifact_bytes: 16 * 1024 * 1024,
        max_section_bytes: 8 * 1024 * 1024,
        max_decoded_state_bytes: 32 * 1024 * 1024,
        max_records: 1_000_000,
        max_string_bytes: 1024 * 1024,
    };
    let written = built.write_compiled_v2(&path, limits.max_artifact_bytes).unwrap();
    let bytes = std::fs::read(path).unwrap();
    let reject = |candidate: &[u8], generation: &str, configuration: &str| {
        let digest: [u8; 32] = sha2::Sha256::digest(candidate).into();
        NativeIndex::open_compiled_v2_bytes(
            candidate,
            generation,
            configuration,
            pinned.generation_sha256,
            digest,
            limits,
        )
        .is_err()
    };

    assert!(reject(&bytes, "different-generation", &pinned.configuration_id));
    assert!(reject(&bytes, &pinned.generation_id, "different-configuration"));

    let mut duplicate = bytes.clone();
    duplicate[40..44].copy_from_slice(&2u32.to_le_bytes());
    assert!(reject(&duplicate, &pinned.generation_id, &pinned.configuration_id));

    let mut overflow = bytes.clone();
    overflow[48..56].copy_from_slice(&u64::MAX.to_le_bytes());
    assert!(reject(&overflow, &pinned.generation_id, &pinned.configuration_id));

    let mut excessive_records = bytes.clone();
    excessive_records[64..72].copy_from_slice(&(limits.max_records + 1).to_le_bytes());
    assert!(reject(&excessive_records, &pinned.generation_id, &pinned.configuration_id));

    let mut invalid_utf8 = bytes.clone();
    let metadata_offset = u64::from_le_bytes(bytes[48..56].try_into().unwrap()) as usize;
    invalid_utf8[metadata_offset + 8] = 0xff;
    let metadata_len = u64::from_le_bytes(bytes[56..64].try_into().unwrap()) as usize;
    let metadata_sha: [u8; 32] = sha2::Sha256::digest(
        &invalid_utf8[metadata_offset..metadata_offset + metadata_len],
    )
    .into();
    invalid_utf8[80..112].copy_from_slice(&metadata_sha);
    assert!(reject(&invalid_utf8, &pinned.generation_id, &pinned.configuration_id));

    let mut invalid_positions = bytes.clone();
    let state_start = u64::from_le_bytes(bytes[120..128].try_into().unwrap()) as usize;
    let mut cursor = state_start;
    cursor += 4; // query-state schema
    for _ in 0..4 {
        let count = u64::from_le_bytes(bytes[cursor..cursor + 8].try_into().unwrap()) as usize;
        cursor += 8 + count * 8;
    }
    let stale_count = u64::from_le_bytes(bytes[cursor..cursor + 8].try_into().unwrap()) as usize;
    cursor += 8 + stale_count;
    let literal_terms = u64::from_le_bytes(bytes[cursor..cursor + 8].try_into().unwrap()) as usize;
    cursor += 8;
    for _ in 0..literal_terms {
        let len = u32::from_le_bytes(bytes[cursor..cursor + 4].try_into().unwrap()) as usize;
        cursor += 4 + len + 4;
    }
    let df_count = u64::from_le_bytes(bytes[cursor..cursor + 8].try_into().unwrap()) as usize;
    cursor += 8 + df_count * 4;
    let posting_terms = u64::from_le_bytes(bytes[cursor..cursor + 8].try_into().unwrap()) as usize;
    cursor += 8;
    for _ in 0..posting_terms {
        let rows = u64::from_le_bytes(bytes[cursor..cursor + 8].try_into().unwrap()) as usize;
        cursor += 8 + rows * 8;
    }
    assert_eq!(u32::from_le_bytes(bytes[cursor..cursor + 4].try_into().unwrap()), 5);
    cursor += 4;
    let offset_count = u64::from_le_bytes(bytes[cursor..cursor + 8].try_into().unwrap()) as usize;
    assert!(offset_count > 1);
    let second_offset = cursor + 8 + 4;
    invalid_positions[second_offset..second_offset + 4].copy_from_slice(&u32::MAX.to_le_bytes());
    let state_len = u64::from_le_bytes(bytes[128..136].try_into().unwrap()) as usize;
    let state_sha: [u8; 32] = sha2::Sha256::digest(
        &invalid_positions[state_start..state_start + state_len],
    )
    .into();
    invalid_positions[152..184].copy_from_slice(&state_sha);
    assert!(reject(&invalid_positions, &pinned.generation_id, &pinned.configuration_id));

    // An internally rehashed artifact is still rejected when the host pins the original root.
    assert!(NativeIndex::open_compiled_v2_bytes(
        &invalid_positions,
        &pinned.generation_id,
        &pinned.configuration_id,
        pinned.generation_sha256,
        written.artifact_sha256,
        limits,
    )
    .is_err());
}

#[test]
fn gnrf_v2_directory_record_counts_must_equal_source_count_before_state_decode() {
    // Directory entry i starts at 40 + 72 * i; its record count is the u64 at +24.
    const METADATA_RECORDS_AT: usize = 40 + 24;
    const STATE_RECORDS_AT: usize = 40 + 72 + 24;
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("generation-v2-record-counts.gnrf");
    let built = NativeIndex::build(spec(), fixture()).unwrap();
    let pinned = built.identity().clone();
    let limits = CompiledAdmissionLimits {
        max_artifact_bytes: 16 * 1024 * 1024,
        max_section_bytes: 8 * 1024 * 1024,
        max_decoded_state_bytes: 32 * 1024 * 1024,
        max_records: 1_000_000,
        max_string_bytes: 1024 * 1024,
    };
    let written = built.write_compiled_v2(&path, limits.max_artifact_bytes).unwrap();
    let bytes = std::fs::read(path).unwrap();
    let source_count = fixture().len() as u64;
    assert_eq!(
        &bytes[METADATA_RECORDS_AT..METADATA_RECORDS_AT + 8],
        &source_count.to_le_bytes()
    );
    assert_eq!(
        &bytes[STATE_RECORDS_AT..STATE_RECORDS_AT + 8],
        &source_count.to_le_bytes()
    );

    // Every candidate is re-hashed at the artifact root, so the only defect left is the count.
    let open_rehashed = |candidate: &[u8]| {
        let digest: [u8; 32] = sha2::Sha256::digest(candidate).into();
        NativeIndex::open_compiled_v2_bytes(
            candidate,
            &pinned.generation_id,
            &pinned.configuration_id,
            pinned.generation_sha256,
            digest,
            limits,
        )
    };
    assert!(open_rehashed(&bytes).is_ok(), "unmodified control must be admitted");

    const DISAGREE: &str = "GNRF v2 section record counts disagree with source identities";
    const OVER_LIMIT: &str = "GNRF v2 section record count exceeds caller limit";
    let cases: [(&str, usize, u64, &str); 6] = [
        ("metadata under", METADATA_RECORDS_AT, source_count - 1, DISAGREE),
        ("metadata over", METADATA_RECORDS_AT, source_count + 1, DISAGREE),
        ("state under", STATE_RECORDS_AT, source_count - 1, DISAGREE),
        ("state over", STATE_RECORDS_AT, source_count + 1, DISAGREE),
        ("state zero", STATE_RECORDS_AT, 0, DISAGREE),
        ("state excessive", STATE_RECORDS_AT, limits.max_records + 1, OVER_LIMIT),
    ];
    for (label, at, value, expected) in cases {
        let mut candidate = bytes.clone();
        candidate[at..at + 8].copy_from_slice(&value.to_le_bytes());
        match open_rehashed(&candidate) {
            Err(GenesisError::InvalidArtifact(message)) => {
                assert_eq!(message, expected, "case={label}")
            }
            Err(other) => panic!("case={label}: expected count refusal, got {other:?}"),
            Ok(_) => panic!("case={label}: directory count mismatch was admitted"),
        }
    }

    // The original root pin rejects the same candidate even without the re-hash.
    let mut unpinned = bytes.clone();
    unpinned[STATE_RECORDS_AT..STATE_RECORDS_AT + 8]
        .copy_from_slice(&(source_count + 1).to_le_bytes());
    assert!(NativeIndex::open_compiled_v2_bytes(
        &unpinned,
        &pinned.generation_id,
        &pinned.configuration_id,
        pinned.generation_sha256,
        written.artifact_sha256,
        limits,
    )
    .is_err());
}

#[test]
fn capabilities_report_the_activated_compiled_format_not_a_constant() {
    let temp = tempfile::tempdir().unwrap();
    let built = NativeIndex::build(spec(), fixture()).unwrap();
    let pinned = built.identity().clone();

    let source_built = built.capabilities();
    assert_eq!(source_built.activated_compiled_format_version, None);
    assert_eq!(source_built.supported_compiled_format_versions, &[1, 2]);

    let v1_path = temp.path().join("generation-v1.gnr");
    built.write_compiled(&v1_path).unwrap();
    let v1 = NativeIndex::open_compiled(
        &v1_path,
        &pinned.generation_id,
        &pinned.configuration_id,
        pinned.generation_sha256,
    )
    .unwrap();
    assert_eq!(v1.capabilities().activated_compiled_format_version, Some(1));
    assert_eq!(v1.capabilities().supported_compiled_format_versions, &[1, 2]);

    let limits = CompiledAdmissionLimits {
        max_artifact_bytes: 16 * 1024 * 1024,
        max_section_bytes: 8 * 1024 * 1024,
        max_decoded_state_bytes: 32 * 1024 * 1024,
        max_records: 1_000_000,
        max_string_bytes: 1024 * 1024,
    };
    let v2_path = temp.path().join("generation-v2.gnrf");
    let written = built.write_compiled_v2(&v2_path, limits.max_artifact_bytes).unwrap();
    let v2 = NativeIndex::open_compiled_v2(
        &v2_path,
        &pinned.generation_id,
        &pinned.configuration_id,
        pinned.generation_sha256,
        written.artifact_sha256,
        limits,
    )
    .unwrap();
    assert_eq!(v2.capabilities().activated_compiled_format_version, Some(2));
    assert_eq!(v2.capabilities().supported_compiled_format_versions, &[1, 2]);
}

fn gnrf_v2_limits_with_decoded(max_decoded_state_bytes: u64) -> CompiledAdmissionLimits {
    CompiledAdmissionLimits {
        max_artifact_bytes: 16 * 1024 * 1024,
        max_section_bytes: 8 * 1024 * 1024,
        max_decoded_state_bytes,
        max_records: 1_000_000,
        max_string_bytes: 1024 * 1024,
    }
}

#[test]
fn gnrf_v2_decoded_state_is_charged_before_allocation_at_an_exact_threshold() {
    const CEILING: u64 = 32 * 1024 * 1024;
    const DECODED_REFUSAL: &str = "decoded state exceeds caller allocation limit";
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("generation-v2-admission.gnrf");
    let built = NativeIndex::build(spec(), fixture()).unwrap();
    let pinned = built.identity().clone();
    built
        .write_compiled_v2(&path, gnrf_v2_limits_with_decoded(CEILING).max_artifact_bytes)
        .unwrap();
    let bytes = std::fs::read(path).unwrap();
    let open_with = |candidate: &[u8], limits: CompiledAdmissionLimits| {
        let digest: [u8; 32] = sha2::Sha256::digest(candidate).into();
        NativeIndex::open_compiled_v2_bytes(
            candidate,
            &pinned.generation_id,
            &pinned.configuration_id,
            pinned.generation_sha256,
            digest,
            limits,
        )
    };
    assert!(open_with(&bytes, gnrf_v2_limits_with_decoded(CEILING)).is_ok());
    assert!(open_with(&bytes, gnrf_v2_limits_with_decoded(0)).is_err());

    // Bisect for the smallest decoded budget that admits the artifact.
    let (mut refused, mut admitted) = (0u64, CEILING);
    while admitted - refused > 1 {
        let middle = refused + (admitted - refused) / 2;
        if open_with(&bytes, gnrf_v2_limits_with_decoded(middle)).is_ok() {
            admitted = middle;
        } else {
            refused = middle;
        }
    }
    assert!(admitted > 0 && admitted < CEILING, "threshold must be a real budget, got {admitted}");
    match open_with(&bytes, gnrf_v2_limits_with_decoded(admitted - 1)) {
        Ok(_) => panic!("one byte below the charged threshold was admitted"),
        Err(error) => assert!(format!("{error:?}").contains(DECODED_REFUSAL), "{error:?}"),
    }
    assert!(open_with(&bytes, gnrf_v2_limits_with_decoded(admitted)).is_ok());

    // A declared external_ids count of 2^30 is 8 GiB of u64 payload. The record limit is lifted so
    // that only the byte charge can refuse it; the refusal must arrive without allocating it.
    let state_start = u64::from_le_bytes(bytes[120..128].try_into().unwrap()) as usize;
    let state_len = u64::from_le_bytes(bytes[128..136].try_into().unwrap()) as usize;
    let mut crafted = bytes.clone();
    crafted[state_start + 4..state_start + 12].copy_from_slice(&(1u64 << 30).to_le_bytes());
    let state_sha: [u8; 32] =
        sha2::Sha256::digest(&crafted[state_start..state_start + state_len]).into();
    crafted[152..184].copy_from_slice(&state_sha);
    let uncounted = CompiledAdmissionLimits {
        max_records: u64::MAX / 4,
        ..gnrf_v2_limits_with_decoded(CEILING)
    };
    match open_with(&crafted, uncounted) {
        Ok(_) => panic!("an 8 GiB declared vector under a 32 MiB budget was admitted"),
        Err(error) => assert!(format!("{error:?}").contains(DECODED_REFUSAL), "{error:?}"),
    }
}

fn lexical_fixture() -> Vec<SourceRevisionInput> {
    let source = |doc_id, text: &str| SourceRevisionInput {
        namespace: "phoenix-synthetic".into(),
        resource_id: format!("lexical-{doc_id}"),
        doc_id,
        revision_id: 1,
        title: "Lexical channels".into(),
        text: text.into(),
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    };
    vec![
        source(
            21,
            "The checkpoint-seal-v3 runbook repeats the checkpoint seal and checkpoint_seal_v3 checks.",
        ),
        source(
            22,
            "Operators reviewed checkpoint-seal-v3 and sealed each checkpoint after the seal check.",
        ),
        source(
            23,
            "Repeated sealing repeats the checkpoint seal procedure for new checkpoints.",
        ),
    ]
}

#[test]
fn supported_configurations_populate_every_reachable_lexical_channel() {
    // Reachability, from the profile and acq tables: alias is set by the GEN and GEN+META
    // profiles; stem and compound come only from GEN-ACQ descendants; no profile sets the morph
    // quality, so morph is unreachable through supported construction and must stay empty.
    for configuration_id in crate::refinery_config::SUPPORTED_CONFIGURATION_IDS {
        let build = crate::refinery_config::resolve(configuration_id).unwrap();
        let spec = GenerationSpec {
            generation_id: format!("lexical-{configuration_id}"),
            configuration_id: (*configuration_id).into(),
            ..spec()
        };
        let index = NativeIndex::build(spec, lexical_fixture()).unwrap();
        let state: serde_json::Value =
            serde_json::from_slice(&index.gen_engine().to_refinery_state().unwrap()).unwrap();
        let rows = |channel: &str| state[channel].as_array().map_or(0, Vec::len);
        let (alias, morph, stem, compound) = (
            rows("alias_dict"),
            rows("morph_dict"),
            rows("stem_dict"),
            rows("compound_dict"),
        );
        eprintln!(
            "lexical-channels configuration={configuration_id} alias={alias} morph={morph} stem={stem} compound={compound}"
        );
        assert!(alias > 0, "{configuration_id}: alias channel is empty");
        assert_eq!(morph, 0, "{configuration_id}: morph channel populated but unreachable");
        let descendant = build.acq.is_some();
        assert_eq!(stem > 0, descendant, "{configuration_id}: stem channel");
        assert_eq!(compound > 0, descendant, "{configuration_id}: compound channel");
    }
}

fn posting_rows(state: &serde_json::Value, channel: &str) -> usize {
    state[channel]
        .as_array()
        .map_or(0, |terms| terms.iter().map(|rows| rows.as_array().map_or(0, Vec::len)).sum())
}

#[test]
fn lexical_channels_persist_in_v1_and_v2_and_answer_identically_without_rebuild() {
    let temp = tempfile::tempdir().unwrap();
    let limits = gnrf_v2_limits_with_decoded(32 * 1024 * 1024);
    for (slot, configuration_id) in crate::refinery_config::SUPPORTED_CONFIGURATION_IDS
        .iter()
        .enumerate()
    {
        let spec = GenerationSpec {
            generation_id: format!("lexical-roundtrip-{slot}"),
            configuration_id: (*configuration_id).into(),
            ..spec()
        };
        let built = NativeIndex::build(spec, lexical_fixture()).unwrap();
        let pinned = built.identity().clone();
        let built_state: serde_json::Value =
            serde_json::from_slice(&built.gen_engine().to_refinery_state().unwrap()).unwrap();
        for (channel, dictionary) in [
            ("alias", "alias_dict"),
            ("stem", "stem_dict"),
            ("compound", "compound_dict"),
        ] {
            let terms = built_state[dictionary].as_array().map_or(0, Vec::len);
            if terms > 0 {
                assert!(
                    posting_rows(&built_state, &format!("{channel}_postings")) > 0,
                    "{configuration_id}: {channel} dictionary has no postings"
                );
            }
        }

        let v1_path = temp.path().join(format!("lexical-{slot}-v1.gnr"));
        built.write_compiled(&v1_path).unwrap();
        let before = NativeIndex::source_index_build_count();
        let v1 = NativeIndex::open_compiled(
            &v1_path,
            &pinned.generation_id,
            &pinned.configuration_id,
            pinned.generation_sha256,
        )
        .unwrap();
        assert_eq!(
            NativeIndex::source_index_build_count(),
            before,
            "{configuration_id}: v1 activation rebuilt the source index"
        );
        assert_eq!(v1.capabilities().activated_compiled_format_version, Some(1));
        let v1_state: serde_json::Value =
            serde_json::from_slice(&v1.gen_engine().to_refinery_state().unwrap()).unwrap();
        assert_eq!(v1_state, built_state, "{configuration_id}: v1 logical state differs");

        let v2_path = temp.path().join(format!("lexical-{slot}-v2.gnrf"));
        let written = built.write_compiled_v2(&v2_path, limits.max_artifact_bytes).unwrap();
        let before = NativeIndex::source_index_build_count();
        let v2 = NativeIndex::open_compiled_v2(
            &v2_path,
            &pinned.generation_id,
            &pinned.configuration_id,
            pinned.generation_sha256,
            written.artifact_sha256,
            limits,
        )
        .unwrap();
        assert_eq!(
            NativeIndex::source_index_build_count(),
            before,
            "{configuration_id}: v2 activation rebuilt the source index"
        );
        assert_eq!(v2.capabilities().activated_compiled_format_version, Some(2));
        let v2_state: serde_json::Value =
            serde_json::from_slice(&v2.gen_engine().to_refinery_state().unwrap()).unwrap();
        assert_eq!(v2_state, built_state, "{configuration_id}: v2 logical state differs");

        for query in [
            "checkpoint seal",
            "checkpoint-seal-v3",
            "checkpoint_seal_v3",
            "repeat",
            "repeats",
            "sealed",
        ] {
            let expected = query_hits(&built, query);
            assert_eq!(query_hits(&v1, query), expected, "{configuration_id}: v1 query={query}");
            assert_eq!(query_hits(&v2, query), expected, "{configuration_id}: v2 query={query}");
        }
        assert!(
            !query_hits(&built, "checkpoint seal").unwrap().is_empty(),
            "{configuration_id}: canonical query has no hits"
        );
    }
}

struct AllowAll;
impl SourcePermissionGate for AllowAll {
    fn may_read(&self, _source: &crate::SourceIdentity) -> bool {
        true
    }
}

struct RevokeOnSecondCheck(Cell<u32>);
impl SourcePermissionGate for RevokeOnSecondCheck {
    fn may_read(&self, _source: &crate::SourceIdentity) -> bool {
        let count = self.0.get() + 1;
        self.0.set(count);
        count == 1
    }
}

struct FixtureProvider(String);
impl SourceRevisionProvider for FixtureProvider {
    fn read_revision(&self, _source: &crate::SourceIdentity) -> Result<Vec<u8>, String> {
        Ok(self.0.as_bytes().to_vec())
    }
}

#[test]
fn source_resolution_checks_binding_utf8_and_permission_again_before_return() {
    let built = NativeIndex::build(spec(), fixture()).unwrap();
    let source = &built.source_identities()[0];
    let binding = SourceBinding {
        doc_id: source.doc_id,
        revision_id: source.revision_id,
        content_blake3: Blake3Digest(source.content_blake3),
        span: SourceByteSpan::new(0, source.source_bytes).unwrap(),
    };
    let text = "Aster café 🌌 repeats repeated repeated; multibyte boundaries matter.";
    let start = text.find("café").unwrap() as u32;
    let end = start + "café".len() as u32;
    let exact = built
        .resolve_source_slice(
            binding,
            SourceByteSpan::new(start, end).unwrap(),
            &AllowAll,
            &FixtureProvider(text.into()),
        )
        .unwrap();
    assert_eq!(exact, "café".as_bytes());

    assert_eq!(
        built.resolve_source_slice(
            binding,
            SourceByteSpan::new(start + 4, end).unwrap(),
            &AllowAll,
            &FixtureProvider(text.into())
        ),
        Err(SourceResolutionError::InvalidUtf8Boundary)
    );
    assert_eq!(
        built.resolve_source_slice(
            binding,
            SourceByteSpan::new(start, end).unwrap(),
            &RevokeOnSecondCheck(Cell::new(0)),
            &FixtureProvider(text.into())
        ),
        Err(SourceResolutionError::PermissionRevoked)
    );
    let wrong = SourceBinding {
        revision_id: 2,
        ..binding
    };
    assert_eq!(
        built.resolve_source_slice(
            wrong,
            SourceByteSpan::new(start, end).unwrap(),
            &AllowAll,
            &FixtureProvider(text.into())
        ),
        Err(SourceResolutionError::BindingMismatch)
    );
}

fn write_reframed(path: &std::path::Path, metadata: &[u8], state: &[u8]) {
    use sha2::{Digest, Sha256};
    let mut bytes = vec![0u8; 156];
    bytes[..8].copy_from_slice(b"GNRF0001");
    bytes[8..12].copy_from_slice(&1_u32.to_le_bytes());
    bytes[12..20].copy_from_slice(&(metadata.len() as u64).to_le_bytes());
    bytes[20..28].copy_from_slice(&(state.len() as u64).to_le_bytes());
    bytes[28..60].copy_from_slice(&<[u8; 32]>::from(Sha256::digest(metadata)));
    bytes[60..92].copy_from_slice(blake3::hash(metadata).as_bytes());
    bytes[92..124].copy_from_slice(&<[u8; 32]>::from(Sha256::digest(state)));
    bytes[124..156].copy_from_slice(blake3::hash(state).as_bytes());
    bytes.extend_from_slice(metadata);
    bytes.extend_from_slice(state);
    std::fs::write(path, bytes).unwrap();
}

#[test]
fn framing_rejects_truncation_identity_changes_and_rehashed_invalid_offsets() {
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("generation.gnr");
    let built = NativeIndex::build(spec(), fixture()).unwrap();
    built.write_compiled(&path).unwrap();
    let identity = built.identity().clone();
    let bytes = std::fs::read(&path).unwrap();
    let metadata_len = u64::from_le_bytes(bytes[12..20].try_into().unwrap()) as usize;
    let metadata = &bytes[156..156 + metadata_len];
    let state = &bytes[156 + metadata_len..];

    assert!(NativeIndex::open_compiled(
        &path,
        "wrong-generation",
        &identity.configuration_id,
        identity.generation_sha256
    )
    .is_err());
    assert!(NativeIndex::open_compiled(
        &path,
        &identity.generation_id,
        "wrong-config",
        identity.generation_sha256
    )
    .is_err());
    assert!(NativeIndex::open_compiled(
        &path,
        &identity.generation_id,
        &identity.configuration_id,
        [0; 32]
    )
    .is_err());

    let truncated = temp.path().join("truncated.gnr");
    std::fs::write(&truncated, &bytes[..70]).unwrap();
    assert!(NativeIndex::open_compiled(
        &truncated,
        &identity.generation_id,
        &identity.configuration_id,
        identity.generation_sha256
    )
    .is_err());

    let bad_version = temp.path().join("bad-version.gnr");
    let mut bad_version_bytes = bytes.clone();
    bad_version_bytes[8..12].copy_from_slice(&2_u32.to_le_bytes());
    std::fs::write(&bad_version, bad_version_bytes).unwrap();
    assert!(NativeIndex::open_compiled(
        &bad_version,
        &identity.generation_id,
        &identity.configuration_id,
        identity.generation_sha256
    )
    .is_err());

    let bad_length = temp.path().join("bad-length.gnr");
    let mut bad_length_bytes = bytes.clone();
    bad_length_bytes[12..20].copy_from_slice(&u64::MAX.to_le_bytes());
    std::fs::write(&bad_length, bad_length_bytes).unwrap();
    assert!(NativeIndex::open_compiled(
        &bad_length,
        &identity.generation_id,
        &identity.configuration_id,
        identity.generation_sha256
    )
    .is_err());

    let mut invalid: serde_json::Value = serde_json::from_slice(state).unwrap();
    invalid["pos"]["namespaces"][0]["offsets"][1] = serde_json::json!(u32::MAX);
    let invalid_state = serde_json::to_vec(&invalid).unwrap();
    let invalid_path = temp.path().join("rehash-invalid.gnr");
    write_reframed(&invalid_path, metadata, &invalid_state);
    assert!(NativeIndex::open_compiled(
        &invalid_path,
        &identity.generation_id,
        &identity.configuration_id,
        identity.generation_sha256
    )
    .is_err());

    let mut invalid_counts: serde_json::Value = serde_json::from_slice(state).unwrap();
    invalid_counts["external_ids"]
        .as_array_mut()
        .unwrap()
        .push(serde_json::json!(99));
    let invalid_counts_state = serde_json::to_vec(&invalid_counts).unwrap();
    let invalid_counts_path = temp.path().join("rehash-invalid-counts.gnr");
    write_reframed(&invalid_counts_path, metadata, &invalid_counts_state);
    assert!(NativeIndex::open_compiled(
        &invalid_counts_path,
        &identity.generation_id,
        &identity.configuration_id,
        identity.generation_sha256
    )
    .is_err());

    let mut invalid_reference: serde_json::Value = serde_json::from_slice(metadata).unwrap();
    invalid_reference["sources"][0]["doc_id"] = serde_json::json!(999);
    let invalid_reference_bytes = serde_json::to_vec(&invalid_reference).unwrap();
    let invalid_reference_path = temp.path().join("rehash-invalid-reference.gnr");
    write_reframed(&invalid_reference_path, &invalid_reference_bytes, state);
    let invalid_metadata_digest: [u8; 32] = sha2::Sha256::digest(&invalid_reference_bytes).into();
    assert!(NativeIndex::open_compiled(
        &invalid_reference_path,
        &identity.generation_id,
        &identity.configuration_id,
        invalid_metadata_digest
    )
    .is_err());
}

#[test]
fn source_revision_identity_does_not_cross_generation_boundaries() {
    let original = NativeIndex::build(spec(), fixture()).unwrap();
    let old_source = &original.source_identities()[0];
    let old_binding = SourceBinding {
        doc_id: old_source.doc_id,
        revision_id: old_source.revision_id,
        content_blake3: Blake3Digest(old_source.content_blake3),
        span: SourceByteSpan::new(0, old_source.source_bytes).unwrap(),
    };
    let revision_text = "Aster revision two has different source bytes.".to_owned();
    let revision_two = NativeIndex::build(
        GenerationSpec {
            generation_id: "refinery-test-generation-02".into(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
        },
        vec![SourceRevisionInput {
            namespace: "phoenix-synthetic".into(),
            resource_id: "resource-6".into(),
            doc_id: 6,
            revision_id: 2,
            title: "Aster notes revision two".into(),
            text: revision_text.clone(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        }],
    )
    .unwrap();
    let current = &revision_two.source_identities()[0];
    assert_eq!(current.revision_id, 2);
    assert_ne!(current.content_blake3, old_source.content_blake3);
    assert_eq!(current.namespace, old_source.namespace);
    assert_eq!(current.resource_id, old_source.resource_id);
    assert_eq!(
        revision_two.resolve_source_slice(
            old_binding,
            SourceByteSpan::new(0, old_source.source_bytes).unwrap(),
            &AllowAll,
            &FixtureProvider(revision_text),
        ),
        Err(SourceResolutionError::BindingMismatch)
    );
}
