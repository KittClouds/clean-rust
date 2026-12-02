//! SOURCE-ONLY synthetic prototype. No grant, OS isolation or scientific authority is created here.
//! The trusted broker must separately freeze this manifest, grant, dependency closure and roles.
pub mod io;
pub mod model;
pub mod output;
#[cfg(windows)]
pub mod windows;

use hashbrown::HashSet;
use kammi_jcs::{canonical, strict_json, JcsError};
use model::*;
use serde::{de::DeserializeOwned, Serialize};

pub type Result<T> = std::result::Result<T, Refusal>;
pub const MAX_MANIFEST_BYTES: usize = 131_072;
pub const MAX_SOURCE_BYTES: usize = 65_536;
pub const MAX_OUTPUT_BYTES: usize = 524_288;
pub const MAX_BATCH_BYTES: usize = 4_194_304;
pub const MAX_SOURCES: usize = 64;
pub const MAX_OBLIGATIONS: usize = 128;
pub const MAX_EVIDENCE: usize = 512;
pub const MAX_RELATIONSHIPS: usize = 256;
pub const MAX_REFS: usize = 32;

/// Fixed synthetic public key from RFC 8032 test 1. This has no production trust.
pub const SYNTHETIC_PUBLIC_KEY: [u8; 32] = [
    0xd7,0x5a,0x98,0x01,0x82,0xb1,0x0a,0xb7,0xd5,0x4b,0xfe,0xd3,0xc9,0x64,0x07,0x3a,
    0x0e,0xe1,0x72,0xf3,0xda,0xa6,0x23,0x25,0xaf,0x02,0x1a,0x68,0xf7,0x07,0x51,0x1a,
];

/// Raw-byte Ed25519, deterministic dalek Signer, fixed raw 64-byte detached signature.
/// The manifest must name exactly this scheme artifact, itself canonical Library JSON.
pub const SIGNATURE_SCHEME: &[u8] = br#"{"algorithm":"ED25519","canonicalization":"KAMMI_JCS_0_1_0","encoding":"RAW_64_BYTES","preimage":"EXACT_PAYLOAD_ARTIFACT_BYTES","schema":"RP02_SYNTHETIC_SIGNATURE_SCHEME_V1","synthetic_only":true}"#;

/// Owned data parsed and validated once; fields are private to prevent unchecked construction.
pub struct BoundManifest { manifest: Manifest, identity: Identity }
impl BoundManifest {
    pub fn manifest(&self) -> &Manifest { &self.manifest }
    pub fn identity(&self) -> Identity { self.identity }
}

/// Read scope is exactly the ordered available subset of the frozen source registry.
pub struct SourceInput<'a> { pub source_key: u32, pub bytes: &'a [u8] }

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Draft { pub payload: Vec<u8>, pub receipt: Vec<u8> }

/// Parses with Library duplicate-key/Unicode/number semantics, then enforces required nullable
/// fields too: serde's implicit missing-Option default must not weaken the closed wire schema.
pub fn parse_closed<T: DeserializeOwned + Serialize>(raw: &[u8], limit: usize) -> Result<T> {
    if raw.is_empty() || raw.len() > limit { return Err(Refusal::ResourceLimit); }
    if memchr::memchr(0, raw).is_some() { return Err(Refusal::MalformedInput); }
    let value = strict_json(raw).map_err(|error| match error {
        JcsError::DuplicateKey(_) => Refusal::DuplicateKey,
        JcsError::TooDeep(_) => Refusal::ResourceLimit,
        _ => Refusal::MalformedInput,
    })?;
    let parsed: T = serde_json::from_value(value.clone()).map_err(|_| Refusal::UnknownLayout)?;
    let reconstructed = serde_json::to_value(&parsed).map_err(|_| Refusal::OutputSchemaFailure)?;
    if value != reconstructed { return Err(Refusal::UnknownLayout); }
    Ok(parsed)
}

pub fn canonical_bytes<T: Serialize>(value: &T) -> Result<Vec<u8>> {
    let value = serde_json::to_value(value).map_err(|_| Refusal::OutputSchemaFailure)?;
    let bytes = canonical(&value).map_err(|_| Refusal::OutputSchemaFailure)?;
    if bytes.len() > MAX_OUTPUT_BYTES { return Err(Refusal::ResourceLimit); }
    Ok(bytes)
}

