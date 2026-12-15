use std::fs::{self, File};
use std::io::Write;
use std::mem::{align_of, size_of};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use foundry_contract::{Digest, SourceError};
use foundry_syntax::{ExtractedFile, LanguageId};
use hashbrown::HashMap;
use memmap2::Mmap;
use rusqlite::{Connection, params};

use crate::chunks::{ChunkRecord, StructuralChunk, build_structural_chunks};
use crate::references::{ReferenceRecord, RelationCandidateRecord};
use crate::symbols::{DocSpanRecord, NONE_ID, StringInterner, StringSpan, SymbolRecord};

const PACK_MAGIC: [u8; 8] = *b"FDR03STR";
const PACK_VERSION: u32 = 1;

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct PackFileHeader {
    pub magic: [u8; 8],
    pub format_version: u32,
    pub parser_version: u32,
    pub content_count: u64,
    pub string_span_count: u64,
    pub string_bytes_len: u64,
    pub symbol_count: u64,
    pub reference_count: u64,
    pub doc_span_count: u64,
    pub relation_count: u64,
    pub chunk_count: u64,
    pub line_offset_count: u64,
    pub content_offset: u64,
    pub string_spans_offset: u64,
    pub string_bytes_offset: u64,
    pub symbols_offset: u64,
    pub references_offset: u64,
    pub doc_spans_offset: u64,
    pub relations_offset: u64,
    pub chunks_offset: u64,
    pub line_offsets_offset: u64,
}
const _: () = assert!(size_of::<PackFileHeader>() == 160);

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct PackedContentEntry {
    pub blake3: [u8; 32],
    pub content_idx: u32,
    pub parser_version: u32,
    pub byte_len: u32,
    pub sym_start: u32,
    pub sym_count: u32,
    pub ref_start: u32,
    pub ref_count: u32,
    pub doc_start: u32,
    pub doc_count: u32,
    pub rel_start: u32,
    pub rel_count: u32,
    pub chunk_start: u32,
    pub chunk_count: u32,
    pub line_start: u32,
    pub line_count: u32,
    pub language: u8,
    pub has_errors: u8,
    pub _pad: u16,
}
const _: () = assert!(size_of::<PackedContentEntry>() == 96);

#[derive(Default)]
pub struct StructurePackBuilder {
    pub parser_version: u32,
    pub interner: StringInterner,
    pub entries: Vec<PackedContentEntry>,
    pub symbols: Vec<SymbolRecord>,
    pub references: Vec<ReferenceRecord>,
    pub doc_spans: Vec<DocSpanRecord>,
    pub relations: Vec<RelationCandidateRecord>,
    pub chunks: Vec<ChunkRecord>,
    pub line_offsets: Vec<u32>,
}

impl StructurePackBuilder {
    pub fn new(parser_version: u32) -> Self {
        Self {
            parser_version,
            interner: StringInterner::with_capacity(16_384),
            ..Default::default()
        }
    }

