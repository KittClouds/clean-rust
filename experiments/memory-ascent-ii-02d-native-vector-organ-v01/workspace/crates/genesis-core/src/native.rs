//! Caller-oriented native API for building and reopening a pinned GEN/IDX-P1 generation.

use std::fs::File;
use std::io::{Read, Write};
use std::path::Path;

use genesis_types::{Blake3Digest, SourceBinding, SourceByteSpan};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::compiled_format::{self, MappedCompiled};
use crate::index::{Index, QueryWorkspace};
use crate::pack_eval::PassageRecord;
use crate::pipeline::GenEngine;
use crate::{CompiledQuery, CoverageObservability, GenesisError, SearchBudget};

pub const SUPPORTED_CONFIGURATION_ID: &str = crate::refinery_config::GEN_CONFIG_ID;
const METADATA_SCHEMA: &str = "genesis.compiled-generation/v1";

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct GenerationSpec {
    pub generation_id: String,
    pub configuration_id: String,
    pub multi_field: bool,
}

/// One immutable source revision supplied by the host. `text` is consumed during construction and
/// is not retained in the compiled generation; the host remains responsible for later resolution.
#[derive(Debug)]
pub struct SourceRevisionInput {
    pub namespace: String,
    pub resource_id: String,
    pub doc_id: u64,
    pub revision_id: u64,
    pub title: String,
    pub text: String,
    pub attachment_bytes: usize,
    pub validity_from_ms: Option<i64>,
    pub validity_to_ms: Option<i64>,
    pub revision_group: Option<String>,
    pub is_stale_revision: bool,
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub struct SourceIdentity {
    pub namespace: String,
    pub resource_id: String,
    pub doc_id: u64,
    pub revision_id: u64,
    pub content_blake3: [u8; 32],
    pub source_bytes: u32,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct GenerationIdentity {
    pub generation_id: String,
    pub configuration_id: String,
    /// Digest of the exact serialized identity manifest; it also keys query receipts.
    pub generation_sha256: [u8; 32],
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Capabilities<'a> {
    pub configuration_id: &'a str,
    pub positional_profile: &'static str,
    /// The compiled format this index was materialized from. `None` for an index built from
    /// source in this process, which has no compiled representation.
    pub activated_compiled_format_version: Option<u32>,
    /// Every compiled format this build can open or write, independent of what is activated.
    pub supported_compiled_format_versions: &'static [u32],
    pub caller_owned_query_workspace: bool,
    pub host_source_resolution: bool,
    pub supported_multi_field: bool,
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct PersistedMetadata {
    schema: String,
    generation_id: String,
    configuration_id: String,
    configuration_sha256: [u8; 32],
    multi_field: bool,
    sources: Vec<SourceIdentity>,
}

#[derive(Serialize)]
struct PersistedMetadataView<'a> {
    schema: &'static str,
    generation_id: &'a str,
    configuration_id: &'a str,
    configuration_sha256: [u8; 32],
    multi_field: bool,
    sources: &'a [SourceIdentity],
}

/// Caller-owned bounds for GNRF v2 admission. The decoded-byte budget measures requested
/// Vec/String payload and a conservative runtime-materialization estimate; allocator metadata,
/// caller-owned input bytes and OS process commit remain governed by their separate host limits.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct CompiledAdmissionLimits {
    pub max_artifact_bytes: u64,
    pub max_section_bytes: u64,
    pub max_decoded_state_bytes: u64,
    pub max_records: u64,
    pub max_string_bytes: u64,
}

/// Physical representation identity returned after a synchronized GNRF v2 write.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct CompiledArtifactIdentity {
    pub format_version: u32,
    pub generation_sha256: [u8; 32],
    pub artifact_sha256: [u8; 32],
    pub artifact_bytes: u64,
}

/// Closed physical profile vocabulary for Confluence Physical Edition V01.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
pub enum PhysicalProfileId {
    /// Mandatory default: Scrooge C0 compacted raw postings/impacts + dense resident workspace.
    P0Velocity,
    /// Optional Slipstream windowed execution with 256-document window.
    P1SlipstreamW256,
    /// Optional Slipstream windowed execution with 2,048-document window.
    P1SlipstreamW2048,
    /// Optional Slipstream windowed execution with 16,384-document window.
    P1SlipstreamW16384,
}

impl PhysicalProfileId {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::P0Velocity => "p0.velocity/v1",
            Self::P1SlipstreamW256 => "p1.slipstream.w256/v1",
            Self::P1SlipstreamW2048 => "p1.slipstream.w2048/v1",
            Self::P1SlipstreamW16384 => "p1.slipstream.w16384/v1",
        }
    }

    pub fn parse(id: &str) -> Option<Self> {
        match id {
            "p0.velocity/v1" | "P0_VELOCITY" => Some(Self::P0Velocity),
            "p1.slipstream.w256/v1" | "P1_SLIPSTREAM_W256" => Some(Self::P1SlipstreamW256),
            "p1.slipstream.w2048/v1" | "P1_SLIPSTREAM_W2048" => Some(Self::P1SlipstreamW2048),
            "p1.slipstream.w16384/v1" | "P1_SLIPSTREAM_W16384" => Some(Self::P1SlipstreamW16384),
            _ => None,
        }
    }

    pub const fn window_docs(self) -> Option<usize> {
        match self {
            Self::P0Velocity => None,
            Self::P1SlipstreamW256 => Some(256),
            Self::P1SlipstreamW2048 => Some(2_048),
            Self::P1SlipstreamW16384 => Some(16_384),
        }
    }

    pub const fn all() -> &'static [Self] {
        &[
            Self::P0Velocity,
            Self::P1SlipstreamW256,
            Self::P1SlipstreamW2048,
            Self::P1SlipstreamW16384,
        ]
    }
}

/// Supported compiled persistence formats.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
pub enum PhysicalFormat {
    GnrfV1,
    GnrfV2,
}

