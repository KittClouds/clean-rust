//! IDX-COLD-01: positional storage layouts for the five positional namespaces.
//!
//! Logical record per occurrence: `(field, position, segment)`; logical record per span: the
//! occurrences of one term in one document, in stored order. The historical layout (`NestedIdx`)
//! keeps a nested per-document directory of `(term, start, length)` triples and one flat pool of
//! `DensePos` occurrences. The three alternatives are representations of the same logical records:
//!
//! * `FlatIdx` (IDX-P0): CSR offsets, exact-capacity vectors, uncompressed triples and occurrences.
//! * `SpanIdx` (IDX-P1): CSR directory of `(term, byte offset, count)`; each span is independently
//!   encoded as a varint stream, decoded selectively.
//! * `StreamIdx` (IDX-P2): one encoded stream per document covering all namespaces; term identifiers
//!   are delta-coded; per-namespace block offsets make namespace skipping constant time.
//!
//! Encoding of one span: `varint(count)` then, per occurrence in stored order, `varint((zz(dpos) << 1) | field)`
//! and `varint(zz(dseg))`, where `dpos` and `dseg` are differences from the previous occurrence in the
//! same span (signed, zigzag-coded). No value is reduced, reordered or dropped. Fields are checked
//! to lie in the supported domain {0, 1} (the only values the producer emits). Offsets are
//! checked against `u32::MAX`.

use crate::direct_runtime::DensePos;

/// Namespace indices: 0 lexical, 1 alias, 2 morphological, 3 stem, 4 compound.
pub const NS_COUNT: usize = 5;
pub const NS_NAMES: [&str; NS_COUNT] = ["lexical", "alias", "morph", "stem", "compound"];

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum CodecError {
    Truncated,
    VarintOverflow,
    FieldOutOfDomain(u16),
    PositionOutOfRange(i64),
    SegmentOutOfRange(i64),
    CountMismatch { expected: u32, found: u32 },
    TrailingBytes,
    OffsetOverflow(u64),
    NamespaceMissing,
}

/// Checked conversion of a length or byte offset to the 32-bit representation.
pub fn checked_u32(x: u64) -> Result<u32, CodecError> {
    u32::try_from(x).map_err(|_| CodecError::OffsetOverflow(x))
}

// ---------------------------------------------------------------------------------------------
// Primitive codec
// ---------------------------------------------------------------------------------------------

pub fn put_varint(out: &mut Vec<u8>, mut v: u64) {
    loop {
        let b = (v & 0x7f) as u8;
        v >>= 7;
        if v == 0 {
            out.push(b);
            return;
        }
        out.push(b | 0x80);
    }
}

pub fn get_varint(bytes: &[u8], pos: &mut usize) -> Result<u64, CodecError> {
    let mut shift = 0_u32;
    let mut v = 0_u64;
    loop {
        let b = *bytes.get(*pos).ok_or(CodecError::Truncated)?;
        *pos += 1;
        if shift >= 64 || (shift == 63 && b > 1) {
            return Err(CodecError::VarintOverflow);
        }
        v |= u64::from(b & 0x7f) << shift;
        if b & 0x80 == 0 {
            return Ok(v);
        }
        shift += 7;
    }
}

#[inline]
pub fn zigzag(d: i64) -> u64 {
    ((d << 1) ^ (d >> 63)) as u64
}

#[inline]
pub fn unzigzag(z: u64) -> i64 {
    ((z >> 1) as i64) ^ -((z & 1) as i64)
}

/// Encode one span (stored order preserved). Errors if a field is outside {0, 1}.
pub fn encode_span(occs: &[DensePos], out: &mut Vec<u8>) -> Result<(), CodecError> {
    put_varint(out, occs.len() as u64);
    let (mut pp, mut ps) = (0_i64, 0_i64);
    for o in occs {
        if o.field > 1 {
            return Err(CodecError::FieldOutOfDomain(o.field));
        }
        let pos = i64::from(o.pos);
        let seg = i64::from(o.seg);
        put_varint(out, (zigzag(pos - pp) << 1) | u64::from(o.field));
        put_varint(out, zigzag(seg - ps));
        pp = pos;
        ps = seg;
    }
    Ok(())
}

