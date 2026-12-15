//! Independent synthetic data. No implementation test fixture is imported.
use ed25519_dalek::{Signer, SigningKey};
use rp02_projection_synthetic::{model::*, output::Packet, *};

pub const CANARIES: [&str; 5] = [
    "AUDIT_FORBIDDEN_TERM_41", "AUDIT_SECRET_ROW_73", "AUDIT_EXCEPTION_89",
    "C:\\audit-private\\path-97", "AUDIT_MOCK_CREDENTIAL_101",
];
pub fn id(bytes: &[u8]) -> Identity { Identity::of(bytes) }
pub fn bytes(value: &serde_json::Value) -> Vec<u8> {
    kammi_jcs::canonical(value).expect("audit fixture is valid canonical JSON")
}
pub fn value<T: serde::Serialize>(v: &T) -> serde_json::Value {
    serde_json::to_value(v).expect("audit fixture serialization")
}
pub struct Fixture {
    pub manifest: Manifest,
    pub raw: Vec<u8>,
    key: SigningKey,
}
impl Fixture {
    pub fn new() -> Self {
        // Fresh audit-only in-memory key. Never serialized, printed, reused as a
        // boundary key, or passed to an implementation signer.
        let mut seed = [0u8; 32];
        getrandom::getrandom(&mut seed).expect("audit entropy unavailable");
        let key = SigningKey::from_bytes(&seed);
        seed.fill(0);
        let event = EvidenceRef { kind: EvidenceKind::Event, identity: id(b"AUDIT_EVENT_V1") };
        let artifact = EvidenceRef { kind: EvidenceKind::Artifact, identity: id(b"AUDIT_APPROVED_ARTIFACT_V1") };
        let seal = EvidenceRef { kind: EvidenceKind::Seal, identity: id(b"AUDIT_SEAL_V1") };
        let metadata = SourceMetadata {
            custodian_key: Some(17), metadata_status: MetadataStatus::RegisteredIdentityRecorded,
            coverage_status: CoverageStatus::VerifiedMetadataOnly, evidence_refs: vec![event.clone()],
            relationships: vec![Relationship {
                source_key: 1, from_ref: seal.clone(), to_ref: artifact.clone(),
                relationship: RelationshipKind::RegisteredArtifactMember,
                evidence_refs: vec![event.clone()],
            }],
        };
        let raw = bytes(&serde_json::json!({
            "schema":"RP02_SYNTHETIC_MIXED_SOURCE_V1", "synthetic_only":true,
            "metadata":metadata, "opaque_body":CANARIES.join(";")
        }));
        let bindings = BindingTemplate {
            collection_grant_id: id(b"AUDIT_SYNTHETIC_GRANT_PLACEHOLDER"),
            policy_id:id(b"AUDIT_POLICY"), registry_manifest_id:id(b"AUDIT_REGISTRY"),
            custody_snapshot_id:seal.clone(), collector_manifest_id:id(b"AUDIT_COLLECTOR"),
            verifier_manifest_id:id(b"AUDIT_VERIFIER"), audit_receipt_id:id(b"AUDIT_RECEIPT"),
            library_acceptance_id:id(b"AUDIT_ACCEPTANCE"),
            signature_scheme_manifest_id:id(SIGNATURE_SCHEME), signer_key:29,
        };
        let mut release_ids = vec![event.identity,artifact.identity,seal.identity,
            bindings.collection_grant_id,bindings.policy_id,bindings.registry_manifest_id,
            bindings.collector_manifest_id,bindings.verifier_manifest_id,bindings.audit_receipt_id,
            bindings.library_acceptance_id,bindings.signature_scheme_manifest_id];
        release_ids.sort_unstable(); release_ids.dedup();
        let mut approved_evidence = vec![event.clone(),artifact.clone(),seal];
        approved_evidence.sort_unstable();
        let manifest = Manifest {
            schema:ManifestSchema::Rp02SyntheticSourceFieldManifestV1,synthetic_only:true,
            signer_public_key:key.verifying_key().to_bytes(), bindings,
            required_source_keys:vec![1,2],required_obligation_keys:vec![5],
            custodian_keys:vec![17],approved_evidence,release_ids,
            sources:vec![SourceSpec {
                source_key:1,input_id:Some(id(&raw)),approved_artifact_id:Some(artifact.identity),
                adapter:Adapter::SyntheticMetadataV1,pointers:POINTERS.to_vec(),expected_metadata:metadata,
            },SourceSpec {
                source_key:2,input_id:None,approved_artifact_id:None,
                adapter:Adapter::ExplicitUnresolvedV1,pointers:POINTERS.to_vec(),
                expected_metadata:SourceMetadata {
                    custodian_key:None,metadata_status:MetadataStatus::SourceBindingUnresolved,
                    coverage_status:CoverageStatus::InScopeUnresolved,
                    evidence_refs:vec![event.clone()],relationships:vec![],
                },
            }],
            obligations:vec![Obligation { obligation_key:5,source_key:Some(2),
                requirement:Requirement::SourceRegistryCoverage,status:ObligationStatus::Unresolved,
                evidence_refs:vec![event] }],
        };
        Self { manifest,raw,key }
    }
    pub fn bound(&self) -> Result<BoundManifest> { bind(&self.manifest) }
    pub fn draft(&self) -> Result<Draft> {
        collect(&self.bound()?, &[SourceInput { source_key:1,bytes:&self.raw }])
    }
    pub fn replace_raw(&mut self, raw:Vec<u8>) {
        self.manifest.sources[0].input_id=Some(id(&raw)); self.raw=raw;
    }
    pub fn packet(&self) -> Packet {
        // Build a signed packet independently. Never call implementation signing.
        let draft=self.draft().expect("audit valid draft");
        let signature=self.key.sign(&draft.payload).to_bytes();
        let envelope=bytes(&serde_json::json!({
            "schema":"RP02_CHIEF_METADATA_PROJECTION_ENVELOPE_V1",
            "payload_artifact_id":id(&draft.payload),"signature_artifact_id":id(&signature),
            "signature_scheme_manifest_id":self.manifest.bindings.signature_scheme_manifest_id,
            "signer_key":self.manifest.bindings.signer_key,"collection_receipt_id":id(&draft.receipt)
        }));
        Packet { payload:draft.payload,receipt:draft.receipt,signature,envelope }
    }
}
pub fn bind(m:&Manifest)->Result<BoundManifest>{
    let raw=bytes(&value(m)); bind_manifest(&raw,id(&raw))
}
pub fn clean(raw:&[u8])->bool {
    CANARIES.iter().all(|c|!raw.windows(c.len()).any(|w|w==c.as_bytes()))
}