impl PhysicalFormat {
    pub const fn version(self) -> u32 {
        match self {
            Self::GnrfV1 => 1,
            Self::GnrfV2 => compiled_format::v2::VERSION,
        }
    }
}

/// Caller options for physical index construction.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct PhysicalBuildOptions {
    pub profile: PhysicalProfileId,
    pub compact_exact_capacities: bool,
}

impl Default for PhysicalBuildOptions {
    fn default() -> Self {
        Self {
            profile: PhysicalProfileId::P0Velocity,
            compact_exact_capacities: true,
        }
    }
}

/// Caller options for activating a compiled GENESIS representation from verified bytes.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct PhysicalOpenOptions {
    pub profile: PhysicalProfileId,
    pub compact_exact_capacities: bool,
    pub format: PhysicalFormat,
    pub limits: CompiledAdmissionLimits,
}

impl PhysicalOpenOptions {
    pub fn v1_default(max_artifact_bytes: u64) -> Self {
        Self {
            profile: PhysicalProfileId::P0Velocity,
            compact_exact_capacities: true,
            format: PhysicalFormat::GnrfV1,
            limits: CompiledAdmissionLimits {
                max_artifact_bytes,
                max_section_bytes: max_artifact_bytes,
                max_decoded_state_bytes: max_artifact_bytes.saturating_mul(4),
                max_records: 1_000_000,
                max_string_bytes: 1_048_576,
            },
        }
    }

    pub fn v2(profile: PhysicalProfileId, limits: CompiledAdmissionLimits) -> Self {
        Self {
            profile,
            compact_exact_capacities: true,
            format: PhysicalFormat::GnrfV2,
            limits,
        }
    }
}

/// Structured introspection summary returned by `NativeIndex::describe`.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct OrganDescriptor {
    pub identity: GenerationIdentity,
    pub physical_profile: PhysicalProfileId,
    pub activated_compiled_format_version: Option<u32>,
    pub document_count: usize,
    pub total_postings: usize,
    pub multi_field: bool,
    pub window_docs: Option<usize>,
    pub heap_len_bytes: usize,
    pub heap_capacity_bytes: usize,
    pub component_anatomy: Vec<(String, usize, usize)>,
}

/// Permission-filtered query result returned by `NativeIndex::search_authorized`.
pub struct AuthorizedSearchResult<'a> {
    pub generation_id: &'a str,
    pub generation_sha256: [u8; 32],
    pub coverage: CoverageObservability,
    pub unauthorized_excluded_count: usize,
    pub completeness_affected_by_permission: bool,
    hits: Vec<NativeHit>,
    sources: &'a [SourceIdentity],
}

impl<'a> AuthorizedSearchResult<'a> {
    pub fn hits(&self) -> impl Iterator<Item = ResolvedNativeHit<'_>> + '_ {
        self.hits.iter().map(|hit| ResolvedNativeHit {
            source: &self.sources[hit.source_index as usize],
            binding: hit.binding,
            score_bits: hit.score_bits,
        })
    }

    pub fn len(&self) -> usize {
        self.hits.len()
    }

    pub fn is_empty(&self) -> bool {
        self.hits.is_empty()
    }
}

pub struct NativeIndex {
    index: Index,
    identity: GenerationIdentity,
    sources: Vec<SourceIdentity>,
    multi_field: bool,
    activated_format: Option<u32>,
    physical_profile: PhysicalProfileId,
}

pub struct NativeWorkspace {
    query: QueryWorkspace,
    hits: Vec<NativeHit>,
}

#[derive(Clone, Copy, Debug)]
struct NativeHit {
    source_index: u32,
    binding: SourceBinding,
    score_bits: u64,
}

#[derive(Clone, Copy, Debug)]
pub struct ResolvedNativeHit<'a> {
    pub source: &'a SourceIdentity,
    pub binding: SourceBinding,
    /// Exact score bits emitted by the frozen kernel.
    pub score_bits: u64,
}

pub struct NativeSearchResult<'a> {
    pub generation_id: &'a str,
    pub generation_sha256: [u8; 32],
    pub coverage: CoverageObservability,
    hits: &'a [NativeHit],
    sources: &'a [SourceIdentity],
}

impl<'a> NativeSearchResult<'a> {
    pub fn hits(&self) -> impl Iterator<Item = ResolvedNativeHit<'_>> + '_ {
        self.hits.iter().map(|hit| ResolvedNativeHit {
            source: &self.sources[hit.source_index as usize],
            binding: hit.binding,
            score_bits: hit.score_bits,
        })
    }
}

pub trait SourcePermissionGate {
    fn may_read(&self, source: &SourceIdentity) -> bool;
}

pub trait SourceRevisionProvider {
    fn read_revision(&self, source: &SourceIdentity) -> Result<Vec<u8>, String>;
}

#[derive(Debug, PartialEq, Eq)]
pub enum SourceResolutionError {
    UnknownDocument,
    BindingMismatch,
    PermissionDenied,
    PermissionRevoked,
    Provider(String),
    RevisionContentMismatch,
    InvalidRange,
    InvalidUtf8Boundary,
}

impl NativeIndex {
    pub fn build(
        spec: GenerationSpec,
        revisions: Vec<SourceRevisionInput>,
    ) -> Result<Self, GenesisError> {
        Self::build_with_options(
            spec,
            revisions,
            PhysicalBuildOptions {
                profile: PhysicalProfileId::P0Velocity,
                compact_exact_capacities: false,
            },
        )
    }