/// IDX-COLD-01 decode-work instrumentation. Diagnostic builds only (`idx_counters`); the timing
/// builds compile `note` to nothing.
#[cfg(feature = "idx_counters")]
pub mod counters {
    use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
    /// Spans whose occurrences were materialised (decoded, or looked up in a flat pool).
    pub static SPANS: AtomicU64 = AtomicU64::new(0);
    /// Occurrences materialised.
    pub static OCCS: AtomicU64 = AtomicU64::new(0);
    /// Bytes read: encoded span bytes for P1/P2; pool bytes (8 per occurrence) for P0 and nested.
    pub static BYTES: AtomicU64 = AtomicU64::new(0);
    /// Directory probes: binary-search steps (nested, flat, span) or block headers walked (stream).
    pub static DIR_STEPS: AtomicU64 = AtomicU64::new(0);
    pub fn reset() {
        for c in [&SPANS, &OCCS, &BYTES, &DIR_STEPS] {
            c.store(0, Relaxed);
        }
    }
    /// `[spans, occurrences, bytes, directory steps]`.
    pub fn snapshot() -> [u64; 4] {
        [SPANS.load(Relaxed), OCCS.load(Relaxed), BYTES.load(Relaxed), DIR_STEPS.load(Relaxed)]
    }
    pub fn note(spans: u64, occs: u64, bytes: u64, steps: u64) {
        SPANS.fetch_add(spans, Relaxed);
        OCCS.fetch_add(occs, Relaxed);
        BYTES.fetch_add(bytes, Relaxed);
        DIR_STEPS.fetch_add(steps, Relaxed);
    }
}

#[cfg(feature = "idx_counters")]
#[inline]
fn note(spans: u64, occs: u64, bytes: u64, steps: u64) {
    counters::note(spans, occs, bytes, steps);
}

#[cfg(not(feature = "idx_counters"))]
#[inline(always)]
fn note(_spans: u64, _occs: u64, _bytes: u64, _steps: u64) {}

/// Binary-search probes for a sorted slice of `len` entries.
#[inline]
fn probes(len: usize) -> u64 {
    u64::from(usize::BITS - len.leading_zeros())
}

/// Decode one span into `buf` (cleared first). `expected` is the directory count; a mismatch,
/// a range violation, a truncated stream or trailing bytes are errors.
pub fn decode_span(bytes: &[u8], expected: u32, buf: &mut Vec<DensePos>) -> Result<(), CodecError> {
    note(1, u64::from(expected), bytes.len() as u64, 0);
    buf.clear();
    let mut p = 0_usize;
    let count = get_varint(bytes, &mut p)?;
    if count != u64::from(expected) {
        return Err(CodecError::CountMismatch { expected, found: count as u32 });
    }
    let (mut pp, mut ps) = (0_i64, 0_i64);
    for i in 0..expected {
        let v = get_varint(bytes, &mut p)?;
        #[cfg(feature = "idx_defect_field")]
        let field_bit = 1 - (v & 1) as u16;
        #[cfg(not(feature = "idx_defect_field"))]
        let field_bit = (v & 1) as u16;
        #[cfg(feature = "idx_defect_delta")]
        let pos = pp + (v >> 1) as i64;
        #[cfg(not(feature = "idx_defect_delta"))]
        let pos = pp + unzigzag(v >> 1);
        if !(0..=i64::from(u32::MAX)).contains(&pos) {
            return Err(CodecError::PositionOutOfRange(pos));
        }
        let zs = get_varint(bytes, &mut p)?;
        #[cfg(feature = "idx_defect_seg")]
        let seg = ps;
        #[cfg(not(feature = "idx_defect_seg"))]
        let seg = ps + unzigzag(zs);
        if !(0..=i64::from(u16::MAX)).contains(&seg) {
            return Err(CodecError::SegmentOutOfRange(seg));
        }
        pp = pos;
        ps = seg;
        #[cfg(feature = "idx_defect_drop")]
        let skip = i == expected / 2;
        #[cfg(not(feature = "idx_defect_drop"))]
        let skip = false;
        if !skip {
            buf.push(DensePos { field: field_bit, pos: pos as u32, seg: seg as u16 });
        }
        #[cfg(feature = "idx_defect_dup")]
        if i == 0 {
            buf.push(DensePos { field: field_bit, pos: pos as u32, seg: seg as u16 });
        }
    }
    if p != bytes.len() {
        return Err(CodecError::TrailingBytes);
    }
    Ok(())
}

// ---------------------------------------------------------------------------------------------
// Layout interface
// ---------------------------------------------------------------------------------------------

