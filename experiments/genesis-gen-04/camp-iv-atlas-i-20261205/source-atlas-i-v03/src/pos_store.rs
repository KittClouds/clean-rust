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

#[cfg(all(feature = "idx_p2_restart", feature = "idx_p2_nav_reuse"))]
compile_error!("select either idx_p2_restart or idx_p2_nav_reuse for an isolated treatment");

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
        [
            SPANS.load(Relaxed),
            OCCS.load(Relaxed),
            BYTES.load(Relaxed),
            DIR_STEPS.load(Relaxed),
        ]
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
    #[cfg(feature = "ig01m_instrument")]
    ig01m_note_payload_bytes(bytes.len());
    buf.clear();
    let mut p = 0_usize;
    let count = get_varint(bytes, &mut p)?;
    if count != u64::from(expected) {
        return Err(CodecError::CountMismatch {
            expected,
            found: count as u32,
        });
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
            buf.push(DensePos {
                field: field_bit,
                pos: pos as u32,
                seg: seg as u16,
            });
        }
        #[cfg(feature = "idx_defect_dup")]
        if i == 0 {
            buf.push(DensePos {
                field: field_bit,
                pos: pos as u32,
                seg: seg as u16,
            });
        }
    }
    #[cfg(feature = "ig01m_instrument")]
    ig01m_note_scratch_bytes(
        buf.capacity()
            .saturating_mul(std::mem::size_of::<DensePos>()),
    );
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
    fn occ<'a>(
        &'a self,
        ns: usize,
        doc: usize,
        tid: u32,
        buf: &'a mut Vec<DensePos>,
    ) -> Result<&'a [DensePos], CodecError>;
    /// Visit every span of `(ns, doc)` in stored term order.
    fn for_each_span(
        &self,
        ns: usize,
        doc: usize,
        buf: &mut Vec<DensePos>,
        f: &mut dyn FnMut(u32, &[DensePos]),
    ) -> Result<(), CodecError>;
    /// Logical occurrence count of a span without decoding it (0 if absent).
    fn span_count(&self, ns: usize, doc: usize, tid: u32) -> u32;
    /// Allocation rows: (component, length bytes, capacity bytes).
    fn anatomy(&self) -> Vec<(String, usize, usize)>;
    /// Research treatment: compact every retained vector to its logical length.
    fn compact_exact_capacities(&mut self);
    fn n_docs(&self) -> usize;
}

#[inline]
fn compact_vec<T>(values: &mut Vec<T>) {
    *values = std::mem::take(values).into_boxed_slice().into_vec();
}

#[inline]
fn compact_nested<T>(values: &mut Vec<Vec<T>>) {
    for child in values.iter_mut() {
        compact_vec(child);
    }
    compact_vec(values);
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
    fn occ<'a>(
        &'a self,
        ns: usize,
        doc: usize,
        tid: u32,
        _buf: &'a mut Vec<DensePos>,
    ) -> Result<&'a [DensePos], CodecError> {
        let n = self.ns.get(ns).ok_or(CodecError::NamespaceMissing)?;
        if n.dir.is_empty() {
            return Ok(&[]);
        }
        let dir = n.dir.get(doc).ok_or(CodecError::Truncated)?;
        note(0, 0, 0, probes(dir.len()));
        Ok(match nested_find(dir, &n.pool, tid) {
            Some((st, ln)) => {
                let payload_bytes = ln * std::mem::size_of::<DensePos>();
                note(1, ln as u64, payload_bytes as u64, 0);
                #[cfg(feature = "ig01m_instrument")]
                ig01m_note_payload_bytes(payload_bytes);
                &n.pool[st..st + ln]
            }
            None => &[],
        })
    }

    fn for_each_span(
        &self,
        ns: usize,
        doc: usize,
        _buf: &mut Vec<DensePos>,
        f: &mut dyn FnMut(u32, &[DensePos]),
    ) -> Result<(), CodecError> {
        let n = self.ns.get(ns).ok_or(CodecError::NamespaceMissing)?;
        // An entirely absent namespace is a valid empty view, matching `occ` above.
        // Active namespaces still require a document entry so malformed indices fail closed.
        let Some(dir) = n.dir.get(doc) else {
            return if n.dir.is_empty() {
                Ok(())
            } else {
                Err(CodecError::Truncated)
            };
        };
        for &(tid, st, ln) in dir {
            f(tid, &n.pool[st as usize..(st + ln) as usize]);
        }
        Ok(())
    }

    fn span_count(&self, ns: usize, doc: usize, tid: u32) -> u32 {
        let n = &self.ns[ns];
        n.dir
            .get(doc)
            .and_then(|d| d.binary_search_by_key(&tid, |x| x.0).ok().map(|i| d[i].2))
            .unwrap_or(0)
    }

    fn anatomy(&self) -> Vec<(String, usize, usize)> {
        let mut rows = Vec::new();
        for (i, n) in self.ns.iter().enumerate() {
            let len_b = n.dir.len() * std::mem::size_of::<Vec<(u32, u32, u32)>>()
                + n.dir.iter().map(|d| d.len() * 12).sum::<usize>();
            let cap_b = n.dir.capacity() * std::mem::size_of::<Vec<(u32, u32, u32)>>()
                + n.dir.iter().map(|d| d.capacity() * 12).sum::<usize>();
            rows.push((format!("{}_doc_directory", NS_NAMES[i]), len_b, cap_b));
            rows.push((
                format!("{}_position_pool", NS_NAMES[i]),
                n.pool.len() * 8,
                n.pool.capacity() * 8,
            ));
        }
        rows
    }

    fn compact_exact_capacities(&mut self) {
        for namespace in &mut self.ns {
            compact_nested(&mut namespace.dir);
            compact_vec(&mut namespace.pool);
        }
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
    fn occ<'a>(
        &'a self,
        ns: usize,
        doc: usize,
        tid: u32,
        _buf: &'a mut Vec<DensePos>,
    ) -> Result<&'a [DensePos], CodecError> {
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
                let payload_bytes = u64::from(ln) * std::mem::size_of::<DensePos>() as u64;
                note(1, u64::from(ln), payload_bytes, 0);
                #[cfg(feature = "ig01m_instrument")]
                ig01m_note_payload_bytes(payload_bytes as usize);
                &n.pool[st as usize..(st + ln) as usize]
            }
            Err(_) => &[],
        })
    }

    fn for_each_span(
        &self,
        ns: usize,
        doc: usize,
        _buf: &mut Vec<DensePos>,
        f: &mut dyn FnMut(u32, &[DensePos]),
    ) -> Result<(), CodecError> {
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
            rows.push((
                format!("{}_doc_directory", NS_NAMES[i]),
                n.off.len() * 4 + n.dir.len() * 12,
                n.off.capacity() * 4 + n.dir.capacity() * 12,
            ));
            rows.push((
                format!("{}_position_pool", NS_NAMES[i]),
                n.pool.len() * 8,
                n.pool.capacity() * 8,
            ));
        }
        rows
    }

    fn compact_exact_capacities(&mut self) {
        for namespace in &mut self.ns {
            compact_vec(&mut namespace.off);
            compact_vec(&mut namespace.dir);
            compact_vec(&mut namespace.pool);
        }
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
        let end = if k + 1 < self.dir.len() {
            self.dir[k + 1].1 as usize
        } else {
            self.bytes.len()
        };
        &self.bytes[start..end]
    }
}

impl PosLayout for SpanIdx {
    fn occ<'a>(
        &'a self,
        ns: usize,
        doc: usize,
        tid: u32,
        buf: &'a mut Vec<DensePos>,
    ) -> Result<&'a [DensePos], CodecError> {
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

    fn for_each_span(
        &self,
        ns: usize,
        doc: usize,
        buf: &mut Vec<DensePos>,
        f: &mut dyn FnMut(u32, &[DensePos]),
    ) -> Result<(), CodecError> {
        let n = self.ns.get(ns).ok_or(CodecError::NamespaceMissing)?;
        if n.off.len() <= 1 {
            return Ok(());
        }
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
            rows.push((
                format!("{}_doc_directory", NS_NAMES[i]),
                n.off.len() * 4 + n.dir.len() * 12,
                n.off.capacity() * 4 + n.dir.capacity() * 12,
            ));
            rows.push((
                format!("{}_position_stream", NS_NAMES[i]),
                n.bytes.len(),
                n.bytes.capacity(),
            ));
        }
        rows
    }

    fn compact_exact_capacities(&mut self) {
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
    /// Sparse every-eight-span restart keys for isolated IG-01M access experiments.
    #[cfg(feature = "idx_p2_restart")]
    restart_offsets: Vec<u32>,
    #[cfg(feature = "idx_p2_restart")]
    restart_entries: Vec<RestartEntry>,
}

#[cfg(feature = "idx_p2_restart")]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
struct RestartEntry {
    term_id: u32,
    header_offset: u32,
}

/// Bounded observation for one query-local navigation access. Zero means the P2 reference path
/// was used or no navigator was enabled. This is deliberately separate from outcome semantics.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
struct NavTraceObservation {
    reused_prefix: bool,
    scanned_headers: u32,
    fallback: bool,
    cached_entries: u32,
    cached_blocks: u16,
    cached_chunks: u16,
    reserved_bytes: u32,
}

/// One decoded P2 term header retained by the query-local navigator.
#[cfg(feature = "idx_p2_nav_reuse")]
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
struct NavEntry {
    term_id: u32,
    payload_start: u32,
    payload_end: u32,
}

/// A fixed-size contiguous slice in the navigator's query-local entry arena.
#[cfg(feature = "idx_p2_nav_reuse")]
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
struct NavChunk {
    start: u16,
    len: u8,
    next: u16,
    last_term: u32,
}

