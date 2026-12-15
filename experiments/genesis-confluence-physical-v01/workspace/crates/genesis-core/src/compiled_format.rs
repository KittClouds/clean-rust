//! Versioned framing for the first portable owned serving snapshot.

use std::fs::{self, File, OpenOptions};
use std::io::Write;
use std::ops::Range;
use std::path::Path;

use memmap2::{Mmap, MmapOptions};
use sha2::{Digest, Sha256};

use crate::GenesisError;

pub(crate) mod v2;

const MAGIC: &[u8; 8] = b"GNRF0001";
const FORMAT_VERSION: u32 = 1;
const HEADER_BYTES: usize = 156;
const MAX_METADATA_BYTES: u64 = 256 * 1024 * 1024;
const MAX_STATE_BYTES: u64 = 64 * 1024 * 1024 * 1024;

pub(crate) struct MappedCompiled {
    map: Mmap,
    layout: CompiledLayout,
}

pub(crate) struct CompiledLayout {
    pub(crate) metadata: Range<usize>,
    pub(crate) state: Range<usize>,
    pub(crate) metadata_sha256: [u8; 32],
}

impl MappedCompiled {
    pub(crate) fn metadata_bytes(&self) -> &[u8] {
        &self.map[self.layout.metadata.clone()]
    }

    pub(crate) fn state_bytes(&self) -> &[u8] {
        &self.map[self.layout.state.clone()]
    }

    pub(crate) fn metadata_sha256(&self) -> [u8; 32] {
        self.layout.metadata_sha256
    }
}

pub(crate) fn encode_bytes(metadata: &[u8], state: &[u8]) -> Result<Vec<u8>, GenesisError> {
    if metadata.len() as u64 > MAX_METADATA_BYTES || state.len() as u64 > MAX_STATE_BYTES {
        return Err(GenesisError::InvalidArtifact(
            "compiled generation exceeds its section size limit",
        ));
    }
    let metadata_sha: [u8; 32] = Sha256::digest(metadata).into();
    let metadata_blake = *blake3::hash(metadata).as_bytes();
    let state_sha: [u8; 32] = Sha256::digest(state).into();
    let state_blake = *blake3::hash(state).as_bytes();
    let total_len = HEADER_BYTES
        .checked_add(metadata.len())
        .and_then(|v| v.checked_add(state.len()))
        .ok_or(GenesisError::InvalidArtifact(
            "compiled artifact byte size overflow",
        ))?;
    let mut out = Vec::with_capacity(total_len);
    out.extend_from_slice(MAGIC);
    out.extend_from_slice(&FORMAT_VERSION.to_le_bytes());
    out.extend_from_slice(&(metadata.len() as u64).to_le_bytes());
    out.extend_from_slice(&(state.len() as u64).to_le_bytes());
    out.extend_from_slice(&metadata_sha);
    out.extend_from_slice(&metadata_blake);
    out.extend_from_slice(&state_sha);
    out.extend_from_slice(&state_blake);
    debug_assert_eq!(out.len(), HEADER_BYTES);
    out.extend_from_slice(metadata);
    out.extend_from_slice(state);
    Ok(out)
}

pub(crate) fn write_new(path: &Path, metadata: &[u8], state: &[u8]) -> Result<(), GenesisError> {
    let bytes = encode_bytes(metadata, state)?;
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut file = OpenOptions::new().write(true).create_new(true).open(path)?;
    let result = (|| -> Result<(), std::io::Error> {
        file.write_all(&bytes)?;
        file.sync_all()
    })();
    if let Err(error) = result {
        drop(file);
        let _ = fs::remove_file(path);
        return Err(GenesisError::Io(error));
    }
    Ok(())
}