/// Read interface shared by all layouts. `buf` is decoder scratch owned by the caller; layouts that
/// borrow their occurrences ignore it.
pub trait PosLayout {
    fn occ<'a>(&'a self, ns: usize, doc: usize, tid: u32, buf: &'a mut Vec<DensePos>) -> Result<&'a [DensePos], CodecError>;
    /// Visit every span of `(ns, doc)` in stored term order.
    fn for_each_span(&self, ns: usize, doc: usize, buf: &mut Vec<DensePos>, f: &mut dyn FnMut(u32, &[DensePos])) -> Result<(), CodecError>;
    /// Logical occurrence count of a span without decoding it (0 if absent).
    fn span_count(&self, ns: usize, doc: usize, tid: u32) -> u32;
    /// Allocation rows: (component, length bytes, capacity bytes).
    fn anatomy(&self) -> Vec<(String, usize, usize)>;
    /// Research-only exact-capacity treatment; non-selected layouts keep the default no-op.
    fn compact_exact_capacities(&mut self) {}
    fn n_docs(&self) -> usize;
}

// ---------------------------------------------------------------------------------------------
// Historical nested layout (IDX-R0)
// ---------------------------------------------------------------------------------------------

#[derive(Clone, Default)]
pub struct NestedNs {
    pub dir: Vec<Vec<(u32, u32, u32)>>,
    pub pool: Vec<DensePos>,
}

#[derive(Clone, Default)]
pub struct NestedIdx {
    pub ns: [NestedNs; NS_COUNT],
}

fn nested_find(dir: &[(u32, u32, u32)], pool: &[DensePos], tid: u32) -> Option<(usize, usize)> {
    let idx = dir.binary_search_by_key(&tid, |x| x.0).ok()?;
    let (_, st, ln) = dir[idx];
    Some((st as usize, ln as usize))
}

impl PosLayout for NestedIdx {
    fn occ<'a>(&'a self, ns: usize, doc: usize, tid: u32, _buf: &'a mut Vec<DensePos>) -> Result<&'a [DensePos], CodecError> {
        let n = self.ns.get(ns).ok_or(CodecError::NamespaceMissing)?;
        if n.dir.is_empty() {
            return Ok(&[]);
        }
        let dir = n.dir.get(doc).ok_or(CodecError::Truncated)?;
        note(0, 0, 0, probes(dir.len()));
        Ok(match nested_find(dir, &n.pool, tid) {
            Some((st, ln)) => {
                note(1, ln as u64, (ln * std::mem::size_of::<DensePos>()) as u64, 0);
                &n.pool[st..st + ln]
            }
            None => &[],
        })
    }

    fn for_each_span(&self, ns: usize, doc: usize, _buf: &mut Vec<DensePos>, f: &mut dyn FnMut(u32, &[DensePos])) -> Result<(), CodecError> {
        let n = self.ns.get(ns).ok_or(CodecError::NamespaceMissing)?;
        for &(tid, st, ln) in n.dir.get(doc).ok_or(CodecError::Truncated)? {
            f(tid, &n.pool[st as usize..(st + ln) as usize]);
        }
        Ok(())
    }

    fn span_count(&self, ns: usize, doc: usize, tid: u32) -> u32 {
        let n = &self.ns[ns];
        n.dir.get(doc).and_then(|d| d.binary_search_by_key(&tid, |x| x.0).ok().map(|i| d[i].2)).unwrap_or(0)
    }

    fn anatomy(&self) -> Vec<(String, usize, usize)> {
        let mut rows = Vec::new();
        for (i, n) in self.ns.iter().enumerate() {
            let len_b = n.dir.len() * std::mem::size_of::<Vec<(u32, u32, u32)>>() + n.dir.iter().map(|d| d.len() * 12).sum::<usize>();
            let cap_b = n.dir.capacity() * std::mem::size_of::<Vec<(u32, u32, u32)>>() + n.dir.iter().map(|d| d.capacity() * 12).sum::<usize>();
            rows.push((format!("{}_doc_directory", NS_NAMES[i]), len_b, cap_b));
            rows.push((format!("{}_position_pool", NS_NAMES[i]), n.pool.len() * 8, n.pool.capacity() * 8));
        }
        rows
    }

    fn n_docs(&self) -> usize {
        self.ns[0].dir.len()
    }
}

// ---------------------------------------------------------------------------------------------
// IDX-P0: flattened CSR layout, exact capacities, uncompressed records
// ---------------------------------------------------------------------------------------------

