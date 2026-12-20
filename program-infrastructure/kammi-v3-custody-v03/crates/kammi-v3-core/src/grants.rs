//! Cryptographic Owner capability grants supporting:
//! - Windows Hello / FIDO2 platform assertions (`webauthn.dll` ECDSA P-256 `-7` AND
//!   RSA-2048+ PKCS#1 v1.5 SHA-256 `-257` for Microsoft Passport Software Key mode, with `UV=1`)
//! - Ed25519 signatures (`ed25519-dalek`) for hardware/cold signing and offline test harnesses
//!
//! Security boundary: in production (`allow_test_signer == false`), `SignerAssurance::TestKeypairOnly`
//! grants are unconditionally rejected even if cryptographically signed.

use crate::{
    parse_node_namespace, sha256_hex, to_canonical_json_string, validate_sha256_hex,
    AuthorityStatus, CoreError, Namespace,
};
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine as _;
use ed25519_dalek::Signer;
pub use ed25519_dalek::{Signature, SigningKey, VerifyingKey};
use ring::signature as ring_sig;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use uuid::Uuid;

pub const GRANT_SCHEMA_V1: &str = "kammi-v3-grant/v1";
pub const GRANT_DOMAIN_V1: &str = "KAMMI-V3-GRANT-V1";
pub const DEFAULT_GRANT_MAX_TTL_MS: u64 = 15 * 60 * 1000;
pub const DEFAULT_WEBAUTHN_RP_ID: &str = "kammi-v3.local";

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum GrantAction {
    Promote,
    ScoreSealed,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SignerAssurance {
    WindowsHelloWebAuthn,
    WindowsHelloCng,
    HardwareToken,
    InteractiveTtyPassphrase,
    TestKeypairOnly,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct OwnerGrantPayload {
    pub version: String,
    pub grant_id: String,
    pub action: GrantAction,
    pub nonce: String,
    pub issued_ms: u64,
    pub exp_ms: u64,
    pub signer_assurance: SignerAssurance,
    pub reason: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub target_key: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub expected_promotion_digest: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub expected_evidence_sha256: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub target_authority_status: Option<AuthorityStatus>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub supporting_receipt_key: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub panel_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub dataset_sha256: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub scorer_binary_sha256: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub scorecard_sha256: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub config_sha256: Option<String>,
    /// Explicit research claims authorized to receive a `VerifiedBy` edge under `ScoreSealed`.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub authorized_target_keys: Vec<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "alg", rename_all = "snake_case")]
pub enum WebAuthnPublicKey {
    /// ECDSA P-256 uncompressed SEC1 public key (65 bytes: `0x04 || X || Y`).
    Es256P256 { pubkey_sec1_hex: String },
    /// RSASSA-PKCS1-v1_5 SHA-256 (`COSE alg = -257`, `>= 2048`-bit modulus).
    Rs256Rsa { n_hex: String, e_hex: String },
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "scheme", rename_all = "snake_case")]
pub enum GrantSignature {
    /// Windows Hello / FIDO2 platform assertion (`webauthn.dll`), ECDSA P-256 + SHA-256 + UP=1 + UV=1.
    WebauthnP256 {
        credential_id_hex: String,
        pubkey_sec1_hex: String,
        authenticator_data_hex: String,
        client_data_json_utf8: String,
        signature_der_hex: String,
    },
    /// Windows Hello / FIDO2 platform assertion (`webauthn.dll`), RSA-PKCS1-SHA256 + UP=1 + UV=1.
    WebauthnRs256 {
        credential_id_hex: String,
        n_hex: String,
        e_hex: String,
        authenticator_data_hex: String,
        client_data_json_utf8: String,
        signature_hex: String,
    },
    /// Ed25519 signature (`ed25519-dalek`).
    Ed25519 {
        pubkey_hex: String,
        signature_hex: String,
    },
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SignedOwnerGrant {
    pub payload: OwnerGrantPayload,
    pub signature: GrantSignature,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum OwnerVerifyingKey {
    WebAuthnP256 {
        rp_id: String,
        pubkey_sec1: [u8; 65],
        allowed_credential_id: Option<Vec<u8>>,
    },
    WebAuthnRs256 {
        rp_id: String,
        n_bytes: Vec<u8>,
        e_bytes: Vec<u8>,
        allowed_credential_id: Option<Vec<u8>>,
    },
    Ed25519 {
        verifying_key: VerifyingKey,
    },
}

impl OwnerVerifyingKey {
    pub fn from_ed25519(verifying_key: VerifyingKey) -> Self {
        Self::Ed25519 { verifying_key }
    }

    pub fn from_webauthn_p256(
        rp_id: impl Into<String>,
        pubkey_sec1: [u8; 65],
        allowed_credential_id: Option<Vec<u8>>,
    ) -> Result<Self, CoreError> {
        let rp = rp_id.into();
        if rp.trim().is_empty() {
            return Err(CoreError::GrantValidation(
                "WebAuthn rp_id cannot be empty".into(),
            ));
        }
        if pubkey_sec1[0] != 0x04 {
            return Err(CoreError::InvalidSignature(
                "ECDSA P-256 SEC1 public key must be 65 bytes uncompressed (0x04 prefix)".into(),
            ));
        }
        Ok(Self::WebAuthnP256 {
            rp_id: rp,
            pubkey_sec1,
            allowed_credential_id,
        })
    }

    pub fn from_webauthn_rs256(
        rp_id: impl Into<String>,
        n_bytes: Vec<u8>,
        e_bytes: Vec<u8>,
        allowed_credential_id: Option<Vec<u8>>,
    ) -> Result<Self, CoreError> {
        let rp = rp_id.into();
        if rp.trim().is_empty() {
            return Err(CoreError::GrantValidation(
                "WebAuthn rp_id cannot be empty".into(),
            ));
        }
        if n_bytes.len() < 256 {
            return Err(CoreError::InvalidSignature(format!(
                "RSA modulus too short ({} bytes < 256 bytes / 2048 bits)",
                n_bytes.len()
            )));
        }
        if e_bytes.is_empty() {
            return Err(CoreError::InvalidSignature(
                "RSA public exponent cannot be empty".into(),
            ));
        }
        Ok(Self::WebAuthnRs256 {
            rp_id: rp,
            n_bytes,
            e_bytes,
            allowed_credential_id,
        })
    }

    pub fn from_webauthn_key(
        rp_id: impl Into<String>,
        key: &WebAuthnPublicKey,
        allowed_credential_id: Option<Vec<u8>>,
    ) -> Result<Self, CoreError> {
        match key {
            WebAuthnPublicKey::Es256P256 { pubkey_sec1_hex } => {
                let sec1 = decode_hex_array::<65>(pubkey_sec1_hex)?;
                Self::from_webauthn_p256(rp_id, sec1, allowed_credential_id)
            }
            WebAuthnPublicKey::Rs256Rsa { n_hex, e_hex } => {
                let n_bytes = decode_hex_vec(n_hex)?;
                let e_bytes = decode_hex_vec(e_hex)?;
                Self::from_webauthn_rs256(rp_id, n_bytes, e_bytes, allowed_credential_id)
            }
        }
    }

    pub fn to_pinned_spec(&self) -> String {
        match self {
            Self::WebAuthnP256 {
                rp_id,
                pubkey_sec1,
                allowed_credential_id: Some(cid),
            } => format!(
                "webauthn-p256:{rp_id}:{}:{}",
                encode_hex(pubkey_sec1),
                encode_hex(cid)
            ),
            Self::WebAuthnP256 {
                rp_id,
                pubkey_sec1,
                allowed_credential_id: None,
            } => format!("webauthn-p256:{rp_id}:{}", encode_hex(pubkey_sec1)),
            Self::WebAuthnRs256 {
                rp_id,
                n_bytes,
                e_bytes,
                allowed_credential_id: Some(cid),
            } => format!(
                "webauthn-rs256:{rp_id}:{}:{}:{}",
                encode_hex(n_bytes),
                encode_hex(e_bytes),
                encode_hex(cid)
            ),
            Self::WebAuthnRs256 {
                rp_id,
                n_bytes,
                e_bytes,
                allowed_credential_id: None,
            } => format!(
                "webauthn-rs256:{rp_id}:{}:{}",
                encode_hex(n_bytes),
                encode_hex(e_bytes)
            ),
            Self::Ed25519 { verifying_key } => {
                format!("ed25519:{}", encode_hex(verifying_key.as_bytes()))
            }
        }
    }

    pub fn pubkey_fingerprint(&self) -> String {
        match self {
            Self::WebAuthnP256 { pubkey_sec1, .. } => encode_hex(pubkey_sec1),
            Self::WebAuthnRs256 {
                n_bytes, e_bytes, ..
            } => {
                let mut combined = Vec::with_capacity(n_bytes.len() + 1 + e_bytes.len());
                combined.extend_from_slice(n_bytes);
                combined.push(b':');
                combined.extend_from_slice(e_bytes);
                sha256_hex(&combined)
            }
            Self::Ed25519 { verifying_key } => encode_hex(verifying_key.as_bytes()),
        }
    }
}

pub fn encode_hex(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        use std::fmt::Write as _;
        let _ = write!(out, "{b:02x}");
    }
    out
}

pub fn decode_hex_vec(raw: &str) -> Result<Vec<u8>, CoreError> {
    let trimmed = raw.trim();
    if trimmed.is_empty()
        || !trimmed.len().is_multiple_of(2)
        || !trimmed.bytes().all(|b| b.is_ascii_hexdigit())
    {
        return Err(CoreError::InvalidSignature(format!(
            "invalid even-length hex string (len={})",
            trimmed.len()
        )));
    }
    let mut out = Vec::with_capacity(trimmed.len() / 2);
    for i in (0..trimmed.len()).step_by(2) {
        let byte = u8::from_str_radix(&trimmed[i..i + 2], 16).map_err(|e| {
            CoreError::InvalidSignature(format!("invalid hex byte at offset {i}: {e}"))
        })?;
        out.push(byte);
    }
    Ok(out)
}

pub fn decode_hex_array<const N: usize>(raw: &str) -> Result<[u8; N], CoreError> {
    let trimmed = raw.trim();
    if trimmed.len() != N * 2 || !trimmed.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(CoreError::InvalidSignature(format!(
            "expected {} hex chars, got {}",
            N * 2,
            trimmed.len()
        )));
    }
    let mut out = [0u8; N];
    for (i, slot) in out.iter_mut().enumerate() {
        let pair = &trimmed[i * 2..i * 2 + 2];
        *slot = u8::from_str_radix(pair, 16)
            .map_err(|e| CoreError::InvalidSignature(format!("invalid hex byte '{pair}': {e}")))?;
    }
    Ok(out)
}

pub fn generate_signing_key() -> SigningKey {
    let a = Uuid::new_v4().into_bytes();
    let b = Uuid::new_v4().into_bytes();
    let mut seed = [0u8; 32];
    seed[..16].copy_from_slice(&a);
    seed[16..].copy_from_slice(&b);
    SigningKey::from_bytes(&seed)
}

pub fn parse_verifying_key_hex(raw: &str) -> Result<VerifyingKey, CoreError> {
    let bytes = decode_hex_array::<32>(raw)?;
    VerifyingKey::from_bytes(&bytes)
        .map_err(|e| CoreError::InvalidSignature(format!("invalid Ed25519 verifying key: {e}")))
}

pub fn parse_signing_key_hex(raw: &str) -> Result<SigningKey, CoreError> {
    let bytes = decode_hex_array::<32>(raw)?;
    Ok(SigningKey::from_bytes(&bytes))
}

/// Parse an `OwnerVerifyingKey` specification:
/// - `webauthn-p256:<rp_id>:<130-hex-sec1>[:<cred_id_hex>]`
/// - `webauthn-rs256:<rp_id>:<n_hex>:<e_hex>[:<cred_id_hex>]`
/// - `ed25519:<64-hex>` or bare `<64-hex>`
pub fn parse_owner_verifying_key(raw: &str) -> Result<OwnerVerifyingKey, CoreError> {
    let trimmed = raw.trim();
    if let Some(rest) = trimmed.strip_prefix("webauthn-p256:") {
        let parts: Vec<&str> = rest.split(':').collect();
        if parts.len() != 2 && parts.len() != 3 {
            return Err(CoreError::InvalidSignature(
                "expected 'webauthn-p256:<rp_id>:<130-hex-sec1>[:<cred_id_hex>]'".into(),
            ));
        }
        let pubkey_sec1 = decode_hex_array::<65>(parts[1])?;
        let cred_id = if parts.len() == 3 {
            Some(decode_hex_vec(parts[2])?)
        } else {
            None
        };
        return OwnerVerifyingKey::from_webauthn_p256(parts[0], pubkey_sec1, cred_id);
    }
    if let Some(rest) = trimmed.strip_prefix("webauthn-rs256:") {
        let parts: Vec<&str> = rest.split(':').collect();
        if parts.len() != 3 && parts.len() != 4 {
            return Err(CoreError::InvalidSignature(
                "expected 'webauthn-rs256:<rp_id>:<n_hex>:<e_hex>[:<cred_id_hex>]'".into(),
            ));
        }
        let n_bytes = decode_hex_vec(parts[1])?;
        let e_bytes = decode_hex_vec(parts[2])?;
        let cred_id = if parts.len() == 4 {
            Some(decode_hex_vec(parts[3])?)
        } else {
            None
        };
        return OwnerVerifyingKey::from_webauthn_rs256(parts[0], n_bytes, e_bytes, cred_id);
    }
    let hex_part = trimmed.strip_prefix("ed25519:").unwrap_or(trimmed);
    let vk = parse_verifying_key_hex(hex_part)?;
    Ok(OwnerVerifyingKey::Ed25519 { verifying_key: vk })
}

fn validate_safe_slug(
    field: &str,
    raw: &str,
    min_len: usize,
    max_len: usize,
) -> Result<(), CoreError> {
    let trimmed = raw.trim();
    if trimmed.len() < min_len || trimmed.len() > max_len || trimmed != raw {
        return Err(CoreError::GrantValidation(format!(
            "field '{field}' must be {min_len}..={max_len} chars without leading/trailing whitespace"
        )));
    }
    if !trimmed
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b':'))
    {
        return Err(CoreError::GrantValidation(format!(
            "field '{field}' contains unsafe characters (allowed: A-Z, a-z, 0-9, -, _, ., :)"
        )));
    }
    Ok(())
}

