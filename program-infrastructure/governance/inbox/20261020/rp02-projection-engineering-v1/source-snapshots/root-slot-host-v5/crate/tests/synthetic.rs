//! Authored synthetic-only tests. Running them requires a separate exact Chief grant.
use rp02_projection_synthetic::{model::*, output, *};

mod common;
use common::fixture;
fn identity(tag: &[u8]) -> Identity { Identity::of(tag) }

fn bound(manifest: &Manifest) -> Result<BoundManifest> {
    let raw = canonical_bytes(manifest)?;
    bind_manifest(&raw, identity(&raw))
}

fn draft(manifest: &Manifest, inputs: &[(u32, Vec<u8>)]) -> Result<Draft> {
    let bound = bound(manifest)?;
    let inputs: Vec<_> = inputs.iter().map(|(key, bytes)| SourceInput { source_key: *key, bytes }).collect();
    collect(&bound, &inputs)
}

#[test]
fn complete_deterministic_projection_preserves_unknown_and_excludes_canaries() {
    let (manifest, inputs) = fixture();
    let first = draft(&manifest, &inputs).unwrap();
    assert_eq!(first, draft(&manifest, &inputs).unwrap());
    let payload: Payload = parse_closed(&first.payload, MAX_OUTPUT_BYTES).unwrap();
    assert_eq!(payload.sources.len(), 2);
    assert_eq!(payload.sources[1].metadata_status, MetadataStatus::SourceBindingUnresolved);
    assert_eq!(payload.sources[1].approved_artifact_id, None);
    assert_eq!(payload.historical_completeness, Unresolved::Unresolved);
    assert!(!payload.semantic_overlap_measured && !payload.capacity_claim_authorized);
    for bytes in [&first.payload, &first.receipt] {
        let text = std::str::from_utf8(bytes).unwrap();
        for canary in ["SYNTHETIC_FORBIDDEN_TERM", "SECRET_ROW", "exception-canary", "opaque_body", "C:\\synthetic"] {
            assert!(!text.contains(canary));
        }
        assert!(kammi_jcs::is_canonical(bytes));
    }
    output::verify_draft(&bound(&manifest).unwrap(), &first).unwrap();
}

#[test]
fn signature_scheme_is_already_library_canonical() {
    assert!(kammi_jcs::is_canonical(SIGNATURE_SCHEME));
}

#[test]
fn duplicate_keys_include_escaped_equivalents_and_nested_opaque_input() {
    for raw in [br#"{"a":1,"a":2}"#.as_slice(), br#"{"a":1,"\u0061":2}"#,
        br#"{"metadata":{"x":1,"x":2}}"#] {
        assert_eq!(parse_closed::<serde_json::Value>(raw, MAX_SOURCE_BYTES).unwrap_err(), Refusal::DuplicateKey);
    }
}

#[test]
fn malformed_unicode_and_unsafe_integers_are_bounded_refusals() {
    for raw in [br#"{"a":"\ud800"}"#.as_slice(), br#"{"a":9007199254740992}"#,
        br#"{"a":1e999}"#, b"\xff", b"{}\0"] {
        assert_eq!(parse_closed::<serde_json::Value>(raw, MAX_SOURCE_BYTES).unwrap_err(), Refusal::MalformedInput);
    }
    assert_eq!(parse_closed::<serde_json::Value>(&vec![b' '; MAX_SOURCE_BYTES + 1], MAX_SOURCE_BYTES).unwrap_err(), Refusal::ResourceLimit);
}

#[test]
fn manifests_reject_omissions_duplicates_non_synthetic_and_wrong_schemes() {
    let (baseline, _) = fixture();
    let mut manifest = baseline.clone(); manifest.synthetic_only = false;
    assert!(bound(&manifest).is_err());
    let mut manifest = baseline.clone(); manifest.sources.pop();
    assert!(bound(&manifest).is_err());
    let mut manifest = baseline.clone(); manifest.obligations.clear();
    assert!(bound(&manifest).is_err());
    let mut manifest = baseline.clone(); manifest.required_obligation_keys.push(101);
    assert!(bound(&manifest).is_err());
    let mut manifest = baseline.clone(); manifest.sources[0].pointers.pop();
    assert!(bound(&manifest).is_err());
    let mut manifest = baseline.clone(); manifest.sources[1].source_key = 1;
    assert!(bound(&manifest).is_err());
    let mut manifest = baseline.clone(); manifest.approved_evidence.push(manifest.approved_evidence[0].clone());
    assert!(bound(&manifest).is_err());
    let mut manifest = baseline.clone(); manifest.bindings.signature_scheme_manifest_id = identity(b"BAD_SCHEME");
    manifest.release_ids.push(identity(b"BAD_SCHEME")); manifest.release_ids.sort_unstable();
    assert!(bound(&manifest).is_err());
}