    /// Builds a Physical Edition generation under an explicit `PhysicalProfileId`.
    pub fn build_with_options(
        spec: GenerationSpec,
        mut revisions: Vec<SourceRevisionInput>,
        options: PhysicalBuildOptions,
    ) -> Result<Self, GenesisError> {
        validate_profile_build_support(options.profile)?;
        validate_spec(&spec)?;
        revisions.sort_unstable_by_key(|source| source.doc_id);
        for pair in revisions.windows(2) {
            if pair[0].doc_id == pair[1].doc_id {
                return Err(GenesisError::DuplicateDocumentId(pair[0].doc_id));
            }
        }
        let mut identity_fields = Vec::with_capacity(revisions.len());
        let mut passages = Vec::with_capacity(revisions.len());
        for revision in revisions {
            validate_source_key(&revision.namespace, &revision.resource_id)?;
            if revision.text.len() > u32::MAX as usize {
                return Err(GenesisError::SourceTooLarge {
                    doc_id: revision.doc_id,
                    bytes: revision.text.len(),
                });
            }
            identity_fields.push((
                revision.namespace,
                revision.resource_id,
                revision.doc_id,
                revision.revision_id,
                revision.text.len() as u32,
            ));
            passages.push((
                PassageRecord {
                    id: revision.doc_id,
                    title: revision.title,
                    text: revision.text,
                    attachment_bytes: revision.attachment_bytes,
                    validity_from_ms: revision.validity_from_ms,
                    validity_to_ms: revision.validity_to_ms,
                    revision_group: revision.revision_group,
                    is_stale_revision: revision.is_stale_revision,
                },
                revision.revision_id,
            ));
        }

        // The identity hash is filled after the builder computes content hashes. The temporary
        // zero digest never escapes this synchronous construction call.
        let mut index = Index::from_owned_passages(
            passages,
            spec.multi_field,
            &spec.configuration_id,
            [0; 32],
        )?;
        let mut sources = Vec::with_capacity(identity_fields.len());
        for ((namespace, resource_id, doc_id, revision_id, source_bytes), binding) in
            identity_fields.into_iter().zip(index.source_bindings())
        {
            if binding.doc_id != doc_id
                || binding.revision_id != revision_id
                || binding.span.end_byte != source_bytes
            {
                return Err(GenesisError::InvalidArtifact(
                    "source builder returned a mismatched revision binding",
                ));
            }
            sources.push(SourceIdentity {
                namespace,
                resource_id,
                doc_id,
                revision_id,
                content_blake3: binding.content_blake3.0,
                source_bytes,
            });
        }
        let metadata = PersistedMetadata {
            schema: METADATA_SCHEMA.to_owned(),
            generation_id: spec.generation_id.clone(),
            configuration_id: spec.configuration_id.clone(),
            configuration_sha256: configuration_fingerprint(&spec.configuration_id)?,
            multi_field: spec.multi_field,
            sources: sources.clone(),
        };
        let metadata_bytes = serde_json::to_vec(&metadata)?;
        let generation_sha256: [u8; 32] = Sha256::digest(&metadata_bytes).into();
        index.set_generation_sha256(generation_sha256);
        if options.compact_exact_capacities {
            index.compact_exact_capacities();
        }
        Ok(Self {
            index,
            identity: GenerationIdentity {
                generation_id: spec.generation_id,
                configuration_id: spec.configuration_id,
                generation_sha256,
            },
            sources,
            multi_field: spec.multi_field,
            activated_format: None,
            physical_profile: options.profile,
        })
    }

    pub fn open_compiled(
        path: &Path,
        expected_generation_id: &str,
        expected_configuration_id: &str,
        expected_generation_sha256: [u8; 32],
    ) -> Result<Self, GenesisError> {
        let mapped = compiled_format::map_verified(path)?;
        Self::restore_mapped(
            mapped,
            expected_generation_id,
            expected_configuration_id,
            expected_generation_sha256,
        )
    }

    /// Opens a caller-pinned byte snapshot after checking the caller's byte-admission limit, then
    /// verifies the complete representation before parsing or materializing query state. The
    /// digest establishes byte identity only; the host still owns authorization and publisher
    /// trust. The host must also enforce the limit before allocating the input buffer.
    pub fn open_compiled_bytes(
        bytes: &[u8],
        expected_generation_id: &str,
        expected_configuration_id: &str,
        expected_generation_sha256: [u8; 32],
        expected_artifact_sha256: [u8; 32],
        max_artifact_bytes: u64,
    ) -> Result<Self, GenesisError> {
        let supplied_bytes = u64::try_from(bytes.len())
            .map_err(|_| GenesisError::InvalidArtifact("compiled artifact length overflow"))?;
        if supplied_bytes > max_artifact_bytes {
            return Err(GenesisError::InvalidArtifact(
                "compiled artifact exceeds caller admission limit",
            ));
        }
        let artifact_sha256: [u8; 32] = Sha256::digest(bytes).into();
        if artifact_sha256 != expected_artifact_sha256 {
            return Err(GenesisError::IntegrityMismatch("compiled artifact root"));
        }
        let layout = compiled_format::validate_bytes(bytes)?;
        Self::restore_sections(
            &bytes[layout.metadata],
            &bytes[layout.state],
            layout.metadata_sha256,
            expected_generation_id,
            expected_configuration_id,
            expected_generation_sha256,
        )
    }

    fn restore_mapped(
        mapped: MappedCompiled,
        expected_generation_id: &str,
        expected_configuration_id: &str,
        expected_generation_sha256: [u8; 32],
    ) -> Result<Self, GenesisError> {
        Self::restore_sections(
            mapped.metadata_bytes(),
            mapped.state_bytes(),
            mapped.metadata_sha256(),
            expected_generation_id,
            expected_configuration_id,
            expected_generation_sha256,
        )
    }

