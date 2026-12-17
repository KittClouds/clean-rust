//! Versioned lexical profiles (PH-01 item 2, PH-02, PH-03C).
//!
//! A profile names every policy that shapes a lexical inventory. Its digest is part of the
//! generation identity, so a policy change is always a new, visible generation.

use dragonfly_alex::{MAX_PHRASE_TOKENS, MAX_SURFACE_BYTES};

/// Boundary policy for acquisition.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BoundaryPolicy {
    /// No token-boundary check (the Alex exact path).
    None,
    /// PH-02: match must start and end on token boundaries (neighbours must not be ASCII alphanumeric).
    TokenBoundary,
    /// PH-02: stricter — neighbours must be neither ASCII alphanumeric nor joiners.
    StrictWord,
    /// PH-03 v3: neighbours must not be Unicode alphanumeric (`char::is_alphanumeric()`).
    UnicodeWord,
    /// PH-03 v3 stricter: neighbours must be neither Unicode alphanumeric nor joiners.
    UnicodeStrictWord,
}

impl BoundaryPolicy {
    fn tag(self) -> u8 {
        match self {
            BoundaryPolicy::None => 0,
            BoundaryPolicy::TokenBoundary => 1,
            BoundaryPolicy::StrictWord => 2,
            BoundaryPolicy::UnicodeWord => 3,
            BoundaryPolicy::UnicodeStrictWord => 4,
        }
    }
}

/// Literal surface admission policy.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AdmissionPolicy {
    /// Inherited Alex/Chrysalis admission: refuses surfaces with >4 meaningful tokens and strips
    /// non-ASCII letters (`alex-canonical-v1`).
    LegacyAlex4,
    /// PH-03 generalized literal admission: admits any surface up to `key_bytes` (256 bytes)
    /// regardless of token count; phrase and anchor views remain independently bounded.
    Generalized,
}

impl AdmissionPolicy {
    fn tag(self) -> u8 {
        match self {
            AdmissionPolicy::LegacyAlex4 => 0,
            AdmissionPolicy::Generalized => 1,
        }
    }
}

/// Normalization behavior for source preparation and surface canonicalization.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NormalizationPolicy {
    /// Historical Alex canonicalization (non-ASCII letters become separators).
    AlexV1,
    /// PH-03 Unicode-preserving normalization: ASCII fast path plus scalar `char::to_lowercase()`
    /// for Unicode alphanumeric characters and preserved combining diacritical marks. Does not
    /// claim NFC/NFKC equivalence or locale-aware full Unicode case folding.
    UnicodeV3,
}

impl NormalizationPolicy {
    fn tag(self) -> u8 {
        match self {
            NormalizationPolicy::AlexV1 => 0,
            NormalizationPolicy::UnicodeV3 => 1,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LexicalProfile {
    /// Stable profile name, for example `pharos-lexical`.
    pub name: String,
    /// Profile revision. Any change to a policy below requires a new revision.
    pub version: u32,
    /// Canonical normalization identifier.
    pub normalization: String,
    /// Maximum explicit aliases per entity (owner decision O-2). Excess aliases are reported
    /// as refusals, never discarded silently.
    pub alias_limit: usize,
    /// Maximum bytes per lexical key.
    pub key_bytes: usize,
    /// Minimum byte length of a phrase token to become an anchor. Selective entry points only.
    pub anchor_min_bytes: usize,
    /// Maximum meaningful tokens for derived phrase/anchor views (not a cap on literal admission
    /// when `admission == AdmissionPolicy::Generalized`).
    pub phrase_token_limit: usize,
    /// Boundary policy for acquisition.
    pub boundary: BoundaryPolicy,
    /// Literal admission policy.
    pub admission: AdmissionPolicy,
    /// Normalization behavior.
    pub normalization_policy: NormalizationPolicy,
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
    PhraseTokenLimitZero,
    IncompatibleLegacyPolicies,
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
            ProfileError::PhraseTokenLimitZero => {
                write!(f, "phrase_token_limit must be at least 1")
            }
            ProfileError::IncompatibleLegacyPolicies => write!(
                f,
                "LegacyAlex4 admission requires AlexV1 normalization and phrase_token_limit == 4"
            ),
        }
    }
}

impl std::error::Error for ProfileError {}

impl LexicalProfile {
    /// The initial Pharos profile, v1 (owner decision O-2). Preserved unchanged.
    pub fn v1() -> Self {
        Self {
            name: "pharos-lexical".to_owned(),
            version: 1,
            normalization: "alex-canonical-v1 (inherited)".to_owned(),
            alias_limit: 64,
            key_bytes: MAX_SURFACE_BYTES,
            anchor_min_bytes: 4,
            phrase_token_limit: MAX_PHRASE_TOKENS,
            boundary: BoundaryPolicy::None,
            admission: AdmissionPolicy::LegacyAlex4,
            normalization_policy: NormalizationPolicy::AlexV1,
        }
    }