#[test]
fn every_projected_identity_must_be_approved_for_release() {
    let (baseline, _) = fixture();
    for index in 0..baseline.release_ids.len() {
        let mut manifest = baseline.clone(); manifest.release_ids.remove(index);
        assert!(bound(&manifest).is_err());
    }
    let mut manifest = baseline.clone();
    manifest.sources[0].approved_artifact_id = Some(identity(b"UNAPPROVED_SOURCE_IDENTITY"));
    assert!(bound(&manifest).is_err());
    let mut manifest = baseline.clone(); manifest.sources[0].expected_metadata.custodian_key = Some(8);
    assert!(bound(&manifest).is_err());
}

#[test]
fn relationship_endpoints_must_exist_have_kind_and_correct_source() {
    let (baseline, _) = fixture();
    let mut manifest = baseline.clone();
    manifest.sources[0].expected_metadata.relationships[0].source_key = 2;
    assert!(bound(&manifest).is_err());
    let mut manifest = baseline.clone();
    manifest.sources[0].expected_metadata.relationships[0].relationship = RelationshipKind::RegisteredSealParent;
    assert!(bound(&manifest).is_err());
    let mut manifest = baseline.clone();
    manifest.sources[0].expected_metadata.relationships[0].to_ref.identity = identity(b"UNREGISTERED_ENDPOINT");
    assert!(bound(&manifest).is_err());
}

#[test]
fn null_fields_are_required_in_payload_and_obligations() {
    let (manifest, inputs) = fixture();
    let original = draft(&manifest, &inputs).unwrap();
    for pointer in ["/sources/1", "/obligations/0"] {
        let fields: &[&str] = if pointer.starts_with("/sources") { &["approved_artifact_id", "custodian_key"] } else { &["source_key"] };
        for field in fields {
            let mut value = kammi_jcs::strict_json(&original.payload).unwrap();
            value.pointer_mut(pointer).unwrap().as_object_mut().unwrap().remove(*field);
            let raw = canonical_bytes(&value).unwrap();
            assert!(parse_closed::<Payload>(&raw, MAX_OUTPUT_BYTES).is_err());
        }
    }
}

#[test]
fn unknown_fields_layouts_codes_and_free_text_metadata_are_rejected() {
    let (mut manifest, mut inputs) = fixture();
    let original = kammi_jcs::strict_json(&inputs[0].1).unwrap();
    for (pointer, key, value) in [
        ("", "unapproved", serde_json::json!("CANARY")),
        ("/metadata", "terms", serde_json::json!(["CANARY"])),
        ("", "schema", serde_json::json!("UNKNOWN_VERSION")),
        ("/metadata", "metadata_status", serde_json::json!("CANARY")),
        ("", "synthetic_only", serde_json::json!(false)),
    ] {
        let mut input = original.clone();
        input.pointer_mut(pointer).unwrap().as_object_mut().unwrap().insert(key.into(), value);
        inputs[0].1 = canonical_bytes(&input).unwrap();
        manifest.sources[0].input_id = Some(identity(&inputs[0].1));
        assert!(draft(&manifest, &inputs).is_err());
    }
}

#[test]
fn whole_batch_rejects_missing_additional_duplicate_wrong_hash_and_unresolved_inputs() {
    let (manifest, inputs) = fixture();
    assert!(draft(&manifest, &[]).is_err());
    let mut changed = inputs.clone(); changed.push(inputs[0].clone());
    assert!(draft(&manifest, &changed).is_err());
    let mut changed = inputs.clone(); changed[0].0 = 2;
    assert!(draft(&manifest, &changed).is_err());
    let mut changed = inputs.clone(); changed[0].1.push(b' ');
    assert!(draft(&manifest, &changed).is_err());
    let raw = canonical_bytes(&manifest).unwrap();
    assert!(bind_manifest(&raw, identity(b"DIFFERENT_MANIFEST")).is_err());
}