#[derive(Clone, Default)]
pub struct FlatNs {
    /// Per-document offsets into `dir`; length n + 1.
    pub off: Vec<u32>,
    /// `(term, start, length)` into `pool`, sorted by term within each document.
    pub dir: Vec<(u32, u32, u32)>,
    pub pool: Vec<DensePos>,
}

#[derive(Clone, Default)]
pub struct FlatIdx {
    pub ns: [FlatNs; NS_COUNT],
}

impl FlatIdx {
    pub fn from_nested(n: NestedIdx) -> Result<Self, CodecError> {
        let mut out: [FlatNs; NS_COUNT] = Default::default();
        for (i, src) in n.ns.into_iter().enumerate() {
            let docs = src.dir.len();
            let total_dir: usize = src.dir.iter().map(Vec::len).sum();
            let mut off = Vec::with_capacity(docs + 1);
            let mut dir = Vec::with_capacity(total_dir);
            off.push(0_u32);
            for d in &src.dir {
                dir.extend_from_slice(d);
                off.push(checked_u32(dir.len() as u64)?);
            }
            let mut pool = src.pool;
            pool.shrink_to_fit();
            out[i] = FlatNs { off, dir, pool };
        }
        Ok(FlatIdx { ns: out })
    }
}

impl PosLayout for FlatIdx {
    fn occ<'a>(&'a self, ns: usize, doc: usize, tid: u32, _buf: &'a mut Vec<DensePos>) -> Result<&'a [DensePos], CodecError> {
        let n = self.ns.get(ns).ok_or(CodecError::NamespaceMissing)?;
        if n.off.len() <= 1 {
            return Ok(&[]);
        }
        let lo = *n.off.get(doc).ok_or(CodecError::Truncated)? as usize;
        let hi = *n.off.get(doc + 1).ok_or(CodecError::Truncated)? as usize;
        let d = &n.dir[lo..hi];
        note(0, 0, 0, probes(d.len()));
        Ok(match d.binary_search_by_key(&tid, |x| x.0) {
            Ok(i) => {
                let (_, st, ln) = d[i];
                note(1, u64::from(ln), u64::from(ln) * std::mem::size_of::<DensePos>() as u64, 0);
                &n.pool[st as usize..(st + ln) as usize]
            }
            Err(_) => &[],
        })
    }

    fn for_each_span(&self, ns: usize, doc: usize, _buf: &mut Vec<DensePos>, f: &mut dyn FnMut(u32, &[DensePos])) -> Result<(), CodecError> {
        let n = self.ns.get(ns).ok_or(CodecError::NamespaceMissing)?;
        let lo = n.off[doc] as usize;
        let hi = n.off[doc + 1] as usize;
        for &(tid, st, ln) in &n.dir[lo..hi] {
            f(tid, &n.pool[st as usize..(st + ln) as usize]);
        }
        Ok(())
    }

    fn span_count(&self, ns: usize, doc: usize, tid: u32) -> u32 {
        let n = &self.ns[ns];
        let (lo, hi) = (n.off[doc] as usize, n.off[doc + 1] as usize);
        match n.dir[lo..hi].binary_search_by_key(&tid, |x| x.0) {
            Ok(i) => n.dir[lo + i].2,
            Err(_) => 0,
        }
    }

    fn anatomy(&self) -> Vec<(String, usize, usize)> {
        let mut rows = Vec::new();
        for (i, n) in self.ns.iter().enumerate() {
            rows.push((format!("{}_doc_directory", NS_NAMES[i]), n.off.len() * 4 + n.dir.len() * 12, n.off.capacity() * 4 + n.dir.capacity() * 12));
            rows.push((format!("{}_position_pool", NS_NAMES[i]), n.pool.len() * 8, n.pool.capacity() * 8));
        }
        rows
    }

    fn n_docs(&self) -> usize {
        self.ns[0].off.len().saturating_sub(1)
    }
}

// ---------------------------------------------------------------------------------------------
// IDX-P1: CSR directory over independently encoded spans
// ---------------------------------------------------------------------------------------------

#[derive(Clone, Default)]
pub struct SpanNs {
    /// Per-document offsets into `dir`; length n + 1.
    pub off: Vec<u32>,
    /// `(term, byte offset, occurrence count)`; a span's bytes end at the next entry's offset
    /// (or at the end of `bytes`), so no byte length is stored.
    pub dir: Vec<(u32, u32, u32)>,
    pub bytes: Vec<u8>,
}