    fn restore_sections(
        metadata_bytes: &[u8],
        state_bytes: &[u8],
        metadata_sha256: [u8; 32],
        expected_generation_id: &str,
        expected_configuration_id: &str,
        expected_generation_sha256: [u8; 32],
    ) -> Result<Self, GenesisError> {
        let metadata: PersistedMetadata = serde_json::from_slice(metadata_bytes)?;
        if metadata.schema != METADATA_SCHEMA {
            return Err(GenesisError::InvalidArtifact(
                "unknown compiled metadata schema",
            ));
        }
        if metadata.generation_id != expected_generation_id {
            return Err(GenesisError::CompiledIdentityMismatch("generation id"));
        }
        if metadata.configuration_id != expected_configuration_id
            || crate::refinery_config::resolve(&metadata.configuration_id).is_none()
        {
            return Err(GenesisError::CompiledIdentityMismatch("configuration id"));
        }
        validate_metadata(&metadata)?;
        if metadata.configuration_sha256 != configuration_fingerprint(&metadata.configuration_id)? {
            return Err(GenesisError::CompiledIdentityMismatch(
                "configuration fingerprint",
            ));
        }
        let generation_sha256 = metadata_sha256;
        if generation_sha256 != expected_generation_sha256 {
            return Err(GenesisError::CompiledIdentityMismatch(
                "generation manifest digest",
            ));
        }
        let bindings = source_bindings(&metadata.sources)?;
        let index = Index::from_refinery_state(
            state_bytes,
            bindings,
            generation_sha256,
            &metadata.configuration_id,
        )?;
        Ok(Self {
            index,
            activated_format: Some(1),
            identity: GenerationIdentity {
                generation_id: metadata.generation_id,
                configuration_id: metadata.configuration_id,
                generation_sha256,
            },
            sources: metadata.sources,
            multi_field: metadata.multi_field,
            physical_profile: PhysicalProfileId::P0Velocity,
        })
    }

    /// Encodes this generation to deterministic GNRF v1 bytes in memory (host persistence seam).
    pub fn encode_compiled_v1_bytes(&self) -> Result<(Vec<u8>, CompiledArtifactIdentity), GenesisError> {
        let (metadata_bytes, state) = self.validated_v1_sections()?;
        let bytes = compiled_format::encode_bytes(&metadata_bytes, &state)?;
        let artifact_sha256: [u8; 32] = Sha256::digest(&bytes).into();
        let artifact_bytes = u64::try_from(bytes.len())
            .map_err(|_| GenesisError::InvalidArtifact("GNRF v1 byte length overflow"))?;
        Ok((
            bytes,
            CompiledArtifactIdentity {
                format_version: 1,
                generation_sha256: self.identity.generation_sha256,
                artifact_sha256,
                artifact_bytes,
            },
        ))
    }

    pub fn write_compiled(&self, path: &Path) -> Result<(), GenesisError> {
        let (metadata_bytes, state) = self.validated_v1_sections()?;
        compiled_format::write_new(path, &metadata_bytes, &state)
    }

    fn validated_v1_sections(&self) -> Result<(Vec<u8>, Vec<u8>), GenesisError> {
        let metadata = PersistedMetadata {
            schema: METADATA_SCHEMA.to_owned(),
            generation_id: self.identity.generation_id.clone(),
            configuration_id: self.identity.configuration_id.clone(),
            configuration_sha256: configuration_fingerprint(&self.identity.configuration_id)?,
            multi_field: self.multi_field,
            sources: self.sources.clone(),
        };
        let metadata_bytes = serde_json::to_vec(&metadata)?;
        let metadata_sha: [u8; 32] = Sha256::digest(&metadata_bytes).into();
        if metadata_sha != self.identity.generation_sha256 {
            return Err(GenesisError::InvalidArtifact(
                "in-memory generation identity no longer matches its source manifest",
            ));
        }
        let state = self.index.refinery_state_bytes()?;
        Ok((metadata_bytes, state))
    }

    /// Encodes this generation to deterministic GNRF v2 bytes in memory (host persistence seam).
    pub fn encode_compiled_v2_bytes(
        &self,
        max_artifact_bytes: u64,
    ) -> Result<(Vec<u8>, CompiledArtifactIdentity), GenesisError> {
        let (generation_sha256, metadata, state, document_count) = self.validated_v2_sections()?;
        let (bytes, artifact_bytes) = compiled_format::v2::encode_bytes(
            &metadata,
            document_count,
            &state,
            document_count,
            max_artifact_bytes,
        )?;
        let artifact_sha256: [u8; 32] = Sha256::digest(&bytes).into();
        Ok((
            bytes,
            CompiledArtifactIdentity {
                format_version: compiled_format::v2::VERSION,
                generation_sha256,
                artifact_sha256,
                artifact_bytes,
            },
        ))
    }

    fn validated_v2_sections(&self) -> Result<([u8; 32], Vec<u8>, Vec<u8>, u64), GenesisError> {
        let configuration_sha256 = configuration_fingerprint(&self.identity.configuration_id)?;
        let generation_sha256 = logical_manifest_sha256(
            &self.identity.generation_id,
            &self.identity.configuration_id,
            configuration_sha256,
            self.multi_field,
            &self.sources,
        )?;
        if generation_sha256 != self.identity.generation_sha256 {
            return Err(GenesisError::InvalidArtifact(
                "logical generation identity differs from its source manifest",
            ));
        }
        validate_source_identities(&self.sources)?;
        let metadata = encode_metadata_v2(
            &self.identity.generation_id,
            &self.identity.configuration_id,
            configuration_sha256,
            self.multi_field,
            &self.sources,
        )?;
        let state = self.index.refinery_state_binary_v2_bytes()?;
        let document_count = self.sources.len() as u64;
        Ok((generation_sha256, metadata, state, document_count))
    }