pub fn canonical_signing_bytes(payload: &OwnerGrantPayload) -> Result<Vec<u8>, CoreError> {
    let val = serde_json::to_value(payload)
        .map_err(|e| CoreError::GrantValidation(format!("cannot serialize payload: {e}")))?;
    let canon = to_canonical_json_string(&val);
    let mut out = Vec::with_capacity(GRANT_DOMAIN_V1.len() + 1 + canon.len());
    out.extend_from_slice(GRANT_DOMAIN_V1.as_bytes());
    out.push(b'\n');
    out.extend_from_slice(canon.as_bytes());
    Ok(out)
}

/// Deterministic WebAuthn `challenge` string (URL-safe base64 without padding) over
/// `SHA256(canonical_signing_bytes(payload))`.
pub fn webauthn_challenge_b64url(payload: &OwnerGrantPayload) -> Result<String, CoreError> {
    let msg = canonical_signing_bytes(payload)?;
    let digest = Sha256::digest(&msg);
    Ok(URL_SAFE_NO_PAD.encode(digest))
}

/// Canonical WebAuthn `clientDataJSON` for Windows Hello `WebAuthNAuthenticatorGetAssertion`.
pub fn build_webauthn_client_data_json(
    rp_id: &str,
    payload: &OwnerGrantPayload,
) -> Result<String, CoreError> {
    let challenge = webauthn_challenge_b64url(payload)?;
    let origin = format!("https://{rp_id}");
    Ok(serde_json::json!({
        "type": "webauthn.get",
        "challenge": challenge,
        "origin": origin,
        "crossOrigin": false,
    })
    .to_string())
}

