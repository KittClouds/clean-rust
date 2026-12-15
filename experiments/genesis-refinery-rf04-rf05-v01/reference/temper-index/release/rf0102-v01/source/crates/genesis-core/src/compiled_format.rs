//! Versioned framing for the first portable owned serving snapshot.

use std::fs::{self, File, OpenOptions};
use std::io::Write;
use std::path::Path;
use std::ops::Range;

use memmap2::{Mmap, MmapOptions};
use sha2::{Digest, Sha256};

use crate::GenesisError;

const MAGIC: &[u8; 8] = b"GNRF0001";
const FORMAT_VERSION: u32 = 1;
const HEADER_BYTES: usize = 156;
const MAX_METADATA_BYTES: u64 = 256 * 1024 * 1024;
const MAX_STATE_BYTES: u64 = 64 * 1024 * 1024 * 1024;

pub(crate) struct MappedCompiled {
    map: Mmap,
    metadata: Range<usize>,
    state: Range<usize>,
    metadata_sha256: [u8; 32],
}

impl MappedCompiled {
    pub(crate) fn metadata_bytes(&self) -> &[u8] {
        &self.map[self.metadata.clone()]
    }

    pub(crate) fn state_bytes(&self) -> &[u8] {
        &self.map[self.state.clone()]
    }

    pub(crate) fn metadata_sha256(&self) -> [u8; 32] {
        self.metadata_sha256
    }
}

pub(crate) fn write_new(
    path: &Path,
    metadata: &[u8],
    state: &[u8],
) -> Result<(), GenesisError> {
    if metadata.len() as u64 > MAX_METADATA_BYTES || state.len() as u64 > MAX_STATE_BYTES {
        return Err(GenesisError::InvalidArtifact(
            "compiled generation exceeds its section size limit",
        ));
    }
    let metadata_sha: [u8; 32] = Sha256::digest(metadata).into();
    let metadata_blake = *blake3::hash(metadata).as_bytes();
    let state_sha: [u8; 32] = Sha256::digest(state).into();
    let state_blake = *blake3::hash(state).as_bytes();
    let mut header = Vec::with_capacity(HEADER_BYTES);
    header.extend_from_slice(MAGIC);
    header.extend_from_slice(&FORMAT_VERSION.to_le_bytes());
    header.extend_from_slice(&(metadata.len() as u64).to_le_bytes());
    header.extend_from_slice(&(state.len() as u64).to_le_bytes());
    header.extend_from_slice(&metadata_sha);
    header.extend_from_slice(&metadata_blake);
    header.extend_from_slice(&state_sha);
    header.extend_from_slice(&state_blake);
    debug_assert_eq!(header.len(), HEADER_BYTES);

    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut file = OpenOptions::new().write(true).create_new(true).open(path)?;
    let result = (|| -> Result<(), std::io::Error> {
        file.write_all(&header)?;
        file.write_all(metadata)?;
        file.write_all(state)?;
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
    if file_len < HEADER_BYTES as u64 {
        return Err(GenesisError::InvalidArtifact("truncated compiled header"));
    }
    if file_len > HEADER_BYTES as u64 + MAX_METADATA_BYTES + MAX_STATE_BYTES {
        return Err(GenesisError::InvalidArtifact("compiled generation exceeds its size limit"));
    }
    // SAFETY: compiled artifacts are immutable after create_new publication. The map is read-only
    // and retained for the entire parse/restore operation.
    let map = unsafe { MmapOptions::new().map(&file)? };
    if map.get(..8) != Some(MAGIC.as_slice()) {
        return Err(GenesisError::InvalidArtifact("bad compiled-generation magic"));
    }
    if read_u32(&map[8..12]) != FORMAT_VERSION {
        return Err(GenesisError::InvalidArtifact("unsupported compiled-generation version"));
    }
    let metadata_len = read_u64(&map[12..20]);
    let state_len = read_u64(&map[20..28]);
    if metadata_len > MAX_METADATA_BYTES || state_len > MAX_STATE_BYTES {
        return Err(GenesisError::InvalidArtifact("compiled section exceeds its size limit"));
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
    if state_end != map.len() {
        return Err(GenesisError::InvalidArtifact("compiled section lengths do not match file size"));
    }
    let metadata_sha: [u8; 32] = map[28..60].try_into().unwrap();
    let metadata_blake: [u8; 32] = map[60..92].try_into().unwrap();
    let state_sha: [u8; 32] = map[92..124].try_into().unwrap();
    let state_blake: [u8; 32] = map[124..156].try_into().unwrap();
    let metadata = &map[HEADER_BYTES..metadata_end];
    let state = &map[metadata_end..state_end];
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
    Ok(MappedCompiled {
        map,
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