    /// Writes the portable GNRF v2 owned representation. The caller supplies the artifact-size
    /// ceiling; the path is create-new and synchronized before this method returns.
    pub fn write_compiled_v2(
        &self,
        path: &Path,
        max_artifact_bytes: u64,
    ) -> Result<CompiledArtifactIdentity, GenesisError> {
        let (generation_sha256, metadata, state, document_count) = self.validated_v2_sections()?;
        let artifact_bytes = compiled_format::v2::write_new(
            path,
            &metadata,
            document_count,
            &state,
            document_count,
            max_artifact_bytes,
        )?;
        let artifact_sha256 = sha256_file(path)?;
        Ok(CompiledArtifactIdentity {
            format_version: compiled_format::v2::VERSION,
            generation_sha256,
            artifact_sha256,
            artifact_bytes,
        })
    }

    /// Opens a stable owned copy after checking the file length before allocation. The caller's
    /// expected whole-artifact digest is checked before any v2 section is parsed.
    pub fn open_compiled_v2(
        path: &Path,
        expected_generation_id: &str,
        expected_configuration_id: &str,
        expected_generation_sha256: [u8; 32],
        expected_artifact_sha256: [u8; 32],
        limits: CompiledAdmissionLimits,
    ) -> Result<Self, GenesisError> {
        let mut file = File::open(path)?;
        let file_len = file.metadata()?.len();
        if file_len > limits.max_artifact_bytes {
            return Err(GenesisError::InvalidArtifact(
                "GNRF v2 exceeds caller artifact admission limit",
            ));
        }
        let capacity = usize::try_from(file_len)
            .map_err(|_| GenesisError::InvalidArtifact("GNRF v2 length does not fit host"))?;
        let mut bytes = Vec::new();
        bytes
            .try_reserve_exact(capacity)
            .map_err(|_| GenesisError::InvalidArtifact("artifact input allocation refused"))?;
        bytes.resize(capacity, 0);
        file.read_exact(&mut bytes)?;
        let mut trailing = [0u8; 1];
        if file.read(&mut trailing)? != 0 {
            return Err(GenesisError::InvalidArtifact(
                "GNRF v2 changed or exceeded its admitted size while reading",
            ));
        }
        Self::open_compiled_v2_bytes(
            &bytes,
            expected_generation_id,
            expected_configuration_id,
            expected_generation_sha256,
            expected_artifact_sha256,
            limits,
        )
    }

    /// Opens caller-pinned GNRF v2 bytes. The expected physical digest is distinct from the
    /// logical generation digest and must come from the host's trusted pin.
    pub fn open_compiled_v2_bytes(
        bytes: &[u8],
        expected_generation_id: &str,
        expected_configuration_id: &str,
        expected_generation_sha256: [u8; 32],
        expected_artifact_sha256: [u8; 32],
        limits: CompiledAdmissionLimits,
    ) -> Result<Self, GenesisError> {
        let supplied_bytes = u64::try_from(bytes.len())
            .map_err(|_| GenesisError::InvalidArtifact("GNRF v2 length overflow"))?;
        if supplied_bytes > limits.max_artifact_bytes {
            return Err(GenesisError::InvalidArtifact(
                "GNRF v2 exceeds caller artifact admission limit",
            ));
        }
        if <[u8; 32]>::from(Sha256::digest(bytes)) != expected_artifact_sha256 {
            return Err(GenesisError::IntegrityMismatch("GNRF v2 artifact root"));
        }
        let sections = compiled_format::v2::validate(
            bytes,
            limits.max_artifact_bytes,
            limits.max_section_bytes,
        )?;
        if sections.metadata_records > limits.max_records
            || sections.state_records > limits.max_records
        {
            return Err(GenesisError::InvalidArtifact(
                "GNRF v2 section record count exceeds caller limit",
            ));
        }
        let decode_limits = compiled_format::v2::DecodeLimits {
            max_decoded_bytes: limits.max_decoded_state_bytes,
            max_records: limits.max_records,
            max_string_bytes: limits.max_string_bytes,
        };
        let mut budget = compiled_format::v2::DecodeBudget::new(decode_limits);
        let metadata = decode_metadata_v2(&bytes[sections.metadata.clone()], &mut budget)?;
        if sections.metadata_records != metadata.sources.len() as u64
            || sections.state_records != metadata.sources.len() as u64
        {
            return Err(GenesisError::InvalidArtifact(
                "GNRF v2 section record counts disagree with source identities",
            ));
        }
        if metadata.generation_id != expected_generation_id {
            return Err(GenesisError::CompiledIdentityMismatch("generation id"));
        }
        if metadata.configuration_id != expected_configuration_id
            || crate::refinery_config::resolve(&metadata.configuration_id).is_none()
        {
            return Err(GenesisError::CompiledIdentityMismatch("configuration id"));
        }
        validate_metadata(&metadata)?;
        if metadata.configuration_sha256
            != configuration_fingerprint(&metadata.configuration_id)?
        {
            return Err(GenesisError::CompiledIdentityMismatch(
                "configuration fingerprint",
            ));
        }
        let generation_sha256 = logical_manifest_sha256(
            &metadata.generation_id,
            &metadata.configuration_id,
            metadata.configuration_sha256,
            metadata.multi_field,
            &metadata.sources,
        )?;
        if generation_sha256 != expected_generation_sha256 {
            return Err(GenesisError::CompiledIdentityMismatch(
                "logical generation manifest digest",
            ));
        }
        budget.charge::<SourceBinding>(metadata.sources.len())
            .map_err(GenesisError::InvalidArtifact)?;
        let bindings = source_bindings(&metadata.sources)?;
        let index = Index::from_refinery_binary_v2_state(
            &bytes[sections.state],
            bindings,
            generation_sha256,
            &metadata.configuration_id,
            &mut budget,
        )?;
        Ok(Self {
            index,
            activated_format: Some(compiled_format::v2::VERSION),
            identity: GenerationIdentity {
                generation_id: metadata.generation_id,
                configuration_id: metadata.configuration_id,
                generation_sha256,
            },
            sources: metadata.sources,
            multi_field: metadata.multi_field,
            physical_profile: PhysicalProfileId::P0Velocity,
        })
    }

