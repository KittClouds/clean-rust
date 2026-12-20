use abyss_chiasma_folded_eye_f01_r::fixed::{Edit, Fixed};
use bytemuck::cast_slice;
use memmap2::Mmap;
use sha2::{Digest, Sha256};
use smallvec::SmallVec;
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::Path;

pub const RECORD_BYTES: usize = 16 * 1024;
pub const SEGMENT_BYTES: usize = 4 * 1024;
pub const MAX_DIM: usize = 768;
pub const STREAM: u64 = 71;
pub const BRANCH: u64 = 9;
pub const GENERATION: u64 = 3;
pub const RESIDUAL: u64 = 0;

#[derive(Clone, Debug)]
pub struct CaseMeta {
    pub population: String,
    pub id: u32,
    pub dimension: usize,
    pub q_edits: SmallVec<[Edit; 8]>,
    pub x_edits: SmallVec<[Edit; 8]>,
}

fn parse_edits(s: &str) -> Result<SmallVec<[Edit; 8]>, String> {
    let mut out = SmallVec::new();
    if s.is_empty() { return Ok(out); }
    for pair in s.split(',') {
        let (index, bits) = pair.split_once(':').ok_or("edit syntax")?;
        out.push(Edit {
            index: index.parse::<usize>().map_err(|e| e.to_string())?,
            bits: u32::from_str_radix(bits, 16).map_err(|e| e.to_string())?,
        });
    }
    Ok(out)
}

pub fn load_metadata(path: &Path) -> Result<Vec<CaseMeta>, String> {
    let text = fs::read_to_string(path).map_err(|e| format!("fixture read: {e}"))?;
    let mut out = Vec::with_capacity(text.lines().count());
    for line in text.lines().filter(|line| !line.is_empty()) {
        let fields: Vec<_> = line.split('|').collect();
        if fields.len() != 7 { return Err("fixture width".into()); }
        let id = fields[1].parse::<u32>().map_err(|e| e.to_string())?;
        let dimension = fields[2].parse::<usize>().map_err(|e| e.to_string())?;
        if dimension == 0 || dimension > MAX_DIM { return Err("dimension outside admitted fixture contract".into()); }
        let q_edits = parse_edits(fields[5])?;
        let x_edits = parse_edits(fields[6])?;
        for edit in q_edits.iter().chain(&x_edits) {
            if edit.index >= dimension { return Err("edit index out of range".into()); }
        }
        for edits in [&q_edits, &x_edits] {
            if edits.windows(2).any(|pair| pair[0].index >= pair[1].index) {
                return Err("fixture edits must be strictly ordered".into());
            }
        }
        out.push(CaseMeta { population: fields[0].to_owned(), id, dimension, q_edits, x_edits });
    }
    Ok(out)
}

fn parse_bits(s: &str) -> Result<Vec<u32>, String> {
    if s.is_empty() { return Ok(Vec::new()); }
    s.split(',').map(|v| u32::from_str_radix(v, 16).map_err(|e| e.to_string())).collect()
}