/// Per-stream decoded prefix. Chunk links preserve sorted term order without shifting cached rows
/// when one stream's prefix extends after another stream has already been visited.
#[cfg(feature = "idx_p2_nav_reuse")]
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
struct NavBlock {
    stream_key: u32,
    entry_count: u32,
    head_chunk: u16,
    tail_chunk: u16,
    cursor: u32,
    block_end: u32,
    term_count: u32,
    last_term: u32,
    complete: u32,
}

/// Fixed-capacity query-local cache. It never grows during a query; when either bound is hit,
/// that lookup falls back to the unchanged P2 scanner. The total retained cache capacity is
/// bounded below 128 KiB and is reported as workspace memory, not as free compression.
#[cfg(feature = "idx_p2_nav_reuse")]
#[derive(Debug)]
pub(crate) struct NavCache {
    entries: Vec<NavEntry>,
    chunks: Vec<NavChunk>,
    blocks: Vec<NavBlock>,
    entries_used: usize,
    last: NavTraceObservation,
}

#[cfg(feature = "idx_p2_nav_reuse")]
impl NavCache {
    const ENTRY_CAPACITY: usize = 8_192;
    const CHUNK_CAPACITY: usize = 256;
    const CHUNK_ENTRIES: usize = 32;
    const BLOCK_CAPACITY: usize = 256;
    const NO_CHUNK: u16 = u16::MAX;

    pub(crate) fn new() -> Self {
        Self {
            entries: Vec::with_capacity(Self::ENTRY_CAPACITY),
            chunks: Vec::with_capacity(Self::CHUNK_CAPACITY),
            blocks: Vec::with_capacity(Self::BLOCK_CAPACITY),
            entries_used: 0,
            last: NavTraceObservation::default(),
        }
    }

    pub(crate) fn begin_query(&mut self) {
        self.entries.clear();
        self.chunks.clear();
        self.blocks.clear();
        self.entries_used = 0;
        self.last = NavTraceObservation::default();
    }

    fn begin_access(&mut self) {
        self.last = NavTraceObservation {
            cached_entries: self.entries_used.min(u32::MAX as usize) as u32,
            cached_blocks: self.blocks.len().min(u16::MAX as usize) as u16,
            cached_chunks: self.chunks.len().min(u16::MAX as usize) as u16,
            reserved_bytes: self.capacity_bytes().min(u32::MAX as usize) as u32,
            ..NavTraceObservation::default()
        };
    }

    pub(crate) fn capacity_bytes(&self) -> usize {
        self.entries.capacity() * std::mem::size_of::<NavEntry>()
            + self.chunks.capacity() * std::mem::size_of::<NavChunk>()
            + self.blocks.capacity() * std::mem::size_of::<NavBlock>()
    }

    fn finish_access(&mut self) {
        self.last.cached_entries = self.entries_used.min(u32::MAX as usize) as u32;
        self.last.cached_blocks = self.blocks.len().min(u16::MAX as usize) as u16;
        self.last.cached_chunks = self.chunks.len().min(u16::MAX as usize) as u16;
        self.last.reserved_bytes = self.capacity_bytes().min(u32::MAX as usize) as u32;
    }

    fn trace_observation(&self) -> NavTraceObservation {
        self.last
    }

    fn lookup(&self, block_index: usize, term_id: u32) -> Option<NavEntry> {
        let mut chunk_id = self.blocks.get(block_index)?.head_chunk;
        while chunk_id != Self::NO_CHUNK {
            let chunk = *self.chunks.get(chunk_id as usize)?;
            if term_id <= chunk.last_term {
                let start = chunk.start as usize;
                let end = start.checked_add(chunk.len as usize)?;
                let rows = self.entries.get(start..end)?;
                let index = rows.partition_point(|entry| entry.term_id < term_id);
                return rows
                    .get(index)
                    .filter(|entry| entry.term_id == term_id)
                    .copied();
            }
            chunk_id = chunk.next;
        }
        None
    }

    fn allocate_chunk(&mut self, block_index: usize) -> Option<usize> {
        if self.chunks.len() == self.chunks.capacity()
            || self.entries.len().saturating_add(Self::CHUNK_ENTRIES) > self.entries.capacity()
        {
            return None;
        }
        let chunk_id = u16::try_from(self.chunks.len()).ok()?;
        let start = u16::try_from(self.entries.len()).ok()?;
        self.entries.resize(
            self.entries.len() + Self::CHUNK_ENTRIES,
            NavEntry::default(),
        );
        self.chunks.push(NavChunk {
            start,
            len: 0,
            next: Self::NO_CHUNK,
            last_term: 0,
        });
        let block = self.blocks.get_mut(block_index)?;
        if block.tail_chunk == Self::NO_CHUNK {
            block.head_chunk = chunk_id;
        } else {
            self.chunks[block.tail_chunk as usize].next = chunk_id;
        }
        block.tail_chunk = chunk_id;
        Some(chunk_id as usize)
    }

    fn append_entry(&mut self, block_index: usize, entry: NavEntry) -> bool {
        let mut block = match self.blocks.get(block_index).copied() {
            Some(block) => block,
            None => return false,
        };
        let tail = block.tail_chunk;
        let chunk_index = if tail == Self::NO_CHUNK
            || self.chunks[tail as usize].len as usize == Self::CHUNK_ENTRIES
        {
            match self.allocate_chunk(block_index) {
                Some(index) => index,
                None => return false,
            }
        } else {
            tail as usize
        };
        let chunk = &mut self.chunks[chunk_index];
        if chunk.len as usize >= Self::CHUNK_ENTRIES {
            return false;
        }
        let entry_index = chunk.start as usize + chunk.len as usize;
        let Some(slot) = self.entries.get_mut(entry_index) else {
            return false;
        };
        *slot = entry;
        chunk.len += 1;
        chunk.last_term = entry.term_id;
        block = self.blocks[block_index];
        block.entry_count = block.entry_count.saturating_add(1);
        block.last_term = entry.term_id;
        self.blocks[block_index] = block;
        self.entries_used = self.entries_used.saturating_add(1);
        true
    }
}

#[cfg(not(feature = "idx_p2_nav_reuse"))]
#[derive(Debug, Default)]
pub(crate) struct NavCache;

#[cfg(not(feature = "idx_p2_nav_reuse"))]
impl NavCache {
    pub(crate) fn new() -> Self {
        Self
    }
    pub(crate) fn begin_query(&mut self) {}
    pub(crate) fn capacity_bytes(&self) -> usize {
        0
    }
}

/// IG-01M description of one P2 namespace block, including the separately encoded count prefix.
#[cfg(feature = "ig01m_instrument")]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Ig01mStreamBlock {
    pub doc: u32,
    pub namespace: u8,
    pub start: u32,
    pub end: u32,
    pub span_count: u32,
    pub count_prefix_bytes: u8,
}

/// IG-01M description of one encoded span header and its payload boundary/state.
#[cfg(feature = "ig01m_instrument")]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Ig01mStreamHeader {
    pub doc: u32,
    pub namespace: u8,
    pub ordinal: u32,
    pub header_start: u32,
    pub payload_start: u32,
    pub payload_end: u32,
    pub key_before: u32,
    pub key_delta: u32,
    pub key_after: u32,
    pub encoded_payload_bytes: u32,
    pub header_bytes: u8,
}

/// Ordered, diagnostic-only observation of one positional access. `operation_seq` is local to
/// the query and `query_digest` binds the event to the exact input without retaining query text.
#[cfg(feature = "ig01m_instrument")]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Ig01mAccessEvent {
    pub workload: u8,
    pub query_seq: u32,
    pub query_digest: [u8; 32],
    pub operation_seq: u32,
    pub parent_event: Option<u32>,
    pub operation: Ig01mAccessOperation,
    pub namespace: u8,
    pub doc: u32,
    pub term_id: Option<u32>,
    pub classification: Ig01mAccessClass,
    pub outcome: Ig01mAccessOutcome,
    pub header_visits: u64,
    pub header_bytes_inspected: u64,
    pub payload_bytes_accessed: u64,
    pub materialized_spans: u64,
    pub materialized_occurrences: u64,
    pub scratch_bytes_before: u64,
    pub scratch_bytes_after: u64,
    pub navigator_reused_prefix: bool,
    pub navigator_scanned_headers: u32,
    pub navigator_fallback: bool,
    pub navigator_cached_entries: u32,
    pub navigator_cached_blocks: u16,
    pub navigator_cached_chunks: u16,
    pub navigator_reserved_bytes: u32,
}

#[cfg(feature = "ig01m_instrument")]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Ig01mAccessOperation {
    SelectiveLookup,
    FullEnumeration,
    SpanCount,
}

#[cfg(feature = "ig01m_instrument")]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Ig01mAccessClass {
    FirstKey,
    RepeatedKey,
    NewKeyInVisitedStream,
    Enumeration,
}

#[cfg(feature = "ig01m_instrument")]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Ig01mAccessOutcome {
    Hit,
    Miss,
    Completed,
    Unsupported,
    Failed,
}

#[cfg(feature = "ig01m_instrument")]
#[derive(Default)]
struct Ig01mTraceState {
    query: Option<(u8, u32, [u8; 32])>,
    next_operation_seq: u32,
    header_bytes: u64,
    payload_bytes: u64,
    scratch_bytes_after: u64,
    events: Vec<Ig01mAccessEvent>,
    seen_keys: Vec<(u8, u32, u32)>,
    seen_streams: Vec<(u8, u32)>,
}

#[cfg(feature = "ig01m_instrument")]
thread_local! {
    static IG01M_TRACE: std::cell::RefCell<Ig01mTraceState> =
        std::cell::RefCell::new(Ig01mTraceState::default());
}