    /// Opens verified GNRF v1/v2 bytes under an explicit `PhysicalProfileId` and admission limits.
    pub fn open_compiled_with_options(
        bytes: &[u8],
        expected_generation_id: &str,
        expected_configuration_id: &str,
        expected_generation_sha256: [u8; 32],
        expected_artifact_sha256: [u8; 32],
        options: PhysicalOpenOptions,
    ) -> Result<Self, GenesisError> {
        validate_profile_build_support(options.profile)?;
        let mut index = match options.format {
            PhysicalFormat::GnrfV1 => Self::open_compiled_bytes(
                bytes,
                expected_generation_id,
                expected_configuration_id,
                expected_generation_sha256,
                expected_artifact_sha256,
                options.limits.max_artifact_bytes,
            )?,
            PhysicalFormat::GnrfV2 => Self::open_compiled_v2_bytes(
                bytes,
                expected_generation_id,
                expected_configuration_id,
                expected_generation_sha256,
                expected_artifact_sha256,
                options.limits,
            )?,
        };
        if options.compact_exact_capacities {
            index.compact_exact_capacities();
        }
        index.physical_profile = options.profile;
        Ok(index)
    }

    pub fn supported_compiled_format_versions() -> &'static [u32] {
        &[1, compiled_format::v2::VERSION]
    }

    pub fn identity(&self) -> &GenerationIdentity {
        &self.identity
    }

    pub fn source_identities(&self) -> &[SourceIdentity] {
        &self.sources
    }

    pub fn gen_engine(&self) -> &GenEngine {
        self.index.engine()
    }

    /// Applies Scrooge C0 exact-capacity compaction to retained runtime vectors and dictionaries.
    #[cfg(feature = "idx_p1")]
    pub fn compact_exact_capacities(&mut self) {
        self.index.compact_exact_capacities();
    }

    pub fn physical_profile(&self) -> PhysicalProfileId {
        self.physical_profile
    }

    /// Returns a structured descriptor (`Describe` verb) covering logical identity, physical profile,
    /// format version, and component heap anatomy.
    pub fn describe(&self) -> OrganDescriptor {
        let component_anatomy = self.index.engine().allocation_anatomy();
        let heap_len_bytes = component_anatomy.iter().map(|(_, len, _)| *len).sum();
        let heap_capacity_bytes = component_anatomy.iter().map(|(_, _, cap)| *cap).sum();
        OrganDescriptor {
            identity: self.identity.clone(),
            physical_profile: self.physical_profile,
            activated_compiled_format_version: self.activated_format,
            document_count: self.sources.len(),
            total_postings: self.index.engine().total_postings(),
            multi_field: self.multi_field,
            window_docs: self.physical_profile.window_docs(),
            heap_len_bytes,
            heap_capacity_bytes,
            component_anatomy,
        }
    }

    /// Source-index builds performed by the calling thread. Only meaningful with the
    /// `refinery_diagnostics` feature; without it the count is always zero.
    pub fn source_index_build_count() -> u64 {
        Index::source_build_count()
    }

    pub fn capabilities(&self) -> Capabilities<'_> {
        Capabilities {
            configuration_id: &self.identity.configuration_id,
            positional_profile: "IDX-P1 span codec",
            activated_compiled_format_version: self.activated_format,
            supported_compiled_format_versions: Self::supported_compiled_format_versions(),
            caller_owned_query_workspace: true,
            host_source_resolution: true,
            supported_multi_field: true,
        }
    }

    pub fn workspace(&self) -> NativeWorkspace {
        match self.physical_profile.window_docs() {
            Some(window_docs) => {
                #[cfg(feature = "slipstream")]
                {
                    if let Ok(query) = self.index.new_windowed_workspace(window_docs) {
                        return NativeWorkspace {
                            query,
                            hits: Vec::with_capacity(window_docs.min(150)),
                        };
                    }
                }
                NativeWorkspace {
                    query: QueryWorkspace::new(&self.index),
                    hits: Vec::with_capacity(150),
                }
            }
            None => NativeWorkspace {
                query: QueryWorkspace::new(&self.index),
                hits: Vec::with_capacity(150),
            },
        }
    }

    /// Creates a caller-owned workspace explicitly bound to `profile` (or this index's default
    /// profile if `None`), failing closed on unsupported profile/feature combinations.
    pub fn workspace_for(
        &self,
        profile: Option<PhysicalProfileId>,
    ) -> Result<NativeWorkspace, GenesisError> {
        let selected = profile.unwrap_or(self.physical_profile);
        validate_profile_build_support(selected)?;
        match selected.window_docs() {
            None => Ok(NativeWorkspace {
                query: QueryWorkspace::new(&self.index),
                hits: Vec::with_capacity(150),
            }),
            Some(window_docs) => {
                #[cfg(feature = "slipstream")]
                {
                    let query = self.index.new_windowed_workspace(window_docs)?;
                    Ok(NativeWorkspace {
                        query,
                        hits: Vec::with_capacity(window_docs.min(150)),
                    })
                }
                #[cfg(not(feature = "slipstream"))]
                {
                    let _ = window_docs;
                    Err(GenesisError::CompiledIdentityMismatch(
                        "Slipstream profile requested without slipstream feature",
                    ))
                }
            }
        }
    }

    /// Executes `search` and filters unauthorized candidate metadata/scores prior to returning
    /// hits, reporting whether permission filtering excluded any candidate from the pool.
    pub fn search_authorized<'a>(
        &'a self,
        workspace: &'a mut NativeWorkspace,
        query: &CompiledQuery,
        budget: SearchBudget,
        permission: &dyn SourcePermissionGate,
    ) -> Result<AuthorizedSearchResult<'a>, GenesisError> {
        let coverage = self
            .index
            .query_into_workspace(&mut workspace.query, query, budget)?;
        let scored = self.index.workspace_hits(&workspace.query);
        let mut authorized_hits = Vec::with_capacity(scored.len());
        let mut excluded = 0usize;
        for candidate in scored {
            let source_index = self
                .sources
                .binary_search_by_key(&candidate.source.doc_id, |source| source.doc_id)
                .map_err(|_| {
                    GenesisError::InvalidArtifact("query result has no host source identity")
                })?;
            let identity = &self.sources[source_index];
            if permission.may_read(identity) {
                authorized_hits.push(NativeHit {
                    source_index: u32::try_from(source_index).map_err(|_| {
                        GenesisError::InvalidArtifact("source table exceeds u32 indexing")
                    })?,
                    binding: candidate.source,
                    score_bits: candidate.score_bits,
                });
            } else {
                excluded += 1;
            }
        }
        Ok(AuthorizedSearchResult {
            generation_id: &self.identity.generation_id,
            generation_sha256: self.identity.generation_sha256,
            coverage,
            unauthorized_excluded_count: excluded,
            completeness_affected_by_permission: excluded > 0,
            hits: authorized_hits,
            sources: &self.sources,
        })
    }

    pub fn search<'a>(
        &'a self,
        workspace: &'a mut NativeWorkspace,
        query: &CompiledQuery,
        budget: SearchBudget,
    ) -> Result<NativeSearchResult<'a>, GenesisError> {
        let coverage = self
            .index
            .query_into_workspace(&mut workspace.query, query, budget)?;
        let scored = self.index.workspace_hits(&workspace.query);
        workspace.hits.clear();
        workspace.hits.reserve(scored.len());
        for candidate in scored {
            let source_index = self
                .sources
                .binary_search_by_key(&candidate.source.doc_id, |source| source.doc_id)
                .map_err(|_| {
                    GenesisError::InvalidArtifact("query result has no host source identity")
                })?;
            workspace.hits.push(NativeHit {
                source_index: u32::try_from(source_index).map_err(|_| {
                    GenesisError::InvalidArtifact("source table exceeds u32 indexing")
                })?,
                binding: candidate.source,
                score_bits: candidate.score_bits,
            });
        }
        Ok(NativeSearchResult {
            generation_id: &self.identity.generation_id,
            generation_sha256: self.identity.generation_sha256,
            coverage,
            hits: &workspace.hits,
            sources: &self.sources,
        })
    }

    /// Returns bytes only after exact source/revision/digest matching, UTF-8 range validation,
    /// host access approval, and a second permission check immediately before delivery.
    pub fn resolve_source_slice(
        &self,
        binding: SourceBinding,
        requested: SourceByteSpan,
        permission: &dyn SourcePermissionGate,
        provider: &dyn SourceRevisionProvider,
    ) -> Result<Vec<u8>, SourceResolutionError> {
        let index = self
            .sources
            .binary_search_by_key(&binding.doc_id, |source| source.doc_id)
            .map_err(|_| SourceResolutionError::UnknownDocument)?;
        let identity = &self.sources[index];
        if identity.revision_id != binding.revision_id
            || identity.content_blake3 != binding.content_blake3.0
            || binding.span.start_byte != 0
            || binding.span.end_byte != identity.source_bytes
        {
            return Err(SourceResolutionError::BindingMismatch);
        }
        if requested.start_byte > requested.end_byte || requested.end_byte > identity.source_bytes {
            return Err(SourceResolutionError::InvalidRange);
        }
        if !permission.may_read(identity) {
            return Err(SourceResolutionError::PermissionDenied);
        }
        let bytes = provider
            .read_revision(identity)
            .map_err(SourceResolutionError::Provider)?;
        if bytes.len() != identity.source_bytes as usize
            || *blake3::hash(&bytes).as_bytes() != identity.content_blake3
        {
            return Err(SourceResolutionError::RevisionContentMismatch);
        }
        let text =
            std::str::from_utf8(&bytes).map_err(|_| SourceResolutionError::InvalidUtf8Boundary)?;
        let start = requested.start_byte as usize;
        let end = requested.end_byte as usize;
        if text.get(start..end).is_none() {
            return Err(SourceResolutionError::InvalidUtf8Boundary);
        }
        if !permission.may_read(identity) {
            return Err(SourceResolutionError::PermissionRevoked);
        }
        Ok(bytes[start..end].to_vec())
    }
}