pub fn sign_grant_payload(
    signing_key: &SigningKey,
    payload: OwnerGrantPayload,
) -> Result<SignedOwnerGrant, CoreError> {
    validate_payload_shape(&payload)?;
    let msg = canonical_signing_bytes(&payload)?;
    let sig: Signature = signing_key.sign(&msg);
    Ok(SignedOwnerGrant {
        payload,
        signature: GrantSignature::Ed25519 {
            pubkey_hex: encode_hex(signing_key.verifying_key().as_bytes()),
            signature_hex: encode_hex(&sig.to_bytes()),
        },
    })
}

pub fn validate_payload_shape(payload: &OwnerGrantPayload) -> Result<(), CoreError> {
    if payload.version != GRANT_SCHEMA_V1 {
        return Err(CoreError::GrantValidation(format!(
            "unsupported grant version '{}', expected '{GRANT_SCHEMA_V1}'",
            payload.version
        )));
    }
    validate_safe_slug("grant_id", &payload.grant_id, 3, 128)?;
    validate_safe_slug("nonce", &payload.nonce, 8, 128)?;
    if payload.reason.trim().is_empty() {
        return Err(CoreError::GrantValidation(
            "grant 'reason' must be non-empty".into(),
        ));
    }
    if payload.exp_ms < payload.issued_ms {
        return Err(CoreError::GrantValidation(
            "grant 'exp_ms' cannot be earlier than 'issued_ms'".into(),
        ));
    }

    match payload.action {
        GrantAction::Promote => {
            let Some(ref tk) = payload.target_key else {
                return Err(CoreError::GrantValidation(
                    "promote grant requires 'target_key'".into(),
                ));
            };
            if tk.trim().is_empty() {
                return Err(CoreError::GrantValidation(
                    "promote grant 'target_key' cannot be empty".into(),
                ));
            }
            let Some(ref pd) = payload.expected_promotion_digest else {
                return Err(CoreError::GrantValidation(
                    "promote grant requires 'expected_promotion_digest'".into(),
                ));
            };
            validate_sha256_hex(pd)?;
            let Some(ref ev) = payload.expected_evidence_sha256 else {
                return Err(CoreError::GrantValidation(
                    "promote grant requires 'expected_evidence_sha256'".into(),
                ));
            };
            validate_sha256_hex(ev)?;
            match payload.target_authority_status {
                Some(AuthorityStatus::Verified) | Some(AuthorityStatus::Governing) => {}
                other => {
                    return Err(CoreError::GrantValidation(format!(
                        "promote grant 'target_authority_status' must be verified or governing, got {other:?}"
                    )));
                }
            }
            if payload.panel_id.is_some()
                || payload.dataset_sha256.is_some()
                || payload.scorer_binary_sha256.is_some()
                || payload.scorecard_sha256.is_some()
                || payload.config_sha256.is_some()
                || !payload.authorized_target_keys.is_empty()
            {
                return Err(CoreError::GrantValidation(
                    "promote grant cannot carry score_sealed fields".into(),
                ));
            }
        }
        GrantAction::ScoreSealed => {
            let Some(ref pid) = payload.panel_id else {
                return Err(CoreError::GrantValidation(
                    "score_sealed grant requires 'panel_id'".into(),
                ));
            };
            validate_safe_slug("panel_id", pid, 2, 128)?;
            let Some(ref ds) = payload.dataset_sha256 else {
                return Err(CoreError::GrantValidation(
                    "score_sealed grant requires 'dataset_sha256'".into(),
                ));
            };
            validate_sha256_hex(ds)?;
            let Some(ref sb) = payload.scorer_binary_sha256 else {
                return Err(CoreError::GrantValidation(
                    "score_sealed grant requires 'scorer_binary_sha256'".into(),
                ));
            };
            validate_sha256_hex(sb)?;
            let Some(ref sc) = payload.scorecard_sha256 else {
                return Err(CoreError::GrantValidation(
                    "score_sealed grant requires 'scorecard_sha256'".into(),
                ));
            };
            validate_sha256_hex(sc)?;
            let Some(ref cfg) = payload.config_sha256 else {
                return Err(CoreError::GrantValidation(
                    "score_sealed grant requires 'config_sha256'".into(),
                ));
            };
            validate_sha256_hex(cfg)?;
            if payload.authorized_target_keys.is_empty()
                || payload.authorized_target_keys.len() > 64
            {
                return Err(CoreError::GrantValidation(
                    "score_sealed grant requires 1..=64 explicit 'authorized_target_keys'".into(),
                ));
            }
            for tk in &payload.authorized_target_keys {
                if parse_node_namespace(tk)? != Namespace::Research {
                    return Err(CoreError::GrantValidation(format!(
                        "score_sealed authorized_target_key '{tk}' must belong to 'research' namespace"
                    )));
                }
            }
            if payload.target_key.is_some()
                || payload.expected_promotion_digest.is_some()
                || payload.expected_evidence_sha256.is_some()
                || payload.target_authority_status.is_some()
            {
                return Err(CoreError::GrantValidation(
                    "score_sealed grant cannot carry promote fields".into(),
                ));
            }
        }
    }
    Ok(())
}