pub fn stage_fixture(fixture: &Path, slab: &Path) -> Result<(usize, u64, String), String> {
    let text = fs::read_to_string(fixture).map_err(|e| format!("fixture read: {e}"))?;
    let mut file = File::create(slab).map_err(|e| format!("slab create: {e}"))?;
    let mut count = 0usize;
    let mut hasher = Sha256::new();
    for line in text.lines().filter(|line| !line.is_empty()) {
        let fields: Vec<_> = line.split('|').collect();
        if fields.len() != 7 { return Err("fixture width".into()); }
        let dim = fields[2].parse::<usize>().map_err(|e| e.to_string())?;
        if dim == 0 || dim > MAX_DIM { return Err("dimension outside admitted fixture contract".into()); }
        let q = parse_bits(fields[3])?;
        let x = parse_bits(fields[4])?;
        if q.len() != dim || x.len() != dim { return Err("fixture dimension".into()); }
        let qe = parse_edits(fields[5])?;
        let xe = parse_edits(fields[6])?;
        let mut q2 = q.clone();
        let mut x2 = x.clone();
        for edit in &qe { q2[edit.index] = edit.bits; }
        for edit in &xe { x2[edit.index] = edit.bits; }
        let mut record = [0u8; RECORD_BYTES];
        for (slot, values) in [&q, &x, &q2, &x2].into_iter().enumerate() {
            let start = slot * SEGMENT_BYTES;
            for (i, bits) in values.iter().enumerate() {
                record[start + i * 4..start + i * 4 + 4].copy_from_slice(&bits.to_le_bytes());
            }
        }
        file.write_all(&record).map_err(|e| format!("slab write: {e}"))?;
        hasher.update(record);
        count += 1;
    }
    file.sync_all().map_err(|e| format!("slab sync: {e}"))?;
    let digest = hex(&hasher.finalize());
    Ok((count, (count * RECORD_BYTES) as u64, digest))
}

#[derive(Clone, Copy)]
#[repr(align(4096))]
struct AlignedRecord([u8; RECORD_BYTES]);

pub enum Source {
    Warm(Mmap),
    Cold(File),
}

impl Source {
    pub fn open(path: &Path, cold: bool) -> Result<Self, String> {
        if cold {
            #[cfg(windows)]
            {
                use std::os::windows::fs::OpenOptionsExt;
                const FILE_FLAG_NO_BUFFERING: u32 = 0x2000_0000;
                let file = OpenOptions::new().read(true).custom_flags(FILE_FLAG_NO_BUFFERING).open(path)
                    .map_err(|e| format!("unbuffered open: {e}"))?;
                if file.metadata().map_err(|e| e.to_string())?.len() % RECORD_BYTES as u64 != 0 {
                    return Err("unbuffered slab size is not record aligned".into());
                }
                Ok(Self::Cold(file))
            }
            #[cfg(not(windows))]
            { Err("FILE_FLAG_NO_BUFFERING requires Windows".into()) }
        } else {
            let file = File::open(path).map_err(|e| format!("warm open: {e}"))?;
            // SAFETY: read-only mapping remains backed by the live File during construction.
            let map = unsafe { memmap2::MmapOptions::new().map(&file) }.map_err(|e| format!("mmap: {e}"))?;
            if map.len() % RECORD_BYTES != 0 { return Err("warm slab size is not record aligned".into()); }
            Ok(Self::Warm(map))
        }
    }

    pub fn old_vectors(&mut self, row: usize, dim: usize) -> Result<(Vec<u32>, Vec<u32>), String> {
        let start = row.checked_mul(RECORD_BYTES).ok_or("row offset overflow")?;
        match self {
            Self::Warm(map) => {
                let qbytes = map.get(start..start + SEGMENT_BYTES).ok_or("q segment short")?;
                let xstart = start + SEGMENT_BYTES;
                let xbytes = map.get(xstart..xstart + SEGMENT_BYTES).ok_or("x segment short")?;
                let q = cast_slice::<u8, u32>(qbytes).get(..dim).ok_or("q segment short")?.iter().copied().map(u32::from_le).collect();
                let x = cast_slice::<u8, u32>(xbytes).get(..dim).ok_or("x segment short")?.iter().copied().map(u32::from_le).collect();
                Ok((q, x))
            }
            Self::Cold(file) => {
                let mut aligned = AlignedRecord([0; RECORD_BYTES]);
                file.seek(SeekFrom::Start(start as u64)).map_err(|e| format!("cold seek q: {e}"))?;
                file.read_exact(&mut aligned.0[..SEGMENT_BYTES]).map_err(|e| format!("cold read q: {e}"))?;
                let q: Vec<u32> = cast_slice::<u8, u32>(&aligned.0[..SEGMENT_BYTES]).get(..dim).ok_or("q segment short")?.iter().copied().map(u32::from_le).collect();
                file.seek(SeekFrom::Start((start + SEGMENT_BYTES) as u64)).map_err(|e| format!("cold seek x: {e}"))?;
                file.read_exact(&mut aligned.0[..SEGMENT_BYTES]).map_err(|e| format!("cold read x: {e}"))?;
                let x: Vec<u32> = cast_slice::<u8, u32>(&aligned.0[..SEGMENT_BYTES]).get(..dim).ok_or("x segment short")?.iter().copied().map(u32::from_le).collect();
                Ok((q, x))
            }
        }
    }