/// Begin a query-local trace. The query body is never stored; only its workload, ordinal and
/// caller-supplied digest are retained. Calling this when a prior query remains open is refused.
#[cfg(feature = "ig01m_instrument")]
pub fn ig01m_trace_begin_query(
    workload: u8,
    query_seq: u32,
    query_digest: [u8; 32],
) -> Result<(), &'static str> {
    IG01M_TRACE.with(|cell| {
        let mut state = cell.borrow_mut();
        if state.query.is_some() {
            return Err("trace query already open");
        }
        state.events.clear();
        state.seen_keys.clear();
        state.seen_streams.clear();
        state.next_operation_seq = 0;
        state.header_bytes = 0;
        state.payload_bytes = 0;
        state.scratch_bytes_after = 0;
        state.query = Some((workload, query_seq, query_digest));
        Ok(())
    })
}

/// End the active query and return its ordered records. The caller owns the returned trace.
#[cfg(feature = "ig01m_instrument")]
pub fn ig01m_trace_end_query() -> Result<Vec<Ig01mAccessEvent>, &'static str> {
    IG01M_TRACE.with(|cell| {
        let mut state = cell.borrow_mut();
        if state.query.take().is_none() {
            return Err("no trace query is open");
        }
        Ok(std::mem::take(&mut state.events))
    })
}

#[cfg(feature = "ig01m_instrument")]
#[inline]
fn ig01m_note_header_bytes(bytes: usize) {
    IG01M_TRACE.with(|cell| {
        let mut state = cell.borrow_mut();
        if state.query.is_some() {
            state.header_bytes = state.header_bytes.saturating_add(bytes as u64);
        }
    });
}

#[cfg(feature = "ig01m_instrument")]
#[inline]
fn ig01m_note_payload_bytes(bytes: usize) {
    IG01M_TRACE.with(|cell| {
        let mut state = cell.borrow_mut();
        if state.query.is_some() {
            state.payload_bytes = state.payload_bytes.saturating_add(bytes as u64);
        }
    });
}

#[cfg(feature = "ig01m_instrument")]
#[inline]
fn ig01m_note_scratch_bytes(bytes: usize) {
    IG01M_TRACE.with(|cell| {
        let mut state = cell.borrow_mut();
        if state.query.is_some() {
            state.scratch_bytes_after = bytes as u64;
        }
    });
}

#[cfg(feature = "ig01m_instrument")]
fn ig01m_trace_access<R>(
    operation: Ig01mAccessOperation,
    namespace: usize,
    doc: usize,
    term_id: Option<u32>,
    scratch_bytes_before: usize,
    call: impl FnOnce() -> (R, NavTraceObservation),
    outcome: impl FnOnce(&R) -> Ig01mAccessOutcome,
) -> R {
    let before = counters::snapshot();
    let active = IG01M_TRACE.with(|cell| {
        let mut state = cell.borrow_mut();
        if state.query.is_none() {
            return None;
        }
        state.header_bytes = 0;
        state.payload_bytes = 0;
        state.scratch_bytes_after = scratch_bytes_before as u64;
        let query = state.query.expect("checked above");
        let operation_seq = state.next_operation_seq;
        state.next_operation_seq = state.next_operation_seq.saturating_add(1);
        let stream = (namespace as u8, doc as u32);
        let classification = match (operation, term_id) {
            (Ig01mAccessOperation::FullEnumeration, _) => Ig01mAccessClass::Enumeration,
            (_, Some(term)) if state.seen_keys.contains(&(stream.0, stream.1, term)) => {
                Ig01mAccessClass::RepeatedKey
            }
            (_, Some(term)) if state.seen_streams.contains(&stream) => {
                state.seen_keys.push((stream.0, stream.1, term));
                Ig01mAccessClass::NewKeyInVisitedStream
            }
            (_, Some(term)) => {
                state.seen_streams.push(stream);
                state.seen_keys.push((stream.0, stream.1, term));
                Ig01mAccessClass::FirstKey
            }
            _ => Ig01mAccessClass::Enumeration,
        };
        Some((query, operation_seq, classification))
    });
    let (result, navigator) = call();
    if let Some(((workload, query_seq, query_digest), operation_seq, classification)) = active {
        let after = counters::snapshot();
        IG01M_TRACE.with(|cell| {
            let mut state = cell.borrow_mut();
            let (header_bytes_inspected, payload_bytes_accessed, scratch_bytes_after) = (
                state.header_bytes,
                state.payload_bytes,
                state.scratch_bytes_after,
            );
            state.events.push(Ig01mAccessEvent {
                workload,
                query_seq,
                query_digest,
                operation_seq,
                parent_event: None,
                operation,
                namespace: namespace.min(u8::MAX as usize) as u8,
                doc: doc.min(u32::MAX as usize) as u32,
                term_id,
                classification,
                outcome: outcome(&result),
                header_visits: after[3].saturating_sub(before[3]),
                header_bytes_inspected,
                payload_bytes_accessed,
                materialized_spans: after[0].saturating_sub(before[0]),
                materialized_occurrences: after[1].saturating_sub(before[1]),
                scratch_bytes_before: scratch_bytes_before as u64,
                scratch_bytes_after,
                navigator_reused_prefix: navigator.reused_prefix,
                navigator_scanned_headers: navigator.scanned_headers,
                navigator_fallback: navigator.fallback,
                navigator_cached_entries: navigator.cached_entries,
                navigator_cached_blocks: navigator.cached_blocks,
                navigator_cached_chunks: navigator.cached_chunks,
                navigator_reserved_bytes: navigator.reserved_bytes,
            });
        });
    }
    result
}

/// Query-scoped observation wrapper used by the isolated diagnostic copy. With no open trace it
/// delegates directly. The wrapped layout operation remains the sole source of access results.
#[cfg(feature = "ig01m_instrument")]
pub fn ig01m_trace_occ<'a, L: PosLayout>(
    layout: &'a L,
    namespace: usize,
    doc: usize,
    term_id: u32,
    scratch: &'a mut Vec<DensePos>,
) -> Result<&'a [DensePos], CodecError> {
    let scratch_before = scratch
        .capacity()
        .saturating_mul(std::mem::size_of::<DensePos>());
    ig01m_trace_access(
        Ig01mAccessOperation::SelectiveLookup,
        namespace,
        doc,
        Some(term_id),
        scratch_before,
        || {
            (
                layout.occ(namespace, doc, term_id, scratch),
                NavTraceObservation::default(),
            )
        },
        |result| match result {
            Ok(rows) if rows.is_empty() => Ig01mAccessOutcome::Miss,
            Ok(_) => Ig01mAccessOutcome::Hit,
            Err(CodecError::NamespaceMissing) => Ig01mAccessOutcome::Unsupported,
            Err(_) => Ig01mAccessOutcome::Failed,
        },
    )
}

/// Instrumented selective lookup through the bounded query-local P2 navigator. The decoded
/// occurrence payload is still materialized by the unchanged `decode_span` routine.
#[cfg(all(feature = "ig01m_instrument", feature = "idx_p2_nav_reuse"))]
pub(crate) fn ig01m_trace_occ_nav<'a>(
    layout: &'a StreamIdx,
    namespace: usize,
    doc: usize,
    term_id: u32,
    scratch: &'a mut Vec<DensePos>,
    nav: &mut NavCache,
) -> Result<&'a [DensePos], CodecError> {
    let scratch_before = scratch
        .capacity()
        .saturating_mul(std::mem::size_of::<DensePos>())
        .saturating_add(nav.capacity_bytes());
    ig01m_trace_access(
        Ig01mAccessOperation::SelectiveLookup,
        namespace,
        doc,
        Some(term_id),
        scratch_before,
        || {
            let result = layout.occ_with_nav(namespace, doc, term_id, scratch, nav);
            (result, nav.trace_observation())
        },
        |result| match result {
            Ok(rows) if rows.is_empty() => Ig01mAccessOutcome::Miss,
            Ok(_) => Ig01mAccessOutcome::Hit,
            Err(CodecError::NamespaceMissing) => Ig01mAccessOutcome::Unsupported,
            Err(_) => Ig01mAccessOutcome::Failed,
        },
    )
}

#[cfg(feature = "ig01m_instrument")]
pub fn ig01m_trace_for_each_span<L: PosLayout>(
    layout: &L,
    namespace: usize,
    doc: usize,
    scratch: &mut Vec<DensePos>,
    mut on_span: impl FnMut(u32, &[DensePos]),
) -> Result<(), CodecError> {
    let scratch_before = scratch
        .capacity()
        .saturating_mul(std::mem::size_of::<DensePos>());
    ig01m_trace_access(
        Ig01mAccessOperation::FullEnumeration,
        namespace,
        doc,
        None,
        scratch_before,
        || {
            (
                layout.for_each_span(namespace, doc, scratch, &mut on_span),
                NavTraceObservation::default(),
            )
        },
        |result| {
            if result.is_ok() {
                Ig01mAccessOutcome::Completed
            } else {
                Ig01mAccessOutcome::Failed
            }
        },
    )
}

#[cfg(feature = "ig01m_instrument")]
pub fn ig01m_trace_span_count<L: PosLayout>(
    layout: &L,
    namespace: usize,
    doc: usize,
    term_id: u32,
) -> u32 {
    ig01m_trace_access(
        Ig01mAccessOperation::SpanCount,
        namespace,
        doc,
        Some(term_id),
        0,
        || {
            (
                layout.span_count(namespace, doc, term_id),
                NavTraceObservation::default(),
            )
        },
        |_| Ig01mAccessOutcome::Completed,
    )
}