pub fn bind_manifest(raw: &[u8], expected: Identity) -> Result<BoundManifest> {
    if Identity::of(raw) != expected { return Err(Refusal::IntegrityMismatch); }
    let manifest: Manifest = parse_closed(raw, MAX_MANIFEST_BYTES)?;
    if canonical_bytes(&manifest)? != raw { return Err(Refusal::MalformedInput); }
    validate_manifest(&manifest)?;
    Ok(BoundManifest { manifest, identity: expected })
}

fn strictly_sorted<T: Ord>(items: &[T]) -> bool { items.windows(2).all(|w| w[0] < w[1]) }
fn require(condition: bool, refusal: Refusal) -> Result<()> {
    if condition { Ok(()) } else { Err(refusal) }
}

fn refs_allowed(refs: &[EvidenceRef], registry: &HashSet<&EvidenceRef>) -> Result<()> {
    require(!refs.is_empty() && refs.len() <= MAX_REFS && strictly_sorted(refs), Refusal::ManifestIncomplete)?;
    require(refs.iter().all(|reference| registry.contains(reference)), Refusal::SourceNotAuthorized)
}

fn validate_manifest(m: &Manifest) -> Result<()> {
    require(m.synthetic_only, Refusal::SourceNotAuthorized)?;
    require(!m.sources.is_empty() && m.sources.len() <= MAX_SOURCES, Refusal::ResourceLimit)?;
    require(!m.obligations.is_empty() && m.obligations.len() <= MAX_OBLIGATIONS, Refusal::ResourceLimit)?;
    require(!m.approved_evidence.is_empty() && m.approved_evidence.len() <= MAX_EVIDENCE
        && strictly_sorted(&m.approved_evidence), Refusal::ManifestIncomplete)?;
    require(!m.release_ids.is_empty() && m.release_ids.len() <= 1024 && strictly_sorted(&m.release_ids)
        && strictly_sorted(&m.custodian_keys) && !m.custodian_keys.is_empty()
        && m.custodian_keys.len() <= MAX_SOURCES, Refusal::ManifestIncomplete)?;
    require(strictly_sorted(&m.required_source_keys) && m.required_source_keys.len() == m.sources.len()
        && m.required_source_keys.iter().copied().eq(m.sources.iter().map(|s| s.source_key)), Refusal::IncompleteBatch)?;
    require(strictly_sorted(&m.required_obligation_keys) && m.required_obligation_keys.len() == m.obligations.len()
        && m.required_obligation_keys.iter().copied().eq(m.obligations.iter().map(|o| o.obligation_key)), Refusal::ManifestIncomplete)?;
    let registry: HashSet<&EvidenceRef> = m.approved_evidence.iter().collect();
    let released: HashSet<Identity> = m.release_ids.iter().copied().collect();
    require(m.approved_evidence.iter().all(|r| released.contains(&r.identity)), Refusal::SourceNotAuthorized)?;
    let b = &m.bindings;
    let ids = [b.collection_grant_id, b.policy_id, b.registry_manifest_id,
        b.collector_manifest_id, b.verifier_manifest_id, b.audit_receipt_id,
        b.library_acceptance_id, b.signature_scheme_manifest_id];
    require(ids.iter().all(|id| released.contains(id)) && registry.contains(&b.custody_snapshot_id), Refusal::UnresolvedBinding)?;
    require(b.signature_scheme_manifest_id == Identity::of(SIGNATURE_SCHEME), Refusal::UnresolvedBinding)?;
    let source_keys: HashSet<u32> = m.required_source_keys.iter().copied().collect();
    let mut relationship_count = 0usize;
    for spec in &m.sources {
        require(spec.pointers.as_slice() == POINTERS.as_slice(), Refusal::FieldNotAuthorized)?;
        if let Some(id) = spec.approved_artifact_id {
            require(released.contains(&id) && registry.contains(&EvidenceRef { kind: EvidenceKind::Artifact, identity: id }), Refusal::SourceNotAuthorized)?;
        }
        let metadata = &spec.expected_metadata;
        if let Some(custodian) = metadata.custodian_key {
            require(m.custodian_keys.binary_search(&custodian).is_ok(), Refusal::SourceNotAuthorized)?;
        }
        refs_allowed(&metadata.evidence_refs, &registry)?;
        match spec.adapter {
            Adapter::SyntheticMetadataV1 => {
                require(spec.input_id.is_some() && spec.approved_artifact_id.is_some(), Refusal::ManifestIncomplete)?;
                require(matches!(metadata.metadata_status, MetadataStatus::RegisteredIdentityRecorded | MetadataStatus::RegisteredSealRecorded)
                    && metadata.custodian_key.is_some(), Refusal::ManifestIncomplete)?;
            }
            Adapter::ExplicitUnresolvedV1 => {
                require(spec.input_id.is_none() && metadata.coverage_status == CoverageStatus::InScopeUnresolved
                    && matches!(metadata.metadata_status, MetadataStatus::SourceBindingUnresolved | MetadataStatus::ExplicitCustodyRecordUnavailable)
                    && metadata.relationships.is_empty(), Refusal::ManifestIncomplete)?;
                require(m.obligations.iter().any(|o| o.source_key == Some(spec.source_key)
                    && o.status == ObligationStatus::Unresolved), Refusal::ManifestIncomplete)?;
            }
        }
        require(strictly_sorted(&metadata.relationships), Refusal::ManifestIncomplete)?;
        relationship_count = relationship_count.checked_add(metadata.relationships.len()).ok_or(Refusal::ResourceLimit)?;
        require(relationship_count <= MAX_RELATIONSHIPS, Refusal::ResourceLimit)?;
        for rel in &metadata.relationships {
            require(rel.source_key == spec.source_key && registry.contains(&rel.from_ref)
                && registry.contains(&rel.to_ref), Refusal::SourceNotAuthorized)?;
            refs_allowed(&rel.evidence_refs, &registry)?;
            match rel.relationship {
                RelationshipKind::RegisteredSealParent => require(rel.from_ref.kind == EvidenceKind::Seal
                    && rel.to_ref.kind == EvidenceKind::Seal && rel.from_ref != rel.to_ref, Refusal::UnknownLayout)?,
                RelationshipKind::RegisteredArtifactMember => require(rel.from_ref.kind == EvidenceKind::Seal
                    && rel.to_ref.kind == EvidenceKind::Artifact, Refusal::UnknownLayout)?,
                RelationshipKind::DeclaredSourceReference => {}
            }
        }
    }
    for obligation in &m.obligations {
        require(obligation.source_key.is_none_or(|key| source_keys.contains(&key)), Refusal::SourceNotAuthorized)?;
        refs_allowed(&obligation.evidence_refs, &registry)?;
    }
    Ok(())
}