    pub fn direct_scores(&mut self, row: usize, dim: usize) -> Result<(Fixed<20>, Fixed<20>), String> {
        let start = row.checked_mul(RECORD_BYTES).ok_or("row offset overflow")?;
        let calculate = |record: &[u8]| -> Result<(Fixed<20>, Fixed<20>), String> {
            let all = cast_slice::<u8, u32>(record);
            let vals = |slot: usize| -> Result<&[u32], String> {
                let from = slot * SEGMENT_BYTES / 4;
                all.get(from..from + dim).ok_or_else(|| "direct segment short".to_string())
            };
            let q0 = vals(0)?; let x0 = vals(1)?; let q1 = vals(2)?; let x1 = vals(3)?;
            #[cfg(target_endian = "little")]
            let (before, after) = (
                Fixed::<20>::recompute(q0, x0).map_err(|e| format!("direct before: {e:?}"))?,
                Fixed::<20>::recompute(q1, x1).map_err(|e| format!("direct after: {e:?}"))?,
            );
            #[cfg(target_endian = "big")]
            let (before, after) = {
                let decode = |v: &[u32]| v.iter().copied().map(u32::from_le).collect::<Vec<_>>();
                (Fixed::<20>::recompute(&decode(q0), &decode(x0)).map_err(|e| format!("direct before: {e:?}"))?,
                 Fixed::<20>::recompute(&decode(q1), &decode(x1)).map_err(|e| format!("direct after: {e:?}"))?)
            };
            Ok((before, after))
        };
        match self {
            Self::Warm(map) => calculate(map.get(start..start + RECORD_BYTES).ok_or("direct row out of range")?),
            Self::Cold(file) => {
                let mut aligned = AlignedRecord([0; RECORD_BYTES]);
                file.seek(SeekFrom::Start(start as u64)).map_err(|e| format!("cold direct seek: {e}"))?;
                file.read_exact(&mut aligned.0).map_err(|e| format!("cold direct read: {e}"))?;
                calculate(&aligned.0)
            }
        }
    }
}

pub fn apply_edits(old: &[u32], edits: &[Edit]) -> Result<Vec<u32>, String> {
    let mut out = old.to_vec();
    for edit in edits {
        if edit.index >= out.len() { return Err("edit out of range".into()); }
        out[edit.index] = edit.bits;
    }
    Ok(out)
}

pub fn sparse_delta(q: &[u32], x: &[u32], q_edits: &[Edit], x_edits: &[Edit]) -> Result<Fixed<20>, String> {
    if q.len() != x.len() { return Err("old vector dimension mismatch".into()); }
    let mut qi = 0usize;
    let mut xi = 0usize;
    let mut total = Fixed::<20>::zero();
    while qi < q_edits.len() || xi < x_edits.len() {
        let q_index = q_edits.get(qi).map(|e| e.index).unwrap_or(usize::MAX);
        let x_index = x_edits.get(xi).map(|e| e.index).unwrap_or(usize::MAX);
        let index = q_index.min(x_index);
        if index >= q.len() { return Err("sparse edit index out of range".into()); }
        let q_new = if q_index == index { let v = q_edits[qi].bits; qi += 1; v } else { q[index] };
        let x_new = if x_index == index { let v = x_edits[xi].bits; xi += 1; v } else { x[index] };
        if qi > 0 && qi < q_edits.len() && q_edits[qi - 1].index >= q_edits[qi].index { return Err("q edits not strictly sorted".into()); }
        if xi > 0 && xi < x_edits.len() && x_edits[xi - 1].index >= x_edits[xi].index { return Err("x edits not strictly sorted".into()); }
        let old = Fixed::<20>::product(q[index], x[index]).map_err(|e| format!("old product: {e:?}"))?;
        let new = Fixed::<20>::product(q_new, x_new).map_err(|e| format!("new product: {e:?}"))?;
        total = total.add(new.sub(old).map_err(|e| format!("product difference: {e:?}"))?)
            .map_err(|e| format!("delta accumulation: {e:?}"))?;
    }
    Ok(total)
}