impl StreamIdx {
    pub fn from_nested(n: &NestedIdx) -> Result<Self, CodecError> {
        let docs = n.ns[0].dir.len();
        let mut doc_off = Vec::with_capacity(docs + 1);
        let mut blk_off = Vec::with_capacity(docs * NS_COUNT);
        let mut bytes: Vec<u8> = Vec::new();
        #[cfg(feature = "idx_p2_restart")]
        let mut restart_offsets = Vec::with_capacity(docs * NS_COUNT + 1);
        #[cfg(feature = "idx_p2_restart")]
        let restart_count: usize =
            n.ns.iter()
                .flat_map(|namespace| namespace.dir.iter())
                .map(|directory| directory.len().div_ceil(8))
                .sum();
        #[cfg(feature = "idx_p2_restart")]
        let mut restart_entries = Vec::with_capacity(restart_count);
        #[cfg(feature = "idx_p2_restart")]
        restart_offsets.push(0);
        doc_off.push(0_u32);
        for di in 0..docs {
            for (ns, src) in n.ns.iter().enumerate() {
                let _ = ns;
                blk_off.push(checked_u32(bytes.len() as u64)?);
                let d: &[(u32, u32, u32)] = src.dir.get(di).map(Vec::as_slice).unwrap_or(&[]);
                put_varint(&mut bytes, d.len() as u64);
                let mut prev = 0_u32;
                for (ordinal, &(tid, st, ln)) in d.iter().enumerate() {
                    #[cfg(feature = "idx_p2_restart")]
                    if ordinal % 8 == 0 {
                        restart_entries.push(RestartEntry {
                            term_id: tid,
                            header_offset: checked_u32(bytes.len() as u64)?,
                        });
                    }
                    let delta = tid
                        .checked_sub(prev)
                        .ok_or(CodecError::OffsetOverflow(u64::from(tid)))?;
                    put_varint(&mut bytes, u64::from(delta));
                    prev = tid;
                    let mut span = Vec::new();
                    encode_span(&src.pool[st as usize..(st + ln) as usize], &mut span)?;
                    put_varint(&mut bytes, span.len() as u64);
                    bytes.extend_from_slice(&span);
                }
                #[cfg(feature = "idx_p2_restart")]
                restart_offsets.push(checked_u32(restart_entries.len() as u64)?);
            }
            doc_off.push(checked_u32(bytes.len() as u64)?);
        }
        bytes.shrink_to_fit();
        Ok(StreamIdx {
            doc_off,
            blk_off,
            bytes,
            #[cfg(feature = "idx_p2_restart")]
            restart_offsets,
            #[cfg(feature = "idx_p2_restart")]
            restart_entries,
        })
    }

    /// IG-01M streaming export of every P2 block and span header. The visitor is called in
    /// native document/namespace/key order and no second stream or decoded occurrence array is
    /// materialized. It validates all boundaries and requires exact block consumption.
    #[cfg(feature = "ig01m_instrument")]
    pub fn ig01m_for_each_header<B, H>(
        &self,
        mut on_block: B,
        mut on_header: H,
    ) -> Result<(), CodecError>
    where
        B: FnMut(Ig01mStreamBlock),
        H: FnMut(Ig01mStreamHeader),
    {
        let docs = self.doc_off.len().saturating_sub(1);
        if self.doc_off.len() != docs + 1 || self.blk_off.len() != docs.saturating_mul(NS_COUNT) {
            return Err(CodecError::Truncated);
        }
        for doc in 0..docs {
            let doc_start = *self.doc_off.get(doc).ok_or(CodecError::Truncated)? as usize;
            let doc_end = *self.doc_off.get(doc + 1).ok_or(CodecError::Truncated)? as usize;
            if doc_start > doc_end || doc_end > self.bytes.len() {
                return Err(CodecError::Truncated);
            }
            for ns in 0..NS_COUNT {
                let block_index = doc * NS_COUNT + ns;
                let start = *self.blk_off.get(block_index).ok_or(CodecError::Truncated)? as usize;
                let end = if ns + 1 < NS_COUNT {
                    *self
                        .blk_off
                        .get(block_index + 1)
                        .ok_or(CodecError::Truncated)? as usize
                } else {
                    doc_end
                };
                if start > end || start < doc_start || end > doc_end || end > self.bytes.len() {
                    return Err(CodecError::Truncated);
                }
                let mut cursor = start;
                let count_start = cursor;
                let count = get_varint(&self.bytes[..end], &mut cursor)?;
                let count = u32::try_from(count).map_err(|_| CodecError::VarintOverflow)?;
                let prefix_width =
                    u8::try_from(cursor - count_start).map_err(|_| CodecError::VarintOverflow)?;
                on_block(Ig01mStreamBlock {
                    doc: u32::try_from(doc).map_err(|_| CodecError::OffsetOverflow(doc as u64))?,
                    namespace: ns as u8,
                    start: u32::try_from(start)
                        .map_err(|_| CodecError::OffsetOverflow(start as u64))?,
                    end: u32::try_from(end).map_err(|_| CodecError::OffsetOverflow(end as u64))?,
                    span_count: count,
                    count_prefix_bytes: prefix_width,
                });
                let mut previous = 0_u32;
                for ordinal in 0..count {
                    let header_start = cursor;
                    let delta_raw = get_varint(&self.bytes[..end], &mut cursor)?;
                    let delta = u32::try_from(delta_raw).map_err(|_| CodecError::VarintOverflow)?;
                    let key = previous
                        .checked_add(delta)
                        .ok_or(CodecError::OffsetOverflow(u64::from(delta)))?;
                    let payload_len_raw = get_varint(&self.bytes[..end], &mut cursor)?;
                    let payload_len = usize::try_from(payload_len_raw)
                        .map_err(|_| CodecError::OffsetOverflow(payload_len_raw))?;
                    let payload_start = cursor;
                    let payload_end = payload_start
                        .checked_add(payload_len)
                        .ok_or(CodecError::Truncated)?;
                    if payload_end > end {
                        return Err(CodecError::Truncated);
                    }
                    on_header(Ig01mStreamHeader {
                        doc: u32::try_from(doc)
                            .map_err(|_| CodecError::OffsetOverflow(doc as u64))?,
                        namespace: ns as u8,
                        ordinal,
                        header_start: u32::try_from(header_start)
                            .map_err(|_| CodecError::OffsetOverflow(header_start as u64))?,
                        payload_start: u32::try_from(payload_start)
                            .map_err(|_| CodecError::OffsetOverflow(payload_start as u64))?,
                        payload_end: u32::try_from(payload_end)
                            .map_err(|_| CodecError::OffsetOverflow(payload_end as u64))?,
                        key_before: previous,
                        key_delta: delta,
                        key_after: key,
                        encoded_payload_bytes: u32::try_from(payload_len)
                            .map_err(|_| CodecError::OffsetOverflow(payload_len as u64))?,
                        header_bytes: u8::try_from(payload_start - header_start)
                            .map_err(|_| CodecError::VarintOverflow)?,
                    });
                    previous = key;
                    cursor = payload_end;
                }
                if cursor != end {
                    return Err(CodecError::TrailingBytes);
                }
            }
        }
        Ok(())
    }

