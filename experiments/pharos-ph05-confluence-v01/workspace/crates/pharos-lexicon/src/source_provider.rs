//! Read-only Memory Ascent (`bc1-03-core`) source provider, durable source bindings, and
//! pre-acquisition permission boundary (`PH-04A`, `PH-04C`, `PH-04E`).

use crate::identity::IdentityRef;
use crate::recognition::{DigestAlgorithm, SourceBinding};
use memory_ascent_bc1_03::{Database, DatabaseError, PayloadRange, RelationKind, RevisionRef};
use sha2::{Digest, Sha256};
use std::collections::BTreeSet;
use std::fmt;

/// Exact boundary stage where permission is validated (`PH-04E` sec 22).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum PermissionCheckStage {
    BeforeEnumeration,
    BeforeRead,
    DuringAcquisition,
    BeforeReturn,
}

/// Completeness claim associated with an authorized source population (`PH-04F` sec 28-29).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PopulationCompleteness {
    CompleteWithinAuthorizedSet,
    Scoped { reason: String },
}

/// Pinned, bounded source set supplied by the caller/provider (`PH-04A` sec 6, `PH-04F` sec 26).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AuthorizedSourcePopulation {
    pub store_instance: String,
    pub store_namespace: String,
    pub resources: Vec<String>,
    pub completeness: PopulationCompleteness,
}

impl AuthorizedSourcePopulation {
    pub fn new(
        store_instance: impl Into<String>,
        store_namespace: impl Into<String>,
        resources: Vec<String>,
    ) -> Self {
        Self {
            store_instance: store_instance.into(),
            store_namespace: store_namespace.into(),
            resources,
            completeness: PopulationCompleteness::CompleteWithinAuthorizedSet,
        }
    }

    /// Stable cryptographic pin over this exact source population descriptor.
    pub fn population_digest(&self) -> [u8; 32] {
        let mut h = blake3::Hasher::new();
        h.update(b"pharos.authorized-population/v1\0");
        h.update(&(self.store_instance.len() as u64).to_le_bytes());
        h.update(self.store_instance.as_bytes());
        h.update(&(self.store_namespace.len() as u64).to_le_bytes());
        h.update(self.store_namespace.as_bytes());
        h.update(&(self.resources.len() as u64).to_le_bytes());
        for res in &self.resources {
            h.update(&(res.len() as u64).to_le_bytes());
            h.update(res.as_bytes());
        }
        *h.finalize().as_bytes()
    }
}

/// Durable physical+logical binding to a Memory Ascent revision and UTF-8 byte interval
/// (`PH-04C` sec 13, 16).
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct DurableSourceBinding {
    pub store_instance: String,
    pub store_namespace: String,
    pub resource_id: String,
    pub revision_id: String,
    pub interval: (usize, usize),
    pub content_digest: [u8; 32],
    pub digest_algorithm: DigestAlgorithm,
}

impl DurableSourceBinding {
    pub fn revision_ref(&self) -> RevisionRef {
        RevisionRef::new(self.resource_id.clone(), self.revision_id.clone())
    }
}

/// Metadata summary returned by a read-only source provider without transferring payload bytes.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ResourceHead {
    pub store_instance: String,
    pub store_namespace: String,
    pub resource_id: String,
    pub current_revision_id: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SourceRevisionMeta {
    pub store_instance: String,
    pub store_namespace: String,
    pub reference: RevisionRef,
    pub payload_digest: [u8; 32],
    pub digest_algorithm: DigestAlgorithm,
    pub payload_length: u64,
    pub format_id: String,
    pub schema_id: String,
    pub created_commit_id: String,
    pub created_unix_ms: u64,
}

/// Verified immutable UTF-8 revision loaded from a [`SourceProvider`].
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VerifiedSourceRevision {
    pub meta: SourceRevisionMeta,
    pub text: String,
    pub blake3_digest: [u8; 32],
}

impl VerifiedSourceRevision {
    /// Returns a BLAKE3-bound `SourceBinding` for Pharos exact/Three Eyes recognition.
    /// Does not substitute BLAKE3 for the persistence `meta.payload_digest` (`Sha256`).
    pub fn to_recognition_binding(&self) -> SourceBinding {
        SourceBinding::Bound {
            resource: self.meta.reference.resource_id.clone(),
            revision: self.meta.reference.revision_id.clone(),
            content_digest: self.blake3_digest,
        }
    }

