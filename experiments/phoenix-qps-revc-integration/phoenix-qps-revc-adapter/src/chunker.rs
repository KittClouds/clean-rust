//! Provenance-preserving ingestion chunker for Phoenix/Bonsai documents.
//!
//! Unchanged `phoenix-lexical-qps` V2.01 increments per-document `segment` (`u16`, max 65,535)
//! on every `.`, `!`, `?`, `\n`, and `\r` (`phoenix-lexical-qps/src/tokenize.rs:30`).
//! Monolithic multi-megabyte engineering logs/transcripts (e.g., `docs/tor.md` at 4.5 MB)
//! overflow `u16` per-document segment IDs if ingested unchunked.
//!
//! This chunker splits any document exceeding `max_chunk_bytes` or `max_chunk_segments`
//! on UTF-8 paragraph/line/boundary offsets while preserving exact lossless byte-range
//! provenance (`source_id`, `source_uri`, `source_sha256`, `chunk_index`, `total_chunks`,
//! `byte_start`, `byte_end`) back to the original source bytes.

use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
pub struct ChunkingConfig {
    /// Maximum UTF-8 byte length per indexed chunk (default: 32,768 bytes ~ 8 pages).
    pub max_chunk_bytes: usize,
    /// Maximum QPS segment delimiters (`.`, `!`, `?`, `\n`, `\r`) per chunk
    /// (default: 4,000 — 16x below QpsBuilder's `u16::MAX` = 65,535 cap).
    pub max_chunk_segments: usize,
}

impl Default for ChunkingConfig {
    fn default() -> Self {
        Self {
            max_chunk_bytes: 32_768,
            max_chunk_segments: 4_000,
        }
    }
}