impl NativeWorkspace {
    pub fn result_capacity(&self) -> usize {
        self.hits.capacity()
    }
}

fn validate_profile_build_support(profile: PhysicalProfileId) -> Result<(), GenesisError> {
    if profile.window_docs().is_some() && !cfg!(feature = "slipstream") {
        return Err(GenesisError::CompiledIdentityMismatch(
            "Slipstream profile requested without slipstream feature",
        ));
    }
    Ok(())
}

fn validate_spec(spec: &GenerationSpec) -> Result<(), GenesisError> {
    if spec.generation_id.trim().is_empty() || spec.generation_id.len() > 512 {
        return Err(GenesisError::InvalidArtifact(
            "generation id is empty or too long",
        ));
    }
    if crate::refinery_config::resolve(&spec.configuration_id).is_none() {
        return Err(GenesisError::CompiledIdentityMismatch(
            "unsupported configuration",
        ));
    }
    if cfg!(feature = "w1_e") {
        return Err(GenesisError::CompiledIdentityMismatch(
            "compiled generation candidate is W1-H; build without w1_e",
        ));
    }
    Ok(())
}

fn validate_source_key(namespace: &str, resource_id: &str) -> Result<(), GenesisError> {
    if namespace.is_empty()
        || namespace.len() > 256
        || resource_id.is_empty()
        || resource_id.len() > 4096
    {
        return Err(GenesisError::InvalidArtifact(
            "source namespace or resource id is empty or too long",
        ));
    }
    Ok(())
}