pub fn collect(bound: &BoundManifest, inputs: &[SourceInput<'_>]) -> Result<Draft> {
    let m = &bound.manifest;
    require(inputs.len() == m.sources.iter().filter(|s| s.input_id.is_some()).count(), Refusal::IncompleteBatch)?;
    let mut input_index = 0;
    let mut total_bytes = 0usize;
    for spec in &m.sources {
        if let Some(expected_id) = spec.input_id {
            let input = inputs.get(input_index).ok_or(Refusal::IncompleteBatch)?;
            require(input.source_key == spec.source_key, Refusal::SourceNotAuthorized)?;
            total_bytes = total_bytes.checked_add(input.bytes.len()).ok_or(Refusal::ResourceLimit)?;
            require(total_bytes <= MAX_BATCH_BYTES && input.bytes.len() <= MAX_SOURCE_BYTES, Refusal::ResourceLimit)?;
            require(Identity::of(input.bytes) == expected_id, Refusal::IntegrityMismatch)?;
            let parsed: SyntheticInput = parse_closed(input.bytes, MAX_SOURCE_BYTES)?;
            require(parsed.synthetic_only, Refusal::SourceNotAuthorized)?;
            require(parsed.metadata == spec.expected_metadata, Refusal::FieldNotAuthorized)?;
            input_index += 1;
        }
    }
    expected_draft(bound)
}

/// Verifier reconstructs solely from the approved manifest and outputs, never raw sources.
pub(crate) fn expected_draft(bound: &BoundManifest) -> Result<Draft> {
    let m = &bound.manifest;
    let b = &m.bindings;
    let receipt = Receipt {
        schema: ReceiptSchema::Rp02ChiefMetadataCollectionReceiptV1,
        collection_grant_id: b.collection_grant_id, source_field_manifest_id: bound.identity,
        registry_manifest_id: b.registry_manifest_id, custody_snapshot_id: b.custody_snapshot_id.clone(),
        collector_manifest_id: b.collector_manifest_id, status: ReceiptStatus::CompleteMetadataOnly,
        refusal_code: Refusal::None, scope: MetadataOnly::MetadataOnly,
    };
    let receipt = canonical_bytes(&receipt)?;
    let bindings = Bindings {
        collection_grant_id: b.collection_grant_id, policy_id: b.policy_id,
        source_field_manifest_id: bound.identity, registry_manifest_id: b.registry_manifest_id,
        custody_snapshot_id: b.custody_snapshot_id.clone(), collector_manifest_id: b.collector_manifest_id,
        verifier_manifest_id: b.verifier_manifest_id, audit_receipt_id: b.audit_receipt_id,
        library_acceptance_id: b.library_acceptance_id, collection_receipt_id: Identity::of(&receipt),
        signature_scheme_manifest_id: b.signature_scheme_manifest_id, signer_key: b.signer_key,
    };
    let sources = m.sources.iter().map(|s| Source {
        source_key: s.source_key, approved_artifact_id: s.approved_artifact_id,
        custodian_key: s.expected_metadata.custodian_key,
        metadata_status: s.expected_metadata.metadata_status, coverage_status: s.expected_metadata.coverage_status,
        evidence_refs: s.expected_metadata.evidence_refs.clone(),
    }).collect();
    let relationships = m.sources.iter().flat_map(|s| s.expected_metadata.relationships.iter().cloned()).collect();
    let payload = Payload {
        schema: PayloadSchema::Rp02ChiefMetadataProjectionPayloadV1, bindings, sources, relationships,
        obligations: m.obligations.clone(), rp02_state: Paused::Paused,
        historical_completeness: Unresolved::Unresolved, semantic_overlap_measured: false,
        capacity_claim_authorized: false,
    };
    Ok(Draft { payload: canonical_bytes(&payload)?, receipt })
}

/// Private bounded refusal receipt. It is never part of a public projection packet.
pub fn refusal_receipt(bound: &BoundManifest, refusal: Refusal) -> Result<Vec<u8>> {
    require(refusal != Refusal::None, Refusal::OutputSchemaFailure)?;
    let b = &bound.manifest.bindings;
    canonical_bytes(&Receipt {
        schema: ReceiptSchema::Rp02ChiefMetadataCollectionReceiptV1,
        collection_grant_id: b.collection_grant_id, source_field_manifest_id: bound.identity,
        registry_manifest_id: b.registry_manifest_id, custody_snapshot_id: b.custody_snapshot_id.clone(),
        collector_manifest_id: b.collector_manifest_id, status: ReceiptStatus::Refused,
        refusal_code: refusal, scope: MetadataOnly::MetadataOnly,
    })
}

/// Source filenames are derived from registry integers, never input paths or text.
pub fn source_filename(key: u32) -> String { format!("synthetic-source-{key:08x}.json") }

/// CLI errors are a single closed code; no error chain, path, key or panic payload is exposed.
pub fn cli_exit(result: Result<()>) {
    use std::io::Write;
    match result {
        Ok(()) => { let _ = std::io::stdout().lock().write_all(b"COMPLETE_METADATA_ONLY\n"); }
        Err(refusal) => {
            let mut stderr = std::io::stderr().lock();
            let _ = stderr.write_all(refusal.code().as_bytes());
            let _ = stderr.write_all(b"\n");
            std::process::exit(2);
        }
    }
}

/// Panic diagnostics must not expose parser traces, paths or synthetic canaries.
pub fn install_bounded_panic_hook() {
    std::panic::set_hook(Box::new(|_| {
        use std::io::Write;
        let _ = std::io::stderr().lock().write_all(b"MALFORMED_INPUT\n");
    }));
}