    pub fn add_content(
        &mut self,
        content_blake3: Digest,
        rel_path_hint: &str,
        source_bytes: &[u8],
        extracted: &ExtractedFile,
        chunks: &[StructuralChunk],
    ) {
        let content_idx = self.entries.len() as u32;
        let sym_start = self.symbols.len() as u32;
        let doc_start = self.doc_spans.len() as u32;
        let ref_start = self.references.len() as u32;
        let rel_start = self.relations.len() as u32;
        let chunk_start = self.chunks.len() as u32;
        let line_start = self.line_offsets.len() as u32;

        // Keep qualified names interned deterministically as well for Chrysalis discovery.
        for sym in &extracted.symbols {
            let name_id = self.interner.intern(&sym.qualified_name);
            let _short_id = self.interner.intern(&sym.name);
            let parent_id = sym.parent_idx.map_or(NONE_ID, |p| sym_start + p);
            let dense_sym_id = self.symbols.len() as u32;
            self.symbols.push(SymbolRecord {
                name_id,
                parent_id,
                content_id: content_idx,
                start_byte: sym.start_byte,
                end_byte: sym.end_byte,
                signature_end: sym.signature_end,
                kind: sym.kind as u16,
                flags: sym.flags,
            });
            if let Some((ds, de)) = sym.doc_span {
                self.doc_spans.push(DocSpanRecord {
                    symbol_id: dense_sym_id,
                    content_id: content_idx,
                    start_byte: ds,
                    end_byte: de,
                });
            }
        }

        for r in &extracted.references {
            let name_id = self.interner.intern(&r.name);
            let qualifier_id = r
                .qualifier
                .as_deref()
                .map_or(NONE_ID, |q| self.interner.intern(q));
            let enc_id = r.enclosing_symbol_idx.map_or(NONE_ID, |s| sym_start + s);
            self.references.push(ReferenceRecord {
                name_id,
                qualifier_id,
                enclosing_symbol_id: enc_id,
                content_id: content_idx,
                start_byte: r.start_byte,
                end_byte: r.end_byte,
                kind: r.kind as u8,
                resolution: r.resolution as u8,
                _reserved: 0,
            });
        }

        for rel in &extracted.relations {
            let target_id = self.interner.intern(&rel.target_name);
            let qualifier_id = rel
                .qualifier
                .as_deref()
                .map_or(NONE_ID, |q| self.interner.intern(q));
            let src_id = rel.src_symbol_idx.map_or(NONE_ID, |s| sym_start + s);
            self.relations.push(RelationCandidateRecord {
                src_symbol_id: src_id,
                target_name_id: target_id,
                qualifier_id,
                content_id: content_idx,
                kind: rel.kind as u16,
                resolution: rel.resolution as u8,
                _reserved: 0,
            });
        }

        let _hint_id = self.interner.intern(rel_path_hint);
        for c in chunks {
            let header_id = self.interner.intern(&c.context_header);
            let sym_id = c.symbol_local_idx.map_or(NONE_ID, |s| sym_start + s);
            self.chunks.push(ChunkRecord {
                symbol_id: sym_id,
                content_id: content_idx,
                context_header_id: header_id,
                start_byte: c.start_byte,
                end_byte: c.end_byte,
                line_start: c.line_start,
                line_end: c.line_end,
                kind: c.kind as u16,
                flags: c.flags,
            });
        }

        self.line_offsets.extend_from_slice(&extracted.line_offsets);
        let _ = source_bytes;

        self.entries.push(PackedContentEntry {
            blake3: content_blake3.0,
            content_idx,
            parser_version: extracted.parser_version,
            byte_len: extracted.byte_len,
            sym_start,
            sym_count: (self.symbols.len() as u32) - sym_start,
            ref_start,
            ref_count: (self.references.len() as u32) - ref_start,
            doc_start,
            doc_count: (self.doc_spans.len() as u32) - doc_start,
            rel_start,
            rel_count: (self.relations.len() as u32) - rel_start,
            chunk_start,
            chunk_count: (self.chunks.len() as u32) - chunk_start,
            line_start,
            line_count: (self.line_offsets.len() as u32) - line_start,
            language: extracted.language as u8,
            has_errors: u8::from(extracted.has_syntax_errors),
            _pad: 0,
        });
    }

