use std::fs::{self, File, OpenOptions};
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, RwLock};

use flate2::Compression;
use flate2::read::DeflateDecoder;
use flate2::write::DeflateEncoder;
use foundry_contract::{ContentId, Digest, SourceError};
use hashbrown::HashMap;
use memmap2::Mmap;
use serde::{Deserialize, Serialize};
use sha2::{Digest as ShaDigest, Sha256};

const PACK_HEADER_MAGIC: &[u8; 8] = b"FDRPKHD1";
const RECORD_HEADER_LEN: usize = 96;
const FLAG_COMPRESSED_DEFLATE: u32 = 1;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CompressionMode {
    None,
    DeflateFast,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum StorageKind {
    Pack,
    Block,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ContentLocation {
    pub content_id: ContentId,
    pub kind: StorageKind,
    pub pack_id: u32,
    pub offset: u64,
    pub stored_len: u64,
    pub compressed: bool,
    pub relative_path: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ContentStoreConfig {
    pub max_pack_bytes: u64,
    pub large_block_threshold_bytes: u64,
    pub compression: CompressionMode,
    pub verify_on_read_default: bool,
}

impl Default for ContentStoreConfig {
    fn default() -> Self {
        Self {
            max_pack_bytes: 64 * 1024 * 1024,
            large_block_threshold_bytes: 256 * 1024,
            compression: CompressionMode::None,
            verify_on_read_default: true,
        }
    }
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
pub struct PutOutcome {
    pub deduplicated: bool,
    pub logical_bytes: u64,
    pub physical_bytes_written: u64,
}

struct PackReader {
    len: u64,
    mmap: Option<Mmap>,
    file_path: PathBuf,
}

impl PackReader {
    fn open(path: &Path, len: u64) -> Result<Self, SourceError> {
        let mmap = if len > 0 {
            let file = File::open(path)?;
            // SAFETY: Pack records up to `len` are immutable append-only bytes that were
            // synced before catalog publication and never shrunk while live generations pin them.
            unsafe { Some(Mmap::map(&file)?) }
        } else {
            None
        };
        Ok(Self {
            len,
            mmap,
            file_path: path.to_path_buf(),
        })
    }

    fn read_slice(&self, offset: u64, stored_len: u64) -> Result<Vec<u8>, SourceError> {
        let end = offset
            .checked_add(stored_len)
            .ok_or_else(|| SourceError::IntegrityFailure("pack offset overflow".into()))?;
        if let Some(map) = &self.mmap
            && end <= map.len() as u64
            && end <= self.len
        {
            return Ok(map[offset as usize..end as usize].to_vec());
        }
        let mut file = File::open(&self.file_path)?;
        file.seek(SeekFrom::Start(offset))?;
        let mut buf = vec![0u8; stored_len as usize];
        file.read_exact(&mut buf)?;
        Ok(buf)
    }
}

struct InnerState {
    config: ContentStoreConfig,
    root: PathBuf,
    objects_dir: PathBuf,
    blocks_dir: PathBuf,
    staging_dir: PathBuf,
    active_pack_id: u32,
    active_pack_offset: u64,
    active_pack_file: Option<File>,
    readers: HashMap<u32, Arc<PackReader>>,
    index: HashMap<[u8; 32], ContentLocation>,
}

pub struct ContentStore {
    inner: RwLock<InnerState>,
}

impl ContentStore {
    pub fn open(root: impl AsRef<Path>, config: ContentStoreConfig) -> Result<Self, SourceError> {
        let root = root.as_ref().to_path_buf();
        let objects_dir = root.join("objects");
        let blocks_dir = objects_dir.join("blocks");
        let staging_dir = root.join("staging");
        fs::create_dir_all(&objects_dir)?;
        fs::create_dir_all(&blocks_dir)?;
        fs::create_dir_all(&staging_dir)?;

        // Clean abandoned staging temp files from prior interrupted runs.
        if let Ok(entries) = fs::read_dir(&staging_dir) {
            for entry in entries.flatten() {
                let p = entry.path();
                if p.is_file() {
                    let _ = fs::remove_file(p);
                }
            }
        }

        // Discover existing packs and pick highest pack_id.
        let mut max_pack_id = 1u32;
        if let Ok(entries) = fs::read_dir(&objects_dir) {
            for entry in entries.flatten() {
                let name = entry.file_name().to_string_lossy().into_owned();
                if let Some(num) = name
                    .strip_prefix("pack-")
                    .and_then(|s| s.strip_suffix(".bin"))
                    && let Ok(id) = num.parse::<u32>()
                {
                    max_pack_id = max_pack_id.max(id);
                }
            }
        }

        let pack_path = pack_file_path(&objects_dir, max_pack_id);
        let active_pack_file = OpenOptions::new()
            .create(true)
            .read(true)
            .write(true)
            .open(&pack_path)?;
        let active_pack_offset = active_pack_file.metadata()?.len();

        Ok(Self {
            inner: RwLock::new(InnerState {
                config,
                root,
                objects_dir,
                blocks_dir,
                staging_dir,
                active_pack_id: max_pack_id,
                active_pack_offset,
                active_pack_file: Some(active_pack_file),
                readers: HashMap::new(),
                index: HashMap::new(),
            }),
        })
    }

    pub fn root(&self) -> PathBuf {
        self.inner.read().expect("poisoned content store").root.clone()
    }

    /// Rehydrates in-memory content location index from committed SQLite catalog rows,
    /// and truncates any uncommitted trailing pack bytes beyond the committed watermark.
    pub fn seed_known_locations<'a>(
        &self,
        locations: impl IntoIterator<Item = &'a ContentLocation>,
    ) -> Result<(), SourceError> {
        let mut guard = self.inner.write().expect("poisoned content store");
        let mut pack_watermarks: HashMap<u32, u64> = HashMap::new();
        for loc in locations {
            guard.index.insert(loc.content_id.blake3.0, loc.clone());
            if loc.kind == StorageKind::Pack {
                let end = loc.offset.saturating_add(loc.stored_len);
                let slot = pack_watermarks.entry(loc.pack_id).or_insert(0);
                *slot = (*slot).max(end);
            }
        }
        // Truncate uncommitted trailing tail in the active pack after interrupted writes.
        let active_id = guard.active_pack_id;
        let committed_end = pack_watermarks.get(&active_id).copied().unwrap_or(0);
        if guard.active_pack_offset > committed_end {
            if let Some(file) = guard.active_pack_file.as_mut() {
                file.set_len(committed_end)?;
                file.seek(SeekFrom::Start(committed_end))?;
                file.sync_all()?;
            }
            guard.active_pack_offset = committed_end;
            guard.readers.remove(&active_id);
        }
        Ok(())
    }

    pub fn get_location(&self, blake3_digest: &Digest) -> Option<ContentLocation> {
        let guard = self.inner.read().expect("poisoned content store");
        guard.index.get(&blake3_digest.0).cloned()
    }

    pub fn put_bytes(&self, plain: &[u8]) -> Result<(ContentLocation, PutOutcome), SourceError> {
        let b3 = Digest(*blake3::hash(plain).as_bytes());
        if let Some(existing) = self.get_location(&b3) {
            return Ok((
                existing,
                PutOutcome {
                    deduplicated: true,
                    logical_bytes: plain.len() as u64,
                    physical_bytes_written: 0,
                },
            ));
        }

        let mut sha_hasher = Sha256::new();
        sha_hasher.update(plain);
        let sha_bytes: [u8; 32] = sha_hasher.finalize().into();
        let content_id = ContentId {
            blake3: b3,
            sha256: Digest(sha_bytes),
            byte_len: plain.len() as u64,
        };

        let mut guard = self.inner.write().expect("poisoned content store");
        if let Some(existing) = guard.index.get(&b3.0).cloned() {
            return Ok((
                existing,
                PutOutcome {
                    deduplicated: true,
                    logical_bytes: plain.len() as u64,
                    physical_bytes_written: 0,
                },
            ));
        }

        let (payload, compressed) = encode_payload(plain, guard.config.compression)?;
        if plain.len() as u64 > guard.config.large_block_threshold_bytes {
            let b3_hex = b3.to_hex();
            let prefix = &b3_hex[..2];
            let subdir = guard.blocks_dir.join(prefix);
            fs::create_dir_all(&subdir)?;
            let final_rel = format!("objects/blocks/{prefix}/{b3_hex}.blk");
            let final_path = guard.root.join(&final_rel);
            let tmp_path = guard.staging_dir.join(format!("{b3_hex}.tmp"));
            {
                let mut f = File::create(&tmp_path)?;
                let header = encode_header(&content_id, payload.len() as u64, compressed);
                f.write_all(&header)?;
                f.write_all(&payload)?;
                f.sync_all()?;
            }
            if !final_path.exists() {
                fs::rename(&tmp_path, &final_path)?;
            } else {
                let _ = fs::remove_file(&tmp_path);
            }
            let total_written = (RECORD_HEADER_LEN + payload.len()) as u64;
            let loc = ContentLocation {
                content_id,
                kind: StorageKind::Block,
                pack_id: 0,
                offset: RECORD_HEADER_LEN as u64,
                stored_len: payload.len() as u64,
                compressed,
                relative_path: final_rel,
            };
            guard.index.insert(b3.0, loc.clone());
            return Ok((
                loc,
                PutOutcome {
                    deduplicated: false,
                    logical_bytes: plain.len() as u64,
                    physical_bytes_written: total_written,
                },
            ));
        }

        // Pack storage path
        let needed = (RECORD_HEADER_LEN + payload.len()) as u64;
        if guard.active_pack_offset > 0
            && guard.active_pack_offset + needed > guard.config.max_pack_bytes
        {
            if let Some(old) = guard.active_pack_file.take() {
                old.sync_all()?;
            }
            let old_pack_id = guard.active_pack_id;
            guard.readers.remove(&old_pack_id);
            guard.active_pack_id += 1;
            let next_path = pack_file_path(&guard.objects_dir, guard.active_pack_id);
            let f = OpenOptions::new()
                .create(true)
                .read(true)
                .write(true)
                .open(&next_path)?;
            guard.active_pack_offset = f.metadata()?.len();
            guard.active_pack_file = Some(f);
        }

        let pack_id = guard.active_pack_id;
        let record_offset = guard.active_pack_offset;
        let payload_offset = record_offset + RECORD_HEADER_LEN as u64;
        let header = encode_header(&content_id, payload.len() as u64, compressed);

        let file = guard
            .active_pack_file
            .as_mut()
            .ok_or_else(|| SourceError::Storage("active pack file not open".into()))?;
        file.seek(SeekFrom::Start(record_offset))?;
        file.write_all(&header)?;
        file.write_all(&payload)?;
        guard.active_pack_offset += needed;
        guard.readers.remove(&pack_id);

        let rel = format!("objects/pack-{pack_id:06}.bin");
        let loc = ContentLocation {
            content_id,
            kind: StorageKind::Pack,
            pack_id,
            offset: payload_offset,
            stored_len: payload.len() as u64,
            compressed,
            relative_path: rel,
        };
        guard.index.insert(b3.0, loc.clone());
        Ok((
            loc,
            PutOutcome {
                deduplicated: false,
                logical_bytes: plain.len() as u64,
                physical_bytes_written: needed,
            },
        ))
    }

    pub fn sync_packs(&self) -> Result<(), SourceError> {
        let mut guard = self.inner.write().expect("poisoned content store");
        if let Some(file) = guard.active_pack_file.as_mut() {
            file.sync_all()?;
        }
        guard.readers.clear();
        Ok(())
    }

    pub fn read_bytes(
        &self,
        location: &ContentLocation,
        verify_integrity: bool,
    ) -> Result<Vec<u8>, SourceError> {
        let raw_payload = match location.kind {
            StorageKind::Block => {
                let path = {
                    let guard = self.inner.read().expect("poisoned content store");
                    guard.root.join(&location.relative_path)
                };
                let mut f = File::open(&path).map_err(|e| {
                    if e.kind() == std::io::ErrorKind::NotFound {
                        SourceError::IntegrityFailure(format!(
                            "missing block object {}",
                            location.relative_path
                        ))
                    } else {
                        SourceError::Io(e)
                    }
                })?;
                f.seek(SeekFrom::Start(location.offset))?;
                let mut buf = vec![0u8; location.stored_len as usize];
                f.read_exact(&mut buf).map_err(|_| {
                    SourceError::IntegrityFailure(format!(
                        "truncated block object {}",
                        location.relative_path
                    ))
                })?;
                buf
            }
            StorageKind::Pack => {
                let reader = {
                    let guard = self.inner.read().expect("poisoned content store");
                    guard.readers.get(&location.pack_id).cloned()
                };
                let reader = if let Some(r) = reader {
                    r
                } else {
                    let mut guard = self.inner.write().expect("poisoned content store");
                    if let Some(r) = guard.readers.get(&location.pack_id).cloned() {
                        r
                    } else {
                        let path = pack_file_path(&guard.objects_dir, location.pack_id);
                        let len = fs::metadata(&path)
                            .map_err(|_| {
                                SourceError::IntegrityFailure(format!(
                                    "missing pack {}",
                                    location.relative_path
                                ))
                            })?
                            .len();
                        let opened = Arc::new(PackReader::open(&path, len)?);
                        guard.readers.insert(location.pack_id, Arc::clone(&opened));
                        opened
                    }
                };
                reader.read_slice(location.offset, location.stored_len).map_err(|_| {
                    SourceError::IntegrityFailure(format!(
                        "corrupt or truncated pack object {}",
                        location.relative_path
                    ))
                })?
            }
        };

        let plain = if location.compressed {
            let mut decoder = DeflateDecoder::new(&raw_payload[..]);
            let mut out = Vec::with_capacity(location.content_id.byte_len as usize);
            decoder.read_to_end(&mut out).map_err(|e| {
                SourceError::IntegrityFailure(format!("decompression failed: {e}"))
            })?;
            out
        } else {
            raw_payload
        };

        if verify_integrity {
            let actual = Digest(*blake3::hash(&plain).as_bytes());
            if actual != location.content_id.blake3 || plain.len() as u64 != location.content_id.byte_len {
                return Err(SourceError::IntegrityFailure(format!(
                    "expected blake3={}, got blake3={}",
                    location.content_id.blake3.short_hex(),
                    actual.short_hex()
                )));
            }
        }

        Ok(plain)
    }

    pub fn physical_disk_bytes(&self) -> Result<u64, SourceError> {
        let guard = self.inner.read().expect("poisoned content store");
        let mut total = 0u64;
        fn sum_dir(dir: &Path, acc: &mut u64) -> Result<(), SourceError> {
            for entry in fs::read_dir(dir)? {
                let entry = entry?;
                let meta = entry.metadata()?;
                if meta.is_dir() {
                    sum_dir(&entry.path(), acc)?;
                } else if meta.is_file() {
                    *acc += meta.len();
                }
            }
            Ok(())
        }
        sum_dir(&guard.objects_dir, &mut total)?;
        Ok(total)
    }
}

fn pack_file_path(objects_dir: &Path, pack_id: u32) -> PathBuf {
    objects_dir.join(format!("pack-{pack_id:06}.bin"))
}

fn encode_payload(plain: &[u8], mode: CompressionMode) -> Result<(Vec<u8>, bool), SourceError> {
    match mode {
        CompressionMode::None => Ok((plain.to_vec(), false)),
        CompressionMode::DeflateFast => {
            if plain.len() < 128 {
                return Ok((plain.to_vec(), false));
            }
            let mut encoder = DeflateEncoder::new(Vec::new(), Compression::fast());
            encoder.write_all(plain)?;
            let compressed = encoder.finish()?;
            if compressed.len() < plain.len() {
                Ok((compressed, true))
            } else {
                Ok((plain.to_vec(), false))
            }
        }
    }
}

fn encode_header(content_id: &ContentId, stored_len: u64, compressed: bool) -> [u8; RECORD_HEADER_LEN] {
    let mut header = [0u8; RECORD_HEADER_LEN];
    header[0..8].copy_from_slice(PACK_HEADER_MAGIC);
    header[8..40].copy_from_slice(&content_id.blake3.0);
    header[40..72].copy_from_slice(&content_id.sha256.0);
    header[72..80].copy_from_slice(&content_id.byte_len.to_le_bytes());
    header[80..88].copy_from_slice(&stored_len.to_le_bytes());
    let flags = if compressed { FLAG_COMPRESSED_DEFLATE } else { 0 };
    header[88..92].copy_from_slice(&flags.to_le_bytes());
    header
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn packed_and_block_roundtrip_dedup_and_corruption_detection() {
        let tmp = tempfile::tempdir().unwrap();
        let store = ContentStore::open(
            tmp.path(),
            ContentStoreConfig {
                max_pack_bytes: 1024,
                large_block_threshold_bytes: 512,
                compression: CompressionMode::DeflateFast,
                verify_on_read_default: true,
            },
        )
        .unwrap();

        let small = b"fn main() { println!(\"hello foundry\"); }\n".repeat(6);
        let (loc1, out1) = store.put_bytes(&small).unwrap();
        assert!(!out1.deduplicated);
        assert_eq!(loc1.kind, StorageKind::Pack);

        let (loc2, out2) = store.put_bytes(&small).unwrap();
        assert!(out2.deduplicated);
        assert_eq!(out2.physical_bytes_written, 0);
        assert_eq!(loc1, loc2);

        let large = b"pub const X: usize = 42;\n".repeat(40);
        let (loc_large, _) = store.put_bytes(&large).unwrap();
        assert_eq!(loc_large.kind, StorageKind::Block);
        store.sync_packs().unwrap();

        assert_eq!(store.read_bytes(&loc1, true).unwrap(), small);
        assert_eq!(store.read_bytes(&loc_large, true).unwrap(), large);

        // Drop mmap readers before mutating pack file on Windows to test corruption detection.
        drop(store);
        let pack_path = tmp.path().join(&loc1.relative_path);
        let mut pack_bytes = fs::read(&pack_path).unwrap();
        let target = loc1.offset as usize;
        pack_bytes[target] ^= 0xff;
        fs::write(&pack_path, pack_bytes).unwrap();
        // Force reader refresh via new ContentStore
        let store2 = ContentStore::open(tmp.path(), ContentStoreConfig::default()).unwrap();
        let err = store2.read_bytes(&loc1, true).unwrap_err();
        assert!(matches!(err, SourceError::IntegrityFailure(_)));
    }
}