    /// The PH-02 recognition profile, version 2 (amendment section 2). Preserved unchanged.
    pub fn v2() -> Self {
        Self {
            version: 2,
            boundary: BoundaryPolicy::TokenBoundary,
            ..Self::v1()
        }
    }

    /// The PH-03 generalized Unicode-preserving recognition profile, version 3.
    ///
    /// Resolves S-9 via Pharos-owned generalized literal admission (up to 256 normalized bytes,
    /// without the 4-token cap) while keeping phrase/anchor views bounded at `phrase_token_limit = 4`,
    /// preserving Unicode alphanumeric scalars under `UnicodeV3`, and evaluating word boundaries
    /// on decoded neighboring Unicode scalars (`UnicodeWord`).
    pub fn v3() -> Self {
        Self {
            name: "pharos-lexical".to_owned(),
            version: 3,
            normalization: "pharos-unicode-v3".to_owned(),
            alias_limit: 64,
            key_bytes: MAX_SURFACE_BYTES,
            anchor_min_bytes: 4,
            phrase_token_limit: MAX_PHRASE_TOKENS,
            boundary: BoundaryPolicy::UnicodeWord,
            admission: AdmissionPolicy::Generalized,
            normalization_policy: NormalizationPolicy::UnicodeV3,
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
        if self.phrase_token_limit == 0 {
            return Err(ProfileError::PhraseTokenLimitZero);
        }
        if self.admission == AdmissionPolicy::LegacyAlex4
            && (self.normalization_policy != NormalizationPolicy::AlexV1
                || self.phrase_token_limit != MAX_PHRASE_TOKENS)
        {
            return Err(ProfileError::IncompatibleLegacyPolicies);
        }
        Ok(())
    }

    /// Content digest of every policy field, in a fixed, length-prefixed encoding.
    ///
    /// Preserves PH-01 `v1()` and PH-02 `v2()` digests bit-for-bit identically while incorporating
    /// PH-03 fields when `version >= 3` or non-legacy policies are configured.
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
        if self.version >= 3
            || self.admission != AdmissionPolicy::LegacyAlex4
            || self.normalization_policy != NormalizationPolicy::AlexV1
            || self.phrase_token_limit != MAX_PHRASE_TOKENS
        {
            hasher.update(b"pharos.lexical-profile/v3-ext\0");
            hasher.update(&(self.phrase_token_limit as u64).to_le_bytes());
            hasher.update(&[self.admission.tag(), self.normalization_policy.tag()]);
        }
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
    fn v3_is_valid_and_distinguished_from_v1_v2() {
        let v1 = LexicalProfile::v1();
        let v2 = LexicalProfile::v2();
        let v3 = LexicalProfile::v3();
        v3.validate().unwrap();
        assert_ne!(v1.digest(), v2.digest());
        assert_ne!(v2.digest(), v3.digest());

        let mut mod_v3 = v3.clone();
        mod_v3.phrase_token_limit = 5;
        assert_ne!(v3.digest(), mod_v3.digest());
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