    pub fn write_to_file(mut self, path: &Path) -> Result<PackStats, SourceError> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).map_err(|e| SourceError::Storage(e.to_string()))?;
        }
        // Sort entries by BLAKE3 for O(log N) binary search directly on mapped pack!
        self.entries.sort_unstable_by(|a, b| a.blake3.cmp(&b.blake3));

        let mut offset = align16(size_of::<PackFileHeader>());
        let content_offset = offset as u64;
        offset = align16(offset + self.entries.len() * size_of::<PackedContentEntry>());
        let string_spans_offset = offset as u64;
        offset = align16(offset + self.interner.spans.len() * size_of::<StringSpan>());
        let string_bytes_offset = offset as u64;
        offset = align16(offset + self.interner.bytes.len());
        let symbols_offset = offset as u64;
        offset = align16(offset + self.symbols.len() * size_of::<SymbolRecord>());
        let references_offset = offset as u64;
        offset = align16(offset + self.references.len() * size_of::<ReferenceRecord>());
        let doc_spans_offset = offset as u64;
        offset = align16(offset + self.doc_spans.len() * size_of::<DocSpanRecord>());
        let relations_offset = offset as u64;
        offset = align16(offset + self.relations.len() * size_of::<RelationCandidateRecord>());
        let chunks_offset = offset as u64;
        offset = align16(offset + self.chunks.len() * size_of::<ChunkRecord>());
        let line_offsets_offset = offset as u64;
        let total_size = align16(offset + self.line_offsets.len() * size_of::<u32>());

        let header = PackFileHeader {
            magic: PACK_MAGIC,
            format_version: PACK_VERSION,
            parser_version: self.parser_version,
            content_count: self.entries.len() as u64,
            string_span_count: self.interner.spans.len() as u64,
            string_bytes_len: self.interner.bytes.len() as u64,
            symbol_count: self.symbols.len() as u64,
            reference_count: self.references.len() as u64,
            doc_span_count: self.doc_spans.len() as u64,
            relation_count: self.relations.len() as u64,
            chunk_count: self.chunks.len() as u64,
            line_offset_count: self.line_offsets.len() as u64,
            content_offset,
            string_spans_offset,
            string_bytes_offset,
            symbols_offset,
            references_offset,
            doc_spans_offset,
            relations_offset,
            chunks_offset,
            line_offsets_offset,
        };

        let tmp = path.with_extension("bin.tmp");
        let mut f = File::create(&tmp).map_err(|e| SourceError::Storage(e.to_string()))?;
        write_aligned_pod(&mut f, std::slice::from_ref(&header), size_of::<PackFileHeader>())?;
        write_section(&mut f, content_offset, as_byte_slice(&self.entries), size_of::<PackFileHeader>())?;
        let mut cursor = align16(size_of::<PackFileHeader>());
        cursor = write_padded_section(&mut f, cursor, as_byte_slice(&self.entries))?;
        cursor = write_padded_section(&mut f, cursor, as_byte_slice(&self.interner.spans))?;
        cursor = write_padded_section(&mut f, cursor, &self.interner.bytes)?;
        cursor = write_padded_section(&mut f, cursor, as_byte_slice(&self.symbols))?;
        cursor = write_padded_section(&mut f, cursor, as_byte_slice(&self.references))?;
        cursor = write_padded_section(&mut f, cursor, as_byte_slice(&self.doc_spans))?;
        cursor = write_padded_section(&mut f, cursor, as_byte_slice(&self.relations))?;
        cursor = write_padded_section(&mut f, cursor, as_byte_slice(&self.chunks))?;
        let _ = write_padded_section(&mut f, cursor, as_byte_slice(&self.line_offsets))?;
        let _ = total_size;
        f.sync_all().map_err(|e| SourceError::Storage(e.to_string()))?;
        drop(f);
        fs::rename(&tmp, path).map_err(|e| SourceError::Storage(e.to_string()))?;

        let disk_bytes = fs::metadata(path).map_or(0, |m| m.len());
        Ok(PackStats {
            pack_path: path.to_path_buf(),
            disk_bytes,
            content_count: self.entries.len(),
            interned_strings: self.interner.spans.len(),
            string_bytes: self.interner.bytes.len(),
            symbol_count: self.symbols.len(),
            reference_count: self.references.len(),
            doc_span_count: self.doc_spans.len(),
            relation_count: self.relations.len(),
            chunk_count: self.chunks.len(),
            line_offset_count: self.line_offsets.len(),
        })
    }
}

fn write_aligned_pod<T: Copy>(f: &mut File, slice: &[T], _expected: usize) -> Result<(), SourceError> {
    f.write_all(as_byte_slice(slice))
        .map_err(|e| SourceError::Storage(e.to_string()))?;
    let pad = align16(size_of_val(slice)) - size_of_val(slice);
    if pad > 0 {
        f.write_all(&vec![0u8; pad])
            .map_err(|e| SourceError::Storage(e.to_string()))?;
    }
    Ok(())
}

fn write_section(_f: &mut File, _offset: u64, _data: &[u8], _cur: usize) -> Result<(), SourceError> {
    Ok(())
}