#[derive(Clone, Default)]
pub struct SpanIdx {
    pub ns: [SpanNs; NS_COUNT],
}

impl SpanIdx {
    pub fn from_nested(n: &NestedIdx) -> Result<Self, CodecError> {
        let mut out: [SpanNs; NS_COUNT] = Default::default();
        for (i, src) in n.ns.iter().enumerate() {
            let docs = src.dir.len();
            let total_dir: usize = src.dir.iter().map(Vec::len).sum();
            let mut off = Vec::with_capacity(docs + 1);
            let mut dir = Vec::with_capacity(total_dir);
            let mut bytes: Vec<u8> = Vec::new();
            off.push(0_u32);
            for d in &src.dir {
                for &(tid, st, ln) in d {
                    let start = checked_u32(bytes.len() as u64)?;
                    encode_span(&src.pool[st as usize..(st + ln) as usize], &mut bytes)?;
                    dir.push((tid, start, ln));
                }
                off.push(checked_u32(dir.len() as u64)?);
            }
            checked_u32(bytes.len() as u64)?;
            bytes.shrink_to_fit();
            out[i] = SpanNs { off, dir, bytes };
        }
        Ok(SpanIdx { ns: out })
    }
}

impl SpanNs {
    #[inline]
    fn span_bytes(&self, k: usize) -> &[u8] {
        #[cfg(feature = "idx_defect_off")]
        let start = self.dir[k].1 as usize + 1;
        #[cfg(not(feature = "idx_defect_off"))]
        let start = self.dir[k].1 as usize;
        let end = if k + 1 < self.dir.len() { self.dir[k + 1].1 as usize } else { self.bytes.len() };
        &self.bytes[start..end]
    }
}

impl PosLayout for SpanIdx {
    fn occ<'a>(&'a self, ns: usize, doc: usize, tid: u32, buf: &'a mut Vec<DensePos>) -> Result<&'a [DensePos], CodecError> {
        let n = self.ns.get(ns).ok_or(CodecError::NamespaceMissing)?;
        if n.off.len() <= 1 {
            return Ok(&[]);
        }
        let lo = n.off[doc] as usize;
        let hi = n.off[doc + 1] as usize;
        note(0, 0, 0, probes(hi - lo));
        match n.dir[lo..hi].binary_search_by_key(&tid, |x| x.0) {
            Ok(i) => {
                let k = lo + i;
                let (_, _, count) = n.dir[k];
                decode_span(n.span_bytes(k), count, buf)?;
                Ok(&buf[..])
            }
            Err(_) => Ok(&[]),
        }
    }

    fn for_each_span(&self, ns: usize, doc: usize, buf: &mut Vec<DensePos>, f: &mut dyn FnMut(u32, &[DensePos])) -> Result<(), CodecError> {
        let n = self.ns.get(ns).ok_or(CodecError::NamespaceMissing)?;
        let lo = n.off[doc] as usize;
        let hi = n.off[doc + 1] as usize;
        for k in lo..hi {
            let (tid, _, count) = n.dir[k];
            decode_span(n.span_bytes(k), count, buf)?;
            f(tid, &buf[..]);
        }
        Ok(())
    }

    fn span_count(&self, ns: usize, doc: usize, tid: u32) -> u32 {
        let n = &self.ns[ns];
        let (lo, hi) = (n.off[doc] as usize, n.off[doc + 1] as usize);
        match n.dir[lo..hi].binary_search_by_key(&tid, |x| x.0) {
            Ok(i) => n.dir[lo + i].2,
            Err(_) => 0,
        }
    }

    fn anatomy(&self) -> Vec<(String, usize, usize)> {
        let mut rows = Vec::new();
        for (i, n) in self.ns.iter().enumerate() {
            rows.push((format!("{}_doc_directory", NS_NAMES[i]), n.off.len() * 4 + n.dir.len() * 12, n.off.capacity() * 4 + n.dir.capacity() * 12));
            rows.push((format!("{}_position_stream", NS_NAMES[i]), n.bytes.len(), n.bytes.capacity()));
        }
        rows
    }

    fn compact_exact_capacities(&mut self) {
        fn compact_vec<T>(values: &mut Vec<T>) {
            *values = std::mem::take(values).into_boxed_slice().into_vec();
        }
        for namespace in &mut self.ns {
            compact_vec(&mut namespace.off);
            compact_vec(&mut namespace.dir);
            compact_vec(&mut namespace.bytes);
        }
    }

