//! Closed, bounded synthetic wire types. No source-derived free text reaches output.
use kammi_jcs::Sha256Id;
use serde::{Deserialize, Deserializer, Serialize, Serializer};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Identity(pub Sha256Id);

impl Identity {
    pub fn of(bytes: &[u8]) -> Self { Self(kammi_jcs::raw_id(bytes)) }
}
impl Serialize for Identity {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        serializer.collect_str(&self.0)
    }
}
impl<'de> Deserialize<'de> for Identity {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let text = String::deserialize(deserializer)?;
        Sha256Id::parse(&text).map(Self).map_err(serde::de::Error::custom)
    }
}

macro_rules! codes {
    ($name:ident { $($variant:ident),+ $(,)? }) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
        #[serde(rename_all = "SCREAMING_SNAKE_CASE")]
        pub enum $name { $($variant),+ }
    }
}
codes!(EvidenceKind { Artifact, Event, Seal });
codes!(MetadataStatus {
    RegisteredIdentityRecorded, RegisteredSealRecorded, ExplicitCustodyRecordUnavailable,
    SourceBindingUnresolved, IntegrityRefusal
});
codes!(CoverageStatus { VerifiedMetadataOnly, InScopeUnresolved, OutOfScopeByAuthority });
codes!(RelationshipKind { DeclaredSourceReference, RegisteredSealParent, RegisteredArtifactMember });
codes!(Requirement {
    SourceRegistryCoverage, RegisteredIdentity, SealLineage, CustodianBinding,
    ApprovedMetadataAccess, SeparateContentAuthority, CrossRegistryReview,
    HistoryClosureRuling, TrustedBoundary, RuntimeSourceClosure, SigningBinding,
    ResourceBinding, IndependentAudit, ExactCollectionGrant
});
codes!(ObligationStatus { Unresolved, MetadataRequirementDocumented, ExplicitOwnerDispositionRecorded });
codes!(ReceiptStatus { CompleteMetadataOnly, Refused });
codes!(Refusal {
    None, SourceNotAuthorized, FieldNotAuthorized, ManifestIncomplete, UnknownLayout,
    DuplicateKey, MalformedInput, IntegrityMismatch, SourceUnavailable, ResourceLimit,
    IncompleteBatch, OutputSchemaFailure, IsolationFailure, UnresolvedBinding
});
impl Refusal {
    /// Fixed public diagnostics. Never use parser, IO or source errors as messages.
    pub const fn code(self) -> &'static str {
        match self {
            Self::None => "NONE", Self::SourceNotAuthorized => "SOURCE_NOT_AUTHORIZED",
            Self::FieldNotAuthorized => "FIELD_NOT_AUTHORIZED",
            Self::ManifestIncomplete => "MANIFEST_INCOMPLETE", Self::UnknownLayout => "UNKNOWN_LAYOUT",
            Self::DuplicateKey => "DUPLICATE_KEY", Self::MalformedInput => "MALFORMED_INPUT",
            Self::IntegrityMismatch => "INTEGRITY_MISMATCH", Self::SourceUnavailable => "SOURCE_UNAVAILABLE",
            Self::ResourceLimit => "RESOURCE_LIMIT", Self::IncompleteBatch => "INCOMPLETE_BATCH",
            Self::OutputSchemaFailure => "OUTPUT_SCHEMA_FAILURE", Self::IsolationFailure => "ISOLATION_FAILURE",
            Self::UnresolvedBinding => "UNRESOLVED_BINDING",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EvidenceRef { pub kind: EvidenceKind, pub identity: Identity }

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Source {
    pub source_key: u32,
    pub approved_artifact_id: Option<Identity>,
    pub custodian_key: Option<u32>,
    pub metadata_status: MetadataStatus,
    pub coverage_status: CoverageStatus,
    pub evidence_refs: Vec<EvidenceRef>,
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Relationship {
    pub source_key: u32,
    pub from_ref: EvidenceRef,
    pub to_ref: EvidenceRef,
    pub relationship: RelationshipKind,
    pub evidence_refs: Vec<EvidenceRef>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Obligation {
    pub obligation_key: u32,
    pub source_key: Option<u32>,
    pub requirement: Requirement,
    pub status: ObligationStatus,
    pub evidence_refs: Vec<EvidenceRef>,
}

/// This closed template omits the manifest and receipt identities to avoid self-reference.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BindingTemplate {
    pub collection_grant_id: Identity,
    pub policy_id: Identity,
    pub registry_manifest_id: Identity,
    pub custody_snapshot_id: EvidenceRef,
    pub collector_manifest_id: Identity,
    pub verifier_manifest_id: Identity,
    pub audit_receipt_id: Identity,
    pub library_acceptance_id: Identity,
    pub signature_scheme_manifest_id: Identity,
    pub signer_key: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Bindings {
    pub collection_grant_id: Identity,
    pub policy_id: Identity,
    pub source_field_manifest_id: Identity,
    pub registry_manifest_id: Identity,
    pub custody_snapshot_id: EvidenceRef,
    pub collector_manifest_id: Identity,
    pub verifier_manifest_id: Identity,
    pub audit_receipt_id: Identity,
    pub library_acceptance_id: Identity,
    pub collection_receipt_id: Identity,
    pub signature_scheme_manifest_id: Identity,
    pub signer_key: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Payload {
    pub schema: PayloadSchema,
    pub bindings: Bindings,
    pub sources: Vec<Source>,
    pub relationships: Vec<Relationship>,
    pub obligations: Vec<Obligation>,
    pub rp02_state: Paused,
    pub historical_completeness: Unresolved,
    pub semantic_overlap_measured: bool,
    pub capacity_claim_authorized: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Receipt {
    pub schema: ReceiptSchema,
    pub collection_grant_id: Identity,
    pub source_field_manifest_id: Identity,
    pub registry_manifest_id: Identity,
    pub custody_snapshot_id: EvidenceRef,
    pub collector_manifest_id: Identity,
    pub status: ReceiptStatus,
    pub refusal_code: Refusal,
    pub scope: MetadataOnly,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Envelope {
    pub schema: EnvelopeSchema,
    pub payload_artifact_id: Identity,
    pub signature_artifact_id: Identity,
    pub signature_scheme_manifest_id: Identity,
    pub signer_key: u32,
    pub collection_receipt_id: Identity,
}

codes!(PayloadSchema { Rp02ChiefMetadataProjectionPayloadV1 });
codes!(ReceiptSchema { Rp02ChiefMetadataCollectionReceiptV1 });
codes!(EnvelopeSchema { Rp02ChiefMetadataProjectionEnvelopeV1 });
codes!(ManifestSchema { Rp02SyntheticSourceFieldManifestV1 });
codes!(InputSchema { Rp02SyntheticMixedSourceV1 });
codes!(Paused { Paused });
codes!(Unresolved { Unresolved });
codes!(MetadataOnly { MetadataOnly });
codes!(Adapter { SyntheticMetadataV1, ExplicitUnresolvedV1 });

/// Fixed pointer vocabulary; arbitrary JSON pointers are unrepresentable.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum FieldPointer {
    #[serde(rename = "/metadata/custodian_key")] CustodianKey,
    #[serde(rename = "/metadata/metadata_status")] MetadataStatus,
    #[serde(rename = "/metadata/coverage_status")] CoverageStatus,
    #[serde(rename = "/metadata/evidence_refs")] EvidenceRefs,
    #[serde(rename = "/metadata/relationships")] Relationships,
}
pub const POINTERS: [FieldPointer; 5] = [
    FieldPointer::CustodianKey, FieldPointer::MetadataStatus, FieldPointer::CoverageStatus,
    FieldPointer::EvidenceRefs, FieldPointer::Relationships,
];

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SourceMetadata {
    pub custodian_key: Option<u32>,
    pub metadata_status: MetadataStatus,
    pub coverage_status: CoverageStatus,
    pub evidence_refs: Vec<EvidenceRef>,
    pub relationships: Vec<Relationship>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SourceSpec {
    pub source_key: u32,
    pub input_id: Option<Identity>,
    pub approved_artifact_id: Option<Identity>,
    pub adapter: Adapter,
    pub pointers: Vec<FieldPointer>,
    pub expected_metadata: SourceMetadata,
}

/// Source bytes may contain forbidden canaries only in this explicitly ignored string.
#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SyntheticInput {
    pub schema: InputSchema,
    pub synthetic_only: bool,
    pub metadata: SourceMetadata,
    #[serde(rename = "opaque_body")]
    pub ignored_opaque_body: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Manifest {
    pub schema: ManifestSchema,
    pub synthetic_only: bool,
    /// Private approved signer registry mapping; never serialized into public outputs.
    pub signer_public_key: [u8; 32],
    pub bindings: BindingTemplate,
    pub required_source_keys: Vec<u32>,
    pub required_obligation_keys: Vec<u32>,
    pub custodian_keys: Vec<u32>,
    pub approved_evidence: Vec<EvidenceRef>,
    pub release_ids: Vec<Identity>,
    pub sources: Vec<SourceSpec>,
    pub obligations: Vec<Obligation>,
}