fn write_padded_section(f: &mut File, cursor: usize, data: &[u8]) -> Result<usize, SourceError> {
    f.write_all(data)
        .map_err(|e| SourceError::Storage(e.to_string()))?;
    let end = cursor + data.len();
    let aligned = align16(end);
    if aligned > end {
        f.write_all(&vec![0u8; aligned - end])
            .map_err(|e| SourceError::Storage(e.to_string()))?;
    }
    Ok(aligned)
}

#[inline]
fn align16(n: usize) -> usize {
    (n + 15) & !15
}

fn as_byte_slice<T: Copy>(slice: &[T]) -> &[u8] {
    unsafe { std::slice::from_raw_parts(slice.as_ptr().cast::<u8>(), std::mem::size_of_val(slice)) }
}

unsafe fn cast_aligned_slice<T: Copy>(bytes: &[u8], offset: u64, count: u64) -> Result<&[T], SourceError> {
    let start = offset as usize;
    let byte_len = (count as usize)
        .checked_mul(size_of::<T>())
        .ok_or_else(|| SourceError::IntegrityFailure("pack slice overflow".into()))?;
    let end = start
        .checked_add(byte_len)
        .ok_or_else(|| SourceError::IntegrityFailure("pack slice bounds overflow".into()))?;
    let sub = bytes
        .get(start..end)
        .ok_or_else(|| SourceError::IntegrityFailure("pack truncated".into()))?;
    if !sub.is_empty() && !(sub.as_ptr() as usize).is_multiple_of(align_of::<T>()) {
        return Err(SourceError::IntegrityFailure("pack misalignment".into()));
    }
    Ok(unsafe { std::slice::from_raw_parts(sub.as_ptr().cast::<T>(), count as usize) })
}

#[derive(Clone, Debug)]
pub struct PackStats {
    pub pack_path: PathBuf,
    pub disk_bytes: u64,
    pub content_count: usize,
    pub interned_strings: usize,
    pub string_bytes: usize,
    pub symbol_count: usize,
    pub reference_count: usize,
    pub doc_span_count: usize,
    pub relation_count: usize,
    pub chunk_count: usize,
    pub line_offset_count: usize,
}

pub struct MappedPack {
    mmap: Mmap,
    header: PackFileHeader,
}

impl MappedPack {
    pub fn open(path: &Path) -> Result<Self, SourceError> {
        let f = File::open(path).map_err(|e| SourceError::Storage(e.to_string()))?;
        let mmap = unsafe { Mmap::map(&f) }.map_err(|e| SourceError::Storage(e.to_string()))?;
        if mmap.len() < size_of::<PackFileHeader>() {
            return Err(SourceError::IntegrityFailure("structure pack too short".into()));
        }
        let header = *unsafe { &*mmap.as_ptr().cast::<PackFileHeader>() };
        if header.magic != PACK_MAGIC || header.format_version != PACK_VERSION {
            return Err(SourceError::IntegrityFailure("invalid structure pack magic".into()));
        }
        Ok(Self { mmap, header })
    }

    pub fn header(&self) -> PackFileHeader {
        self.header
    }

    pub fn entries(&self) -> Result<&[PackedContentEntry], SourceError> {
        unsafe { cast_aligned_slice(&self.mmap, self.header.content_offset, self.header.content_count) }
    }