    /// Creates a [`DurableSourceBinding`] anchored to the persistence payload's actual digest and
    /// explicit UTF-8 interval (`start..end`).
    pub fn durable_binding_for_interval(
        &self,
        interval: (usize, usize),
    ) -> Result<DurableSourceBinding, SourceProviderError> {
        validate_utf8_interval(&self.text, interval)?;
        Ok(DurableSourceBinding {
            store_instance: self.meta.store_instance.clone(),
            store_namespace: self.meta.store_namespace.clone(),
            resource_id: self.meta.reference.resource_id.clone(),
            revision_id: self.meta.reference.revision_id.clone(),
            interval,
            content_digest: self.meta.payload_digest,
            digest_algorithm: self.meta.digest_algorithm,
        })
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SourceProviderError {
    NamespaceMismatch {
        expected: String,
        got: String,
    },
    InstanceMismatch {
        expected: String,
        got: String,
    },
    ResourceNotFound(String),
    RevisionNotFound {
        resource_id: String,
        revision_id: String,
    },
    DigestAlgorithmMismatch {
        expected: DigestAlgorithm,
        got: DigestAlgorithm,
    },
    DigestMismatch {
        resource_id: String,
        revision_id: String,
        algorithm: DigestAlgorithm,
    },
    InvalidInterval {
        start: usize,
        end: usize,
        len: usize,
    },
    InvalidUtf8Boundary {
        start: usize,
        end: usize,
    },
    NotUtf8Text {
        format_id: String,
    },
    InvalidStoredUtf8,
    SourceTooLarge {
        bytes: usize,
        max: usize,
    },
    PermissionDenied {
        stage: PermissionCheckStage,
        resource_id: String,
        reason: String,
    },
    Unavailable(String),
    Backend(String),
}

impl fmt::Display for SourceProviderError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::NamespaceMismatch { expected, got } => {
                write!(
                    f,
                    "store namespace mismatch: expected {expected:?}, got {got:?}"
                )
            }
            Self::InstanceMismatch { expected, got } => {
                write!(
                    f,
                    "store instance mismatch: expected {expected:?}, got {got:?}"
                )
            }
            Self::ResourceNotFound(r) => write!(f, "resource not found: {r:?}"),
            Self::RevisionNotFound {
                resource_id,
                revision_id,
            } => write!(f, "revision not found: {resource_id}/{revision_id}"),
            Self::DigestAlgorithmMismatch { expected, got } => {
                write!(
                    f,
                    "digest algorithm mismatch: expected {expected:?}, got {got:?}"
                )
            }
            Self::DigestMismatch {
                resource_id,
                revision_id,
                algorithm,
            } => write!(
                f,
                "digest mismatch ({algorithm:?}) on {resource_id}/{revision_id}"
            ),
            Self::InvalidInterval { start, end, len } => {
                write!(
                    f,
                    "invalid byte interval [{start}, {end}) for payload of {len} bytes"
                )
            }
            Self::InvalidUtf8Boundary { start, end } => {
                write!(
                    f,
                    "interval [{start}, {end}) does not lie on UTF-8 codepoint boundaries"
                )
            }
            Self::NotUtf8Text { format_id } => {
                write!(f, "revision format {format_id:?} is not text/utf-8")
            }
            Self::InvalidStoredUtf8 => write!(f, "stored bytes are not valid UTF-8"),
            Self::SourceTooLarge { bytes, max } => {
                write!(f, "source of {bytes} bytes exceeds {max}-byte bound")
            }
            Self::PermissionDenied {
                stage,
                resource_id,
                reason,
            } => write!(
                f,
                "permission denied at {stage:?} for resource {resource_id:?}: {reason}"
            ),
            Self::Unavailable(msg) => write!(f, "source authority unavailable: {msg}"),
            Self::Backend(msg) => write!(f, "source provider backend error: {msg}"),
        }
    }
}

impl std::error::Error for SourceProviderError {}

/// Pre-acquisition and identity-visibility access policy (`PH-04E` sec 20-24).
pub trait SourceAccessContext {
    fn authorize_source(
        &self,
        store_namespace: &str,
        resource_id: &str,
        stage: PermissionCheckStage,
    ) -> Result<(), String>;

    fn allow_identity(&self, identity: &IdentityRef) -> bool;

    fn allow_association(&self, resource_id: &str, identity: &IdentityRef) -> bool {
        let _ = resource_id;
        self.allow_identity(identity)
    }