    fn n_docs(&self) -> usize {
        self.ns[0].off.len().saturating_sub(1)
    }
}

// ---------------------------------------------------------------------------------------------
// IDX-P2: one stream per document, all namespaces, delta-coded term identifiers
// ---------------------------------------------------------------------------------------------

/// Stream layout per document: for each namespace block in order 0..5:
/// `varint(term_count)`, then per term `varint(tid - prev_tid)`, `varint(span_bytes)`, `span bytes`.
/// `prev_tid` restarts at 0 for each namespace block. Block start offsets are stored per document
/// and namespace, so namespace skipping does not decode other blocks.
#[derive(Clone, Default)]
pub struct StreamIdx {
    /// Per-document start offset into `bytes`; length n + 1.
    pub doc_off: Vec<u32>,
    /// Per-document, per-namespace block start (absolute offset into `bytes`), length n * NS_COUNT.
    pub blk_off: Vec<u32>,
    pub bytes: Vec<u8>,
}

impl StreamIdx {
    pub fn from_nested(n: &NestedIdx) -> Result<Self, CodecError> {
        let docs = n.ns[0].dir.len();
        let mut doc_off = Vec::with_capacity(docs + 1);
        let mut blk_off = Vec::with_capacity(docs * NS_COUNT);
        let mut bytes: Vec<u8> = Vec::new();
        doc_off.push(0_u32);
        for di in 0..docs {
            for (ns, src) in n.ns.iter().enumerate() {
                let _ = ns;
                blk_off.push(checked_u32(bytes.len() as u64)?);
                let d: &[(u32, u32, u32)] = src.dir.get(di).map(Vec::as_slice).unwrap_or(&[]);
                put_varint(&mut bytes, d.len() as u64);
                let mut prev = 0_u32;
                for &(tid, st, ln) in d {
                    let delta = tid.checked_sub(prev).ok_or(CodecError::OffsetOverflow(u64::from(tid)))?;
                    put_varint(&mut bytes, u64::from(delta));
                    prev = tid;
                    let mut span = Vec::new();
                    encode_span(&src.pool[st as usize..(st + ln) as usize], &mut span)?;
                    put_varint(&mut bytes, span.len() as u64);
                    bytes.extend_from_slice(&span);
                }
            }
            doc_off.push(checked_u32(bytes.len() as u64)?);
        }
        bytes.shrink_to_fit();
        Ok(StreamIdx { doc_off, blk_off, bytes })
    }

    /// Decode every term of one namespace block, calling `f(tid, span_slice_start, span_slice_end)`.
    fn walk_block(&self, ns: usize, doc: usize, mut f: impl FnMut(u32, usize, usize) -> Result<bool, CodecError>) -> Result<(), CodecError> {
        #[cfg(feature = "idx_defect_ns")]
        let ns = if ns == 0 { 1 } else { ns - 1 };
        let start = self.blk_off[doc * NS_COUNT + ns] as usize;
        let mut p = start;
        let terms = get_varint(&self.bytes, &mut p)?;
        let mut tid = 0_u32;
        for _ in 0..terms {
            note(0, 0, 0, 1);
            let delta = get_varint(&self.bytes, &mut p)?;
            tid = tid.checked_add(u32::try_from(delta).map_err(|_| CodecError::OffsetOverflow(delta))?).ok_or(CodecError::OffsetOverflow(delta))?;
            let len = get_varint(&self.bytes, &mut p)? as usize;
            let end = p.checked_add(len).ok_or(CodecError::Truncated)?;
            if end > self.bytes.len() {
                return Err(CodecError::Truncated);
            }
            let cont = f(tid, p, end)?;
            p = end;
            if !cont {
                break;
            }
        }
        Ok(())
    }
}

impl PosLayout for StreamIdx {
    fn occ<'a>(&'a self, ns: usize, doc: usize, tid: u32, buf: &'a mut Vec<DensePos>) -> Result<&'a [DensePos], CodecError> {
        if ns >= NS_COUNT {
            return Err(CodecError::NamespaceMissing);
        }
        let mut found: Option<(usize, usize, u32)> = None;
        self.walk_block(ns, doc, |t, s, e| {
            if t == tid {
                found = Some((s, e, t));
                Ok(false)
            } else {
                Ok(t < tid)
            }
        })?;
        match found {
            Some((s, e, _)) => {
                let count = {
                    let mut q = s;
                    get_varint(&self.bytes, &mut q)? as u32
                };
                decode_span(&self.bytes[s..e], count, buf)?;
                Ok(&buf[..])
            }
            None => Ok(&[]),
        }
    }