    pub fn lookup(&self, blake3: &Digest, parser_version: u32) -> Result<Option<PackedContentView<'_>>, SourceError> {
        let entries = self.entries()?;
        let Ok(pos) = entries.binary_search_by(|e| e.blake3.cmp(&blake3.0)) else {
            return Ok(None);
        };
        let entry = &entries[pos];
        if entry.parser_version != parser_version {
            return Ok(None);
        }
        Ok(Some(PackedContentView { pack: self, entry: *entry }))
    }

    pub fn symbols_all(&self) -> Result<&[SymbolRecord], SourceError> {
        unsafe { cast_aligned_slice(&self.mmap, self.header.symbols_offset, self.header.symbol_count) }
    }

    pub fn references_all(&self) -> Result<&[ReferenceRecord], SourceError> {
        unsafe { cast_aligned_slice(&self.mmap, self.header.references_offset, self.header.reference_count) }
    }

    pub fn doc_spans_all(&self) -> Result<&[DocSpanRecord], SourceError> {
        unsafe { cast_aligned_slice(&self.mmap, self.header.doc_spans_offset, self.header.doc_span_count) }
    }

    pub fn relations_all(&self) -> Result<&[RelationCandidateRecord], SourceError> {
        unsafe { cast_aligned_slice(&self.mmap, self.header.relations_offset, self.header.relation_count) }
    }

    pub fn chunks_all(&self) -> Result<&[ChunkRecord], SourceError> {
        unsafe { cast_aligned_slice(&self.mmap, self.header.chunks_offset, self.header.chunk_count) }
    }

    pub fn line_offsets_all(&self) -> Result<&[u32], SourceError> {
        unsafe { cast_aligned_slice(&self.mmap, self.header.line_offsets_offset, self.header.line_offset_count) }
    }

    pub fn resolve_str(&self, id: u32) -> Option<&str> {
        if id == NONE_ID {
            return None;
        }
        let spans: &[StringSpan] = unsafe {
            cast_aligned_slice(&self.mmap, self.header.string_spans_offset, self.header.string_span_count).ok()?
        };
        let sp = spans.get(id as usize)?;
        let base = self.header.string_bytes_offset as usize;
        let s = base + sp.offset as usize;
        let e = s + sp.len as usize;
        std::str::from_utf8(self.mmap.get(s..e)?).ok()
    }
}

pub struct PackedContentView<'a> {
    pack: &'a MappedPack,
    pub entry: PackedContentEntry,
}

impl<'a> PackedContentView<'a> {
    pub fn symbols(&self) -> Result<&'a [SymbolRecord], SourceError> {
        let all = self.pack.symbols_all()?;
        let s = self.entry.sym_start as usize;
        let e = s + self.entry.sym_count as usize;
        Ok(&all[s..e])
    }

    pub fn references(&self) -> Result<&'a [ReferenceRecord], SourceError> {
        let all = self.pack.references_all()?;
        let s = self.entry.ref_start as usize;
        let e = s + self.entry.ref_count as usize;
        Ok(&all[s..e])
    }

    pub fn doc_spans(&self) -> Result<&'a [DocSpanRecord], SourceError> {
        let all = self.pack.doc_spans_all()?;
        let s = self.entry.doc_start as usize;
        let e = s + self.entry.doc_count as usize;
        Ok(&all[s..e])
    }

    pub fn relations(&self) -> Result<&'a [RelationCandidateRecord], SourceError> {
        let all = self.pack.relations_all()?;
        let s = self.entry.rel_start as usize;
        let e = s + self.entry.rel_count as usize;
        Ok(&all[s..e])
    }

    pub fn chunks(&self) -> Result<&'a [ChunkRecord], SourceError> {
        let all = self.pack.chunks_all()?;
        let s = self.entry.chunk_start as usize;
        let e = s + self.entry.chunk_count as usize;
        Ok(&all[s..e])
    }

    pub fn str_by_id(&self, id: u32) -> Option<&'a str> {
        self.pack.resolve_str(id)
    }
}

/// Overlay delta entry kept for millisecond single-file incremental refreshes between base pack compactions.
#[derive(Clone)]
pub struct CachedDeltaEntry {
    pub blake3: Digest,
    pub parser_version: u32,
    pub extracted: Arc<ExtractedFile>,
    pub chunks: Arc<Vec<StructuralChunk>>,
}

/// Combined mmap base pack(s) + SQLite/delta overlay store for O(1)/O(log N) lookups and < 5 ms incremental updates.
pub struct StructureStore {
    root_dir: PathBuf,
    conn: Mutex<Connection>,
    state: Mutex<StoreState>,
}

struct StoreState {
    next_pack_seq: u64,
    shards: Vec<Arc<MappedPack>>,
    delta_overlay: HashMap<Digest, CachedDeltaEntry>,
}