#[derive(Clone, Debug)]
pub struct SourceDocument {
    pub source_id: String,
    pub source_uri: String,
    pub source_sha256: String,
    pub title: String,
    pub body: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChunkProvenance {
    pub chunk_external_id: u64,
    pub source_id: String,
    pub source_uri: String,
    pub source_sha256: String,
    pub chunk_index: usize,
    pub total_chunks: usize,
    pub byte_start: usize,
    pub byte_end: usize,
    pub was_chunked: bool,
}

#[derive(Clone, Debug)]
pub struct IndexedChunk {
    pub external_id: u64,
    pub title: String,
    pub body: String,
    pub provenance: ChunkProvenance,
}

#[inline]
pub fn count_qps_segments(text: &str) -> usize {
    text.bytes()
        .filter(|&b| matches!(b, b'.' | b'!' | b'?' | b'\n' | b'\r'))
        .count()
}

/// Split `doc.body` into contiguous, non-overlapping UTF-8 slices respecting both
/// `cfg.max_chunk_bytes` and `cfg.max_chunk_segments`, preferring newline/whitespace
/// boundaries when splitting. Guarantees exact byte-range fidelity:
/// `&doc.body[c.provenance.byte_start..c.provenance.byte_end] == c.body`.
pub fn chunk_source_document(
    doc: &SourceDocument,
    cfg: ChunkingConfig,
    next_external_id: &mut u64,
) -> Vec<IndexedChunk> {
    let body = doc.body.as_str();
    let total_bytes = body.len();
    let total_segs = count_qps_segments(body);

    if total_bytes <= cfg.max_chunk_bytes && total_segs <= cfg.max_chunk_segments {
        let ext_id = *next_external_id;
        *next_external_id += 1;
        return vec![IndexedChunk {
            external_id: ext_id,
            title: doc.title.clone(),
            body: doc.body.clone(),
            provenance: ChunkProvenance {
                chunk_external_id: ext_id,
                source_id: doc.source_id.clone(),
                source_uri: doc.source_uri.clone(),
                source_sha256: doc.source_sha256.clone(),
                chunk_index: 0,
                total_chunks: 1,
                byte_start: 0,
                byte_end: total_bytes,
                was_chunked: false,
            },
        }];
    }

    let mut ranges: Vec<(usize, usize)> = Vec::new();
    let mut start = 0usize;

    while start < total_bytes {
        let mut end = start;
        let mut segs = 0usize;
        let mut last_newline_end: Option<usize> = None;
        let mut last_space_end: Option<usize> = None;

        for (rel_idx, ch) in body[start..].char_indices() {
            let char_end = start + rel_idx + ch.len_utf8();
            let is_seg = matches!(ch, '.' | '!' | '?' | '\n' | '\r');
            let next_segs = segs + usize::from(is_seg);
            let next_bytes = char_end - start;

            if (next_bytes > cfg.max_chunk_bytes || next_segs > cfg.max_chunk_segments)
                && end > start
            {
                break;
            }
            end = char_end;
            segs = next_segs;
            if ch == '\n' {
                last_newline_end = Some(char_end);
            } else if ch.is_whitespace() {
                last_space_end = Some(char_end);
            }
        }

        // Prefer a clean newline or whitespace split if we haven't reached EOF and it keeps >= 50% of chunk
        let chosen_end = if end < total_bytes {
            let min_pref = start + (end - start) / 2;
            if let Some(nl) = last_newline_end.filter(|&p| p >= min_pref) {
                nl
            } else if let Some(sp) = last_space_end.filter(|&p| p >= min_pref) {
                sp
            } else {
                end
            }
        } else {
            end
        };

        // Guarantee strict forward progress even on degenerate 1-char limits
        let final_end = if chosen_end <= start {
            let first_len = body[start..]
                .chars()
                .next()
                .map(char::len_utf8)
                .unwrap_or(1);
            (start + first_len).min(total_bytes)
        } else {
            chosen_end
        };

        ranges.push((start, final_end));
        start = final_end;
    }

    let total_chunks = ranges.len();
    let mut out = Vec::with_capacity(total_chunks);
    for (idx, (b_start, b_end)) in ranges.into_iter().enumerate() {
        let ext_id = *next_external_id;
        *next_external_id += 1;
        out.push(IndexedChunk {
            external_id: ext_id,
            title: doc.title.clone(),
            body: body[b_start..b_end].to_string(),
            provenance: ChunkProvenance {
                chunk_external_id: ext_id,
                source_id: doc.source_id.clone(),
                source_uri: doc.source_uri.clone(),
                source_sha256: doc.source_sha256.clone(),
                chunk_index: idx,
                total_chunks,
                byte_start: b_start,
                byte_end: b_end,
                was_chunked: true,
            },
        });
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chunker_handles_segment_heavy_monolithic_document_with_exact_byte_provenance() {
        // 70,000 short lines would overflow QpsBuilder's u16 segment cap if unchunked!
        let mut body = String::with_capacity(70_000 * 12);
        for i in 0..70_000 {
            body.push_str(&format!("line {i}.\n"));
        }
        let doc = SourceDocument {
            source_id: "mono-1".into(),
            source_uri: "docs/monolithic.md".into(),
            source_sha256: "deadbeef".into(),
            title: "Monolithic Log".into(),
            body: body.clone(),
        };
        let mut next_id = 0u64;
        let cfg = ChunkingConfig::default();
        let chunks = chunk_source_document(&doc, cfg, &mut next_id);

        assert!(
            chunks.len() > 20,
            "expected monolithic doc to split into chunks"
        );
        let mut reconstructed = String::new();
        let mut prev_end = 0usize;
        for (i, c) in chunks.iter().enumerate() {
            assert_eq!(c.provenance.chunk_index, i);
            assert_eq!(c.provenance.total_chunks, chunks.len());
            assert_eq!(c.provenance.byte_start, prev_end);
            assert!(c.body.len() <= cfg.max_chunk_bytes);
            assert!(count_qps_segments(&c.body) <= cfg.max_chunk_segments);
            assert_eq!(
                &body[c.provenance.byte_start..c.provenance.byte_end],
                c.body
            );
            reconstructed.push_str(&c.body);
            prev_end = c.provenance.byte_end;
        }
        assert_eq!(prev_end, body.len());
        assert_eq!(reconstructed, body);
    }
}