    fn for_each_span(&self, ns: usize, doc: usize, buf: &mut Vec<DensePos>, f: &mut dyn FnMut(u32, &[DensePos])) -> Result<(), CodecError> {
        if ns >= NS_COUNT {
            return Err(CodecError::NamespaceMissing);
        }
        let mut spans: Vec<(u32, usize, usize)> = Vec::new();
        self.walk_block(ns, doc, |t, s, e| {
            spans.push((t, s, e));
            Ok(true)
        })?;
        for (t, s, e) in spans {
            let mut q = s;
            let count = get_varint(&self.bytes, &mut q)? as u32;
            decode_span(&self.bytes[s..e], count, buf)?;
            f(t, &buf[..]);
        }
        Ok(())
    }

    fn span_count(&self, ns: usize, doc: usize, tid: u32) -> u32 {
        let mut count = 0_u32;
        let _ = self.walk_block(ns, doc, |t, s, _e| {
            if t == tid {
                let mut q = s;
                count = get_varint(&self.bytes, &mut q).unwrap_or(0) as u32;
                Ok(false)
            } else {
                Ok(t < tid)
            }
        });
        count
    }

    fn anatomy(&self) -> Vec<(String, usize, usize)> {
        vec![
            ("stream_doc_offsets".to_string(), self.doc_off.len() * 4 + self.blk_off.len() * 4, self.doc_off.capacity() * 4 + self.blk_off.capacity() * 4),
            ("stream_bytes".to_string(), self.bytes.len(), self.bytes.capacity()),
        ]
    }

    fn n_docs(&self) -> usize {
        self.doc_off.len().saturating_sub(1)
    }
}

// ---------------------------------------------------------------------------------------------
// Round-trip comparator
// ---------------------------------------------------------------------------------------------

/// Compares every span of every namespace and document of `candidate` against the nested reference.
/// Returns (spans compared, occurrences compared, mismatching spans, decode errors).
pub fn round_trip<L: PosLayout>(reference: &NestedIdx, candidate: &L) -> (u64, u64, u64, u64) {
    let mut spans = 0_u64;
    let mut occs = 0_u64;
    let mut bad = 0_u64;
    let mut errors = 0_u64;
    let mut buf = Vec::new();
    let mut scratch = Vec::new();
    for ns in 0..NS_COUNT {
        let n = &reference.ns[ns];
        for doc in 0..n.dir.len() {
            for &(tid, st, ln) in &n.dir[doc] {
                spans += 1;
                occs += u64::from(ln);
                let want = &n.pool[st as usize..(st + ln) as usize];
                match candidate.occ(ns, doc, tid, &mut buf) {
                    Ok(got) => {
                        if got != want {
                            bad += 1;
                        }
                    }
                    Err(_) => errors += 1,
                }
                if candidate.span_count(ns, doc, tid) != ln {
                    bad += 1;
                }
            }
            // Full-document walk must agree with the reference order and content.
            let mut walked: Vec<(u32, Vec<DensePos>)> = Vec::new();
            let r = candidate.for_each_span(ns, doc, &mut scratch, &mut |t, s| walked.push((t, s.to_vec())));
            if r.is_err() {
                errors += 1;
                continue;
            }
            let expect: Vec<(u32, Vec<DensePos>)> = n.dir[doc]
                .iter()
                .map(|&(t, st, ln)| (t, n.pool[st as usize..(st + ln) as usize].to_vec()))
                .collect();
            if walked != expect {
                bad += 1;
            }
        }
    }
    (spans, occs, bad, errors)
}

// ---------------------------------------------------------------------------------------------
// Layout selection (compile-time, one layout per build)
// ---------------------------------------------------------------------------------------------

#[cfg(not(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2")))]
pub type PosSel = NestedIdx;
#[cfg(feature = "idx_p0")]
pub type PosSel = FlatIdx;
#[cfg(feature = "idx_p1")]
pub type PosSel = SpanIdx;
#[cfg(feature = "idx_p2")]
pub type PosSel = StreamIdx;

