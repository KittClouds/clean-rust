use std::{fs::File, path::Path};

use bytemuck::{Pod, Zeroable};
use memchr::memmem;
use memmap2::{Mmap, MmapOptions};
use thiserror::Error;

pub const MAX_N: usize = 16_384;
pub const MAX_D: usize = 128;
pub const MAX_Q: usize = 16;
pub const MAX_FILE: usize = 32 * 1024 * 1024;

#[derive(Debug, Error)]
pub enum FixtureError {
    #[error("fixture IO: {0}")]
    Io(#[from] std::io::Error),
    #[error("fixture refused: {0}")]
    Invalid(&'static str),
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
pub struct Edge {
    pub source: u32,
    pub target: u32,
    pub kind: u16,
    pub flags: u16,
}

pub struct NumericFixture {
    map: Mmap,
    pub n: usize,
    pub d: usize,
    pub nq: usize,
    pub edge_count: usize,
    pub role: u32,
    pub family: u32,
    query_offset: usize,
    edge_offset: usize,
}

impl NumericFixture {
    pub fn open(path: impl AsRef<Path>) -> Result<Self, FixtureError> {
        let file = File::open(path)?;
        let len = usize::try_from(file.metadata()?.len())
            .map_err(|_| FixtureError::Invalid("file length overflow"))?;
        if len > MAX_FILE || len < 68 {
            return Err(FixtureError::Invalid("file length outside admitted range"));
        }
        // Mapping is deliberately after the byte/count cap: malformed large files are refused pre-map.
        let map = unsafe { MmapOptions::new().map(&file)? };
        let b = &map[..];
        if &b[0..8] != b"DE01POP1" || u16le(b, 8)? != 1 || u16le(b, 10)? != 64 {
            return Err(FixtureError::Invalid(
                "magic, version or header size mismatch",
            ));
        }
        let n = u32le(b, 12)? as usize;
        let d = u32le(b, 16)? as usize;
        let nq = u32le(b, 20)? as usize;
        let edge_count = u32le(b, 24)? as usize;
        let role = u32le(b, 28)?;
        let family = u32le(b, 32)?;
        let query_offset = usize::try_from(u64le(b, 36)?)
            .map_err(|_| FixtureError::Invalid("query offset overflow"))?;
        let edge_offset = usize::try_from(u64le(b, 44)?)
            .map_err(|_| FixtureError::Invalid("edge offset overflow"))?;
        if n == 0
            || n > MAX_N
            || d == 0
            || d > MAX_D
            || nq == 0
            || nq > MAX_Q
            || edge_count > n.saturating_mul(4)
        {
            return Err(FixtureError::Invalid(
                "population count outside admitted range",
            ));
        }
        let coords_end = 64usize
            .checked_add(
                n.checked_mul(d)
                    .and_then(|x| x.checked_mul(2))
                    .ok_or(FixtureError::Invalid("coordinate length overflow"))?,
            )
            .ok_or(FixtureError::Invalid("coordinate end overflow"))?;
        let query_bytes = nq
            .checked_mul(d)
            .and_then(|x| x.checked_mul(2))
            .ok_or(FixtureError::Invalid("query length overflow"))?;
        let expected_edge_offset = (query_offset
            .checked_add(query_bytes)
            .ok_or(FixtureError::Invalid("query end overflow"))?
            + 3)
            & !3;
        let edge_bytes = edge_count
            .checked_mul(12)
            .ok_or(FixtureError::Invalid("edge length overflow"))?;
        let end = edge_offset
            .checked_add(edge_bytes)
            .ok_or(FixtureError::Invalid("edge end overflow"))?;
        if query_offset != coords_end
            || edge_offset != expected_edge_offset
            || end.checked_add(4) != Some(b.len())
        {
            return Err(FixtureError::Invalid("offset/layout/length mismatch"));
        }
        if memmem::find(&b[edge_offset..end], b"END1").is_some() || &b[end..] != b"END1" {
            return Err(FixtureError::Invalid("footer mismatch"));
        }
        Ok(Self {
            map,
            n,
            d,
            nq,
            edge_count,
            role,
            family,
            query_offset,
            edge_offset,
        })
    }

    pub fn vectors(&self) -> &[i16] {
        let end = self.query_offset;
        bytemuck::try_cast_slice(&self.map[64..end]).expect("validated aligned i16 vector payload")
    }

    pub fn queries(&self) -> &[i16] {
        let end = self.query_offset + self.nq * self.d * 2;
        bytemuck::try_cast_slice(&self.map[self.query_offset..end])
            .expect("validated aligned i16 query payload")
    }

    pub fn edges(&self) -> &[Edge] {
        let end = self.edge_offset + self.edge_count * 12;
        bytemuck::try_cast_slice(&self.map[self.edge_offset..end])
            .expect("validated aligned edge payload")
    }

    pub fn vector(&self, id: usize) -> Option<&[i16]> {
        let start = id.checked_mul(self.d)?;
        self.vectors().get(start..start + self.d)
    }

    pub fn query(&self, id: usize) -> Option<&[i16]> {
        let start = id.checked_mul(self.d)?;
        self.queries().get(start..start + self.d)
    }
}

fn u16le(b: &[u8], i: usize) -> Result<u16, FixtureError> {
    let v = b
        .get(i..i + 2)
        .ok_or(FixtureError::Invalid("short header"))?;
    Ok(u16::from_le_bytes([v[0], v[1]]))
}
fn u32le(b: &[u8], i: usize) -> Result<u32, FixtureError> {
    let v = b
        .get(i..i + 4)
        .ok_or(FixtureError::Invalid("short header"))?;
    Ok(u32::from_le_bytes([v[0], v[1], v[2], v[3]]))
}
fn u64le(b: &[u8], i: usize) -> Result<u64, FixtureError> {
    let v = b
        .get(i..i + 8)
        .ok_or(FixtureError::Invalid("short header"))?;
    Ok(u64::from_le_bytes([
        v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7],
    ]))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        fs,
        time::{SystemTime, UNIX_EPOCH},
    };

    fn temp_file(tag: &str) -> std::path::PathBuf {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!("de01-{tag}-{}-{nonce}.bin", std::process::id()))
    }

    #[test]
    fn truncated_fixture_refuses_before_mapping() {
        let p = temp_file("truncated");
        fs::write(&p, b"DE01POP1").unwrap();
        assert!(matches!(
            NumericFixture::open(&p),
            Err(FixtureError::Invalid(_))
        ));
        let _ = fs::remove_file(p);
    }

    #[test]
    fn malformed_offset_refuses_after_bounded_map() {
        let source = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../data/frozen/numeric-dev-isotropic.de01");
        let mut bytes = fs::read(source).unwrap();
        bytes[36..44].copy_from_slice(&u64::MAX.to_le_bytes());
        let p = temp_file("offset");
        fs::write(&p, bytes).unwrap();
        assert!(matches!(
            NumericFixture::open(&p),
            Err(FixtureError::Invalid(_))
        ));
        let _ = fs::remove_file(p);
    }
}
