//! CLI helper for Owner grant signing via Windows Hello (`webauthn.dll` P-256 `-7` or
//! RSA-2048+ `-257` + `UV=1`) or explicit offline dev/test Ed25519 keys.

#[path = "../win_hello.rs"]
mod win_hello;

use anyhow::{anyhow, Result};
use kammi_v3_core::grants::{
    build_webauthn_client_data_json, decode_hex_vec, encode_hex, generate_signing_key,
    parse_owner_verifying_key, parse_signing_key_hex, sign_grant_payload, validate_payload_shape,
    verify_signed_grant_with_policy, GrantAction, GrantSignature, OwnerGrantPayload,
    OwnerVerifyingKey, SignedOwnerGrant, SignerAssurance, WebAuthnPublicKey,
    DEFAULT_GRANT_MAX_TTL_MS, DEFAULT_WEBAUTHN_RP_ID, GRANT_SCHEMA_V1,
};
use kammi_v3_core::{now_ms, AuthorityStatus};
use serde::{Deserialize, Serialize};
use std::fmt::Write as _;
use std::fs;
use std::io::{self, IsTerminal, Write};
use std::path::PathBuf;

#[derive(Clone, Debug, Serialize, Deserialize)]
struct HelloOwnerProfile {
    schema: String,
    rp_id: String,
    user_name: String,
    credential_id_hex: String,
    public_key: WebAuthnPublicKey,
    pinned_owner_pubkey: String,
}

fn default_hello_profile_path() -> Result<PathBuf> {
    let base = std::env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .ok_or_else(|| anyhow!("LOCALAPPDATA is unset; pass --profile <path>"))?;
    Ok(base.join("KammiV3").join("owner-hello-public.json"))
}

fn load_hello_profile(profile_path: Option<PathBuf>) -> Result<HelloOwnerProfile> {
    let path = match profile_path {
        Some(p) => p,
        None => default_hello_profile_path()?,
    };
    let raw = fs::read_to_string(&path).map_err(|e| {
        anyhow!(
            "failed to read Windows Hello public profile '{}': {e}. Run 'kammi-owner-sign register-hello' first.",
            path.display()
        )
    })?;
    Ok(serde_json::from_str(&raw)?)
}

fn build_hello_signature(
    profile: &HelloOwnerProfile,
    authenticator_data: &[u8],
    signature: &[u8],
    client_data_json_utf8: String,
) -> GrantSignature {
    match &profile.public_key {
        WebAuthnPublicKey::Es256P256 { pubkey_sec1_hex } => GrantSignature::WebauthnP256 {
            credential_id_hex: profile.credential_id_hex.clone(),
            pubkey_sec1_hex: pubkey_sec1_hex.clone(),
            authenticator_data_hex: encode_hex(authenticator_data),
            client_data_json_utf8,
            signature_der_hex: encode_hex(signature),
        },
        WebAuthnPublicKey::Rs256Rsa { n_hex, e_hex } => GrantSignature::WebauthnRs256 {
            credential_id_hex: profile.credential_id_hex.clone(),
            n_hex: n_hex.clone(),
            e_hex: e_hex.clone(),
            authenticator_data_hex: encode_hex(authenticator_data),
            client_data_json_utf8,
            signature_hex: encode_hex(signature),
        },
    }
}