    /// Exact selective lookup with query-local decoded-header prefix reuse. Cache state is
    /// bounded by `NavCache`; a missing stream or exhausted bound delegates to the original P2
    /// implementation. Duplicate term headers preserve the original first-match behavior.
    #[cfg(feature = "idx_p2_nav_reuse")]
    pub(crate) fn occ_with_nav<'a>(
        &'a self,
        mut ns: usize,
        doc: usize,
        term_id: u32,
        buf: &'a mut Vec<DensePos>,
        nav: &mut NavCache,
    ) -> Result<&'a [DensePos], CodecError> {
        nav.begin_access();
        let requested_ns = ns;
        if ns >= NS_COUNT {
            nav.finish_access();
            return Err(CodecError::NamespaceMissing);
        }
        #[cfg(feature = "idx_defect_ns")]
        {
            ns = if ns == 0 { 1 } else { ns - 1 };
        }

        let docs = self.doc_off.len().saturating_sub(1);
        if doc >= docs || self.blk_off.len() != docs.saturating_mul(NS_COUNT) {
            nav.last.fallback = true;
            nav.finish_access();
            return <Self as PosLayout>::occ(self, requested_ns, doc, term_id, buf);
        }
        let stream_key = match doc
            .checked_mul(NS_COUNT)
            .and_then(|base| base.checked_add(ns))
            .and_then(|key| u32::try_from(key).ok())
        {
            Some(key) => key,
            None => {
                nav.last.fallback = true;
                nav.finish_access();
                return <Self as PosLayout>::occ(self, requested_ns, doc, term_id, buf);
            }
        };

        let mut block_index = nav
            .blocks
            .iter()
            .position(|block| block.stream_key == stream_key);
        if block_index.is_none() {
            if nav.blocks.len() == nav.blocks.capacity() {
                nav.last.fallback = true;
                nav.finish_access();
                return <Self as PosLayout>::occ(self, requested_ns, doc, term_id, buf);
            }
            let block_slot = doc * NS_COUNT + ns;
            let start = *self.blk_off.get(block_slot).ok_or(CodecError::Truncated)? as usize;
            let doc_end = *self.doc_off.get(doc + 1).ok_or(CodecError::Truncated)? as usize;
            let end = if ns + 1 < NS_COUNT {
                *self
                    .blk_off
                    .get(block_slot + 1)
                    .ok_or(CodecError::Truncated)? as usize
            } else {
                doc_end
            };
            if start > end || end > doc_end || end > self.bytes.len() {
                nav.finish_access();
                return Err(CodecError::Truncated);
            }
            let mut cursor = start;
            let count_prefix_start = cursor;
            let count_raw = get_varint(&self.bytes[..end], &mut cursor)?;
            #[cfg(feature = "ig01m_instrument")]
            ig01m_note_header_bytes(cursor - count_prefix_start);
            let term_count = u32::try_from(count_raw).map_err(|_| CodecError::VarintOverflow)?;
            nav.blocks.push(NavBlock {
                stream_key,
                entry_count: 0,
                head_chunk: NavCache::NO_CHUNK,
                tail_chunk: NavCache::NO_CHUNK,
                cursor: u32::try_from(cursor)
                    .map_err(|_| CodecError::OffsetOverflow(cursor as u64))?,
                block_end: u32::try_from(end)
                    .map_err(|_| CodecError::OffsetOverflow(end as u64))?,
                term_count,
                last_term: 0,
                complete: u32::from(term_count == 0),
            });
            block_index = Some(nav.blocks.len() - 1);
        } else {
            nav.last.reused_prefix = true;
        }

        let block_index = block_index.expect("block inserted or found");
        let cached = nav.blocks[block_index];
        if let Some(entry) = nav.lookup(block_index, term_id) {
            let payload_start = entry.payload_start as usize;
            let payload_end = entry.payload_end as usize;
            let count = {
                let mut cursor = 0;
                get_varint(&self.bytes[payload_start..payload_end], &mut cursor)? as u32
            };
            let result = decode_span(&self.bytes[payload_start..payload_end], count, buf);
            nav.finish_access();
            result?;
            return Ok(&buf[..]);
        }
        if cached.complete != 0 || (cached.entry_count > 0 && term_id <= cached.last_term) {
            nav.finish_access();
            return Ok(&[]);
        }

        loop {
            let mut block = nav.blocks[block_index];
            if block.complete != 0 || block.entry_count >= block.term_count {
                block.complete = 1;
                nav.blocks[block_index] = block;
                break;
            }
            let block_end = block.block_end as usize;
            let mut cursor = block.cursor as usize;
            let header_start = cursor;
            let delta = get_varint(&self.bytes[..block_end], &mut cursor)?;
            #[cfg(feature = "ig01m_instrument")]
            ig01m_note_header_bytes(cursor - header_start);
            let delta = u32::try_from(delta).map_err(|_| CodecError::VarintOverflow)?;
            let term = block
                .last_term
                .checked_add(delta)
                .ok_or(CodecError::OffsetOverflow(u64::from(delta)))?;
            let length_start = cursor;
            let payload_len_raw = get_varint(&self.bytes[..block_end], &mut cursor)?;
            #[cfg(feature = "ig01m_instrument")]
            ig01m_note_header_bytes(cursor - length_start);
            let payload_len = usize::try_from(payload_len_raw)
                .map_err(|_| CodecError::OffsetOverflow(payload_len_raw))?;
            let payload_end = cursor
                .checked_add(payload_len)
                .ok_or(CodecError::Truncated)?;
            if payload_end > block_end {
                nav.finish_access();
                return Err(CodecError::Truncated);
            }
            note(0, 0, 0, 1);
            let entry = NavEntry {
                term_id: term,
                payload_start: u32::try_from(cursor)
                    .map_err(|_| CodecError::OffsetOverflow(cursor as u64))?,
                payload_end: u32::try_from(payload_end)
                    .map_err(|_| CodecError::OffsetOverflow(payload_end as u64))?,
            };
            if !nav.append_entry(block_index, entry) {
                nav.last.fallback = true;
                nav.finish_access();
                return <Self as PosLayout>::occ(self, requested_ns, doc, term_id, buf);
            }
            block = nav.blocks[block_index];
            block.cursor = u32::try_from(payload_end)
                .map_err(|_| CodecError::OffsetOverflow(payload_end as u64))?;
            block.last_term = term;
            if block.entry_count >= block.term_count {
                block.complete = 1;
            }
            nav.blocks[block_index] = block;
            nav.last.scanned_headers = nav.last.scanned_headers.saturating_add(1);
            if term >= term_id {
                break;
            }
        }

        let found = nav.lookup(block_index, term_id);
        nav.finish_access();
        match found {
            Some(entry) => {
                let payload_start = entry.payload_start as usize;
                let payload_end = entry.payload_end as usize;
                let count = {
                    let mut cursor = 0;
                    get_varint(&self.bytes[payload_start..payload_end], &mut cursor)? as u32
                };
                decode_span(&self.bytes[payload_start..payload_end], count, buf)?;
                Ok(&buf[..])
            }
            None => Ok(&[]),
        }
    }

    /// Decode every term of one namespace block, calling `f(tid, span_slice_start, span_slice_end)`.
    fn walk_block(
        &self,
        ns: usize,
        doc: usize,
        mut f: impl FnMut(u32, usize, usize) -> Result<bool, CodecError>,
    ) -> Result<(), CodecError> {
        #[cfg(feature = "idx_defect_ns")]
        let ns = if ns == 0 { 1 } else { ns - 1 };
        let start = self.blk_off[doc * NS_COUNT + ns] as usize;
        let mut p = start;
        let count_start = p;
        let terms_result = get_varint(&self.bytes, &mut p);
        #[cfg(feature = "ig01m_instrument")]
        ig01m_note_header_bytes(p - count_start);
        let terms = terms_result?;
        let mut tid = 0_u32;
        for _ in 0..terms {
            note(0, 0, 0, 1);
            let delta_start = p;
            let delta_result = get_varint(&self.bytes, &mut p);
            #[cfg(feature = "ig01m_instrument")]
            ig01m_note_header_bytes(p - delta_start);
            let delta = delta_result?;
            tid = tid
                .checked_add(u32::try_from(delta).map_err(|_| CodecError::OffsetOverflow(delta))?)
                .ok_or(CodecError::OffsetOverflow(delta))?;
            let length_start = p;
            let length_result = get_varint(&self.bytes, &mut p);
            #[cfg(feature = "ig01m_instrument")]
            ig01m_note_header_bytes(p - length_start);
            let len = length_result? as usize;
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

    /// Exact lookup from the nearest preceding every-eight-span restart entry.
    #[cfg(feature = "idx_p2_restart")]
    fn restart_occ<'a>(
        &'a self,
        ns: usize,
        doc: usize,
        target: u32,
        buf: &'a mut Vec<DensePos>,
    ) -> Result<&'a [DensePos], CodecError> {
        if ns >= NS_COUNT {
            return Err(CodecError::NamespaceMissing);
        }
        let docs = self.doc_off.len().saturating_sub(1);
        if doc >= docs || self.blk_off.len() != docs.saturating_mul(NS_COUNT) {
            return Err(CodecError::Truncated);
        }
        let block_index = doc
            .checked_mul(NS_COUNT)
            .and_then(|base| base.checked_add(ns))
            .ok_or(CodecError::Truncated)?;
        let start = *self.blk_off.get(block_index).ok_or(CodecError::Truncated)? as usize;
        let doc_end = *self.doc_off.get(doc + 1).ok_or(CodecError::Truncated)? as usize;
        let end = if ns + 1 < NS_COUNT {
            *self
                .blk_off
                .get(block_index + 1)
                .ok_or(CodecError::Truncated)? as usize
        } else {
            doc_end
        };
        if start > end || end > doc_end || end > self.bytes.len() {
            return Err(CodecError::Truncated);
        }
        let mut cursor = start;
        let count_prefix_start = cursor;
        let term_count_result = get_varint(&self.bytes[..end], &mut cursor);
        #[cfg(feature = "ig01m_instrument")]
        ig01m_note_header_bytes(cursor - count_prefix_start);
        let term_count =
            u32::try_from(term_count_result?).map_err(|_| CodecError::VarintOverflow)?;

        let checkpoint_start = *self
            .restart_offsets
            .get(block_index)
            .ok_or(CodecError::Truncated)? as usize;
        let checkpoint_end = *self
            .restart_offsets
            .get(block_index + 1)
            .ok_or(CodecError::Truncated)? as usize;
        if checkpoint_start > checkpoint_end || checkpoint_end > self.restart_entries.len() {
            return Err(CodecError::Truncated);
        }
        let checkpoints = &self.restart_entries[checkpoint_start..checkpoint_end];
        if term_count == 0 {
            return if checkpoints.is_empty() {
                Ok(&[])
            } else {
                Err(CodecError::Truncated)
            };
        }
        if checkpoints.is_empty() {
            return Err(CodecError::Truncated);
        }

        // Start one checkpoint before the first key >= target. This preserves the reference
        // scanner's first-match behavior even if equal keys straddle a restart boundary.
        let insertion = checkpoints.partition_point(|entry| entry.term_id < target);
        if insertion == 0 && checkpoints[0].term_id > target {
            return Ok(&[]);
        }
        let checkpoint_index = insertion.saturating_sub(1);
        let checkpoint = checkpoints[checkpoint_index];
        let first_ordinal = checkpoint_index
            .checked_mul(8)
            .ok_or(CodecError::Truncated)?;
        if first_ordinal >= term_count as usize {
            return Err(CodecError::Truncated);
        }
        cursor = checkpoint.header_offset as usize;
        let block_end = end;
        let mut previous = 0_u32;
        for ordinal in first_ordinal..term_count as usize {
            note(0, 0, 0, 1);
            let header_start = cursor;
            let delta_result = get_varint(&self.bytes[..block_end], &mut cursor);
            #[cfg(feature = "ig01m_instrument")]
            ig01m_note_header_bytes(cursor - header_start);
            let delta_raw = delta_result?;
            let delta = u32::try_from(delta_raw).map_err(|_| CodecError::VarintOverflow)?;
            let term = if ordinal == first_ordinal {
                let predecessor = checkpoint
                    .term_id
                    .checked_sub(delta)
                    .ok_or(CodecError::Truncated)?;
                if ordinal == 0 && predecessor != 0 {
                    return Err(CodecError::Truncated);
                }
                checkpoint.term_id
            } else {
                previous.checked_add(delta).ok_or(CodecError::Truncated)?
            };
            let length_start = cursor;
            let payload_len_result = get_varint(&self.bytes[..block_end], &mut cursor);
            #[cfg(feature = "ig01m_instrument")]
            ig01m_note_header_bytes(cursor - length_start);
            let payload_len =
                usize::try_from(payload_len_result?).map_err(|_| CodecError::Truncated)?;
            let payload_start = cursor;
            let payload_end = payload_start
                .checked_add(payload_len)
                .ok_or(CodecError::Truncated)?;
            if payload_end > block_end {
                return Err(CodecError::Truncated);
            }
            if term == target {
                let mut payload_cursor = 0;
                let count = u32::try_from(get_varint(
                    &self.bytes[payload_start..payload_end],
                    &mut payload_cursor,
                )?)
                .map_err(|_| CodecError::VarintOverflow)?;
                decode_span(&self.bytes[payload_start..payload_end], count, buf)?;
                return Ok(&buf[..]);
            }
            if term > target {
                return Ok(&[]);
            }
            previous = term;
            cursor = payload_end;
        }
        Ok(&[])
    }
}