#[derive(Clone, Debug)]
pub struct WireReceipt {
    pub row: u32,
    pub id: u32,
    pub dimension: u32,
    pub from_epoch: u64,
    pub to_epoch: u64,
    pub q_edits: SmallVec<[Edit; 8]>,
    pub x_edits: SmallVec<[Edit; 8]>,
    pub after_bits: u32,
}

pub fn encode_wire(w: &WireReceipt) -> Vec<u8> {
    let mut b = Vec::with_capacity(64 + (w.q_edits.len() + w.x_edits.len()) * 12);
    b.extend_from_slice(b"CHIA2R\0\0");
    b.extend_from_slice(&STREAM.to_le_bytes());
    b.extend_from_slice(&BRANCH.to_le_bytes());
    b.extend_from_slice(&GENERATION.to_le_bytes());
    b.extend_from_slice(&w.row.to_le_bytes());
    b.extend_from_slice(&w.id.to_le_bytes());
    b.extend_from_slice(&w.dimension.to_le_bytes());
    b.extend_from_slice(&w.from_epoch.to_le_bytes());
    b.extend_from_slice(&w.to_epoch.to_le_bytes());
    b.extend_from_slice(&RESIDUAL.to_le_bytes());
    b.extend_from_slice(&w.after_bits.to_le_bytes());
    for edits in [&w.q_edits, &w.x_edits] {
        b.extend_from_slice(&(edits.len() as u32).to_le_bytes());
        for e in edits { b.extend_from_slice(&(e.index as u32).to_le_bytes()); b.extend_from_slice(&e.bits.to_le_bytes()); }
    }
    b
}

pub fn decode_wire(bytes: &[u8]) -> Result<WireReceipt, String> {
    let mut c = Cursor { bytes, at: 0 };
    if c.take(8)? != b"CHIA2R\0\0" { return Err("wire magic".into()); }
    if c.u64()? != STREAM || c.u64()? != BRANCH || c.u64()? != GENERATION { return Err("wire identity".into()); }
    let row = c.u32()?; let id = c.u32()?; let dimension = c.u32()?;
    let from_epoch = c.u64()?; let to_epoch = c.u64()?;
    if c.u64()? != RESIDUAL { return Err("wire residual contract".into()); }
    let after_bits = c.u32()?;
    let mut read_edits = || -> Result<SmallVec<[Edit; 8]>, String> {
        let n = c.u32()? as usize;
        if n > MAX_DIM { return Err("edit count ceiling".into()); }
        let mut out = SmallVec::with_capacity(n);
        for _ in 0..n { out.push(Edit { index: c.u32()? as usize, bits: c.u32()? }); }
        Ok(out)
    };
    let q_edits = read_edits()?; let x_edits = read_edits()?;
    if c.at != bytes.len() { return Err("wire trailing bytes".into()); }
    if dimension as usize > MAX_DIM || from_epoch.checked_add(1) != Some(to_epoch) { return Err("wire epoch or dimension".into()); }
    for edits in [&q_edits, &x_edits] {
        let mut prev = None;
        for e in edits {
            if prev.is_some_and(|p| p >= e.index) { return Err("wire edit order".into()); }
            if e.index >= dimension as usize { return Err("wire edit range".into()); }
            prev = Some(e.index);
        }
    }
    Ok(WireReceipt { row, id, dimension, from_epoch, to_epoch, q_edits, x_edits, after_bits })
}

