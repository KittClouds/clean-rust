//! Independent output verification and synthetic-only signing.
//! The collector binary neither calls signing nor contains the development seed.
use ed25519_dalek::{Signature, Verifier, VerifyingKey};
use crate::{canonical_bytes, expected_draft, parse_closed, BoundManifest, Draft, Result,
    MAX_OUTPUT_BYTES, SYNTHETIC_PUBLIC_KEY};
use crate::model::*;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Packet {
    pub payload: Vec<u8>,
    pub receipt: Vec<u8>,
    pub signature: [u8; 64],
    pub envelope: Vec<u8>,
}

impl Packet {
    pub fn entries(&self) -> [(&'static str, &[u8]); 4] {
        [("payload.json", &self.payload), ("signature.bin", &self.signature),
            ("envelope.json", &self.envelope), ("receipt.json", &self.receipt)]
    }
}

pub fn verify_draft(bound: &BoundManifest, draft: &Draft) -> Result<()> {
    let payload: Payload = parse_closed(&draft.payload, MAX_OUTPUT_BYTES)?;
    let receipt: Receipt = parse_closed(&draft.receipt, MAX_OUTPUT_BYTES)?;
    if payload.semantic_overlap_measured || payload.capacity_claim_authorized
        || receipt.status != ReceiptStatus::CompleteMetadataOnly || receipt.refusal_code != Refusal::None {
        return Err(Refusal::OutputSchemaFailure);
    }
    // Reconstruct exact schema, approved values, sorted complete source/obligation inventory,
    // explicit relationships, dynamic receipt binding and all grant/registry references.
    let expected = expected_draft(bound)?;
    if expected != *draft { return Err(Refusal::IntegrityMismatch); }
    Ok(())
}

fn envelope(bound: &BoundManifest, draft: &Draft, signature: &[u8; 64]) -> Result<Vec<u8>> {
    canonical_bytes(&Envelope {
        schema: EnvelopeSchema::Rp02ChiefMetadataProjectionEnvelopeV1,
        payload_artifact_id: Identity::of(&draft.payload), signature_artifact_id: Identity::of(signature),
        signature_scheme_manifest_id: bound.manifest().bindings.signature_scheme_manifest_id,
        signer_key: bound.manifest().bindings.signer_key, collection_receipt_id: Identity::of(&draft.receipt),
    })
}

/// Reads no source, secret, Library store or network. This verifies the complete approved
/// packet; successful integrity verification alone never proves a collection took place.
pub fn verify(bound: &BoundManifest, packet: &Packet) -> Result<()> {
    let draft = Draft { payload: packet.payload.clone(), receipt: packet.receipt.clone() };
    verify_draft(bound, &draft)?;
    let _: Envelope = parse_closed(&packet.envelope, MAX_OUTPUT_BYTES)?;
    if envelope(bound, &draft, &packet.signature)? != packet.envelope {
        return Err(Refusal::IntegrityMismatch);
    }
    let key = VerifyingKey::from_bytes(&SYNTHETIC_PUBLIC_KEY).map_err(|_| Refusal::UnresolvedBinding)?;
    // Same raw payload preimage and dalek verification rule as reviewed kammi-core/rules.rs.
    key.verify(&packet.payload, &Signature::from_bytes(&packet.signature))
        .map_err(|_| Refusal::IntegrityMismatch)
}

#[cfg(feature = "synthetic-signing")]
pub fn sign_synthetic(bound: &BoundManifest, draft: Draft, mut seed: [u8; 32]) -> Result<Packet> {
    use ed25519_dalek::{Signer, SigningKey};
    // RFC8032 test vector: public development material, never a Library credential.
    const DEVELOPMENT_SEED: [u8; 32] = [
        0x9d,0x61,0xb1,0x9d,0xef,0xfd,0x5a,0x60,0xba,0x84,0x4a,0xf4,0x92,0xec,0x2c,0xc4,
        0x44,0x49,0xc5,0x69,0x7b,0x32,0x69,0x19,0x70,0x3b,0xac,0x03,0x1c,0xae,0x7f,0x60,
    ];
    let is_development = seed == DEVELOPMENT_SEED;
    let key = SigningKey::from_bytes(&seed);
    seed.fill(0);
    if !is_development || key.verifying_key().as_bytes() != &SYNTHETIC_PUBLIC_KEY {
        return Err(Refusal::SourceNotAuthorized);
    }
    verify_draft(bound, &draft)?;
    let signature = key.sign(&draft.payload).to_bytes();
    let envelope = envelope(bound, &draft, &signature)?;
    let packet = Packet { payload: draft.payload, receipt: draft.receipt, signature, envelope };
    verify(bound, &packet)?;
    Ok(packet)
}