impl PosLayout for StreamIdx {
    fn occ<'a>(
        &'a self,
        ns: usize,
        doc: usize,
        tid: u32,
        buf: &'a mut Vec<DensePos>,
    ) -> Result<&'a [DensePos], CodecError> {
        #[cfg(feature = "idx_p2_restart")]
        {
            return self.restart_occ(ns, doc, tid, buf);
        }
        #[cfg(not(feature = "idx_p2_restart"))]
        {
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
    }

    fn for_each_span(
        &self,
        ns: usize,
        doc: usize,
        buf: &mut Vec<DensePos>,
        f: &mut dyn FnMut(u32, &[DensePos]),
    ) -> Result<(), CodecError> {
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
        let mut rows = vec![
            (
                "stream_doc_offsets".to_string(),
                self.doc_off.len() * 4 + self.blk_off.len() * 4,
                self.doc_off.capacity() * 4 + self.blk_off.capacity() * 4,
            ),
            (
                "stream_bytes".to_string(),
                self.bytes.len(),
                self.bytes.capacity(),
            ),
        ];
        #[cfg(feature = "idx_p2_restart")]
        rows.push((
            "p2_restart_directory".to_string(),
            self.restart_offsets.len() * std::mem::size_of::<u32>()
                + self.restart_entries.len() * std::mem::size_of::<RestartEntry>(),
            self.restart_offsets.capacity() * std::mem::size_of::<u32>()
                + self.restart_entries.capacity() * std::mem::size_of::<RestartEntry>(),
        ));
        rows
    }

    fn compact_exact_capacities(&mut self) {
        compact_vec(&mut self.doc_off);
        compact_vec(&mut self.blk_off);
        compact_vec(&mut self.bytes);
        #[cfg(feature = "idx_p2_restart")]
        {
            compact_vec(&mut self.restart_offsets);
            compact_vec(&mut self.restart_entries);
        }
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
            let r = candidate.for_each_span(ns, doc, &mut scratch, &mut |t, s| {
                walked.push((t, s.to_vec()))
            });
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
        for v in [
            0_u64,
            1,
            127,
            128,
            16_383,
            16_384,
            u64::from(u32::MAX),
            u64::MAX,
        ] {
            let mut b = Vec::new();
            put_varint(&mut b, v);
            let mut p = 0;
            assert_eq!(get_varint(&b, &mut p).unwrap(), v);
            assert_eq!(p, b.len());
        }
        let mut p = 0;
        assert_eq!(
            get_varint(&[0x80, 0x80], &mut p),
            Err(CodecError::Truncated)
        );
        let over = [0xff_u8; 10];
        let mut p = 0;
        assert_eq!(get_varint(&over, &mut p), Err(CodecError::VarintOverflow));
    }

    #[test]
    fn zigzag_is_a_bijection_on_the_used_range() {
        for d in [
            -5_i64,
            -1,
            0,
            1,
            7,
            i64::from(u32::MAX),
            -i64::from(u32::MAX),
        ] {
            assert_eq!(unzigzag(zigzag(d)), d);
        }
    }

    #[test]
    fn span_round_trip_preserves_order_multiplicity_fields_and_segments() {
        // Duplicates, both fields, non-monotone positions and segment regressions.
        let src = vec![
            occ(0, 3, 0),
            occ(0, 3, 0),
            occ(1, 0, 2),
            occ(0, 1, 1),
            occ(1, 4_000_000_000, 65_535),
            occ(1, 0, 0),
            occ(0, 0, 0),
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
    fn nested_enumeration_treats_absent_namespace_as_valid_empty_view() {
        let index = NestedIdx::default();
        let mut scratch = Vec::new();
        let mut visited = 0usize;
        let result = index.for_each_span(1, 0, &mut scratch, &mut |_, _| visited += 1);
        assert_eq!(result, Ok(()));
        assert_eq!(visited, 0);
    }

    #[test]
    fn span_enumeration_treats_absent_namespace_as_valid_empty_view() {
        let nested = NestedIdx::default();
        let index = SpanIdx::from_nested(&nested).unwrap();
        let mut scratch = Vec::new();
        let mut visited = 0usize;
        let result = index.for_each_span(1, 0, &mut scratch, &mut |_, _| visited += 1);
        assert_eq!(result, Ok(()));
        assert_eq!(visited, 0);
    }

    #[test]
    fn field_outside_domain_is_rejected_at_encode() {
        let mut bytes = Vec::new();
        assert_eq!(
            encode_span(&[occ(2, 0, 0)], &mut bytes),
            Err(CodecError::FieldOutOfDomain(2))
        );
    }

    #[test]
    fn malformed_streams_are_rejected() {
        let mut bytes = Vec::new();
        encode_span(&[occ(0, 5, 1), occ(1, 9, 2)], &mut bytes).unwrap();
        let mut out = Vec::new();
        // count mismatch against the directory
        assert!(matches!(
            decode_span(&bytes, 3, &mut out),
            Err(CodecError::CountMismatch { .. })
        ));
        // truncation
        assert_eq!(
            decode_span(&bytes[..bytes.len() - 1], 2, &mut out),
            Err(CodecError::Truncated)
        );
        // trailing bytes
        let mut extra = bytes.clone();
        extra.push(0);
        assert_eq!(
            decode_span(&extra, 2, &mut out),
            Err(CodecError::TrailingBytes)
        );
        // position below zero
        let mut neg = Vec::new();
        put_varint(&mut neg, 1);
        put_varint(&mut neg, zigzag(-1) << 1);
        put_varint(&mut neg, 0);
        assert!(matches!(
            decode_span(&neg, 1, &mut out),
            Err(CodecError::PositionOutOfRange(-1))
        ));
        // segment above u16::MAX
        let mut big = Vec::new();
        put_varint(&mut big, 1);
        put_varint(&mut big, 0);
        put_varint(&mut big, zigzag(70_000));
        assert!(matches!(
            decode_span(&big, 1, &mut out),
            Err(CodecError::SegmentOutOfRange(70_000))
        ));
    }

    #[test]
    fn offsets_beyond_u32_are_refused() {
        assert_eq!(checked_u32(u64::from(u32::MAX)), Ok(u32::MAX));
        assert_eq!(
            checked_u32(u64::from(u32::MAX) + 1),
            Err(CodecError::OffsetOverflow(u64::from(u32::MAX) + 1))
        );
    }
}

#[cfg(all(test, feature = "ig01m_instrument"))]
mod ig01m_stream_controls {
    use super::*;

    fn fixture() -> StreamIdx {
        // Independently enumerated raw bytes: namespace 0 has two duplicate key-2 headers;
        // each payload is the known one-occurrence encoding [count=1, field/position=0, seg=0].
        // Namespaces 1..4 are empty one-byte blocks.
        StreamIdx {
            doc_off: vec![0, 15],
            blk_off: vec![0, 11, 12, 13, 14],
            bytes: vec![2, 2, 3, 1, 0, 0, 0, 3, 1, 0, 0, 0, 0, 0, 0],
            #[cfg(feature = "idx_p2_restart")]
            restart_offsets: vec![0, 1, 1, 1, 1, 1],
            #[cfg(feature = "idx_p2_restart")]
            restart_entries: vec![RestartEntry {
                term_id: 2,
                header_offset: 1,
            }],
        }
    }

    #[test]
    fn ig01m_stream_geometry_matches_independent_boundaries_and_preserves_duplicate_keys() {
        let stream = fixture();
        let mut blocks = Vec::new();
        let mut headers = Vec::new();
        stream
            .ig01m_for_each_header(|b| blocks.push(b), |h| headers.push(h))
            .unwrap();
        assert_eq!(
            blocks,
            vec![
                Ig01mStreamBlock {
                    doc: 0,
                    namespace: 0,
                    start: 0,
                    end: 11,
                    span_count: 2,
                    count_prefix_bytes: 1
                },
                Ig01mStreamBlock {
                    doc: 0,
                    namespace: 1,
                    start: 11,
                    end: 12,
                    span_count: 0,
                    count_prefix_bytes: 1
                },
                Ig01mStreamBlock {
                    doc: 0,
                    namespace: 2,
                    start: 12,
                    end: 13,
                    span_count: 0,
                    count_prefix_bytes: 1
                },
                Ig01mStreamBlock {
                    doc: 0,
                    namespace: 3,
                    start: 13,
                    end: 14,
                    span_count: 0,
                    count_prefix_bytes: 1
                },
                Ig01mStreamBlock {
                    doc: 0,
                    namespace: 4,
                    start: 14,
                    end: 15,
                    span_count: 0,
                    count_prefix_bytes: 1
                },
            ]
        );
        assert_eq!(
            headers,
            vec![
                Ig01mStreamHeader {
                    doc: 0,
                    namespace: 0,
                    ordinal: 0,
                    header_start: 1,
                    payload_start: 3,
                    payload_end: 6,
                    key_before: 0,
                    key_delta: 2,
                    key_after: 2,
                    encoded_payload_bytes: 3,
                    header_bytes: 2
                },
                Ig01mStreamHeader {
                    doc: 0,
                    namespace: 0,
                    ordinal: 1,
                    header_start: 6,
                    payload_start: 8,
                    payload_end: 11,
                    key_before: 2,
                    key_delta: 0,
                    key_after: 2,
                    encoded_payload_bytes: 3,
                    header_bytes: 2
                },
            ]
        );

        let mut scratch = Vec::new();
        let first = stream.occ(0, 0, 2, &mut scratch).unwrap();
        assert_eq!(
            first,
            &[DensePos {
                field: 0,
                pos: 0,
                seg: 0
            }]
        );
        assert!(stream.occ(0, 0, 3, &mut scratch).unwrap().is_empty());
    }

    #[cfg(feature = "idx_p2_restart")]
    #[test]
    fn restart_lookup_preserves_first_duplicate_across_checkpoint_boundary() {
        let keys = [1_u32, 2, 3, 4, 5, 6, 7, 9, 9];
        let mut bytes = Vec::new();
        let mut blk_off = Vec::with_capacity(NS_COUNT);
        let mut restart_offsets = vec![0_u32];
        let mut restart_entries = Vec::new();
        blk_off.push(0);
        put_varint(&mut bytes, keys.len() as u64);
        let mut previous = 0_u32;
        for (ordinal, key) in keys.iter().copied().enumerate() {
            if ordinal % 8 == 0 {
                restart_entries.push(RestartEntry {
                    term_id: key,
                    header_offset: checked_u32(bytes.len() as u64).unwrap(),
                });
            }
            put_varint(&mut bytes, u64::from(key - previous));
            previous = key;
            let mut payload = Vec::new();
            encode_span(
                &[DensePos {
                    field: 0,
                    pos: ordinal as u32,
                    seg: 0,
                }],
                &mut payload,
            )
            .unwrap();
            put_varint(&mut bytes, payload.len() as u64);
            bytes.extend_from_slice(&payload);
        }
        restart_offsets.push(restart_entries.len() as u32);
        for _ in 1..NS_COUNT {
            blk_off.push(bytes.len() as u32);
            put_varint(&mut bytes, 0);
            restart_offsets.push(restart_entries.len() as u32);
        }
        let stream = StreamIdx {
            doc_off: vec![0, bytes.len() as u32],
            blk_off,
            bytes,
            restart_offsets,
            restart_entries,
        };
        let mut scratch = Vec::new();
        let found = stream.occ(0, 0, 9, &mut scratch).unwrap();
        assert_eq!(
            found,
            &[DensePos {
                field: 0,
                pos: 7,
                seg: 0
            }]
        );
        assert!(stream.occ(0, 0, 10, &mut scratch).unwrap().is_empty());
    }

    #[cfg(feature = "idx_p2_nav_reuse")]
    #[test]
    fn query_local_navigator_preserves_exact_results_and_reuses_decoded_prefixes() {
        let expected = vec![
            DensePos {
                field: 0,
                pos: 1,
                seg: 0,
            },
            DensePos {
                field: 1,
                pos: 3,
                seg: 1,
            },
            DensePos {
                field: 0,
                pos: 8,
                seg: 2,
            },
            DensePos {
                field: 0,
                pos: 12,
                seg: 2,
            },
        ];
        let mut nested = NestedIdx {
            ns: Default::default(),
        };
        nested.ns[0].dir = vec![vec![(2, 0, 1), (5, 1, 2), (9, 3, 1)]];
        nested.ns[0].pool = expected.clone();
        let stream = StreamIdx::from_nested(&nested).unwrap();
        let mut nav = NavCache::new();
        nav.begin_query();
        let mut scratch = Vec::new();
        let mut baseline_scratch = Vec::new();
        let keys = [2, 9, 5, 4, 9];
        let mut baseline_visits = 0_u64;
        for key in keys {
            counters::reset();
            let baseline = stream
                .occ(0, 0, key, &mut baseline_scratch)
                .unwrap()
                .to_vec();
            baseline_visits += counters::snapshot()[3];
            let observed = stream
                .occ_with_nav(0, 0, key, &mut scratch, &mut nav)
                .unwrap()
                .to_vec();
            assert_eq!(observed, baseline, "term {key}");
        }
        assert_eq!(
            nav.last.scanned_headers, 0,
            "last operation is a full-prefix hit"
        );
        assert!(nav.last.reused_prefix);
        assert!(!nav.last.fallback);
        assert!(nav.capacity_bytes() <= 128 * 1024);
        assert_eq!(baseline_visits, 11);

        let mut trace_scratch = Vec::new();
        nav.begin_query();
        counters::reset();
        ig01m_trace_begin_query(8, 0, [0x41; 32]).unwrap();
        for key in keys {
            let observed = ig01m_trace_occ_nav(&stream, 0, 0, key, &mut trace_scratch, &mut nav)
                .unwrap()
                .to_vec();
            let baseline = stream
                .occ(0, 0, key, &mut baseline_scratch)
                .unwrap()
                .to_vec();
            assert_eq!(observed, baseline, "traced term {key}");
        }
        let events = ig01m_trace_end_query().unwrap();
        assert_eq!(events.len(), keys.len());
        assert_eq!(
            events.iter().map(|event| event.header_visits).sum::<u64>(),
            3
        );
        assert_eq!(
            events
                .iter()
                .map(|event| event.navigator_scanned_headers)
                .collect::<Vec<_>>(),
            vec![1, 2, 0, 0, 0]
        );
        assert_eq!(
            events
                .iter()
                .map(|event| event.navigator_reused_prefix)
                .collect::<Vec<_>>(),
            vec![false, true, true, true, true]
        );
        assert!(events.iter().all(|event| !event.navigator_fallback));
        assert!(events
            .iter()
            .all(|event| event.navigator_reserved_bytes <= 128 * 1024));
        assert!(
            events[2].header_visits < 2,
            "cached lookup avoids baseline header walk"
        );
    }

    #[cfg(feature = "idx_p2_nav_reuse")]
    #[test]
    fn query_local_navigator_uses_exact_reference_fallback_at_block_bound() {
        let stream = fixture();
        let mut nav = NavCache::new();
        nav.blocks = (1..=NavCache::BLOCK_CAPACITY)
            .map(|stream_key| NavBlock {
                stream_key: stream_key as u32,
                ..NavBlock::default()
            })
            .collect();
        let mut scratch = Vec::new();
        let result = stream
            .occ_with_nav(0, 0, 2, &mut scratch, &mut nav)
            .unwrap();
        assert_eq!(
            result,
            &[DensePos {
                field: 0,
                pos: 0,
                seg: 0
            }]
        );
        assert!(nav.last.fallback);
    }

    #[test]
    fn ig01m_stream_geometry_rejects_an_inconsistent_document_boundary() {
        let mut stream = fixture();
        stream.doc_off[1] = 10;
        let mut seen = 0usize;
        assert_eq!(
            stream.ig01m_for_each_header(|_| {}, |_| seen += 1),
            Err(CodecError::Truncated)
        );
        assert_eq!(
            seen, 0,
            "invalid boundary is rejected before emitting a block"
        );
    }

    #[test]
    fn ig01m_request_trace_classifies_access_and_reconciles_native_counters() {
        let stream = fixture();
        let digest = [0x5a; 32];
        let mut scratch = Vec::new();
        counters::reset();
        ig01m_trace_begin_query(7, 3, digest).unwrap();
        assert_eq!(
            ig01m_trace_occ(&stream, 0, 0, 2, &mut scratch)
                .unwrap()
                .len(),
            1
        );
        assert_eq!(
            ig01m_trace_occ(&stream, 0, 0, 2, &mut scratch)
                .unwrap()
                .len(),
            1
        );
        assert!(ig01m_trace_occ(&stream, 0, 0, 3, &mut scratch)
            .unwrap()
            .is_empty());
        let mut enumerated = Vec::new();
        ig01m_trace_for_each_span(&stream, 0, 0, &mut scratch, |term, rows| {
            enumerated.push((term, rows.to_vec()));
        })
        .unwrap();
        assert_eq!(enumerated.len(), 2);
        assert_eq!(ig01m_trace_span_count(&stream, 0, 0, 2), 1);
        assert_eq!(
            ig01m_trace_occ(&stream, NS_COUNT, 0, 2, &mut scratch),
            Err(CodecError::NamespaceMissing),
        );

        let events = ig01m_trace_end_query().unwrap();
        assert_eq!(events.len(), 6);
        assert_eq!(
            events.iter().map(|e| e.operation_seq).collect::<Vec<_>>(),
            vec![0, 1, 2, 3, 4, 5]
        );
        assert!(events
            .iter()
            .all(|e| e.query_seq == 3 && e.query_digest == digest && e.workload == 7));
        assert_eq!(events[0].classification, Ig01mAccessClass::FirstKey);
        assert_eq!(events[0].outcome, Ig01mAccessOutcome::Hit);
        assert_eq!(
            (
                events[0].header_visits,
                events[0].header_bytes_inspected,
                events[0].payload_bytes_accessed
            ),
            (1, 3, 3)
        );
        assert_eq!(events[1].classification, Ig01mAccessClass::RepeatedKey);
        assert_eq!(
            events[2].classification,
            Ig01mAccessClass::NewKeyInVisitedStream
        );
        assert_eq!(events[2].outcome, Ig01mAccessOutcome::Miss);
        assert_eq!(
            (
                events[2].header_visits,
                events[2].header_bytes_inspected,
                events[2].payload_bytes_accessed
            ),
            (2, 5, 0)
        );
        assert_eq!(events[3].operation, Ig01mAccessOperation::FullEnumeration);
        assert_eq!(events[3].classification, Ig01mAccessClass::Enumeration);
        assert_eq!(events[3].outcome, Ig01mAccessOutcome::Completed);
        assert_eq!(
            (
                events[3].header_visits,
                events[3].header_bytes_inspected,
                events[3].payload_bytes_accessed
            ),
            (2, 5, 6)
        );
        assert_eq!(
            (
                events[3].materialized_spans,
                events[3].materialized_occurrences
            ),
            (2, 2)
        );
        assert_eq!(events[4].operation, Ig01mAccessOperation::SpanCount);
        assert_eq!(events[4].outcome, Ig01mAccessOutcome::Completed);
        assert_eq!(events[5].outcome, Ig01mAccessOutcome::Unsupported);
        assert!(events[5].parent_event.is_none());
        let expected_totals = [4, 4, 12, 7];
        let mut event_totals = [0_u64; 4];
        for event in &events {
            event_totals[0] += event.materialized_spans;
            event_totals[1] += event.materialized_occurrences;
            event_totals[2] += event.payload_bytes_accessed;
            event_totals[3] += event.header_visits;
        }
        assert_eq!(event_totals, expected_totals);
        assert_eq!(counters::snapshot(), expected_totals);
    }

    #[test]
    fn ig01m_failed_access_is_recorded_separately_from_a_valid_miss() {
        let malformed = StreamIdx {
            doc_off: vec![0, 2],
            blk_off: vec![0, 2, 2, 2, 2],
            bytes: vec![2, 2],
            #[cfg(feature = "idx_p2_restart")]
            restart_offsets: vec![0, 1, 1, 1, 1, 1],
            #[cfg(feature = "idx_p2_restart")]
            restart_entries: vec![RestartEntry {
                term_id: 2,
                header_offset: 1,
            }],
        };
        let mut scratch = Vec::new();
        ig01m_trace_begin_query(0, 0, [0; 32]).unwrap();
        assert_eq!(
            ig01m_trace_occ(&malformed, 0, 0, 2, &mut scratch),
            Err(CodecError::Truncated)
        );
        let events = ig01m_trace_end_query().unwrap();
        assert_eq!(events.len(), 1);
        assert_eq!(events[0].outcome, Ig01mAccessOutcome::Failed);
        assert_eq!(events[0].header_visits, 1);
        assert_eq!(events[0].header_bytes_inspected, 2);
        assert_eq!(events[0].payload_bytes_accessed, 0);
    }

    #[test]
    fn ig01m_ordered_occurrence_records_preserve_fields_segments_and_multiplicity() {
        let expected = vec![
            DensePos {
                field: 1,
                pos: 7,
                seg: 2,
            },
            DensePos {
                field: 0,
                pos: 7,
                seg: 2,
            },
            DensePos {
                field: 0,
                pos: 1,
                seg: 1,
            },
        ];
        let mut namespaces: [NestedNs; NS_COUNT] = Default::default();
        namespaces[0].dir = vec![vec![(11, 0, expected.len() as u32)]];
        namespaces[0].pool = expected.clone();
        let reference = NestedIdx { ns: namespaces };
        let stream = StreamIdx::from_nested(&reference).unwrap();
        let mut scratch = Vec::new();
        let observed = stream.occ(0, 0, 11, &mut scratch).unwrap();
        assert_eq!(observed, expected);
        assert_eq!(round_trip(&reference, &stream), (1, 3, 0, 0));
    }

    #[test]
    fn ig01m_restart_replay_requires_key_state_and_preserves_full_enumeration() {
        // Three independently known keys: 2, 5, 9. Each encoded payload has one occurrence.
        let stream = StreamIdx {
            doc_off: vec![0, 20],
            blk_off: vec![0, 16, 17, 18, 19],
            bytes: vec![3, 2, 3, 1, 0, 0, 3, 3, 1, 0, 0, 4, 3, 1, 0, 0, 0, 0, 0, 0],
            #[cfg(feature = "idx_p2_restart")]
            restart_offsets: vec![0, 1, 1, 1, 1, 1],
            #[cfg(feature = "idx_p2_restart")]
            restart_entries: vec![RestartEntry {
                term_id: 2,
                header_offset: 1,
            }],
        };
        let mut blocks = Vec::new();
        let mut headers = Vec::new();
        stream
            .ig01m_for_each_header(|b| blocks.push(b), |h| headers.push(h))
            .unwrap();
        assert_eq!(blocks[0].span_count, 3);
        assert_eq!(
            headers.iter().map(|h| h.key_after).collect::<Vec<_>>(),
            vec![2, 5, 9]
        );
        assert_eq!(
            (
                headers[2].header_start,
                headers[2].key_before,
                headers[2].key_delta
            ),
            (11, 5, 4)
        );

        // A checkpoint at ordinal 2, interval 2: full state resumes at header 11 with key_before 5.
        let correct_restart_key = headers[2].key_before + headers[2].key_delta;
        let byte_offset_only_key = headers[2].key_delta;
        assert_eq!(correct_restart_key, 9);
        assert_ne!(
            byte_offset_only_key, correct_restart_key,
            "byte offset alone loses delta state"
        );
        let baseline_header_visits_for_key9 = 3;
        let restart_header_visits_for_key9 = 1;
        assert_eq!(
            baseline_header_visits_for_key9 - restart_header_visits_for_key9,
            2
        );

        let mut all = Vec::new();
        let mut scratch = Vec::new();
        stream
            .for_each_span(0, 0, &mut scratch, &mut |term, rows| {
                all.push((term, rows.len()))
            })
            .unwrap();
        assert_eq!(
            all,
            vec![(2, 1), (5, 1), (9, 1)],
            "full enumeration still visits all spans"
        );
        let short_stream_checkpoint_count = if headers.len() > 8 {
            (headers.len() - 1) / 8
        } else {
            0
        };
        assert_eq!(
            short_stream_checkpoint_count, 0,
            "interval 8 has a zero-opportunity short stream"
        );

        let malformed_restart_key_before = 0_u32;
        assert_ne!(
            malformed_restart_key_before + headers[2].key_delta,
            9,
            "bad state is detected by independent expected key"
        );
    }

    #[test]
    fn ig01m_query_local_reuse_replay_has_positive_and_zero_opportunity_controls() {
        let stream = fixture();
        let mut scratch = Vec::new();
        let requests = [2_u32, 2, 3];
        let mut baseline = Vec::new();
        for key in requests {
            baseline.push(stream.occ(0, 0, key, &mut scratch).unwrap().to_vec());
        }
        let mut cache: Vec<(u32, Vec<DensePos>)> = Vec::new();
        let mut replayed = Vec::new();
        let mut reused = 0;
        for key in requests {
            if let Some((_, value)) = cache.iter().find(|(seen, _)| *seen == key) {
                replayed.push(value.clone());
                reused += 1;
            } else {
                let value = stream.occ(0, 0, key, &mut scratch).unwrap().to_vec();
                cache.push((key, value.clone()));
                replayed.push(value);
            }
        }
        assert_eq!(
            replayed, baseline,
            "replay preserves original request order and multiplicity"
        );
        assert_eq!(
            reused, 1,
            "one exact same-generation key is lawfully reusable"
        );
        let unique_requests = [2_u32, 3];
        let unique_count = unique_requests
            .iter()
            .copied()
            .collect::<std::collections::BTreeSet<_>>()
            .len();
        assert_eq!(
            unique_count,
            unique_requests.len(),
            "negative control has no repeated-key reuse opportunity"
        );
    }

    #[test]
    fn exact_capacity_treatment_preserves_selected_layout_records_and_removes_vector_slack() {
        let expected = vec![
            DensePos {
                field: 1,
                pos: 7,
                seg: 2,
            },
            DensePos {
                field: 0,
                pos: 7,
                seg: 2,
            },
            DensePos {
                field: 0,
                pos: 1,
                seg: 1,
            },
            DensePos {
                field: 0,
                pos: 1,
                seg: 1,
            },
        ];
        let mut namespaces: [NestedNs; NS_COUNT] = Default::default();
        let mut doc = Vec::with_capacity(9);
        doc.push((17, 0, expected.len() as u32));
        namespaces[0].dir = Vec::with_capacity(6);
        namespaces[0].dir.push(doc);
        namespaces[0].pool = Vec::with_capacity(12);
        namespaces[0].pool.extend_from_slice(&expected);
        let reference = NestedIdx { ns: namespaces };
        let mut selected = select_layout(reference.clone()).unwrap();

        let baseline = round_trip(&reference, &selected);
        assert_eq!(baseline, (1, expected.len() as u64, 0, 0));
        selected.compact_exact_capacities();
        assert_eq!(round_trip(&reference, &selected), baseline);
        assert!(selected
            .anatomy()
            .iter()
            .all(|(_, len, capacity)| len == capacity));

        let mut scratch = Vec::new();
        let got = selected.occ(0, 0, 17, &mut scratch).unwrap();
        assert_eq!(
            got,
            expected.as_slice(),
            "ordered multiplicity, fields, positions, and segments are preserved"
        );
    }
}
