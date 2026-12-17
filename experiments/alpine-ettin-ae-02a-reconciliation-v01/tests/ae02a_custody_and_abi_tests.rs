use alpine_ettin_ae02a::{
    audit_capsule_hmac_domain, audit_pre_freeze_custody, hex_encode, hmac_sha256, sha256_bytes,
    verify_confirm_unlock, CustodyVaultPolicy, GateError, AE01_EXPOSED_CONFIRM_SHA256,
    CAPSULE_FORMAT_VERSION, CAPSULE_MAGIC, FIXED_HEADER_LEN,
};
use std::fs;
use std::path::PathBuf;

fn temp_dir(name: &str) -> PathBuf {
    let p = std::env::temp_dir().join(format!("ae02a_test_{name}_{}", std::process::id()));
    let _ = fs::remove_dir_all(&p);
    fs::create_dir_all(&p).unwrap();
    p
}

#[test]
fn pre_freeze_custody_rejects_leak_and_passes_when_blind() {
    let root = temp_dir("custody_leak");
    let custody = root.join("confirm_custody");
    fs::create_dir_all(&custody).unwrap();
    let policy = CustodyVaultPolicy {
        schema: "ae02.confirm_custody_policy/1".into(),
        stage: "AE-02A_PRE_FREEZE".into(),
        ae02_confirm_status: "UNMATERIALIZED_PRE_FREEZE_ISOLATED".into(),
        pre_freeze_nonexistence_required: true,
        ae01_confirm_classification: "EXPOSED_REGRESSION_EVIDENCE".into(),
        ae01_confirm_sha256: AE01_EXPOSED_CONFIRM_SHA256.into(),
        required_verifier_seed_min_bytes: 16,
    };
    fs::write(
        custody.join("CUSTODY-VAULT-POLICY.json"),
        serde_json::to_string_pretty(&policy).unwrap(),
    )
    .unwrap();

    let ae01_confirm = PathBuf::from(
        r"D:\Kinetic-Kammi\Research-Banks\AE-01\populations\confirm_custody\ae_confirm.jsonl",
    );
    let rep = audit_pre_freeze_custody(&custody, &ae01_confirm).unwrap();
    assert_eq!(rep.isolation_status, "PRE_FREEZE_BLIND_CUSTODY_VERIFIED");
    assert!(rep.ae01_exposed_confirm_verified);

    // Inject a leaked pre-freeze confirm file -> must fail closed!
    fs::write(custody.join("ae02_confirm.jsonl"), "{}\n").unwrap();
    let err = audit_pre_freeze_custody(&custody, &ae01_confirm).unwrap_err();
    assert!(matches!(err, GateError::CustodyViolation(_)));

    let _ = fs::remove_dir_all(&root);
}

#[test]
fn confirm_unlock_requires_precommit_freeze_exclusion_and_seed() {
    let root = temp_dir("unlock");
    let custody = root.join("confirm_custody");
    fs::create_dir_all(&custody).unwrap();
    let pre = root.join("pre.json");
    let frz = root.join("frz.json");
    let ex = root.join("ex.json");
    let art = root.join("model.pt");
    fs::write(&art, b"synthetic-frozen-weights-bytes").unwrap();
    let art_sha = hex_encode(&sha256_bytes(b"synthetic-frozen-weights-bytes"));

    fs::write(
        &pre,
        serde_json::json!({
            "schema": "ae02.statistical_precommitment/1",
            "locked_before_confirm": true,
            "bootstrap_resamples": 2000,
            "planned_comparisons": ["ExactS0 vs Neural"]
        })
        .to_string(),
    )
    .unwrap();
    fs::write(
        &frz,
        serde_json::json!({
            "schema": "ae02.specimen_freeze/1",
            "frozen_artifacts": [{
                "run_id": "test_spec",
                "artifact_path": art.to_string_lossy(),
                "sha256": art_sha
            }]
        })
        .to_string(),
    )
    .unwrap();
    fs::write(
        &ex,
        serde_json::json!({
            "schema": "ae02.open_exclusion/1",
            "ae01_exposed_confirm_sha256": AE01_EXPOSED_CONFIRM_SHA256,
            "excluded_vocab_tokens": ["Mara"],
            "excluded_nonce_verbs": ["drel"],
            "excluded_skeleton_ids": ["sk01"]
        })
        .to_string(),
    )
    .unwrap();

    // Missing seed fails closed
    assert!(verify_confirm_unlock(&custody, &pre, &frz, &ex, "short", "nonce1").is_err());

    // Valid unlock succeeds
    let lock = verify_confirm_unlock(&custody, &pre, &frz, &ex, "verifier-secret-entropy-0001", "nonce1").unwrap();
    assert_eq!(lock.len(), 64);

    // Tampered artifact fails closed
    fs::write(&art, b"mutated").unwrap();
    assert!(verify_confirm_unlock(&custody, &pre, &frz, &ex, "verifier-secret-entropy-0001", "nonce1").is_err());

    let _ = fs::remove_dir_all(&root);
}

#[test]
fn capsule_hmac_domain_is_32byte_sha256_digest_not_raw_body() {
    let key: [u8; 32] = *b"ae01-research-hold-dev-hmac-v001";
    let mut body = Vec::with_capacity(FIXED_HEADER_LEN + 6);
    body.extend_from_slice(&CAPSULE_MAGIC);
    body.extend_from_slice(&CAPSULE_FORMAT_VERSION.to_le_bytes());
    for _ in 0..6 {
        body.extend_from_slice(&0u32.to_le_bytes());
    }
    body.extend_from_slice(&0u32.to_le_bytes()); // scope
    body.extend_from_slice(&2u64.to_le_bytes()); // exec_len
    body.extend_from_slice(&2u64.to_le_bytes()); // dev_len
    body.extend_from_slice(&2u64.to_le_bytes()); // auth_len
    body.extend_from_slice(&0u64.to_le_bytes()); // pad_reserved
    body.extend_from_slice(&[0u8; 48]); // reserved bytes [72..120]
    body.extend_from_slice(b"{}{}{}");

    let sha = sha256_bytes(&body);
    let hmac_digest = hmac_sha256(&key, &sha);
    let mut blob = body.clone();
    blob.extend_from_slice(&sha);
    blob.extend_from_slice(&hmac_digest);

    let audit = audit_capsule_hmac_domain(&blob, &key).unwrap();
    assert!(audit.reserved_bytes_72_to_120_all_zero);
    assert!(audit.matches_sha256_digest_domain);
    assert!(!audit.matches_raw_body_domain);

    // Confirm real AE-01 .aecap artifact on disk obeys the exact same domain rule
    let real_cap = PathBuf::from(
        r"D:\Kinetic-Kammi\Research-Banks\AE-01\capsules\S3_SEAM__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207.aecap",
    );
    let real_bytes = fs::read(real_cap).unwrap();
    let real_audit = audit_capsule_hmac_domain(&real_bytes, &key).unwrap();
    assert!(real_audit.matches_sha256_digest_domain);
    assert!(!real_audit.matches_raw_body_domain);
}