/// Render a human-readable authorization prompt derived strictly from the exact `OwnerGrantPayload`
/// being signed so Windows Hello consent is bound to visible grant parameters (Gate G3).
fn format_human_authorization_summary(payload: &OwnerGrantPayload) -> String {
    let mut out = String::new();
    let ttl_secs = payload.exp_ms.saturating_sub(payload.issued_ms) / 1000;
    let _ = writeln!(
        out,
        "=== KAMMI OWNER AUTHORIZATION (INFORMED CONSENT CHECK) ==="
    );
    let _ = writeln!(out, "Grant ID       : {}", payload.grant_id);
    let _ = writeln!(out, "Single-UseNonce: {}", payload.nonce);
    let _ = writeln!(
        out,
        "Grant Lifetime : {ttl_secs} seconds (exp_ms={})",
        payload.exp_ms
    );
    let _ = writeln!(out, "Assurance      : {:?}", payload.signer_assurance);
    let _ = writeln!(out, "Reason         : {}", payload.reason);
    match payload.action {
        GrantAction::Promote => {
            let _ = writeln!(out, "Request        : Promote research finding");
            let _ = writeln!(
                out,
                "Target Key     : {}",
                payload.target_key.as_deref().unwrap_or("<missing>")
            );
            let _ = writeln!(
                out,
                "Authority      : Proposed -> {}",
                payload
                    .target_authority_status
                    .map(|s| s.as_str())
                    .unwrap_or("<missing>")
            );
            let _ = writeln!(
                out,
                "Promo Digest   : {}",
                payload
                    .expected_promotion_digest
                    .as_deref()
                    .unwrap_or("<missing>")
            );
            let _ = writeln!(
                out,
                "Evidence SHA256: {}",
                payload
                    .expected_evidence_sha256
                    .as_deref()
                    .unwrap_or("<missing>")
            );
            if let Some(ref sup) = payload.supporting_receipt_key {
                let _ = writeln!(out, "Support Receipt: {sup}");
            }
            let _ = writeln!(out, "Sealed Panel   : None");
        }
        GrantAction::ScoreSealed => {
            let _ = writeln!(
                out,
                "Request        : Authorize one-shot sealed panel scoring"
            );
            let _ = writeln!(
                out,
                "Panel ID       : {}",
                payload.panel_id.as_deref().unwrap_or("<missing>")
            );
            let _ = writeln!(
                out,
                "Dataset SHA256 : {}",
                payload.dataset_sha256.as_deref().unwrap_or("<missing>")
            );
            let _ = writeln!(
                out,
                "Scorer SHA256  : {}",
                payload
                    .scorer_binary_sha256
                    .as_deref()
                    .unwrap_or("<missing>")
            );
            let _ = writeln!(
                out,
                "ScorecardSHA256: {}",
                payload.scorecard_sha256.as_deref().unwrap_or("<missing>")
            );
            let _ = writeln!(
                out,
                "Config SHA256  : {}",
                payload.config_sha256.as_deref().unwrap_or("<missing>")
            );
            let _ = writeln!(
                out,
                "Target Claims  : {}",
                payload.authorized_target_keys.join(", ")
            );
        }
    }
    let _ = writeln!(
        out,
        "=========================================================="
    );
    out
}

fn confirm_interactive_human_consent(payload: &OwnerGrantPayload) -> Result<()> {
    let summary = format_human_authorization_summary(payload);
    eprintln!("{summary}");
    if !io::stdin().is_terminal() {
        return Err(anyhow!(
            "refusing Windows Hello prompt on non-interactive stdin (G3 informed-consent boundary: human console confirmation required)"
        ));
    }
    eprint!("Type AUTHORIZE and press Enter to launch Windows Hello: ");
    io::stderr().flush()?;
    let mut response = String::new();
    io::stdin().read_line(&mut response)?;
    if response.trim() != "AUTHORIZE" {
        return Err(anyhow!("Owner aborted before Windows Hello confirmation"));
    }
    Ok(())
}

