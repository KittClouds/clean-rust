//! Four distinct identities. None is a generation-local ordinal, and none is a source identity.
//!
//! * `NumericalSpaceId`: the coordinate system and producer contract. Equal dimensionality does
//!   not establish compatibility.
//! * `GenerationId`: an immutable numerical population, bound to its occurrence inventory and
//!   vector values.
//! * `RepresentationId`: a physical representation (format, precision, dimension, payload digest).
//!   A change in execution arrangement does not change it.
//! * `ActivationId`: a transient executable instance. It never establishes durable existence.

use serde::{Deserialize, Serialize};

use crate::admission;
use crate::error::{OrganError, Result};

pub const SPACE_DOMAIN: &[u8] = b"memory-ascent-vector/numerical-space/v1";
pub const GENERATION_DOMAIN: &[u8] = b"memory-ascent-vector/generation/v1";
pub const REPRESENTATION_DOMAIN: &[u8] = b"memory-ascent-vector/representation/v1";

pub fn hex(bytes: &[u8]) -> String {
    let mut text = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        use std::fmt::Write as _;
        let _ = write!(text, "{byte:02x}");
    }
    text
}

pub fn parse_hex32(text: &str) -> Result<[u8; 32]> {
    if text.len() != 64 {
        return Err(OrganError::Admission(format!(
            "expected 64 hex digits, found {}",
            text.len()
        )));
    }
    let mut out = [0_u8; 32];
    for (index, chunk) in text.as_bytes().chunks_exact(2).enumerate() {
        let pair = std::str::from_utf8(chunk)
            .map_err(|_| OrganError::Admission("hex digest is not ASCII".into()))?;
        out[index] = u8::from_str_radix(pair, 16)
            .map_err(|_| OrganError::Admission("hex digest contains a non-hex digit".into()))?;
    }
    Ok(out)
}

/// Length-prefixed absorption, so concatenated fields cannot collide.
pub(crate) fn absorb(hasher: &mut blake3::Hasher, bytes: &[u8]) {
    hasher.update(&(bytes.len() as u64).to_le_bytes());
    hasher.update(bytes);
}

macro_rules! digest_identity {
    ($name:ident, $doc:literal) => {
        #[doc = $doc]
        #[derive(Clone, Copy, Debug, Eq, PartialEq, Hash, Ord, PartialOrd)]
        pub struct $name(pub [u8; 32]);

        impl $name {
            pub fn to_hex(self) -> String {
                hex(&self.0)
            }
        }
    };
}

digest_identity!(NumericalSpaceId, "Identity of a numerical space contract.");
digest_identity!(
    GenerationId,
    "Identity of an immutable numerical generation."
);
digest_identity!(
    RepresentationId,
    "Identity of a physical numerical representation."
);

/// Transient activation counter. It is process-local and carries no durable meaning.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Hash, Ord, PartialOrd, Serialize, Deserialize)]
pub struct ActivationId(pub u64);

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Metric {
    /// Inner product over unit-normalized rows. Higher scores are better.
    InnerProductF32,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Normalization {
    /// Every row and every query must be unit L2 norm within the declared tolerance.
    /// Vectors are validated, never silently normalized.
    UnitL2,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Role {
    /// Query and corpus share one encoding contract. Asymmetric roles are not qualified.
    Symmetric,
}

/// The numerical space contract. Its identity covers every field.
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct NumericalSpace {
    /// Producer identity, for example the caller's embedding producer label. No model is loaded.
    pub producer_id: String,
    /// SHA-256 of the producer's canonical configuration bytes, supplied by the caller.
    pub configuration_sha256: String,
    pub dimension: u32,
    pub metric: Metric,
    pub normalization: Normalization,
    pub role: Role,
}

impl NumericalSpace {
    pub fn validate(&self) -> Result<()> {
        if self.producer_id.is_empty() || self.producer_id.len() > 256 {
            return Err(OrganError::Admission(
                "producer identity must be 1..=256 bytes".into(),
            ));
        }
        parse_hex32(&self.configuration_sha256)?;
        admission::validate_dimension(self.dimension)
    }

    pub fn id(&self) -> Result<NumericalSpaceId> {
        self.validate()?;
        let canonical = serde_json::to_vec(self)?;
        let mut hasher = blake3::Hasher::new();
        hasher.update(SPACE_DOMAIN);
        absorb(&mut hasher, &canonical);
        Ok(NumericalSpaceId(*hasher.finalize().as_bytes()))
    }

    /// The producer identity digest bound into artifact authority.
    pub(crate) fn model_identity_digest(&self) -> [u8; 32] {
        *blake3::hash(self.producer_id.as_bytes()).as_bytes()
    }
}
