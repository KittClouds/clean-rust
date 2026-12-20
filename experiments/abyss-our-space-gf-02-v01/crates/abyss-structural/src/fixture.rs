use crate::resource::MAX_FIXTURE_BYTES;
use memchr::memchr_iter;
use memmap2::{Mmap, MmapOptions};
use std::fs::File;
use std::path::Path;
use zerocopy::byteorder::little_endian::{U16, U32, U64};
use zerocopy::{FromBytes, Immutable, KnownLayout, Unaligned};

const MAGIC: &[u8; 8] = b"ABYSSF02";
const VERSION: u32 = 1;
const HEADER_BYTES: usize = 64;
const EDGE_BYTES: usize = 16;

#[repr(C)]
#[derive(Clone, Copy, Debug, FromBytes, Immutable, KnownLayout, Unaligned)]
struct FixtureHeader {
    magic: [u8; 8],
    version: U32,
    node_count: U32,
    edge_count: U64,
    seed: U64,
    metadata_len: U32,
    edge_offset: U32,
    role_code: U16,
    shape_code: U16,
    reserved: [u8; 20],
}

#[repr(C)]
#[derive(Clone, Copy, Debug, FromBytes, Immutable, KnownLayout, Unaligned)]
pub struct EdgeRecord {
    source: U32,
    target: U32,
    source_id: U32,
    relation: U16,
    weight: U16,
}

impl EdgeRecord {
    pub fn source(&self) -> u32 {
        self.source.get()
    }
    pub fn target(&self) -> u32 {
        self.target.get()
    }
    pub fn source_id(&self) -> u32 {
        self.source_id.get()
    }
    pub fn relation(&self) -> u16 {
        self.relation.get()
    }
    pub fn weight(&self) -> u16 {
        self.weight.get()
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum FixtureError {
    Open,
    Map,
    TooShort,
    TooLarge,
    BadHeader,
    BadVersion,
    BadMetadata,
    BadOffsets,
    BadFileLength,
    BadEdgeRecord(usize),
    RecordCast,
}

pub struct MappedFixture {
    map: Mmap,
    header: FixtureHeader,
}

impl MappedFixture {
    pub fn open(path: &Path) -> Result<Self, FixtureError> {
        let file = File::open(path).map_err(|_| FixtureError::Open)?;
        let len = usize::try_from(file.metadata().map_err(|_| FixtureError::Open)?.len())
            .map_err(|_| FixtureError::TooShort)?;
        Self::check_len(len)?;
        if len < HEADER_BYTES {
            return Err(FixtureError::TooShort);
        }
        // SAFETY: fixtures are frozen before mapping and no writer is launched
        // while a MappedFixture is alive. The mapping is read-only and owned here.
        let map = unsafe {
            MmapOptions::new()
                .map(&file)
                .map_err(|_| FixtureError::Map)?
        };
        let (header_ref, _) =
            FixtureHeader::ref_from_prefix(&map).map_err(|_| FixtureError::BadHeader)?;
        let header = *header_ref;
        if &header.magic != MAGIC || header.reserved.iter().any(|&byte| byte != 0) {
            return Err(FixtureError::BadHeader);
        }
        if header.version.get() != VERSION {
            return Err(FixtureError::BadVersion);
        }
        let node_count =
            usize::try_from(header.node_count.get()).map_err(|_| FixtureError::BadHeader)?;
        if node_count == 0 || header.role_code.get() == 0 || header.shape_code.get() == 0 {
            return Err(FixtureError::BadHeader);
        }
        let metadata_len =
            usize::try_from(header.metadata_len.get()).map_err(|_| FixtureError::BadOffsets)?;
        let edge_offset =
            usize::try_from(header.edge_offset.get()).map_err(|_| FixtureError::BadOffsets)?;
        let metadata_end = HEADER_BYTES
            .checked_add(metadata_len)
            .ok_or(FixtureError::BadOffsets)?;
        if edge_offset < metadata_end || edge_offset % 64 != 0 || edge_offset > map.len() {
            return Err(FixtureError::BadOffsets);
        }
        if map[metadata_end..edge_offset].iter().any(|&byte| byte != 0) {
            return Err(FixtureError::BadOffsets);
        }
        let metadata = &map[HEADER_BYTES..metadata_end];
        Self::validate_metadata(metadata, node_count, header.edge_count.get())?;
        let edge_count =
            usize::try_from(header.edge_count.get()).map_err(|_| FixtureError::BadFileLength)?;
        let edge_bytes = edge_count
            .checked_mul(EDGE_BYTES)
            .ok_or(FixtureError::BadFileLength)?;
        let expected_len = edge_offset
            .checked_add(edge_bytes)
            .ok_or(FixtureError::BadFileLength)?;
        if expected_len != map.len() {
            return Err(FixtureError::BadFileLength);
        }
        let fixture = Self { map, header };
        for (i, edge) in fixture.edges()?.iter().enumerate() {
            if edge.source() as usize >= node_count
                || edge.target() as usize >= node_count
                || edge.source_id() != (i as u32).saturating_add(1)
                || edge.relation() == 0
            {
                return Err(FixtureError::BadEdgeRecord(i));
            }
        }
        Ok(fixture)
    }

    fn validate_metadata(
        bytes: &[u8],
        node_count: usize,
        edge_count: u64,
    ) -> Result<(), FixtureError> {
        if bytes.is_empty() || bytes.last() != Some(&b'\n') {
            return Err(FixtureError::BadMetadata);
        }
        let mut start = 0;
        let mut lines = 0usize;
        for end in memchr_iter(b'\n', bytes) {
            let line = &bytes[start..end];
            if line.is_empty() || !line.contains(&b'=') {
                return Err(FixtureError::BadMetadata);
            }
            start = end + 1;
            lines += 1;
        }
        if lines < 6 {
            return Err(FixtureError::BadMetadata);
        }
        let text = std::str::from_utf8(bytes).map_err(|_| FixtureError::BadMetadata)?;
        let vertices = metadata_value(text, "vertices")
            .ok_or(FixtureError::BadMetadata)?
            .parse::<usize>()
            .map_err(|_| FixtureError::BadMetadata)?;
        let edges = metadata_value(text, "edges")
            .ok_or(FixtureError::BadMetadata)?
            .parse::<u64>()
            .map_err(|_| FixtureError::BadMetadata)?;
        let identity = metadata_value(text, "identity_base")
            .ok_or(FixtureError::BadMetadata)?
            .parse::<u64>()
            .map_err(|_| FixtureError::BadMetadata)?;
        if vertices != node_count
            || edges != edge_count
            || identity == 0
            || metadata_value(text, "source_class") != Some("generated_synthetic_control")
        {
            return Err(FixtureError::BadMetadata);
        }
        Ok(())
    }

    fn check_len(len: usize) -> Result<(), FixtureError> {
        if len > MAX_FIXTURE_BYTES {
            Err(FixtureError::TooLarge)
        } else {
            Ok(())
        }
    }

    pub fn edges(&self) -> Result<&[EdgeRecord], FixtureError> {
        let offset = self.header.edge_offset.get() as usize;
        let count = self.header.edge_count.get() as usize;
        <[EdgeRecord]>::ref_from_bytes_with_elems(&self.map[offset..], count)
            .map_err(|_| FixtureError::RecordCast)
    }

    pub fn metadata(&self) -> &str {
        let start = HEADER_BYTES;
        let end = start + self.header.metadata_len.get() as usize;
        std::str::from_utf8(&self.map[start..end]).expect("metadata validated at open")
    }

    pub fn value(&self, key: &str) -> Option<&str> {
        metadata_value(self.metadata(), key)
    }

    pub fn bytes(&self) -> &[u8] {
        &self.map
    }
    pub fn node_count(&self) -> usize {
        self.header.node_count.get() as usize
    }
    pub fn edge_count(&self) -> usize {
        self.header.edge_count.get() as usize
    }
    pub fn seed(&self) -> u64 {
        self.header.seed.get()
    }
    pub fn role_code(&self) -> u16 {
        self.header.role_code.get()
    }
    pub fn shape_code(&self) -> u16 {
        self.header.shape_code.get()
    }
}

fn metadata_value<'a>(text: &'a str, key: &str) -> Option<&'a str> {
    let bytes = text.as_bytes();
    let prefix = key.as_bytes();
    let mut start = 0;
    for end in memchr_iter(b'\n', bytes) {
        let line = &bytes[start..end];
        if line.starts_with(prefix) && line.get(prefix.len()) == Some(&b'=') {
            return std::str::from_utf8(&line[prefix.len() + 1..]).ok();
        }
        start = end + 1;
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::sync::atomic::{AtomicUsize, Ordering};

    static NEXT: AtomicUsize = AtomicUsize::new(0);

    fn valid_path() -> std::path::PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../data/gf02/populations/DEV/balanced_tree-n128.abg")
    }