#[test]
fn verifier_reconstructs_claims_receipt_hash_bindings_and_exact_canonical_bytes() {
    let (manifest, inputs) = fixture();
    let bound = bound(&manifest).unwrap();
    let original = draft(&manifest, &inputs).unwrap();
    for pointer in ["/semantic_overlap_measured", "/capacity_claim_authorized"] {
        let mut forged = original.clone();
        let mut payload = kammi_jcs::strict_json(&forged.payload).unwrap();
        *payload.pointer_mut(pointer).unwrap() = serde_json::json!(true);
        forged.payload = canonical_bytes(&payload).unwrap();
        assert!(output::verify_draft(&bound, &forged).is_err());
    }
    let mut forged = original.clone(); forged.payload.push(b' ');
    assert!(output::verify_draft(&bound, &forged).is_err());
    let mut forged = original.clone(); forged.receipt = refusal_receipt(&bound, Refusal::SourceUnavailable).unwrap();
    assert!(output::verify_draft(&bound, &forged).is_err());
    let mut forged = original.clone();
    let mut value = kammi_jcs::strict_json(&forged.payload).unwrap();
    value["sources"].as_array_mut().unwrap().pop();
    forged.payload = canonical_bytes(&value).unwrap();
    assert!(output::verify_draft(&bound, &forged).is_err());
}

#[test]
fn refusal_receipts_are_closed_and_contain_no_output_or_source_text() {
    let (manifest, _) = fixture(); let bound = bound(&manifest).unwrap();
    let receipt = refusal_receipt(&bound, Refusal::DuplicateKey).unwrap();
    let parsed: Receipt = parse_closed(&receipt, MAX_OUTPUT_BYTES).unwrap();
    assert_eq!(parsed.status, ReceiptStatus::Refused);
    assert_eq!(parsed.refusal_code, Refusal::DuplicateKey);
    assert!(refusal_receipt(&bound, Refusal::None).is_err());
    let text = std::str::from_utf8(&receipt).unwrap();
    assert!(!text.contains("payload_artifact_id") && !text.contains("SECRET_ROW"));
}

#[test]
fn fixed_numeric_source_slot_has_no_user_controlled_path_segment() {
    assert_eq!(source_filename(0), "synthetic-source-00000000.json");
    assert_eq!(source_filename(u32::MAX), "synthetic-source-ffffffff.json");
}

#[cfg(feature = "synthetic-signing")]
#[test]
fn independent_verifier_checks_deterministic_detached_signature_and_all_bindings() {
    const SEED: [u8; 32] = [
        0x9d,0x61,0xb1,0x9d,0xef,0xfd,0x5a,0x60,0xba,0x84,0x4a,0xf4,0x92,0xec,0x2c,0xc4,
        0x44,0x49,0xc5,0x69,0x7b,0x32,0x69,0x19,0x70,0x3b,0xac,0x03,0x1c,0xae,0x7f,0x60,
    ];
    let (manifest, inputs) = fixture(); let bound = bound(&manifest).unwrap();
    let draft = draft(&manifest, &inputs).unwrap();
    let packet = output::sign_synthetic(&bound, draft.clone(), SEED).unwrap();
    assert_eq!(packet, output::sign_synthetic(&bound, draft.clone(), SEED).unwrap());
    output::verify(&bound, &packet).unwrap();
    assert!(output::sign_synthetic(&bound, draft, [0; 32]).is_err());
    let mut forged = packet.clone(); forged.signature[0] ^= 1;
    assert!(output::verify(&bound, &forged).is_err());
    let mut forged = packet.clone();
    let mut value = kammi_jcs::strict_json(&forged.envelope).unwrap();
    value["signer_key"] = serde_json::json!(10);
    forged.envelope = canonical_bytes(&value).unwrap();
    assert!(output::verify(&bound, &forged).is_err());
    let mut forged = packet.clone(); forged.receipt.push(b' ');
    assert!(output::verify(&bound, &forged).is_err());
}

#[cfg(feature = "synthetic-signing")]
#[test]
fn signer_key_is_bound_per_manifest_and_not_a_reusable_fixed_seed() {
    let (mut manifest, inputs) = fixture();
    let seed = [37; 32]; // Unit-only synthetic input; operational setup generates its own key.
    let key = ed25519_dalek::SigningKey::from_bytes(&seed);
    manifest.signer_public_key = key.verifying_key().to_bytes();
    let binding = bound(&manifest).unwrap();
    let packet = output::sign_synthetic(&binding, draft(&manifest, &inputs).unwrap(), seed).unwrap();
    output::verify(&binding, &packet).unwrap();
    manifest.signer_public_key = ed25519_dalek::SigningKey::from_bytes(&[38; 32]).verifying_key().to_bytes();
    assert!(output::verify(&bound(&manifest).unwrap(), &packet).is_err());
    assert!(output::sign_synthetic(&binding, draft(&manifest, &inputs).unwrap(), [38; 32]).is_err());
}