struct Cursor<'a> { bytes: &'a [u8], at: usize }
impl<'a> Cursor<'a> {
    fn take(&mut self, n: usize) -> Result<&'a [u8], String> {
        let end = self.at.checked_add(n).ok_or("wire offset overflow")?;
        let s = self.bytes.get(self.at..end).ok_or("truncated wire")?;
        self.at = end; Ok(s)
    }
    fn u32(&mut self) -> Result<u32, String> { Ok(u32::from_le_bytes(self.take(4)?.try_into().unwrap())) }
    fn u64(&mut self) -> Result<u64, String> { Ok(u64::from_le_bytes(self.take(8)?.try_into().unwrap())) }
}

pub fn sha256(bytes: &[u8]) -> [u8; 32] { Sha256::digest(bytes).into() }
pub fn hex(bytes: &[u8]) -> String { bytes.iter().map(|b| format!("{b:02x}")).collect() }

pub fn after_score(before: Fixed<20>, delta: Fixed<20>) -> Result<Fixed<20>, String> {
    before.add(delta).map_err(|e| format!("after accumulation: {e:?}"))
}

pub fn write_checkpoint(path: &Path, generation: u64, branch: u64, q: &[u32], x: &[u32]) -> Result<usize, String> {
    let bytes = chiasma_f01r_phase_h_a003::checkpoint_encode(generation, branch, q, x)?;
    fs::write(path, &bytes).map_err(|e| format!("checkpoint write: {e}"))?;
    Ok(bytes.len())
}

#[cfg(test)]
mod tests {
    use super::*;
    const ONE: u32 = 0x3f80_0000;

    #[test]
    fn wire_round_trip_preserves_identity_and_signed_zero_edit() {
        let mut q = SmallVec::new();
        q.push(Edit { index: 0, bits: 0x8000_0000 });
        let wire = WireReceipt { row: 2, id: 8, dimension: 4, from_epoch: 3, to_epoch: 4, q_edits: q, x_edits: SmallVec::new(), after_bits: 0 };
        let bytes = encode_wire(&wire);
        let got = decode_wire(&bytes).unwrap();
        assert_eq!(got.q_edits[0].bits, 0x8000_0000);
        assert_eq!((got.row, got.id, got.from_epoch, got.to_epoch), (2, 8, 3, 4));
    }

    #[test]
    fn sparse_bilinear_delta_matches_independent_full_recomputation() {
        let q = [ONE, 0x4000_0000, 0xbf80_0000];
        let x = [0x3f00_0000, ONE, 0x3f80_0000];
        let qe = [Edit { index: 0, bits: 0x8000_0000 }];
        let xe = [Edit { index: 1, bits: 0xc000_0000 }];
        let q2 = apply_edits(&q, &qe).unwrap();
        let x2 = apply_edits(&x, &xe).unwrap();
        let a = Fixed::<20>::recompute(&q, &x).unwrap();
        let b = Fixed::<20>::recompute(&q2, &x2).unwrap();
        assert_eq!(after_score(a, sparse_delta(&q, &x, &qe, &xe).unwrap()).unwrap(), b);
    }

    #[test]
    fn malformed_wire_fails_closed() {
        let wire = WireReceipt { row: 0, id: 1, dimension: 1, from_epoch: 0, to_epoch: 1, q_edits: SmallVec::new(), x_edits: SmallVec::new(), after_bits: 0 };
        let mut bytes = encode_wire(&wire);
        bytes.pop();
        assert!(decode_wire(&bytes).is_err());
    }
}