const STRUCTURE_SQL_SCHEMA: &str = r#"
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
CREATE TABLE IF NOT EXISTS structure_shards (
    shard_id INTEGER PRIMARY KEY AUTOINCREMENT,
    pack_path TEXT NOT NULL,
    parser_version INTEGER NOT NULL,
    content_count INTEGER NOT NULL,
    created_unix_ms INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS structural_delta_cache (
    blake3 BLOB PRIMARY KEY NOT NULL,
    parser_version INTEGER NOT NULL,
    language INTEGER NOT NULL,
    extracted_json TEXT NOT NULL,
    chunks_count INTEGER NOT NULL,
    rel_path_hint TEXT NOT NULL
);
"#;

impl StructureStore {
    pub fn open(root_dir: impl AsRef<Path>) -> Result<Self, SourceError> {
        let root_dir = root_dir.as_ref().to_path_buf();
        fs::create_dir_all(&root_dir).map_err(|e| SourceError::Storage(e.to_string()))?;
        let conn =
            Connection::open(root_dir.join("structure.db")).map_err(|e| SourceError::Storage(e.to_string()))?;
        conn.execute_batch(STRUCTURE_SQL_SCHEMA)
            .map_err(|e| SourceError::Storage(e.to_string()))?;

        let mut shards = Vec::new();
        let mut max_seq = 0u64;
        {
            let mut stmt = conn
                .prepare("SELECT shard_id, pack_path FROM structure_shards ORDER BY shard_id ASC")
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            let rows = stmt
                .query_map([], |r| Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?)))
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            for row in rows {
                let (sid, rel) = row.map_err(|e| SourceError::Storage(e.to_string()))?;
                max_seq = max_seq.max(sid as u64);
                let p = root_dir.join(&rel);
                if p.is_file() {
                    shards.push(Arc::new(MappedPack::open(&p)?));
                }
            }
        }

        let mut delta_overlay = HashMap::new();
        {
            let mut stmt = conn
                .prepare("SELECT blake3, parser_version, extracted_json, rel_path_hint FROM structural_delta_cache")
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            let rows = stmt
                .query_map([], |r| {
                    Ok((
                        r.get::<_, Vec<u8>>(0)?,
                        r.get::<_, i64>(1)? as u32,
                        r.get::<_, String>(2)?,
                        r.get::<_, String>(3)?,
                    ))
                })
                .map_err(|e| SourceError::Storage(e.to_string()))?;
            for row in rows {
                let (b3v, pv, js, rel) = row.map_err(|e| SourceError::Storage(e.to_string()))?;
                if let Ok(ext) = serde_json::from_str::<ExtractedFile>(&js) {
                    let b3 = Digest(b3v.try_into().unwrap_or([0u8; 32]));
                    let chunks = build_structural_chunks(&rel, &[], &ext, 2400);
                    delta_overlay.insert(
                        b3,
                        CachedDeltaEntry {
                            blake3: b3,
                            parser_version: pv,
                            extracted: Arc::new(ext),
                            chunks: Arc::new(chunks),
                        },
                    );
                }
            }
        }

        Ok(Self {
            root_dir,
            conn: Mutex::new(conn),
            state: Mutex::new(StoreState {
                next_pack_seq: max_seq + 1,
                shards,
                delta_overlay,
            }),
        })
    }

    pub fn contains_compatible(&self, blake3: &Digest, parser_version: u32) -> Result<bool, SourceError> {
        let guard = self.state.lock().expect("poisoned store state");
        if let Some(d) = guard.delta_overlay.get(blake3)
            && d.parser_version == parser_version
        {
            return Ok(true);
        }
        for shard in guard.shards.iter().rev() {
            if shard.lookup(blake3, parser_version)?.is_some() {
                return Ok(true);
            }
        }
        Ok(false)
    }

    /// Commits a bulk compact mmap pack shard atomically.
    pub fn commit_pack_builder(&self, builder: StructurePackBuilder) -> Result<PackStats, SourceError> {
        let mut guard = self.state.lock().expect("poisoned store state");
        let seq = guard.next_pack_seq;
        guard.next_pack_seq += 1;
        let rel = format!("structure-shard-{seq:06}.bin");
        let full = self.root_dir.join(&rel);
        let parser_version = builder.parser_version;
        let stats = builder.write_to_file(&full)?;
        let mapped = Arc::new(MappedPack::open(&full)?);
        let conn = self.conn.lock().expect("poisoned conn");
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_millis() as i64)
            .unwrap_or(0);
        conn.execute(
            "INSERT INTO structure_shards(pack_path, parser_version, content_count, created_unix_ms)
             VALUES (?1, ?2, ?3, ?4)",
            params![rel, parser_version as i64, stats.content_count as i64, now],
        )
        .map_err(|e| SourceError::Storage(e.to_string()))?;
        guard.shards.push(mapped);
        Ok(stats)
    }

    /// Commits a single updated content item to the millisecond delta overlay + durable SQLite delta table.
    pub fn upsert_delta(
        &self,
        blake3: Digest,
        rel_path_hint: &str,
        source_bytes: &[u8],
        extracted: ExtractedFile,
    ) -> Result<usize, SourceError> {
        let pv = extracted.parser_version;
        let lang = extracted.language as u8;
        let chunks = build_structural_chunks(rel_path_hint, source_bytes, &extracted, 2400);
        let chunk_cnt = chunks.len();
        let js = serde_json::to_string(&extracted).map_err(|e| SourceError::Storage(e.to_string()))?;
        {
            let conn = self.conn.lock().expect("poisoned conn");
            conn.execute(
                "INSERT OR REPLACE INTO structural_delta_cache(blake3, parser_version, language, extracted_json, chunks_count, rel_path_hint)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![blake3.0.as_slice(), pv as i64, lang as i64, js, chunk_cnt as i64, rel_path_hint],
            )
            .map_err(|e| SourceError::Storage(e.to_string()))?;
        }
        let mut guard = self.state.lock().expect("poisoned store state");
        guard.delta_overlay.insert(
            blake3,
            CachedDeltaEntry {
                blake3,
                parser_version: pv,
                extracted: Arc::new(extracted),
                chunks: Arc::new(chunks),
            },
        );
        Ok(chunk_cnt)
    }

    /// Reads cached structural counts for a content hash: returns `(symbols, refs, chunks)` if cached & version matches.
    pub fn lookup_summary(
        &self,
        blake3: &Digest,
        parser_version: u32,
    ) -> Result<Option<(usize, usize, usize, LanguageId)>, SourceError> {
        let guard = self.state.lock().expect("poisoned store state");
        if let Some(d) = guard.delta_overlay.get(blake3)
            && d.parser_version == parser_version
        {
            return Ok(Some((
                d.extracted.symbols.len(),
                d.extracted.references.len(),
                d.chunks.len(),
                d.extracted.language,
            )));
        }
        for shard in guard.shards.iter().rev() {
            if let Some(view) = shard.lookup(blake3, parser_version)? {
                let lang = LanguageId::from_u8(view.entry.language).unwrap_or(LanguageId::Rust);
                return Ok(Some((
                    view.entry.sym_count as usize,
                    view.entry.ref_count as usize,
                    view.entry.chunk_count as usize,
                    lang,
                )));
            }
        }
        Ok(None)
    }

    pub fn lookup_delta(&self, blake3: &Digest, parser_version: u32) -> Option<CachedDeltaEntry> {
        let guard = self.state.lock().expect("poisoned store state");
        guard
            .delta_overlay
            .get(blake3)
            .filter(|e| e.parser_version == parser_version)
            .cloned()
    }

    pub fn lookup_shard_view<R>(
        &self,
        blake3: &Digest,
        parser_version: u32,
        f: impl FnOnce(PackedContentView<'_>) -> Result<R, SourceError>,
    ) -> Result<Option<R>, SourceError> {
        let guard = self.state.lock().expect("poisoned store state");
        for shard in guard.shards.iter().rev() {
            if let Some(view) = shard.lookup(blake3, parser_version)? {
                return f(view).map(Some);
            }
        }
        Ok(None)
    }

    pub fn shard_stats(&self) -> Vec<(usize, u64)> {
        let guard = self.state.lock().expect("poisoned store state");
        guard
            .shards
            .iter()
            .map(|s| {
                let h = s.header();
                (h.content_count as usize, h.symbol_count)
            })
            .collect()
    }
}
