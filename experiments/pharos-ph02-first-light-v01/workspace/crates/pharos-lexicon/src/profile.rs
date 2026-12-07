//! Versioned lexical profiles (PH-01 item 2).
//!
//! A profile names every policy that shapes a lexical inventory. Its digest is part of the
//! generation identity, so a policy change is always a new, visible generation.

use dragonfly_alex::MAX_SURFACE_BYTES;

/// Boundary policy for acquisition. PH-01 records the policy; acquisition in PH-02 applies it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BoundaryPolicy {
    /// No token-boundary check (the Alex exact path).
    None,
    /// A match must start and end on token boundaries (neighbours must not be ASCII alphanumeric).
    TokenBoundary,
    /// Stricter (PH-02, amendment section 3): neighbours must be neither alphanumeric nor joiners.
    StrictWord,
}

impl BoundaryPolicy {
    fn tag(self) -> u8 {
        match self {
            BoundaryPolicy::None => 0,
            BoundaryPolicy::TokenBoundary => 1,
            BoundaryPolicy::StrictWord => 2,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LexicalProfile {
    /// Stable profile name, for example `pharos-lexical`.
    pub name: String,
    /// Profile revision. Any change to a policy below requires a new revision.
    pub version: u32,
    /// Normalisation is inherited from the qualified Alex canonicalisation. The identifier names it.
    pub normalization: String,
    /// Maximum explicit aliases per entity (owner decision O-2). Excess aliases are reported
    /// as refusals, never discarded silently.
    pub alias_limit: usize,
    /// Maximum bytes per lexical key. Inherited from the qualified admission path.
    pub key_bytes: usize,
    /// Minimum byte length of a phrase token to become an anchor. Selective entry points only.
    pub anchor_min_bytes: usize,
    /// Boundary policy for acquisition.
    pub boundary: BoundaryPolicy,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ProfileError {
    /// `key_bytes` must equal the qualified admission bound it inherits.
    KeyBytesMismatch {
        profile: usize,
        qualified: usize,
    },
    AliasLimitZero,
    AnchorMinZero,
}

impl std::fmt::Display for ProfileError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ProfileError::KeyBytesMismatch { profile, qualified } => write!(
                f,
                "key_bytes {profile} differs from the qualified admission bound {qualified}"
            ),
            ProfileError::AliasLimitZero => write!(f, "alias_limit must be at least 1"),
            ProfileError::AnchorMinZero => write!(f, "anchor_min_bytes must be at least 1"),
        }
    }
}

impl std::error::Error for ProfileError {}

impl LexicalProfile {
    /// The initial Pharos profile, v1 (owner decision O-2).
    ///
    /// It deliberately does not carry the Alex four-token phrase limit. That limit is inherited
    /// from the qualified admission path, which PH-01 does not reopen. Refusals caused by it are
    /// reported with reason `TooManyTokens`. See amendment A6.
    pub fn v1() -> Self {
        Self {
            name: "pharos-lexical".to_owned(),
            version: 1,
            normalization: "alex-canonical-v1 (inherited)".to_owned(),
            alias_limit: 64,
            key_bytes: MAX_SURFACE_BYTES,
            anchor_min_bytes: 4,
            boundary: BoundaryPolicy::None,
        }
    }

    /// The PH-02 recognition profile, version 2 (amendment section 2). `v1` is unchanged, so the
    /// PH-01 digests and registrations stay valid.
    pub fn v2() -> Self {
        Self {
            version: 2,
            boundary: BoundaryPolicy::TokenBoundary,
            ..Self::v1()
        }
    }

    pub fn validate(&self) -> Result<(), ProfileError> {
        if self.key_bytes != MAX_SURFACE_BYTES {
            return Err(ProfileError::KeyBytesMismatch {
                profile: self.key_bytes,
                qualified: MAX_SURFACE_BYTES,
            });
        }
        if self.alias_limit == 0 {
            return Err(ProfileError::AliasLimitZero);
        }
        if self.anchor_min_bytes == 0 {
            return Err(ProfileError::AnchorMinZero);
        }
        Ok(())
    }

    /// Content digest of every policy field, in a fixed, length-prefixed encoding.
    pub fn digest(&self) -> [u8; 32] {
        let mut hasher = blake3::Hasher::new();
        hasher.update(b"pharos.lexical-profile/v1\0");
        put(&mut hasher, self.name.as_bytes());
        hasher.update(&self.version.to_le_bytes());
        put(&mut hasher, self.normalization.as_bytes());
        hasher.update(&(self.alias_limit as u64).to_le_bytes());
        hasher.update(&(self.key_bytes as u64).to_le_bytes());
        hasher.update(&(self.anchor_min_bytes as u64).to_le_bytes());
        hasher.update(&[self.boundary.tag()]);
        *hasher.finalize().as_bytes()
    }
}

pub(crate) fn put(hasher: &mut blake3::Hasher, bytes: &[u8]) {
    hasher.update(&(bytes.len() as u64).to_le_bytes());
    hasher.update(bytes);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn v1_is_valid_and_digest_changes_with_any_policy() {
        let base = LexicalProfile::v1();
        base.validate().unwrap();
        let mut other = base.clone();
        other.alias_limit = 63;
        assert_ne!(base.digest(), other.digest());
    }

    #[test]
    fn key_bytes_cannot_diverge_from_the_qualified_bound() {
        let mut profile = LexicalProfile::v1();
        profile.key_bytes = 512;
        assert!(matches!(
            profile.validate(),
            Err(ProfileError::KeyBytesMismatch { .. })
        ));
    }
}