/// Build the selected layout from the nested construction state.
pub fn select_layout(n: NestedIdx) -> Result<PosSel, CodecError> {
    #[cfg(not(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2")))]
    {
        Ok(n)
    }
    #[cfg(feature = "idx_p0")]
    {
        FlatIdx::from_nested(n)
    }
    #[cfg(feature = "idx_p1")]
    {
        SpanIdx::from_nested(&n)
    }
    #[cfg(feature = "idx_p2")]
    {
        StreamIdx::from_nested(&n)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn occ(field: u16, pos: u32, seg: u16) -> DensePos {
        DensePos { field, pos, seg }
    }

    #[test]
    fn varint_round_trip_and_malformed() {
        for v in [0_u64, 1, 127, 128, 16_383, 16_384, u64::from(u32::MAX), u64::MAX] {
            let mut b = Vec::new();
            put_varint(&mut b, v);
            let mut p = 0;
            assert_eq!(get_varint(&b, &mut p).unwrap(), v);
            assert_eq!(p, b.len());
        }
        let mut p = 0;
        assert_eq!(get_varint(&[0x80, 0x80], &mut p), Err(CodecError::Truncated));
        let over = [0xff_u8; 10];
        let mut p = 0;
        assert_eq!(get_varint(&over, &mut p), Err(CodecError::VarintOverflow));
    }

    #[test]
    fn zigzag_is_a_bijection_on_the_used_range() {
        for d in [-5_i64, -1, 0, 1, 7, i64::from(u32::MAX), -i64::from(u32::MAX)] {
            assert_eq!(unzigzag(zigzag(d)), d);
        }
    }

    #[test]
    fn span_round_trip_preserves_order_multiplicity_fields_and_segments() {
        // Duplicates, both fields, non-monotone positions and segment regressions.
        let src = vec![
            occ(0, 3, 0), occ(0, 3, 0), occ(1, 0, 2), occ(0, 1, 1), occ(1, 4_000_000_000, 65_535),
            occ(1, 0, 0), occ(0, 0, 0),
        ];
        let mut bytes = Vec::new();
        encode_span(&src, &mut bytes).unwrap();
        let mut out = Vec::new();
        decode_span(&bytes, src.len() as u32, &mut out).unwrap();
        assert_eq!(out, src);
    }

    #[test]
    fn empty_span_round_trips() {
        let mut bytes = Vec::new();
        encode_span(&[], &mut bytes).unwrap();
        let mut out = vec![occ(1, 1, 1)];
        decode_span(&bytes, 0, &mut out).unwrap();
        assert!(out.is_empty());
    }

    #[test]
    fn field_outside_domain_is_rejected_at_encode() {
        let mut bytes = Vec::new();
        assert_eq!(encode_span(&[occ(2, 0, 0)], &mut bytes), Err(CodecError::FieldOutOfDomain(2)));
    }

    #[test]
    fn malformed_streams_are_rejected() {
        let mut bytes = Vec::new();
        encode_span(&[occ(0, 5, 1), occ(1, 9, 2)], &mut bytes).unwrap();
        let mut out = Vec::new();
        // count mismatch against the directory
        assert!(matches!(decode_span(&bytes, 3, &mut out), Err(CodecError::CountMismatch { .. })));
        // truncation
        assert_eq!(decode_span(&bytes[..bytes.len() - 1], 2, &mut out), Err(CodecError::Truncated));
        // trailing bytes
        let mut extra = bytes.clone();
        extra.push(0);
        assert_eq!(decode_span(&extra, 2, &mut out), Err(CodecError::TrailingBytes));
        // position below zero
        let mut neg = Vec::new();
        put_varint(&mut neg, 1);
        put_varint(&mut neg, zigzag(-1) << 1);
        put_varint(&mut neg, 0);
        assert!(matches!(decode_span(&neg, 1, &mut out), Err(CodecError::PositionOutOfRange(-1))));
        // segment above u16::MAX
        let mut big = Vec::new();
        put_varint(&mut big, 1);
        put_varint(&mut big, 0);
        put_varint(&mut big, zigzag(70_000));
        assert!(matches!(decode_span(&big, 1, &mut out), Err(CodecError::SegmentOutOfRange(70_000))));
    }

    #[test]
    fn offsets_beyond_u32_are_refused() {
        assert_eq!(checked_u32(u64::from(u32::MAX)), Ok(u32::MAX));
        assert_eq!(checked_u32(u64::from(u32::MAX) + 1), Err(CodecError::OffsetOverflow(u64::from(u32::MAX) + 1)));
    }
}