pub(crate) fn map_verified(path: &Path) -> Result<MappedCompiled, GenesisError> {
    let file = File::open(path)?;
    let file_len = file.metadata()?.len();
    // SAFETY: compiled artifacts are immutable after create_new publication. The map is read-only
    // and retained for the entire parse/restore operation.
    let map = unsafe { MmapOptions::new().map(&file)? };
    if map.len() as u64 != file_len {
        return Err(GenesisError::InvalidArtifact(
            "compiled artifact changed length while opening",
        ));
    }
    let layout = validate_bytes(&map)?;
    Ok(MappedCompiled { map, layout })
}

pub(crate) fn validate_bytes(bytes: &[u8]) -> Result<CompiledLayout, GenesisError> {
    if bytes.len() < HEADER_BYTES {
        return Err(GenesisError::InvalidArtifact("truncated compiled header"));
    }
    let file_len = u64::try_from(bytes.len())
        .map_err(|_| GenesisError::InvalidArtifact("compiled file length overflow"))?;
    if file_len > HEADER_BYTES as u64 + MAX_METADATA_BYTES + MAX_STATE_BYTES {
        return Err(GenesisError::InvalidArtifact(
            "compiled generation exceeds its size limit",
        ));
    }
    if bytes.get(..8) != Some(MAGIC.as_slice()) {
        return Err(GenesisError::InvalidArtifact(
            "bad compiled-generation magic",
        ));
    }
    if read_u32(&bytes[8..12]) != FORMAT_VERSION {
        return Err(GenesisError::InvalidArtifact(
            "unsupported compiled-generation version",
        ));
    }
    let metadata_len = read_u64(&bytes[12..20]);
    let state_len = read_u64(&bytes[20..28]);
    if metadata_len > MAX_METADATA_BYTES || state_len > MAX_STATE_BYTES {
        return Err(GenesisError::InvalidArtifact(
            "compiled section exceeds its size limit",
        ));
    }
    let metadata_len = usize::try_from(metadata_len)
        .map_err(|_| GenesisError::InvalidArtifact("metadata length overflow"))?;
    let state_len = usize::try_from(state_len)
        .map_err(|_| GenesisError::InvalidArtifact("query-state length overflow"))?;
    let metadata_end = HEADER_BYTES
        .checked_add(metadata_len)
        .ok_or(GenesisError::InvalidArtifact("metadata range overflow"))?;
    let state_end = metadata_end
        .checked_add(state_len)
        .ok_or(GenesisError::InvalidArtifact("query-state range overflow"))?;
    if state_end != bytes.len() {
        return Err(GenesisError::InvalidArtifact(
            "compiled section lengths do not match file size",
        ));
    }
    let metadata_sha: [u8; 32] = bytes[28..60].try_into().unwrap();
    let metadata_blake: [u8; 32] = bytes[60..92].try_into().unwrap();
    let state_sha: [u8; 32] = bytes[92..124].try_into().unwrap();
    let state_blake: [u8; 32] = bytes[124..156].try_into().unwrap();
    let metadata = &bytes[HEADER_BYTES..metadata_end];
    let state = &bytes[metadata_end..state_end];
    if <[u8; 32]>::from(Sha256::digest(metadata)) != metadata_sha
        || *blake3::hash(metadata).as_bytes() != metadata_blake
    {
        return Err(GenesisError::IntegrityMismatch("compiled metadata"));
    }
    if <[u8; 32]>::from(Sha256::digest(state)) != state_sha
        || *blake3::hash(state).as_bytes() != state_blake
    {
        return Err(GenesisError::IntegrityMismatch("compiled query state"));
    }
    Ok(CompiledLayout {
        metadata: HEADER_BYTES..metadata_end,
        state: metadata_end..state_end,
        metadata_sha256: metadata_sha,
    })
}

fn read_u32(bytes: &[u8]) -> u32 {
    u32::from_le_bytes(bytes.try_into().unwrap())
}

fn read_u64(bytes: &[u8]) -> u64 {
    u64::from_le_bytes(bytes.try_into().unwrap())
}
