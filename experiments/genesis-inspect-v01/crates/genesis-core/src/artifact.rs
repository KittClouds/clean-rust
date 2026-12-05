use std::fs::{self, File, OpenOptions};
use std::io::Write;
use std::path::Path;

use memmap2::{Mmap, MmapOptions};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::GenesisError;

const MAGIC: &[u8; 8] = b"GENIDX01";
const FORMAT_VERSION: u32 = 1;
const HEADER_BYTES: usize = 84;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum PositionalProfile {
    IdxP0FlatCsr,
    IdxP1SpanCodec,
    IdxP2DocStream,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct DocumentInput {
    pub doc_id: u64,
    pub revision_id: u64,
    pub title: String,
    pub text: String,
}

#[derive(Serialize, Deserialize)]
pub(crate) struct ArtifactBody {
    schema: String,
    positional_profile: PositionalProfileWire,
    multi_field: bool,
    documents: Vec<ArtifactDocument>,
}

#[derive(Clone, Copy, Serialize, Deserialize)]
enum PositionalProfileWire {
    IdxP1SpanCodec,
}

#[derive(Serialize, Deserialize)]
pub(crate) struct ArtifactDocument {
    pub doc_id: u64,
    pub revision_id: u64,
    pub title: String,
    pub text: String,
    pub content_blake3: [u8; 32],
}

pub(crate) struct MappedArtifact {
    pub body: ArtifactBody,
    pub sha256: [u8; 32],
}

impl ArtifactBody {
    pub(crate) fn document_count(&self) -> usize {
        self.documents.len()
    }

    pub(crate) fn multi_field(&self) -> bool {
        self.multi_field
    }

    pub(crate) fn into_documents(self) -> Vec<ArtifactDocument> {
        self.documents
    }
}

/// Writes a versioned, immutable source bundle. Existing paths are never overwritten.
/// The bundle is an input/interchange artifact; this first extraction still materializes the
/// runtime postings when opened. The mmap-backed serving format is a follow-on format revision.
pub fn write_artifact(
    path: &Path,
    documents: &[DocumentInput],
    multi_field: bool,
) -> Result<(), GenesisError> {
    let mut ordered: Vec<&DocumentInput> = documents.iter().collect();
    ordered.sort_unstable_by_key(|doc| doc.doc_id);
    for pair in ordered.windows(2) {
        if pair[0].doc_id == pair[1].doc_id {
            return Err(GenesisError::DuplicateDocumentId(pair[0].doc_id));
        }
    }

    let mut stored = Vec::with_capacity(documents.len());
    for doc in ordered {
        if doc.text.len() > u32::MAX as usize {
            return Err(GenesisError::SourceTooLarge {
                doc_id: doc.doc_id,
                bytes: doc.text.len(),
            });
        }
        stored.push(ArtifactDocument {
            doc_id: doc.doc_id,
            revision_id: doc.revision_id,
            title: doc.title.clone(),
            content_blake3: *blake3::hash(doc.text.as_bytes()).as_bytes(),
            text: doc.text.clone(),
        });
    }
    let body = ArtifactBody {
        schema: "genesis.source-bundle/v1".to_owned(),
        positional_profile: PositionalProfileWire::IdxP1SpanCodec,
        multi_field,
        documents: stored,
    };
    let payload = serde_json::to_vec(&body)?;
    let sha256: [u8; 32] = Sha256::digest(&payload).into();
    let blake3 = *blake3::hash(&payload).as_bytes();
    write_framed(path, &payload, sha256, blake3)
}

fn write_framed(
    path: &Path,
    payload: &[u8],
    sha256: [u8; 32],
    blake3: [u8; 32],
) -> Result<(), GenesisError> {
    if path.exists() {
        return Err(GenesisError::Io(std::io::Error::new(
            std::io::ErrorKind::AlreadyExists,
            "immutable artifact path already exists",
        )));
    }
    let mut file = OpenOptions::new().write(true).create_new(true).open(path)?;
    let write_result = (|| -> Result<(), std::io::Error> {
        file.write_all(MAGIC)?;
        file.write_all(&FORMAT_VERSION.to_le_bytes())?;
        file.write_all(&(payload.len() as u64).to_le_bytes())?;
        file.write_all(&sha256)?;
        file.write_all(&blake3)?;
        file.write_all(payload)?;
        file.sync_all()
    })();
    if let Err(error) = write_result {
        drop(file);
        let _ = fs::remove_file(path);
        return Err(GenesisError::Io(error));
    }
    Ok(())
}

pub(crate) fn map_verified(path: &Path) -> Result<MappedArtifact, GenesisError> {
    let file = File::open(path)?;
    if file.metadata()?.len() < HEADER_BYTES as u64 {
        return Err(GenesisError::InvalidArtifact("truncated header"));
    }
    // SAFETY: the artifact contract requires an immutable file for the mapping lifetime. This
    // process opens it read-only and validates all framing before exposing the payload.
    let mapping: Mmap = unsafe { MmapOptions::new().map(&file)? };
    if mapping.get(..8) != Some(MAGIC.as_slice()) {
        return Err(GenesisError::InvalidArtifact("bad magic"));
    }
    let version = read_u32(&mapping[8..12]);
    if version != FORMAT_VERSION {
        return Err(GenesisError::InvalidArtifact("unsupported format version"));
    }
    let payload_len = read_u64(&mapping[12..20]);
    let payload_len = usize::try_from(payload_len)
        .map_err(|_| GenesisError::InvalidArtifact("payload length overflow"))?;
    let end = HEADER_BYTES
        .checked_add(payload_len)
        .ok_or(GenesisError::InvalidArtifact("payload range overflow"))?;
    if end != mapping.len() {
        return Err(GenesisError::InvalidArtifact("payload length mismatch"));
    }
    let expected_sha: [u8; 32] = mapping[20..52].try_into().unwrap();
    let expected_blake: [u8; 32] = mapping[52..84].try_into().unwrap();
    let payload = &mapping[HEADER_BYTES..end];
    let actual_sha: [u8; 32] = Sha256::digest(payload).into();
    let actual_blake = *blake3::hash(payload).as_bytes();
    if actual_sha != expected_sha {
        return Err(GenesisError::IntegrityMismatch("payload SHA-256"));
    }
    if actual_blake != expected_blake {
        return Err(GenesisError::IntegrityMismatch("payload BLAKE3"));
    }
    let body: ArtifactBody = serde_json::from_slice(payload)?;
    if body.schema != "genesis.source-bundle/v1" {
        return Err(GenesisError::InvalidArtifact("unknown payload schema"));
    }
    match &body.positional_profile {
        PositionalProfileWire::IdxP1SpanCodec => {}
    }
    // The map only protects framing and hashing. The current kernel is built from the decoded
    // source records, so release the mapping instead of retaining an unused mapped copy.
    drop(mapping);
    Ok(MappedArtifact {
        body,
        sha256: actual_sha,
    })
}

fn read_u32(bytes: &[u8]) -> u32 {
    u32::from_le_bytes(bytes.try_into().unwrap())
}

fn read_u64(bytes: &[u8]) -> u64 {
    u64::from_le_bytes(bytes.try_into().unwrap())
}