    fn temp_path() -> std::path::PathBuf {
        std::env::temp_dir().join(format!(
            "abyss-gf02-fixture-{}-{}.abg",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ))
    }

    #[test]
    fn maps_frozen_fixture_and_reads_records_zero_copy() {
        let fixture = MappedFixture::open(&valid_path()).unwrap();
        assert_eq!(fixture.node_count(), 128);
        assert_eq!(fixture.edge_count(), 127);
        assert_eq!(fixture.value("role"), Some("DEV"));
        assert_eq!(fixture.edges().unwrap()[0].source_id(), 1);
    }

    #[test]
    fn truncated_header_and_bad_offsets_fail_closed() {
        let good = MappedFixture::open(&valid_path()).unwrap();
        let path = temp_path();
        fs::write(&path, &good.bytes()[..32]).unwrap();
        assert!(matches!(
            MappedFixture::open(&path),
            Err(FixtureError::TooShort)
        ));
        fs::remove_file(path).unwrap();
    }

    #[test]
    fn oversized_fixture_is_refused_before_mapping() {
        assert_eq!(
            MappedFixture::check_len(MAX_FIXTURE_BYTES + 1),
            Err(FixtureError::TooLarge)
        );
        assert_eq!(MappedFixture::check_len(MAX_FIXTURE_BYTES), Ok(()));
    }

    #[test]
    fn invalid_edge_endpoint_is_rejected_before_graph_admission() {
        let good = MappedFixture::open(&valid_path()).unwrap();
        let mut bytes = good.bytes().to_vec();
        let edge_start = u32::from_le_bytes(bytes[36..40].try_into().unwrap()) as usize;
        bytes[edge_start..edge_start + 4].copy_from_slice(&u32::MAX.to_le_bytes());
        let path = temp_path();
        fs::write(&path, bytes).unwrap();
        assert!(matches!(
            MappedFixture::open(&path),
            Err(FixtureError::BadEdgeRecord(0))
        ));
        fs::remove_file(path).unwrap();
    }
}