fn main() -> Result<()> {
    let mut args = std::env::args().skip(1);
    let Some(cmd) = args.next() else {
        return Err(anyhow!(
            "usage: kammi-owner-sign <register-hello|sign-hello-promote|sign-hello-score-sealed|keygen --unsafe-dev-seed|sign-promote --unsafe-dev-seed-file ...|sign-score-sealed --unsafe-dev-seed-file ...>"
        ));
    };

    match cmd.as_str() {
        "register-hello" => {
            let mut rp_id = DEFAULT_WEBAUTHN_RP_ID.to_string();
            let mut user_name = std::env::var("USERNAME").unwrap_or_else(|_| "owner".into());
            let mut out_profile: Option<PathBuf> = None;
            while let Some(a) = args.next() {
                match a.as_str() {
                    "--rp-id" => {
                        if let Some(v) = args.next() {
                            rp_id = v;
                        }
                    }
                    "--user-name" => {
                        if let Some(v) = args.next() {
                            user_name = v;
                        }
                    }
                    "--out-profile" => out_profile = args.next().map(PathBuf::from),
                    _ => {}
                }
            }

            let enrolled = win_hello::make_hello_credential(&rp_id, &user_name)?;
            let pinned = OwnerVerifyingKey::from_webauthn_key(
                rp_id.clone(),
                &enrolled.public_key,
                Some(enrolled.credential_id.clone()),
            )?;
            let profile = HelloOwnerProfile {
                schema: "kammi-v3-hello-owner-public/v2".into(),
                rp_id,
                user_name,
                credential_id_hex: encode_hex(&enrolled.credential_id),
                public_key: enrolled.public_key,
                pinned_owner_pubkey: pinned.to_pinned_spec(),
            };
            let dest = match out_profile {
                Some(p) => p,
                None => default_hello_profile_path()?,
            };
            if let Some(parent) = dest.parent() {
                if !parent.as_os_str().is_empty() {
                    fs::create_dir_all(parent)?;
                }
            }
            fs::write(&dest, serde_json::to_string_pretty(&profile)?)?;
            println!("{}", serde_json::to_string_pretty(&profile)?);
            Ok(())
        }
        "sign-hello-promote" => {
            let mut profile_path: Option<PathBuf> = None;
            let mut grant_id = format!("grant-{}", now_ms());
            let mut target_key: Option<String> = None;
            let mut promotion_digest: Option<String> = None;
            let mut evidence_sha256: Option<String> = None;
            let mut status = AuthorityStatus::Verified;
            let mut support_key: Option<String> = None;
            let mut reason = "Owner Windows Hello verified promotion".to_string();
            let mut ttl_secs: u64 = 300;
            while let Some(a) = args.next() {
                match a.as_str() {
                    "--profile" => profile_path = args.next().map(PathBuf::from),
                    "--grant-id" => {
                        if let Some(v) = args.next() {
                            grant_id = v;
                        }
                    }
                    "--target-key" => target_key = args.next(),
                    "--promotion-digest" => promotion_digest = args.next(),
                    "--evidence-sha256" => evidence_sha256 = args.next(),
                    "--status" => {
                        if let Some(v) = args.next() {
                            status = match v.as_str() {
                                "verified" => AuthorityStatus::Verified,
                                "governing" => AuthorityStatus::Governing,
                                other => return Err(anyhow!("invalid status '{other}'")),
                            };
                        }
                    }
                    "--supporting-receipt-key" => support_key = args.next(),
                    "--reason" => {
                        if let Some(v) = args.next() {
                            reason = v;
                        }
                    }
                    "--ttl-secs" => {
                        if let Some(v) = args.next() {
                            ttl_secs = v.parse()?;
                        }
                    }
                    _ => {}
                }
            }

            let profile = load_hello_profile(profile_path)?;
            let cred_id = decode_hex_vec(&profile.credential_id_hex)?;
            let now = now_ms();
            let payload = OwnerGrantPayload {
                version: GRANT_SCHEMA_V1.into(),
                grant_id,
                action: GrantAction::Promote,
                nonce: format!("nonce-{}", uuid::Uuid::new_v4()),
                issued_ms: now,
                exp_ms: now.saturating_add(ttl_secs.saturating_mul(1000)),
                signer_assurance: SignerAssurance::WindowsHelloWebAuthn,
                reason,
                target_key: Some(target_key.ok_or_else(|| anyhow!("missing --target-key"))?),
                expected_promotion_digest: Some(
                    promotion_digest.ok_or_else(|| anyhow!("missing --promotion-digest"))?,
                ),
                expected_evidence_sha256: Some(
                    evidence_sha256.ok_or_else(|| anyhow!("missing --evidence-sha256"))?,
                ),
                target_authority_status: Some(status),
                supporting_receipt_key: support_key,
                panel_id: None,
                dataset_sha256: None,
                scorer_binary_sha256: None,
                scorecard_sha256: None,
                config_sha256: None,
                authorized_target_keys: Vec::new(),
            };
            validate_payload_shape(&payload)?;
            confirm_interactive_human_consent(&payload)?;
            let client_json = build_webauthn_client_data_json(&profile.rp_id, &payload)?;
            let assertion =
                win_hello::assert_hello_signature(&profile.rp_id, &cred_id, &client_json)?;
            let sig = build_hello_signature(
                &profile,
                &assertion.authenticator_data,
                &assertion.signature,
                client_json,
            );
            let signed = SignedOwnerGrant {
                payload,
                signature: sig,
            };
            let pinned = parse_owner_verifying_key(&profile.pinned_owner_pubkey)?;
            verify_signed_grant_with_policy(
                &signed,
                &pinned,
                now_ms(),
                DEFAULT_GRANT_MAX_TTL_MS,
                false,
            )?;
            println!("{}", serde_json::to_string_pretty(&signed)?);
            Ok(())
        }
        "sign-hello-score-sealed" => {
            let mut profile_path: Option<PathBuf> = None;
            let mut grant_id = format!("grant-{}", now_ms());
            let mut panel_id: Option<String> = None;
            let mut dataset_sha256: Option<String> = None;
            let mut scorer_sha256: Option<String> = None;
            let mut scorecard_sha256: Option<String> = None;
            let mut config_sha256: Option<String> = None;
            let mut authorized_claims: Vec<String> = Vec::new();
            let mut reason = "Owner Windows Hello signed sealed evaluation".to_string();
            let mut ttl_secs: u64 = 300;
            while let Some(a) = args.next() {
                match a.as_str() {
                    "--profile" => profile_path = args.next().map(PathBuf::from),
                    "--grant-id" => {
                        if let Some(v) = args.next() {
                            grant_id = v;
                        }
                    }
                    "--panel-id" => panel_id = args.next(),
                    "--dataset-sha256" => dataset_sha256 = args.next(),
                    "--scorer-sha256" => scorer_sha256 = args.next(),
                    "--scorecard-sha256" => scorecard_sha256 = args.next(),
                    "--config-sha256" => config_sha256 = args.next(),
                    "--authorized-claim" => {
                        if let Some(v) = args.next() {
                            authorized_claims.push(v);
                        }
                    }
                    "--reason" => {
                        if let Some(v) = args.next() {
                            reason = v;
                        }
                    }
                    "--ttl-secs" => {
                        if let Some(v) = args.next() {
                            ttl_secs = v.parse()?;
                        }
                    }
                    _ => {}
                }
            }

            let profile = load_hello_profile(profile_path)?;
            let cred_id = decode_hex_vec(&profile.credential_id_hex)?;
            let now = now_ms();
            let payload = OwnerGrantPayload {
                version: GRANT_SCHEMA_V1.into(),
                grant_id,
                action: GrantAction::ScoreSealed,
                nonce: format!("nonce-{}", uuid::Uuid::new_v4()),
                issued_ms: now,
                exp_ms: now.saturating_add(ttl_secs.saturating_mul(1000)),
                signer_assurance: SignerAssurance::WindowsHelloWebAuthn,
                reason,
                target_key: None,
                expected_promotion_digest: None,
                expected_evidence_sha256: None,
                target_authority_status: None,
                supporting_receipt_key: None,
                panel_id: Some(panel_id.ok_or_else(|| anyhow!("missing --panel-id"))?),
                dataset_sha256: Some(
                    dataset_sha256.ok_or_else(|| anyhow!("missing --dataset-sha256"))?,
                ),
                scorer_binary_sha256: Some(
                    scorer_sha256.ok_or_else(|| anyhow!("missing --scorer-sha256"))?,
                ),
                scorecard_sha256: Some(
                    scorecard_sha256.ok_or_else(|| anyhow!("missing --scorecard-sha256"))?,
                ),
                config_sha256: Some(
                    config_sha256.ok_or_else(|| anyhow!("missing --config-sha256"))?,
                ),
                authorized_target_keys: authorized_claims,
            };
            validate_payload_shape(&payload)?;
            confirm_interactive_human_consent(&payload)?;
            let client_json = build_webauthn_client_data_json(&profile.rp_id, &payload)?;
            let assertion =
                win_hello::assert_hello_signature(&profile.rp_id, &cred_id, &client_json)?;
            let sig = build_hello_signature(
                &profile,
                &assertion.authenticator_data,
                &assertion.signature,
                client_json,
            );
            let signed = SignedOwnerGrant {
                payload,
                signature: sig,
            };
            let pinned = parse_owner_verifying_key(&profile.pinned_owner_pubkey)?;
            verify_signed_grant_with_policy(
                &signed,
                &pinned,
                now_ms(),
                DEFAULT_GRANT_MAX_TTL_MS,
                false,
            )?;
            println!("{}", serde_json::to_string_pretty(&signed)?);
            Ok(())
        }
        "keygen" => {
            let mut unsafe_dev = false;
            let mut out_seed: Option<PathBuf> = None;
            while let Some(a) = args.next() {
                match a.as_str() {
                    "--unsafe-dev-seed" => unsafe_dev = true,
                    "--out-seed-file" => out_seed = args.next().map(PathBuf::from),
                    _ => {}
                }
            }
            if !unsafe_dev {
                return Err(anyhow!(
                    "plaintext Ed25519 keygen requires --unsafe-dev-seed (for human Windows Hello custody, run 'register-hello')"
                ));
            }
            let sk = generate_signing_key();
            let vk_hex = encode_hex(sk.verifying_key().as_bytes());
            let sk_hex = encode_hex(&sk.to_bytes());
            if let Some(p) = out_seed {
                if let Some(parent) = p.parent() {
                    if !parent.as_os_str().is_empty() {
                        fs::create_dir_all(parent)?;
                    }
                }
                fs::write(&p, format!("{sk_hex}\n"))?;
                println!(
                    "{}",
                    serde_json::json!({
                        "pinned_owner_pubkey": format!("ed25519:{vk_hex}"),
                        "pubkey_hex": vk_hex,
                        "seed_file": p.display().to_string(),
                        "warning": "DEV/TEST ONLY: plaintext seed produces TestKeypairOnly grants rejected by production kammid."
                    })
                );
            } else {
                println!(
                    "{}",
                    serde_json::json!({
                        "pinned_owner_pubkey": format!("ed25519:{vk_hex}"),
                        "pubkey_hex": vk_hex,
                        "seed_hex": sk_hex,
                        "warning": "DEV/TEST ONLY: plaintext seed produces TestKeypairOnly grants rejected by production kammid."
                    })
                );
            }
            Ok(())
        }
        "sign-promote" => {
            let mut seed_file: Option<PathBuf> = None;
            let mut grant_id = format!("grant-{}", now_ms());
            let mut target_key: Option<String> = None;
            let mut promotion_digest: Option<String> = None;
            let mut evidence_sha256: Option<String> = None;
            let mut status = AuthorityStatus::Verified;
            let mut support_key: Option<String> = None;
            let mut reason = "Dev/test signed promotion".to_string();
            let mut ttl_secs: u64 = 300;
            while let Some(a) = args.next() {
                match a.as_str() {
                    "--unsafe-dev-seed-file" => seed_file = args.next().map(PathBuf::from),
                    "--grant-id" => {
                        if let Some(v) = args.next() {
                            grant_id = v;
                        }
                    }
                    "--target-key" => target_key = args.next(),
                    "--promotion-digest" => promotion_digest = args.next(),
                    "--evidence-sha256" => evidence_sha256 = args.next(),
                    "--status" => {
                        if let Some(v) = args.next() {
                            status = match v.as_str() {
                                "verified" => AuthorityStatus::Verified,
                                "governing" => AuthorityStatus::Governing,
                                other => return Err(anyhow!("invalid status '{other}'")),
                            };
                        }
                    }
                    "--supporting-receipt-key" => support_key = args.next(),
                    "--reason" => {
                        if let Some(v) = args.next() {
                            reason = v;
                        }
                    }
                    "--ttl-secs" => {
                        if let Some(v) = args.next() {
                            ttl_secs = v.parse()?;
                        }
                    }
                    _ => {}
                }
            }
            let sf = seed_file.ok_or_else(|| {
                anyhow!("missing --unsafe-dev-seed-file (use sign-hello-promote for Windows Hello)")
            })?;
            let sk = parse_signing_key_hex(&fs::read_to_string(sf)?)?;
            let now = now_ms();
            let payload = OwnerGrantPayload {
                version: GRANT_SCHEMA_V1.into(),
                grant_id,
                action: GrantAction::Promote,
                nonce: format!("nonce-{}", uuid::Uuid::new_v4()),
                issued_ms: now,
                exp_ms: now.saturating_add(ttl_secs.saturating_mul(1000)),
                signer_assurance: SignerAssurance::TestKeypairOnly,
                reason,
                target_key: Some(target_key.ok_or_else(|| anyhow!("missing --target-key"))?),
                expected_promotion_digest: Some(
                    promotion_digest.ok_or_else(|| anyhow!("missing --promotion-digest"))?,
                ),
                expected_evidence_sha256: Some(
                    evidence_sha256.ok_or_else(|| anyhow!("missing --evidence-sha256"))?,
                ),
                target_authority_status: Some(status),
                supporting_receipt_key: support_key,
                panel_id: None,
                dataset_sha256: None,
                scorer_binary_sha256: None,
                scorecard_sha256: None,
                config_sha256: None,
                authorized_target_keys: Vec::new(),
            };
            let signed = sign_grant_payload(&sk, payload)?;
            println!("{}", serde_json::to_string_pretty(&signed)?);
            Ok(())
        }
        "sign-score-sealed" => {
            let mut seed_file: Option<PathBuf> = None;
            let mut grant_id = format!("grant-{}", now_ms());
            let mut panel_id: Option<String> = None;
            let mut dataset_sha256: Option<String> = None;
            let mut scorer_sha256: Option<String> = None;
            let mut scorecard_sha256: Option<String> = None;
            let mut config_sha256: Option<String> = None;
            let mut authorized_claims: Vec<String> = Vec::new();
            let mut reason = "Dev/test signed sealed evaluation".to_string();
            let mut ttl_secs: u64 = 300;
            while let Some(a) = args.next() {
                match a.as_str() {
                    "--unsafe-dev-seed-file" => seed_file = args.next().map(PathBuf::from),
                    "--grant-id" => {
                        if let Some(v) = args.next() {
                            grant_id = v;
                        }
                    }
                    "--panel-id" => panel_id = args.next(),
                    "--dataset-sha256" => dataset_sha256 = args.next(),
                    "--scorer-sha256" => scorer_sha256 = args.next(),
                    "--scorecard-sha256" => scorecard_sha256 = args.next(),
                    "--config-sha256" => config_sha256 = args.next(),
                    "--authorized-claim" => {
                        if let Some(v) = args.next() {
                            authorized_claims.push(v);
                        }
                    }
                    "--reason" => {
                        if let Some(v) = args.next() {
                            reason = v;
                        }
                    }
                    "--ttl-secs" => {
                        if let Some(v) = args.next() {
                            ttl_secs = v.parse()?;
                        }
                    }
                    _ => {}
                }
            }
            let sf = seed_file.ok_or_else(|| {
                anyhow!("missing --unsafe-dev-seed-file (use sign-hello-score-sealed for Windows Hello)")
            })?;
            let sk = parse_signing_key_hex(&fs::read_to_string(sf)?)?;
            let now = now_ms();
            let payload = OwnerGrantPayload {
                version: GRANT_SCHEMA_V1.into(),
                grant_id,
                action: GrantAction::ScoreSealed,
                nonce: format!("nonce-{}", uuid::Uuid::new_v4()),
                issued_ms: now,
                exp_ms: now.saturating_add(ttl_secs.saturating_mul(1000)),
                signer_assurance: SignerAssurance::TestKeypairOnly,
                reason,
                target_key: None,
                expected_promotion_digest: None,
                expected_evidence_sha256: None,
                target_authority_status: None,
                supporting_receipt_key: None,
                panel_id: Some(panel_id.ok_or_else(|| anyhow!("missing --panel-id"))?),
                dataset_sha256: Some(
                    dataset_sha256.ok_or_else(|| anyhow!("missing --dataset-sha256"))?,
                ),
                scorer_binary_sha256: Some(
                    scorer_sha256.ok_or_else(|| anyhow!("missing --scorer-sha256"))?,
                ),
                scorecard_sha256: Some(
                    scorecard_sha256.ok_or_else(|| anyhow!("missing --scorecard-sha256"))?,
                ),
                config_sha256: Some(
                    config_sha256.ok_or_else(|| anyhow!("missing --config-sha256"))?,
                ),
                authorized_target_keys: authorized_claims,
            };
            let signed = sign_grant_payload(&sk, payload)?;
            println!("{}", serde_json::to_string_pretty(&signed)?);
            Ok(())
        }
        other => Err(anyhow!("unknown subcommand '{other}'")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn informed_consent_summary_displays_exact_promote_and_score_fields() {
        let promo = OwnerGrantPayload {
            version: GRANT_SCHEMA_V1.into(),
            grant_id: "g-promo-42".into(),
            action: GrantAction::Promote,
            nonce: "nonce-12345678".into(),
            issued_ms: 1_000,
            exp_ms: 121_000,
            signer_assurance: SignerAssurance::WindowsHelloWebAuthn,
            reason: "BANK-07 verification".into(),
            target_key: Some("research:bank-07-p0".into()),
            expected_promotion_digest: Some("a".repeat(64)),
            expected_evidence_sha256: Some("b".repeat(64)),
            target_authority_status: Some(AuthorityStatus::Verified),
            supporting_receipt_key: None,
            panel_id: None,
            dataset_sha256: None,
            scorer_binary_sha256: None,
            scorecard_sha256: None,
            config_sha256: None,
            authorized_target_keys: Vec::new(),
        };
        let p_txt = format_human_authorization_summary(&promo);
        assert!(p_txt.contains("Promote research finding"));
        assert!(p_txt.contains("research:bank-07-p0"));
        assert!(p_txt.contains("Proposed -> verified"));
        assert!(p_txt.contains("120 seconds"));
        assert!(p_txt.contains("Sealed Panel   : None"));
        assert!(p_txt.contains(&"a".repeat(64)));

        let score = OwnerGrantPayload {
            version: GRANT_SCHEMA_V1.into(),
            grant_id: "g-score-42".into(),
            action: GrantAction::ScoreSealed,
            nonce: "nonce-87654321".into(),
            issued_ms: 2_000,
            exp_ms: 302_000,
            signer_assurance: SignerAssurance::WindowsHelloWebAuthn,
            reason: "Synthetic panel qualification".into(),
            target_key: None,
            expected_promotion_digest: None,
            expected_evidence_sha256: None,
            target_authority_status: None,
            supporting_receipt_key: None,
            panel_id: Some("syn-panel-01".into()),
            dataset_sha256: Some("1".repeat(64)),
            scorer_binary_sha256: Some("2".repeat(64)),
            scorecard_sha256: Some("3".repeat(64)),
            config_sha256: Some("4".repeat(64)),
            authorized_target_keys: vec!["research:c1".into()],
        };
        let s_txt = format_human_authorization_summary(&score);
        assert!(s_txt.contains("syn-panel-01"));
        assert!(s_txt.contains(&"1".repeat(64)));
        assert!(s_txt.contains(&"2".repeat(64)));
        assert!(s_txt.contains(&"3".repeat(64)));
        assert!(s_txt.contains(&"4".repeat(64)));
        assert!(s_txt.contains("research:c1"));
    }
}