    /// Cryptographic fingerprint binding caches and continuation state to this access context.
    fn context_digest(&self) -> [u8; 32];
}

#[derive(Clone, Copy, Debug, Default)]
pub struct PermissiveSourceAccess;

impl SourceAccessContext for PermissiveSourceAccess {
    fn authorize_source(
        &self,
        _store_namespace: &str,
        _resource_id: &str,
        _stage: PermissionCheckStage,
    ) -> Result<(), String> {
        Ok(())
    }

    fn allow_identity(&self, _identity: &IdentityRef) -> bool {
        true
    }

    fn context_digest(&self) -> [u8; 32] {
        *blake3::hash(b"pharos.source-access.permissive/v1\0").as_bytes()
    }
}

/// Controlled access policy supporting denied resources, hidden identities, and stage-specific
/// revocation for `PH-04E` verification without claiming OS side-channel immunity.
#[derive(Clone, Debug, Default)]
pub struct ControlledAccessContext {
    pub context_id: String,
    pub denied_resources: BTreeSet<String>,
    pub hidden_identities: BTreeSet<IdentityRef>,
    pub revoke_at_stage: Option<(PermissionCheckStage, String, String)>,
}

impl ControlledAccessContext {
    pub fn new(context_id: impl Into<String>) -> Self {
        Self {
            context_id: context_id.into(),
            denied_resources: BTreeSet::new(),
            hidden_identities: BTreeSet::new(),
            revoke_at_stage: None,
        }
    }
}

impl SourceAccessContext for ControlledAccessContext {
    fn authorize_source(
        &self,
        _store_namespace: &str,
        resource_id: &str,
        stage: PermissionCheckStage,
    ) -> Result<(), String> {
        if self.denied_resources.contains(resource_id) {
            return Err("resource excluded by policy".to_owned());
        }
        if let Some((revoked_stage, target_res, reason)) = &self.revoke_at_stage {
            if *revoked_stage == stage && target_res == resource_id {
                return Err(reason.clone());
            }
        }
        Ok(())
    }

    fn allow_identity(&self, identity: &IdentityRef) -> bool {
        !self.hidden_identities.contains(identity)
    }

    fn context_digest(&self) -> [u8; 32] {
        let mut h = blake3::Hasher::new();
        h.update(b"pharos.source-access.controlled/v1\0");
        h.update(&(self.context_id.len() as u64).to_le_bytes());
        h.update(self.context_id.as_bytes());
        h.update(&(self.denied_resources.len() as u64).to_le_bytes());
        for res in &self.denied_resources {
            h.update(&(res.len() as u64).to_le_bytes());
            h.update(res.as_bytes());
        }
        h.update(&(self.hidden_identities.len() as u64).to_le_bytes());
        for id in &self.hidden_identities {
            let enc = id.encode();
            h.update(&(enc.len() as u64).to_le_bytes());
            h.update(enc.as_bytes());
        }
        if let Some((stage, res, reason)) = &self.revoke_at_stage {
            h.update(&[*stage as u8]);
            h.update(&(res.len() as u64).to_le_bytes());
            h.update(res.as_bytes());
            h.update(&(reason.len() as u64).to_le_bytes());
            h.update(reason.as_bytes());
        }
        *h.finalize().as_bytes()
    }
}

/// Strictly read-only Pharos source provider interface (`PH-04A` sec 6).
pub trait SourceProvider {
    fn store_instance(&self) -> &str;
    fn store_namespace(&self) -> &str;

    fn inspect_head(&self, resource_id: &str) -> Result<Option<ResourceHead>, SourceProviderError>;

    fn revision_metadata(
        &self,
        reference: &RevisionRef,
    ) -> Result<SourceRevisionMeta, SourceProviderError>;

    fn read_verified_revision(
        &self,
        reference: &RevisionRef,
        expected: Option<(DigestAlgorithm, [u8; 32])>,
    ) -> Result<VerifiedSourceRevision, SourceProviderError>;

    fn resolve_verified_interval(
        &self,
        binding: &DurableSourceBinding,
    ) -> Result<String, SourceProviderError>;

    fn supersedes(&self, reference: &RevisionRef) -> Result<Vec<RevisionRef>, SourceProviderError>;

    fn superseded_by(
        &self,
        reference: &RevisionRef,
    ) -> Result<Vec<RevisionRef>, SourceProviderError>;
}