fn configuration_fingerprint(configuration_id: &str) -> Result<[u8; 32], GenesisError> {
    let config = crate::refinery_config::resolve(configuration_id).ok_or(
        GenesisError::CompiledIdentityMismatch("unsupported configuration"),
    )?;
    Ok(crate::refinery_config::variant_fingerprint(
        &config.variant(),
    ))
}

fn validate_metadata(metadata: &PersistedMetadata) -> Result<(), GenesisError> {
    validate_source_identities(&metadata.sources)
}

fn validate_source_identities(sources: &[SourceIdentity]) -> Result<(), GenesisError> {
    if sources.len() > u32::MAX as usize {
        return Err(GenesisError::InvalidArtifact(
            "source identity table is too large",
        ));
    }
    let mut previous = None;
    for source in sources {
        validate_source_key(&source.namespace, &source.resource_id)?;
        if previous.is_some_and(|id| id >= source.doc_id) {
            return Err(GenesisError::InvalidArtifact(
                "source identities are duplicated or unordered",
            ));
        }
        previous = Some(source.doc_id);
    }
    Ok(())
}

fn source_bindings(sources: &[SourceIdentity]) -> Result<Vec<SourceBinding>, GenesisError> {
    sources
        .iter()
        .map(|source| {
            Ok(SourceBinding {
                doc_id: source.doc_id,
                revision_id: source.revision_id,
                content_blake3: Blake3Digest(source.content_blake3),
                span: SourceByteSpan::new(0, source.source_bytes)
                    .ok_or(GenesisError::InvalidArtifact("invalid source byte length"))?,
            })
        })
        .collect()
}

fn encode_metadata_v2(
    generation_id: &str,
    configuration_id: &str,
    configuration_sha256: [u8; 32],
    multi_field: bool,
    sources: &[SourceIdentity],
) -> Result<Vec<u8>, GenesisError> {
    let mut out = compiled_format::v2::Encoder::new();
    out.u32(1);
    out.string(generation_id)
        .map_err(GenesisError::InvalidArtifact)?;
    out.string(configuration_id)
        .map_err(GenesisError::InvalidArtifact)?;
    out.raw(&configuration_sha256);
    out.u8(u8::from(multi_field));
    out.count(sources.len());
    for source in sources {
        out.string(&source.namespace)
            .map_err(GenesisError::InvalidArtifact)?;
        out.string(&source.resource_id)
            .map_err(GenesisError::InvalidArtifact)?;
        out.u64(source.doc_id);
        out.u64(source.revision_id);
        out.raw(&source.content_blake3);
        out.u32(source.source_bytes);
    }
    Ok(out.finish())
}

fn decode_metadata_v2(
    bytes: &[u8],
    budget: &mut compiled_format::v2::DecodeBudget,
) -> Result<PersistedMetadata, GenesisError> {
    let mut input = compiled_format::v2::Decoder::new(bytes, budget);
    if input.u32().map_err(GenesisError::InvalidArtifact)? != 1 {
        return Err(GenesisError::InvalidArtifact(
            "unsupported GNRF v2 metadata schema",
        ));
    }
    let generation_id = input.string().map_err(GenesisError::InvalidArtifact)?;
    let configuration_id = input.string().map_err(GenesisError::InvalidArtifact)?;
    let configuration_sha256: [u8; 32] = input
        .raw(32)
        .map_err(GenesisError::InvalidArtifact)?
        .try_into()
        .unwrap();
    let multi_field = match input.u8().map_err(GenesisError::InvalidArtifact)? {
        0 => false,
        1 => true,
        _ => return Err(GenesisError::InvalidArtifact("invalid metadata boolean")),
    };
    let count = input.count().map_err(GenesisError::InvalidArtifact)?;
    let mut sources = input
        .vec(count)
        .map_err(GenesisError::InvalidArtifact)?;
    for _ in 0..count {
        let namespace = input.string().map_err(GenesisError::InvalidArtifact)?;
        let resource_id = input.string().map_err(GenesisError::InvalidArtifact)?;
        let doc_id = input.u64().map_err(GenesisError::InvalidArtifact)?;
        let revision_id = input.u64().map_err(GenesisError::InvalidArtifact)?;
        let content_blake3: [u8; 32] = input
            .raw(32)
            .map_err(GenesisError::InvalidArtifact)?
            .try_into()
            .unwrap();
        let source_bytes = input.u32().map_err(GenesisError::InvalidArtifact)?;
        sources.push(SourceIdentity {
            namespace,
            resource_id,
            doc_id,
            revision_id,
            content_blake3,
            source_bytes,
        });
    }
    input.finish().map_err(GenesisError::InvalidArtifact)?;
    Ok(PersistedMetadata {
        schema: METADATA_SCHEMA.to_owned(),
        generation_id,
        configuration_id,
        configuration_sha256,
        multi_field,
        sources,
    })
}

fn logical_manifest_sha256(
    generation_id: &str,
    configuration_id: &str,
    configuration_sha256: [u8; 32],
    multi_field: bool,
    sources: &[SourceIdentity],
) -> Result<[u8; 32], GenesisError> {
    let metadata = PersistedMetadataView {
        schema: METADATA_SCHEMA,
        generation_id,
        configuration_id,
        configuration_sha256,
        multi_field,
        sources,
    };
    let mut sink = Sha256Sink(Sha256::new());
    serde_json::to_writer(&mut sink, &metadata)?;
    Ok(sink.0.finalize().into())
}

struct Sha256Sink(Sha256);

impl Write for Sha256Sink {
    fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
        self.0.update(buf);
        Ok(buf.len())
    }

    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

fn sha256_file(path: &Path) -> Result<[u8; 32], GenesisError> {
    let mut file = File::open(path)?;
    let mut digest = Sha256::new();
    let mut buffer = [0u8; 64 * 1024];
    loop {
        let read = file.read(&mut buffer)?;
        if read == 0 {
            break;
        }
        digest.update(&buffer[..read]);
    }
    Ok(digest.finalize().into())
}
