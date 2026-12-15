use genesis_core::{
    GenerationSpec, GenesisError, NativeIndex, SourceRevisionInput, SUPPORTED_CONFIGURATION_ID,
};
use sha2::{Digest, Sha256};

fn fixture() -> Vec<SourceRevisionInput> {
    [6_u64, 7]
        .into_iter()
        .map(|doc_id| SourceRevisionInput {
            namespace: "rf03-synthetic".into(),
            resource_id: format!("resource-{doc_id}"),
            doc_id,
            revision_id: 1,
            title: "Same bytes, distinct resource identities".into(),
            text: "café 🌌 and repeated source bytes".into(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect()
}

fn spec() -> GenerationSpec {
    GenerationSpec {
        generation_id: "rf03-identity-test-v1".into(),
        configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
        multi_field: true,
    }
}

#[test]
fn exact_artifact_root_is_required_for_compiled_reopen() {
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("generation.gnr");
    let built = NativeIndex::build(spec(), fixture()).unwrap();
    built.write_compiled(&path).unwrap();
    let identity = built.identity().clone();
    let bytes = std::fs::read(path).unwrap();
    let artifact_sha256: [u8; 32] = Sha256::digest(&bytes).into();
    let builds_before_open = NativeIndex::source_index_build_count();

    let reopened = NativeIndex::open_compiled_bytes(
        &bytes,
        &identity.generation_id,
        &identity.configuration_id,
        identity.generation_sha256,
        artifact_sha256,
        1024 * 1024,
    )
    .unwrap();
    assert_eq!(reopened.identity(), &identity);
    assert_eq!(
        NativeIndex::source_index_build_count(),
        builds_before_open,
        "compiled reopen must not call the source builder",
    );

    let mut rehashed = bytes.clone();
    let metadata_len = u64::from_le_bytes(rehashed[12..20].try_into().unwrap()) as usize;
    let metadata_end = 156 + metadata_len;
    let metadata = &mut rehashed[156..metadata_end];
    let source_id = b"resource-6";
    let position = metadata
        .windows(source_id.len())
        .position(|window| window == source_id)
        .unwrap();
    metadata[position + source_id.len() - 1] = b'X';
    let metadata_sha: [u8; 32] = Sha256::digest(&*metadata).into();
    let metadata_blake = *blake3::hash(&*metadata).as_bytes();
    rehashed[28..60].copy_from_slice(&metadata_sha);
    rehashed[60..92].copy_from_slice(&metadata_blake);
    let changed_artifact_sha: [u8; 32] = Sha256::digest(&rehashed).into();

    assert!(matches!(
        NativeIndex::open_compiled_bytes(
            &rehashed,
            &identity.generation_id,
            &identity.configuration_id,
            identity.generation_sha256,
            artifact_sha256,
            1024 * 1024,
        ),
        Err(GenesisError::IntegrityMismatch("compiled artifact root"))
    ));
    assert!(NativeIndex::open_compiled_bytes(
        &rehashed,
        &identity.generation_id,
        &identity.configuration_id,
        identity.generation_sha256,
        changed_artifact_sha,
        1024 * 1024,
    )
    .is_err());
}

#[test]
fn caller_admission_limit_rejects_oversized_representation() {
    let built = NativeIndex::build(spec(), fixture()).unwrap();
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("generation.gnr");
    built.write_compiled(&path).unwrap();
    let identity = built.identity().clone();
    let bytes = std::fs::read(path).unwrap();
    let artifact_sha256: [u8; 32] = Sha256::digest(&bytes).into();

    assert!(matches!(
        NativeIndex::open_compiled_bytes(
            &bytes,
            &identity.generation_id,
            &identity.configuration_id,
            identity.generation_sha256,
            artifact_sha256,
            (bytes.len() - 1) as u64,
        ),
        Err(GenesisError::InvalidArtifact(
            "compiled artifact exceeds caller admission limit"
        ))
    ));
}