fn verify_webauthn_assertion_common(
    rp_id: &str,
    credential_id_hex: &str,
    allowed_credential_id: &Option<Vec<u8>>,
    authenticator_data_hex: &str,
    client_data_json_utf8: &str,
    payload: &OwnerGrantPayload,
) -> Result<Vec<u8>, CoreError> {
    if payload.signer_assurance != SignerAssurance::WindowsHelloWebAuthn {
        return Err(CoreError::GrantValidation(
            "WebAuthn signatures require signer_assurance == windows_hello_web_authn".into(),
        ));
    }
    let cred_id = decode_hex_vec(credential_id_hex)?;
    if let Some(expected_cid) = allowed_credential_id {
        if &cred_id != expected_cid {
            return Err(CoreError::InvalidSignature(
                "WebAuthn credential_id does not match pinned owner credential".into(),
            ));
        }
    }

    let auth_data = decode_hex_vec(authenticator_data_hex)?;
    if auth_data.len() < 37 {
        return Err(CoreError::InvalidSignature(format!(
            "WebAuthn authenticatorData too short ({} bytes < 37)",
            auth_data.len()
        )));
    }
    let expected_rp_hash = Sha256::digest(rp_id.as_bytes());
    if auth_data[..32] != expected_rp_hash[..] {
        return Err(CoreError::InvalidSignature(
            "WebAuthn authenticatorData rpIdHash mismatch".into(),
        ));
    }
    let flags = auth_data[32];
    if (flags & 0x01) == 0 {
        return Err(CoreError::InvalidSignature(
            "WebAuthn assertion missing UP (User Present) flag".into(),
        ));
    }
    if (flags & 0x04) == 0 {
        return Err(CoreError::InvalidSignature(
            "WebAuthn assertion missing UV (User Verified / Windows Hello) flag".into(),
        ));
    }

    let client_val: serde_json::Value = serde_json::from_str(client_data_json_utf8)
        .map_err(|e| CoreError::InvalidSignature(format!("invalid clientDataJSON: {e}")))?;
    if client_val.get("type").and_then(|v| v.as_str()) != Some("webauthn.get") {
        return Err(CoreError::InvalidSignature(
            "clientDataJSON.type must be 'webauthn.get'".into(),
        ));
    }
    let expected_challenge = webauthn_challenge_b64url(payload)?;
    if client_val.get("challenge").and_then(|v| v.as_str()) != Some(expected_challenge.as_str()) {
        return Err(CoreError::InvalidSignature(
            "clientDataJSON.challenge does not match canonical grant payload digest".into(),
        ));
    }
    let expected_origin = format!("https://{rp_id}");
    if client_val.get("origin").and_then(|v| v.as_str()) != Some(expected_origin.as_str()) {
        return Err(CoreError::InvalidSignature(format!(
            "clientDataJSON.origin mismatch (expected '{expected_origin}')"
        )));
    }
    if client_val.get("crossOrigin").and_then(|v| v.as_bool()) == Some(true) {
        return Err(CoreError::InvalidSignature(
            "clientDataJSON.crossOrigin cannot be true".into(),
        ));
    }

    let client_data_hash = Sha256::digest(client_data_json_utf8.as_bytes());
    let mut signed_msg = Vec::with_capacity(auth_data.len() + 32);
    signed_msg.extend_from_slice(&auth_data);
    signed_msg.extend_from_slice(&client_data_hash);
    Ok(signed_msg)
}

pub fn verify_signed_grant_with_policy(
    grant: &SignedOwnerGrant,
    pinned_key: &OwnerVerifyingKey,
    now_ms: u64,
    max_ttl_ms: u64,
    allow_test_signer: bool,
) -> Result<(), CoreError> {
    validate_payload_shape(&grant.payload)?;

    if grant.payload.signer_assurance == SignerAssurance::TestKeypairOnly && !allow_test_signer {
        return Err(CoreError::GrantValidation(
            "SignerAssurance::TestKeypairOnly is forbidden unless server --allow-test-signer is enabled".into(),
        ));
    }

    if grant.payload.exp_ms.saturating_sub(grant.payload.issued_ms) > max_ttl_ms {
        return Err(CoreError::GrantValidation(format!(
            "grant lifetime {} ms exceeds server maximum {} ms",
            grant.payload.exp_ms - grant.payload.issued_ms,
            max_ttl_ms
        )));
    }
    if now_ms > grant.payload.exp_ms {
        return Err(CoreError::GrantExpired);
    }

    match (&grant.signature, pinned_key) {
        (
            GrantSignature::WebauthnP256 {
                credential_id_hex,
                pubkey_sec1_hex,
                authenticator_data_hex,
                client_data_json_utf8,
                signature_der_hex,
            },
            OwnerVerifyingKey::WebAuthnP256 {
                rp_id,
                pubkey_sec1,
                allowed_credential_id,
            },
        ) => {
            let declared_pk = decode_hex_array::<65>(pubkey_sec1_hex)?;
            if &declared_pk != pubkey_sec1 {
                return Err(CoreError::InvalidSignature(
                    "WebAuthn grant pubkey_sec1_hex does not match pinned owner verifying key"
                        .into(),
                ));
            }
            let signed_msg = verify_webauthn_assertion_common(
                rp_id,
                credential_id_hex,
                allowed_credential_id,
                authenticator_data_hex,
                client_data_json_utf8,
                &grant.payload,
            )?;
            let sig_der = decode_hex_vec(signature_der_hex)?;
            let verifier =
                ring_sig::UnparsedPublicKey::new(&ring_sig::ECDSA_P256_SHA256_ASN1, pubkey_sec1);
            verifier.verify(&signed_msg, &sig_der).map_err(|_| {
                CoreError::InvalidSignature("ECDSA P-256 WebAuthn verification failed".into())
            })
        }
        (
            GrantSignature::WebauthnRs256 {
                credential_id_hex,
                n_hex,
                e_hex,
                authenticator_data_hex,
                client_data_json_utf8,
                signature_hex,
            },
            OwnerVerifyingKey::WebAuthnRs256 {
                rp_id,
                n_bytes,
                e_bytes,
                allowed_credential_id,
            },
        ) => {
            let declared_n = decode_hex_vec(n_hex)?;
            let declared_e = decode_hex_vec(e_hex)?;
            if &declared_n != n_bytes || &declared_e != e_bytes {
                return Err(CoreError::InvalidSignature(
                    "WebAuthn RSA grant public key does not match pinned owner verifying key"
                        .into(),
                ));
            }
            let signed_msg = verify_webauthn_assertion_common(
                rp_id,
                credential_id_hex,
                allowed_credential_id,
                authenticator_data_hex,
                client_data_json_utf8,
                &grant.payload,
            )?;
            let sig_bytes = decode_hex_vec(signature_hex)?;
            let verifier = ring_sig::RsaPublicKeyComponents {
                n: n_bytes.as_slice(),
                e: e_bytes.as_slice(),
            };
            verifier
                .verify(
                    &ring_sig::RSA_PKCS1_2048_8192_SHA256,
                    &signed_msg,
                    &sig_bytes,
                )
                .map_err(|_| {
                    CoreError::InvalidSignature(
                        "RSA-2048+ WebAuthn RS256 verification failed".into(),
                    )
                })
        }
        (
            GrantSignature::Ed25519 {
                pubkey_hex,
                signature_hex,
            },
            OwnerVerifyingKey::Ed25519 { verifying_key },
        ) => {
            let declared_pk = decode_hex_array::<32>(pubkey_hex)?;
            if &declared_pk != verifying_key.as_bytes() {
                return Err(CoreError::InvalidSignature(
                    "grant pubkey_hex does not match server's pinned owner verifying key".into(),
                ));
            }
            let sig_bytes = decode_hex_array::<64>(signature_hex)?;
            let sig = Signature::from_bytes(&sig_bytes);
            let msg = canonical_signing_bytes(&grant.payload)?;
            verifying_key.verify_strict(&msg, &sig).map_err(|e| {
                CoreError::InvalidSignature(format!("Ed25519 signature verification failed: {e}"))
            })
        }
        _ => Err(CoreError::InvalidSignature(
            "grant signature scheme does not match server pinned owner key type".into(),
        )),
    }
}