/// Validates exact UTF-8 boundaries and interval range without silently clamping (`PH-04C` sec 16).
pub fn validate_utf8_interval(
    text: &str,
    interval: (usize, usize),
) -> Result<(), SourceProviderError> {
    let (start, end) = interval;
    let len = text.len();
    if start > end || end > len {
        return Err(SourceProviderError::InvalidInterval { start, end, len });
    }
    if !text.is_char_boundary(start) || !text.is_char_boundary(end) {
        return Err(SourceProviderError::InvalidUtf8Boundary { start, end });
    }
    Ok(())
}

/// Read-only adapter over Memory Ascent's pinned `bc1-03-core::Database` (`PH-04A` sec 4, 6).
/// Holds `&Database` only, making writes unrepresentable through this provider.
pub struct Bc1SourceProvider<'a> {
    db: &'a Database,
    store_instance: String,
    store_namespace: String,
}

impl<'a> Bc1SourceProvider<'a> {
    pub fn new(
        db: &'a Database,
        store_instance: impl Into<String>,
        store_namespace: impl Into<String>,
    ) -> Self {
        Self {
            db,
            store_instance: store_instance.into(),
            store_namespace: store_namespace.into(),
        }
    }

    pub fn database(&self) -> &'a Database {
        self.db
    }

    fn map_db_err(err: DatabaseError, reference: Option<&RevisionRef>) -> SourceProviderError {
        match err {
            DatabaseError::ResourceNotFound(r) => SourceProviderError::ResourceNotFound(r),
            DatabaseError::RevisionNotFound {
                resource_id,
                revision_id,
            } => SourceProviderError::RevisionNotFound {
                resource_id,
                revision_id,
            },
            DatabaseError::PayloadDigestCollision => {
                if let Some(r) = reference {
                    SourceProviderError::DigestMismatch {
                        resource_id: r.resource_id.clone(),
                        revision_id: r.revision_id.clone(),
                        algorithm: DigestAlgorithm::Sha256,
                    }
                } else {
                    SourceProviderError::Backend("payload digest collision".into())
                }
            }
            DatabaseError::RangeOutOfBounds => SourceProviderError::InvalidInterval {
                start: 0,
                end: 0,
                len: 0,
            },
            DatabaseError::InvalidUtf8Boundary => {
                SourceProviderError::InvalidUtf8Boundary { start: 0, end: 0 }
            }
            DatabaseError::NotUtf8Text => SourceProviderError::NotUtf8Text {
                format_id: "non-utf8".into(),
            },
            DatabaseError::InvalidStoredUtf8 => SourceProviderError::InvalidStoredUtf8,
            other => SourceProviderError::Backend(other.to_string()),
        }
    }
}

