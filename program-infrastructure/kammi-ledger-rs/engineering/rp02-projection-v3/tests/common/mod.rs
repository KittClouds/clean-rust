use rp02_projection_synthetic::{model::*, *};
fn identity(tag: &[u8]) -> Identity { Identity::of(tag) }
pub fn fixture() -> (Manifest, Vec<(u32, Vec<u8>)>) {
    let event = EvidenceRef { kind: EvidenceKind::Event, identity: identity(b"SYNTHETIC_EVENT") };
    let artifact = EvidenceRef { kind: EvidenceKind::Artifact, identity: identity(b"SYNTHETIC_APPROVED_ARTIFACT") };
    let seal = EvidenceRef { kind: EvidenceKind::Seal, identity: identity(b"SYNTHETIC_SEAL") };
    let relationship = Relationship {
        source_key: 1, from_ref: seal.clone(), to_ref: artifact.clone(),
        relationship: RelationshipKind::RegisteredArtifactMember, evidence_refs: vec![event.clone()],
    };
    let metadata = SourceMetadata {
        custodian_key: Some(7), metadata_status: MetadataStatus::RegisteredIdentityRecorded,
        coverage_status: CoverageStatus::VerifiedMetadataOnly, evidence_refs: vec![event.clone()],
        relationships: vec![relationship],
    };
    let input = serde_json::json!({
        "schema": "RP02_SYNTHETIC_MIXED_SOURCE_V1", "synthetic_only": true,
        "metadata": metadata, "opaque_body": "SYNTHETIC_FORBIDDEN_TERM; row=SECRET_ROW; C:\\synthetic\\exception-canary"
    });
    let raw = canonical_bytes(&input).unwrap();
    let sources = vec![
        SourceSpec { source_key: 1, input_id: Some(identity(&raw)), approved_artifact_id: Some(artifact.identity),
            adapter: Adapter::SyntheticMetadataV1, pointers: POINTERS.to_vec(), expected_metadata: metadata },
        SourceSpec { source_key: 2, input_id: None, approved_artifact_id: None,
            adapter: Adapter::ExplicitUnresolvedV1, pointers: POINTERS.to_vec(), expected_metadata: SourceMetadata {
                custodian_key: None, metadata_status: MetadataStatus::SourceBindingUnresolved,
                coverage_status: CoverageStatus::InScopeUnresolved, evidence_refs: vec![event.clone()], relationships: vec![],
            } },
    ];
    let bindings = BindingTemplate {
        collection_grant_id: identity(b"SYNTHETIC_GRANT"), policy_id: identity(b"SYNTHETIC_POLICY"),
        registry_manifest_id: identity(b"SYNTHETIC_REGISTRY"), custody_snapshot_id: seal.clone(),
        collector_manifest_id: identity(b"SYNTHETIC_COLLECTOR"), verifier_manifest_id: identity(b"SYNTHETIC_VERIFIER"),
        audit_receipt_id: identity(b"SYNTHETIC_AUDIT"), library_acceptance_id: identity(b"SYNTHETIC_ACCEPTANCE"),
        signature_scheme_manifest_id: identity(SIGNATURE_SCHEME), signer_key: 9,
    };
    let mut release_ids = vec![artifact.identity, event.identity, seal.identity,
        bindings.collection_grant_id, bindings.policy_id, bindings.registry_manifest_id,
        bindings.collector_manifest_id, bindings.verifier_manifest_id, bindings.audit_receipt_id,
        bindings.library_acceptance_id, bindings.signature_scheme_manifest_id];
    release_ids.sort_unstable(); release_ids.dedup();
    let mut approved_evidence = vec![event.clone(), artifact, seal];
    approved_evidence.sort_unstable();
    let manifest = Manifest {
        schema: ManifestSchema::Rp02SyntheticSourceFieldManifestV1, synthetic_only: true, bindings,
        // Public placeholder only. Windows setup binds a fresh private synthetic key before use.
        signer_public_key: [
            0xd7,0x5a,0x98,0x01,0x82,0xb1,0x0a,0xb7,0xd5,0x4b,0xfe,0xd3,0xc9,0x64,0x07,0x3a,
            0x0e,0xe1,0x72,0xf3,0xda,0xa6,0x23,0x25,0xaf,0x02,0x1a,0x68,0xf7,0x07,0x51,0x1a,
        ],
        required_source_keys: vec![1, 2], required_obligation_keys: vec![100], custodian_keys: vec![7],
        approved_evidence, release_ids, sources,
        obligations: vec![Obligation { obligation_key: 100, source_key: Some(2),
            requirement: Requirement::SourceRegistryCoverage, status: ObligationStatus::Unresolved,
            evidence_refs: vec![event] }],
    };
    (manifest, vec![(1, raw)])
}