pub fn verify_signed_grant(
    grant: &SignedOwnerGrant,
    pinned_key: &OwnerVerifyingKey,
    now_ms: u64,
    max_ttl_ms: u64,
) -> Result<(), CoreError> {
    verify_signed_grant_with_policy(grant, pinned_key, now_ms, max_ttl_ms, false)
}

/// Extract `(credential_id, WebAuthnPublicKey)` from attested `authenticatorData` returned by
/// Windows Hello `WebAuthNAuthenticatorMakeCredential` (supports COSE ES256 `-7` and RS256 `-257`).
pub fn extract_attested_key_from_auth_data(
    auth_data: &[u8],
) -> Result<(Vec<u8>, WebAuthnPublicKey), CoreError> {
    if auth_data.len() < 55 {
        return Err(CoreError::InvalidSignature(
            "attested authenticatorData shorter than 55 bytes".into(),
        ));
    }
    let flags = auth_data[32];
    if (flags & 0x40) == 0 {
        return Err(CoreError::InvalidSignature(
            "authenticatorData missing AT (attestedCredentialData) flag".into(),
        ));
    }
    let cred_len = u16::from_be_bytes([auth_data[53], auth_data[54]]) as usize;
    let cred_end = 55 + cred_len;
    if cred_len == 0 || auth_data.len() <= cred_end {
        return Err(CoreError::InvalidSignature(
            "truncated credentialId or missing COSE public key".into(),
        ));
    }
    let cred_id = auth_data[55..cred_end].to_vec();
    let cose_slice = &auth_data[cred_end..];
    let pk = parse_cose_pubkey(cose_slice)?;
    Ok((cred_id, pk))
}

fn cbor_read_head(buf: &[u8], pos: &mut usize) -> Result<(u8, u64), CoreError> {
    if *pos >= buf.len() {
        return Err(CoreError::InvalidSignature(
            "unexpected EOF in COSE CBOR".into(),
        ));
    }
    let initial = buf[*pos];
    *pos += 1;
    let major = initial >> 5;
    let info = initial & 0x1f;
    let val = match info {
        0..=23 => info as u64,
        24 => {
            if *pos + 1 > buf.len() {
                return Err(CoreError::InvalidSignature("truncated CBOR u8".into()));
            }
            let v = buf[*pos] as u64;
            *pos += 1;
            v
        }
        25 => {
            if *pos + 2 > buf.len() {
                return Err(CoreError::InvalidSignature("truncated CBOR u16".into()));
            }
            let v = u16::from_be_bytes([buf[*pos], buf[*pos + 1]]) as u64;
            *pos += 2;
            v
        }
        26 => {
            if *pos + 4 > buf.len() {
                return Err(CoreError::InvalidSignature("truncated CBOR u32".into()));
            }
            let v =
                u32::from_be_bytes([buf[*pos], buf[*pos + 1], buf[*pos + 2], buf[*pos + 3]]) as u64;
            *pos += 4;
            v
        }
        _ => {
            return Err(CoreError::InvalidSignature(
                "unsupported CBOR length encoding in COSE key".into(),
            ));
        }
    };
    Ok((major, val))
}

#[derive(Debug)]
enum CborSimple {
    Int(i64),
    Bytes(Vec<u8>),
    Other,
}

fn cbor_read_item(buf: &[u8], pos: &mut usize) -> Result<CborSimple, CoreError> {
    let (major, arg) = cbor_read_head(buf, pos)?;
    match major {
        0 => Ok(CborSimple::Int(arg as i64)),
        1 => Ok(CborSimple::Int(-1 - (arg as i64))),
        2 => {
            let len = arg as usize;
            if *pos + len > buf.len() {
                return Err(CoreError::InvalidSignature("truncated CBOR bstr".into()));
            }
            let b = buf[*pos..*pos + len].to_vec();
            *pos += len;
            Ok(CborSimple::Bytes(b))
        }
        3 => {
            let len = arg as usize;
            if *pos + len > buf.len() {
                return Err(CoreError::InvalidSignature("truncated CBOR tstr".into()));
            }
            *pos += len;
            Ok(CborSimple::Other)
        }
        4 => {
            for _ in 0..arg {
                let _ = cbor_read_item(buf, pos)?;
            }
            Ok(CborSimple::Other)
        }
        5 => {
            for _ in 0..arg {
                let _ = cbor_read_item(buf, pos)?;
                let _ = cbor_read_item(buf, pos)?;
            }
            Ok(CborSimple::Other)
        }
        6 => cbor_read_item(buf, pos),
        _ => Ok(CborSimple::Other),
    }
}