impl SourceProvider for Bc1SourceProvider<'_> {
    fn store_instance(&self) -> &str {
        &self.store_instance
    }

    fn store_namespace(&self) -> &str {
        &self.store_namespace
    }

    fn inspect_head(&self, resource_id: &str) -> Result<Option<ResourceHead>, SourceProviderError> {
        let res = self
            .db
            .get_resource(resource_id)
            .map_err(|e| Self::map_db_err(e, None))?;
        Ok(res.map(|r| ResourceHead {
            store_instance: self.store_instance.clone(),
            store_namespace: self.store_namespace.clone(),
            resource_id: r.resource_id,
            current_revision_id: r.current_revision_id,
        }))
    }

    fn revision_metadata(
        &self,
        reference: &RevisionRef,
    ) -> Result<SourceRevisionMeta, SourceProviderError> {
        let meta = self
            .db
            .get_revision_metadata(reference)
            .map_err(|e| Self::map_db_err(e, Some(reference)))?;
        Ok(SourceRevisionMeta {
            store_instance: self.store_instance.clone(),
            store_namespace: self.store_namespace.clone(),
            reference: meta.reference,
            payload_digest: meta.payload_digest,
            digest_algorithm: DigestAlgorithm::Sha256,
            payload_length: meta.payload_length,
            format_id: meta.format_id,
            schema_id: meta.schema_id,
            created_commit_id: meta.created_commit_id,
            created_unix_ms: meta.created_unix_ms,
        })
    }

    fn read_verified_revision(
        &self,
        reference: &RevisionRef,
        expected: Option<(DigestAlgorithm, [u8; 32])>,
    ) -> Result<VerifiedSourceRevision, SourceProviderError> {
        let rev = self
            .db
            .get_revision(reference)
            .map_err(|e| Self::map_db_err(e, Some(reference)))?;
        if rev.format_id != "text/utf-8" {
            return Err(SourceProviderError::NotUtf8Text {
                format_id: rev.format_id,
            });
        }
        // Always verify persistence SHA-256 over the stored payload bytes.
        let computed_sha256: [u8; 32] = Sha256::digest(&rev.payload).into();
        if computed_sha256 != rev.payload_digest {
            return Err(SourceProviderError::DigestMismatch {
                resource_id: rev.reference.resource_id,
                revision_id: rev.reference.revision_id,
                algorithm: DigestAlgorithm::Sha256,
            });
        }
        let blake3_digest: [u8; 32] = *blake3::hash(&rev.payload).as_bytes();
        if let Some((alg, digest)) = expected {
            match alg {
                DigestAlgorithm::Sha256 => {
                    if computed_sha256 != digest {
                        return Err(SourceProviderError::DigestMismatch {
                            resource_id: rev.reference.resource_id,
                            revision_id: rev.reference.revision_id,
                            algorithm: DigestAlgorithm::Sha256,
                        });
                    }
                }
                DigestAlgorithm::Blake3 => {
                    if blake3_digest != digest {
                        return Err(SourceProviderError::DigestMismatch {
                            resource_id: rev.reference.resource_id,
                            revision_id: rev.reference.revision_id,
                            algorithm: DigestAlgorithm::Blake3,
                        });
                    }
                }
            }
        }
        let text =
            String::from_utf8(rev.payload).map_err(|_| SourceProviderError::InvalidStoredUtf8)?;
        Ok(VerifiedSourceRevision {
            meta: SourceRevisionMeta {
                store_instance: self.store_instance.clone(),
                store_namespace: self.store_namespace.clone(),
                reference: rev.reference,
                payload_digest: rev.payload_digest,
                digest_algorithm: DigestAlgorithm::Sha256,
                payload_length: rev.payload_length,
                format_id: rev.format_id,
                schema_id: rev.schema_id,
                created_commit_id: rev.created_commit_id,
                created_unix_ms: rev.created_unix_ms,
            },
            text,
            blake3_digest,
        })
    }

    fn resolve_verified_interval(
        &self,
        binding: &DurableSourceBinding,
    ) -> Result<String, SourceProviderError> {
        if binding.store_instance != self.store_instance {
            return Err(SourceProviderError::InstanceMismatch {
                expected: self.store_instance.clone(),
                got: binding.store_instance.clone(),
            });
        }
        if binding.store_namespace != self.store_namespace {
            return Err(SourceProviderError::NamespaceMismatch {
                expected: self.store_namespace.clone(),
                got: binding.store_namespace.clone(),
            });
        }
        let rev = self.read_verified_revision(
            &binding.revision_ref(),
            Some((binding.digest_algorithm, binding.content_digest)),
        )?;
        validate_utf8_interval(&rev.text, binding.interval)?;
        let (start, end) = binding.interval;
        // Double-check against BC1 store's own range reader to confirm byte-for-byte agreement.
        let range = PayloadRange {
            offset: start as u64,
            length: end - start,
        };
        let slice_from_store = self
            .db
            .read_text_range(&binding.revision_ref(), range)
            .map_err(|e| Self::map_db_err(e, Some(&binding.revision_ref())))?;
        let slice_from_payload = &rev.text[start..end];
        if slice_from_store != slice_from_payload {
            return Err(SourceProviderError::DigestMismatch {
                resource_id: binding.resource_id.clone(),
                revision_id: binding.revision_id.clone(),
                algorithm: binding.digest_algorithm,
            });
        }
        Ok(slice_from_store)
    }

    fn supersedes(&self, reference: &RevisionRef) -> Result<Vec<RevisionRef>, SourceProviderError> {
        let rels = self
            .db
            .relations_from(reference)
            .map_err(|e| Self::map_db_err(e, Some(reference)))?;
        Ok(rels
            .into_iter()
            .filter(|r| r.kind == RelationKind::Supersedes)
            .map(|r| r.to)
            .collect())
    }

    fn superseded_by(
        &self,
        reference: &RevisionRef,
    ) -> Result<Vec<RevisionRef>, SourceProviderError> {
        let rels = self
            .db
            .relations_to(reference)
            .map_err(|e| Self::map_db_err(e, Some(reference)))?;
        Ok(rels
            .into_iter()
            .filter(|r| r.kind == RelationKind::Supersedes)
            .map(|r| r.from)
            .collect())
    }
}