fn parse_cose_pubkey(cose: &[u8]) -> Result<WebAuthnPublicKey, CoreError> {
    let mut pos = 0usize;
    let (major, pairs) = cbor_read_head(cose, &mut pos)?;
    if major != 5 {
        return Err(CoreError::InvalidSignature(
            "COSE key is not a CBOR map".into(),
        ));
    }
    let mut kty: Option<i64> = None;
    let mut alg: Option<i64> = None;
    let mut crv: Option<i64> = None;
    let mut bstr_m1: Option<Vec<u8>> = None;
    let mut bstr_m2: Option<Vec<u8>> = None;
    let mut bstr_m3: Option<Vec<u8>> = None;

    for _ in 0..pairs {
        let CborSimple::Int(key) = cbor_read_item(cose, &mut pos)? else {
            let _ = cbor_read_item(cose, &mut pos)?;
            continue;
        };
        let val = cbor_read_item(cose, &mut pos)?;
        match (key, val) {
            (1, CborSimple::Int(v)) => kty = Some(v),
            (3, CborSimple::Int(v)) => alg = Some(v),
            (-1, CborSimple::Int(v)) => crv = Some(v),
            (-1, CborSimple::Bytes(b)) => bstr_m1 = Some(b),
            (-2, CborSimple::Bytes(b)) => bstr_m2 = Some(b),
            (-3, CborSimple::Bytes(b)) => bstr_m3 = Some(b),
            _ => {}
        }
    }

    match (kty, alg) {
        (Some(2), Some(-7)) => {
            if crv != Some(1) {
                return Err(CoreError::InvalidSignature(format!(
                    "expected P-256 curve (crv=1), got {crv:?}"
                )));
            }
            let x = bstr_m2
                .filter(|b| b.len() == 32)
                .ok_or_else(|| CoreError::InvalidSignature("missing/invalid COSE P-256 x".into()))?;
            let y = bstr_m3
                .filter(|b| b.len() == 32)
                .ok_or_else(|| CoreError::InvalidSignature("missing/invalid COSE P-256 y".into()))?;
            let mut sec1 = [0u8; 65];
            sec1[0] = 0x04;
            sec1[1..33].copy_from_slice(&x);
            sec1[33..65].copy_from_slice(&y);
            Ok(WebAuthnPublicKey::Es256P256 {
                pubkey_sec1_hex: encode_hex(&sec1),
            })
        }
        (Some(3), Some(-257)) => {
            let n = bstr_m1
                .filter(|b| b.len() >= 256)
                .ok_or_else(|| CoreError::InvalidSignature("missing/short COSE RSA modulus n".into()))?;
            let e = bstr_m2
                .filter(|b| !b.is_empty())
                .ok_or_else(|| CoreError::InvalidSignature("missing COSE RSA exponent e".into()))?;
            Ok(WebAuthnPublicKey::Rs256Rsa {
                n_hex: encode_hex(&n),
                e_hex: encode_hex(&e),
            })
        }
        _ => Err(CoreError::InvalidSignature(format!(
            "unsupported COSE WebAuthn key (kty={kty:?}, alg={alg:?}; supported: ES256 -7, RS256 -257)"
        ))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use ring::rand::SystemRandom;
    use ring::signature::{EcdsaKeyPair, KeyPair, ECDSA_P256_SHA256_ASN1_SIGNING};

    fn sample_promote_payload(
        issued_ms: u64,
        exp_ms: u64,
        assurance: SignerAssurance,
    ) -> OwnerGrantPayload {
        OwnerGrantPayload {
            version: GRANT_SCHEMA_V1.into(),
            grant_id: "grant-001".into(),
            action: GrantAction::Promote,
            nonce: "nonce-12345678".into(),
            issued_ms,
            exp_ms,
            signer_assurance: assurance,
            reason: "Owner verified receipt".into(),
            target_key: Some("research:claim-1".into()),
            expected_promotion_digest: Some("a".repeat(64)),
            expected_evidence_sha256: Some("b".repeat(64)),
            target_authority_status: Some(AuthorityStatus::Verified),
            supporting_receipt_key: Some("custody:scoring_receipt:r1".into()),
            panel_id: None,
            dataset_sha256: None,
            scorer_binary_sha256: None,
            scorecard_sha256: None,
            config_sha256: None,
            authorized_target_keys: Vec::new(),
        }
    }

    #[test]
    fn signs_verifies_ed25519_and_enforces_test_signer_policy() {
        let sk = generate_signing_key();
        let vk = OwnerVerifyingKey::from_ed25519(sk.verifying_key());
        let grant = sign_grant_payload(
            &sk,
            sample_promote_payload(1_000, 10_000, SignerAssurance::InteractiveTtyPassphrase),
        )
        .unwrap();

        verify_signed_grant(&grant, &vk, 5_000, DEFAULT_GRANT_MAX_TTL_MS).unwrap();

        assert_eq!(
            verify_signed_grant(&grant, &vk, 10_001, DEFAULT_GRANT_MAX_TTL_MS),
            Err(CoreError::GrantExpired)
        );

        let test_grant = sign_grant_payload(
            &sk,
            sample_promote_payload(1_000, 10_000, SignerAssurance::TestKeypairOnly),
        )
        .unwrap();
        assert!(matches!(
            verify_signed_grant(&test_grant, &vk, 5_000, DEFAULT_GRANT_MAX_TTL_MS),
            Err(CoreError::GrantValidation(_))
        ));
        verify_signed_grant_with_policy(&test_grant, &vk, 5_000, DEFAULT_GRANT_MAX_TTL_MS, true)
            .unwrap();

        let attacker = generate_signing_key();
        let forged = sign_grant_payload(
            &attacker,
            sample_promote_payload(1_000, 10_000, SignerAssurance::HardwareToken),
        )
        .unwrap();
        assert!(matches!(
            verify_signed_grant(&forged, &vk, 5_000, DEFAULT_GRANT_MAX_TTL_MS),
            Err(CoreError::InvalidSignature(_))
        ));
    }

    #[test]
    fn verifies_webauthn_p256_hello_uv_and_rejects_uv_zero_or_tamper() {
        let rng = SystemRandom::new();
        let pkcs8 = EcdsaKeyPair::generate_pkcs8(&ECDSA_P256_SHA256_ASN1_SIGNING, &rng).unwrap();
        let kp = EcdsaKeyPair::from_pkcs8(&ECDSA_P256_SHA256_ASN1_SIGNING, pkcs8.as_ref(), &rng)
            .unwrap();
        let mut pub_sec1 = [0u8; 65];
        pub_sec1.copy_from_slice(kp.public_key().as_ref());

        let cred_id = b"hello-cred-01".to_vec();
        let pinned = OwnerVerifyingKey::from_webauthn_p256(
            DEFAULT_WEBAUTHN_RP_ID,
            pub_sec1,
            Some(cred_id.clone()),
        )
        .unwrap();
        assert_eq!(
            parse_owner_verifying_key(&pinned.to_pinned_spec()).unwrap(),
            pinned
        );

        let payload = sample_promote_payload(1_000, 10_000, SignerAssurance::WindowsHelloWebAuthn);
        let client_json =
            build_webauthn_client_data_json(DEFAULT_WEBAUTHN_RP_ID, &payload).unwrap();

        let sign_with_flags = |flags: u8| -> SignedOwnerGrant {
            let mut auth_data = Vec::new();
            auth_data.extend_from_slice(&Sha256::digest(DEFAULT_WEBAUTHN_RP_ID.as_bytes()));
            auth_data.push(flags);
            auth_data.extend_from_slice(&1u32.to_be_bytes());
            let mut signed_msg = auth_data.clone();
            signed_msg.extend_from_slice(&Sha256::digest(client_json.as_bytes()));
            let sig = kp.sign(&rng, &signed_msg).unwrap();
            SignedOwnerGrant {
                payload: payload.clone(),
                signature: GrantSignature::WebauthnP256 {
                    credential_id_hex: encode_hex(&cred_id),
                    pubkey_sec1_hex: encode_hex(&pub_sec1),
                    authenticator_data_hex: encode_hex(&auth_data),
                    client_data_json_utf8: client_json.clone(),
                    signature_der_hex: encode_hex(sig.as_ref()),
                },
            }
        };

        let valid_hello = sign_with_flags(0x05);
        verify_signed_grant(&valid_hello, &pinned, 5_000, DEFAULT_GRANT_MAX_TTL_MS).unwrap();

        let no_uv = sign_with_flags(0x01);
        assert!(matches!(
            verify_signed_grant(&no_uv, &pinned, 5_000, DEFAULT_GRANT_MAX_TTL_MS),
            Err(CoreError::InvalidSignature(_))
        ));

        let mut tampered = valid_hello.clone();
        tampered.payload.reason = "Tampered after Hello".into();
        assert!(matches!(
            verify_signed_grant(&tampered, &pinned, 5_000, DEFAULT_GRANT_MAX_TTL_MS),
            Err(CoreError::InvalidSignature(_))
        ));
    }

    #[test]
    fn parses_cose_es256_and_rs256_and_pinned_rs256_spec() {
        // 1. ES256 P-256
        let mut cose_ec = vec![0xa5];
        cose_ec.extend_from_slice(&[0x01, 0x02]);
        cose_ec.extend_from_slice(&[0x03, 0x26]);
        cose_ec.extend_from_slice(&[0x20, 0x01]);
        cose_ec.extend_from_slice(&[0x21, 0x58, 0x20]);
        cose_ec.extend_from_slice(&[0x11; 32]);
        cose_ec.extend_from_slice(&[0x22, 0x58, 0x20]);
        cose_ec.extend_from_slice(&[0x22; 32]);

        let cid = b"cred-xyz";
        let mut auth_data = vec![0xaa; 32];
        auth_data.push(0x45);
        auth_data.extend_from_slice(&1u32.to_be_bytes());
        auth_data.extend_from_slice(&[0u8; 16]);
        auth_data.extend_from_slice(&(cid.len() as u16).to_be_bytes());
        auth_data.extend_from_slice(cid);
        auth_data.extend_from_slice(&cose_ec);

        let (parsed_cid, pk_ec) = extract_attested_key_from_auth_data(&auth_data).unwrap();
        assert_eq!(parsed_cid, cid);
        assert!(matches!(pk_ec, WebAuthnPublicKey::Es256P256 { .. }));

        // 2. RS256 RSA-2048 (-257) as used by Windows Hello Software Key container
        let mut cose_rsa = vec![0xa4];
        cose_rsa.extend_from_slice(&[0x01, 0x03]); // kty: 3 (RSA)
        cose_rsa.extend_from_slice(&[0x03, 0x39, 0x01, 0x00]); // alg: -257
        cose_rsa.extend_from_slice(&[0x20, 0x59, 0x01, 0x00]); // -1: 256-byte modulus
        cose_rsa.extend_from_slice(&[0xab; 256]);
        cose_rsa.extend_from_slice(&[0x21, 0x43, 0x01, 0x00, 0x01]); // -2: 65537

        let mut auth_rsa = vec![0xbb; 32];
        auth_rsa.push(0x45);
        auth_rsa.extend_from_slice(&1u32.to_be_bytes());
        auth_rsa.extend_from_slice(&[0u8; 16]);
        auth_rsa.extend_from_slice(&(cid.len() as u16).to_be_bytes());
        auth_rsa.extend_from_slice(cid);
        auth_rsa.extend_from_slice(&cose_rsa);

        let (_, pk_rsa) = extract_attested_key_from_auth_data(&auth_rsa).unwrap();
        assert!(matches!(pk_rsa, WebAuthnPublicKey::Rs256Rsa { .. }));
        let pinned_rsa = OwnerVerifyingKey::from_webauthn_key(
            DEFAULT_WEBAUTHN_RP_ID,
            &pk_rsa,
            Some(cid.to_vec()),
        )
        .unwrap();
        assert_eq!(
            parse_owner_verifying_key(&pinned_rsa.to_pinned_spec()).unwrap(),
            pinned_rsa
        );
    }

    #[test]
    fn verifies_webauthn_rs256_hello_uv_and_rejects_bad_contract() {
        let n_hex = "ab522ed7c4781a09e469b284b7a777966eae7f4fd0769b559289dc83df1aa2d5b08e84d49daa5dbf55e3e89f4eb6a79942b0c5af5a8c77388341c90aa2755e4e3c9f7eb2c35a997ecae2af3254e434bbb19ccf96892811ec590e5f46ce0484605c23dd6cd7bf4b68e909b51539e60baa7591e0044da18273bc30a1168846cb0b2fba2ebbf02163d9fb923f0dc0655841fc8f39d10b4c34b7207f70cb9fb19bb4f57f5bf90bedf4984da95b35315c0d8b2e421f0fa3ec33afd77da91fd67e082c44ffa1d0aa06f98dc513aa9c3942ff3c7fe7378b591dc99ce7810c56259e522b52a77ecbe7ab0f69977f6c6dec0405602d9dc971106950bd60ac2756454dcc89";
        let e_hex = "010001";
        let cred_id = b"hello-rsa-cred-01".to_vec();
        let cred_hex = encode_hex(&cred_id);
        let spec = format!("webauthn-rs256:{DEFAULT_WEBAUTHN_RP_ID}:{n_hex}:{e_hex}:{cred_hex}");
        let pinned = parse_owner_verifying_key(&spec).unwrap();

        let payload = OwnerGrantPayload {
            version: GRANT_SCHEMA_V1.into(),
            grant_id: "grant-rsa-001".into(),
            action: GrantAction::ScoreSealed,
            nonce: "nonce-rsa-12345678".into(),
            issued_ms: 1_000,
            exp_ms: 10_000,
            signer_assurance: SignerAssurance::WindowsHelloWebAuthn,
            reason: "Owner Hello RS256 sealed test".into(),
            target_key: None,
            expected_promotion_digest: None,
            expected_evidence_sha256: None,
            target_authority_status: None,
            supporting_receipt_key: None,
            panel_id: Some("panel-rsa-01".into()),
            dataset_sha256: Some("a".repeat(64)),
            scorer_binary_sha256: Some("b".repeat(64)),
            scorecard_sha256: Some("d".repeat(64)),
            config_sha256: Some("c".repeat(64)),
            authorized_target_keys: vec!["research:claim-rsa-1".into()],
        };
        let client_json =
            r#"{"challenge":"Qy-PU4Svf-3RgUvXCeWNYXlh-JwaPmqyXM8ASF3XmEo","crossOrigin":false,"origin":"https://kammi-v3.local","type":"webauthn.get"}"#.to_string();
        assert_eq!(
            build_webauthn_client_data_json(DEFAULT_WEBAUTHN_RP_ID, &payload).unwrap(),
            client_json
        );

        let auth_05 = "b34f8f0653ce2336674c5cf56520c92406e76741e6d627ff8467c7eb17b697d50500000001";
        let sig_05 = "8a0d8b5dd4262b97f3d8758729d54c2675124ef323677979da0a79191239676cd3a90c9fd88baa1eff2208513c8e2a6d27a7d8fbca9663d4e4b0b9a68b2a18d498a5ae93107abe68d2857745b844a51d13d0d4d02c80ee01ee269c9170e0455758892b824439e25d21340ec400d250a5afa9d8eed2aeef9a28f898cddacaf01e1c9dfb8717723a569ffb517a42e2aafc7aaaef44bed4a6a03421501087b3693f131b27e8bff6b0babcab1698f7805c52c8cf472cdf064964be909fac1091fd0b6e4ccd116ff472d0c6de59ef43c57dee663cfa2b69c08895eab42968aaf4d0bbada019a35d21847f001cf799e26d2b0588f180697a09db23bdae0201692cf072";
        let valid = SignedOwnerGrant {
            payload: payload.clone(),
            signature: GrantSignature::WebauthnRs256 {
                credential_id_hex: cred_hex.clone(),
                n_hex: n_hex.into(),
                e_hex: e_hex.into(),
                authenticator_data_hex: auth_05.into(),
                client_data_json_utf8: client_json.clone(),
                signature_hex: sig_05.into(),
            },
        };
        verify_signed_grant(&valid, &pinned, 5_000, DEFAULT_GRANT_MAX_TTL_MS).unwrap();

        // Reject UV=0 even with cryptographically valid RSA signature over flags=0x01
        let no_uv = SignedOwnerGrant {
            payload: payload.clone(),
            signature: GrantSignature::WebauthnRs256 {
                credential_id_hex: cred_hex.clone(),
                n_hex: n_hex.into(),
                e_hex: e_hex.into(),
                authenticator_data_hex:
                    "b34f8f0653ce2336674c5cf56520c92406e76741e6d627ff8467c7eb17b697d50100000001".into(),
                client_data_json_utf8: client_json.clone(),
                signature_hex:
                    "2f9af4fcf82a34ec2fd956c7d8e274a67908eb53c8319447ad3d38eaf7889cc57fb8cf288415ee9618677a416c790ed01955b54cbbe8f6b2897bc5a67313271839d990cec9b8a94cbab8a3d5dcda08b4be1bfeab7093113c0d915b76168ccd3dceab359322ad1aef825c05086df9681f55475a2524f1a474a3601cef6d8322865c5d650cdff3b9d67c937569fd36efe6c2df7721c319e9149c6f500ac0b939eaf03441148ba4de4bb8d79211ee9a18709c3ac89796ccf4af57f754f22ac4a4424504ea7e13066f862ca8ee36ccd300ed7c93ba90a6f2843c351b46773a8dfb48e356af752c2a7c809f547146684979abe83a62b9c28bd00e82e8531c52f3318d".into(),
            },
        };
        assert!(matches!(
            verify_signed_grant(&no_uv, &pinned, 5_000, DEFAULT_GRANT_MAX_TTL_MS),
            Err(CoreError::InvalidSignature(_))
        ));

        // Reject UP=0 even with cryptographically valid RSA signature over flags=0x04
        let no_up = SignedOwnerGrant {
            payload: payload.clone(),
            signature: GrantSignature::WebauthnRs256 {
                credential_id_hex: cred_hex.clone(),
                n_hex: n_hex.into(),
                e_hex: e_hex.into(),
                authenticator_data_hex:
                    "b34f8f0653ce2336674c5cf56520c92406e76741e6d627ff8467c7eb17b697d50400000001".into(),
                client_data_json_utf8: client_json.clone(),
                signature_hex:
                    "43e2f61f91811298b0084dd9a9c1273fc8a0bd495c66a372a1e839ff1db82c050f168b0185fad5cb94287285922179beb2cb2dfecd7b43aa76488adcd89b82f30804beee9e55510084c681de21c6e650b813f7130f81aa3fc51b35dacf45676381c089efb9df4c7c49c7e07d11f57582bc91222be2ccf1484920b1f3c1c68b4b58a048c0b87d6635e080bc32a42643a673e3cc27a9f2054025dc789fc9383b16ea6e5fcc26dbccd4c8b576a7523655a0da28d4233ee12bba7fd0671bc56aa1d323d80074a5655d38756e95ed205b90420fee9448313c67f7fe9c637c917ff60d6e68ba9b5c6f1d6979c0b75120d5dd539ffdcdaa605e06bb11783f65cb2b3f76".into(),
            },
        };
        assert!(matches!(
            verify_signed_grant(&no_up, &pinned, 5_000, DEFAULT_GRANT_MAX_TTL_MS),
            Err(CoreError::InvalidSignature(_))
        ));

        // Reject wrong credential_id, wrong origin/type/crossOrigin/challenge, tampered payload & bad signature
        let mut wrong_cid = valid.clone();
        if let GrantSignature::WebauthnRs256 {
            ref mut credential_id_hex,
            ..
        } = wrong_cid.signature
        {
            *credential_id_hex = encode_hex(b"other-cred");
        }
        assert!(matches!(
            verify_signed_grant(&wrong_cid, &pinned, 5_000, DEFAULT_GRANT_MAX_TTL_MS),
            Err(CoreError::InvalidSignature(_))
        ));

        let mut wrong_origin = valid.clone();
        if let GrantSignature::WebauthnRs256 {
            ref mut client_data_json_utf8,
            ..
        } = wrong_origin.signature
        {
            *client_data_json_utf8 =
                client_json.replace("https://kammi-v3.local", "https://evil.local");
        }
        assert!(matches!(
            verify_signed_grant(&wrong_origin, &pinned, 5_000, DEFAULT_GRANT_MAX_TTL_MS),
            Err(CoreError::InvalidSignature(_))
        ));

        let mut wrong_cross_origin = valid.clone();
        if let GrantSignature::WebauthnRs256 {
            ref mut client_data_json_utf8,
            ..
        } = wrong_cross_origin.signature
        {
            *client_data_json_utf8 =
                client_json.replace("\"crossOrigin\":false", "\"crossOrigin\":true");
        }
        assert!(matches!(
            verify_signed_grant(
                &wrong_cross_origin,
                &pinned,
                5_000,
                DEFAULT_GRANT_MAX_TTL_MS
            ),
            Err(CoreError::InvalidSignature(_))
        ));

        let mut tampered_payload = valid.clone();
        tampered_payload.payload.scorecard_sha256 = Some("f".repeat(64));
        assert!(matches!(
            verify_signed_grant(&tampered_payload, &pinned, 5_000, DEFAULT_GRANT_MAX_TTL_MS),
            Err(CoreError::InvalidSignature(_))
        ));

        let mut tampered_sig = valid;
        if let GrantSignature::WebauthnRs256 {
            ref mut signature_hex,
            ..
        } = tampered_sig.signature
        {
            let mut b = signature_hex.as_bytes().to_vec();
            b[0] = if b[0] == b'0' { b'1' } else { b'0' };
            *signature_hex = String::from_utf8(b).unwrap();
        }
        assert!(matches!(
            verify_signed_grant(&tampered_sig, &pinned, 5_000, DEFAULT_GRANT_MAX_TTL_MS),
            Err(CoreError::InvalidSignature(_))
        ));
    }
}
