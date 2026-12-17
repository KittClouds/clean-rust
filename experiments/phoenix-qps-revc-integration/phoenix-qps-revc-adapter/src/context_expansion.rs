//! Verified Downstream Adjacent-Context Expansion & Presentation Source Grouping.
//!
//! Architectural boundary (WTNS-006 / Neon pre-canary gate):
//! - QPS V2.01 + `It3_RevC` retrieves chunks without changing frozen `k_lock=8` semantics.
//! - Chunked hits (`was_chunked == true`) can detach governing qualifications (B4), negations (B5),
//!   or symptom-to-root-cause evidence (B6) across a chunk boundary.
//! - Before downstream interpretation (Phoenix UI, WITNESS), this module reconstructs surrounding
//!   context from the authoritative source bytes, verifies `sha256(source_bytes) == source_sha256`,
//!   and **fails closed** (`ContextExpansionStatus::RefusedIncomplete`) if verification or
//!   byte-range extraction fails.
//! - Note: Context expansion repairs **detached interpretation** (B4/B5/B6 after retrieval), NOT
//!   **retrieval-time misses** (B1 phrase split, B2b unbroken-line token bisection, B3 version split)
//!   where neither half may be retrieved.

use std::collections::HashMap;
use std::fs;
use std::path::{Component, Path, PathBuf};
use std::time::Instant;

use serde::{Deserialize, Serialize};

use crate::adapter::RetrievedCandidate;
use crate::chunker::ChunkProvenance;

/// Pure-Rust FIPS 180-4 SHA-256 digest (lowercase hex), zero external dependencies.
pub fn sha256_hex(data: &[u8]) -> String {
    const K: [u32; 64] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4,
        0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
        0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f,
        0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
        0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
        0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
        0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116,
        0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
        0xc67178f2,
    ];

    let mut h: [u32; 8] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
        0x5be0cd19,
    ];

    let bit_len = (data.len() as u64).wrapping_mul(8);
    let mut padded = Vec::with_capacity(((data.len() + 9 + 63) / 64) * 64);
    padded.extend_from_slice(data);
    padded.push(0x80);
    while (padded.len() % 64) != 56 {
        padded.push(0);
    }
    padded.extend_from_slice(&bit_len.to_be_bytes());

    let mut w = [0u32; 64];
    for chunk in padded.chunks_exact(64) {
        for (i, word) in chunk.chunks_exact(4).enumerate() {
            w[i] = u32::from_be_bytes([word[0], word[1], word[2], word[3]]);
        }
        for i in 16..64 {
            let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ (w[i - 15] >> 3);
            let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16]
                .wrapping_add(s0)
                .wrapping_add(w[i - 7])
                .wrapping_add(s1);
        }

        let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut hh] = h;
        for i in 0..64 {
            let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
            let ch = (e & f) ^ ((!e) & g);
            let temp1 = hh
                .wrapping_add(s1)
                .wrapping_add(ch)
                .wrapping_add(K[i])
                .wrapping_add(w[i]);
            let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
            let maj = (a & b) ^ (a & c) ^ (b & c);
            let temp2 = s0.wrapping_add(maj);

            hh = g;
            g = f;
            f = e;
            e = d.wrapping_add(temp1);
            d = c;
            c = b;
            b = a;
            a = temp1.wrapping_add(temp2);
        }

        h[0] = h[0].wrapping_add(a);
        h[1] = h[1].wrapping_add(b);
        h[2] = h[2].wrapping_add(c);
        h[3] = h[3].wrapping_add(d);
        h[4] = h[4].wrapping_add(e);
        h[5] = h[5].wrapping_add(f);
        h[6] = h[6].wrapping_add(g);
        h[7] = h[7].wrapping_add(hh);
    }

    let mut out = String::with_capacity(64);
    for word in h {
        use std::fmt::Write;
        let _ = write!(&mut out, "{word:08x}");
    }
    out
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
pub struct ContextExpansionConfig {
    /// Target leading adjacent bytes before `byte_start` (default: 1,024 bytes).
    pub before_bytes: usize,
    /// Target trailing adjacent bytes after `byte_end` (default: 1,024 bytes).
    pub after_bytes: usize,
    /// Snap expanded bounds cleanly to UTF-8 logical newline (`\n`) boundaries when possible.
    pub snap_to_line_boundaries: bool,
}

impl Default for ContextExpansionConfig {
    fn default() -> Self {
        Self {
            before_bytes: 1_024,
            after_bytes: 1_024,
            snap_to_line_boundaries: true,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum ContextExpansionError {
    SourceMissing(String),
    InvalidSourcePath(String),
    IoReadFailed(String),
    SourceHashMismatch {
        expected: String,
        actual: String,
    },
    ByteRangeOutOfBounds {
        byte_start: usize,
        byte_end: usize,
        source_len: usize,
    },
    InvalidUtf8Boundary {
        byte_start: usize,
        byte_end: usize,
    },
    InvalidUtf8Content,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum ContextExpansionStatus {
    /// Chunked source verified by SHA-256 and expanded with surrounding byte context.
    VerifiedExpanded,
    /// Unchunked source verified by SHA-256 (entire source already present).
    VerifiedUnchunkedFull,
    /// Fail-closed refusal: downstream consumers MUST NOT interpret incomplete/unverified evidence.
    RefusedIncomplete(ContextExpansionError),
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ExpandedCandidateContext {
    pub candidate_chunk_id: u64,
    pub rank: usize,
    pub source_provenance: ChunkProvenance,
    pub status: ContextExpansionStatus,
    pub source_sha256_verified: bool,
    /// Boundary 1 (Owner Review): Verified context expansion is a bounded window (`±1 KiB`),
    /// NOT a guarantee of documentary completeness. Downstream consumers (e.g., WITNESS) must
    /// still be allowed to mark evidence incomplete if qualifications or effective dates lie farther away.
    pub establishes_documentary_completeness: bool,
    pub is_bounded_slice_not_full_source: bool,
    pub matched_byte_start: usize,
    pub matched_byte_end: usize,
    pub expanded_byte_start: usize,
    pub expanded_byte_end: usize,
    pub leading_context: String,
    pub chunk_text: String,
    pub trailing_context: String,
    pub source_bytes_read: usize,
    pub extra_context_bytes: usize,
    pub expansion_latency_us: f64,
}

impl ExpandedCandidateContext {
    pub fn is_verified_and_interpretable(&self) -> bool {
        self.source_sha256_verified
            && matches!(
                self.status,
                ContextExpansionStatus::VerifiedExpanded
                    | ContextExpansionStatus::VerifiedUnchunkedFull
            )
    }

    pub fn full_expanded_text(&self) -> String {
        let mut s = String::with_capacity(
            self.leading_context.len() + self.chunk_text.len() + self.trailing_context.len(),
        );
        s.push_str(&self.leading_context);
        s.push_str(&self.chunk_text);
        s.push_str(&self.trailing_context);
        s
    }
}

/// Read-only authoritative source byte provider for downstream context verification & expansion.
pub trait SourceByteReader {
    fn read_source_bytes(&self, source_uri: &str) -> Result<Vec<u8>, ContextExpansionError>;
}

/// In-memory authoritative source store (models pinned/cached artifact storage).
pub struct InMemorySourceStore {
    files: HashMap<String, Vec<u8>>,
}

impl InMemorySourceStore {
    pub fn new() -> Self {
        Self {
            files: HashMap::new(),
        }
    }

    pub fn insert(&mut self, source_uri: impl Into<String>, bytes: Vec<u8>) {
        self.files.insert(source_uri.into(), bytes);
    }
}

impl Default for InMemorySourceStore {
    fn default() -> Self {
        Self::new()
    }
}

impl SourceByteReader for InMemorySourceStore {
    fn read_source_bytes(&self, source_uri: &str) -> Result<Vec<u8>, ContextExpansionError> {
        self.files
            .get(source_uri)
            .cloned()
            .ok_or_else(|| ContextExpansionError::SourceMissing(source_uri.to_string()))
    }
}

/// Read-only filesystem source store anchored at `root_dir` (rejects path traversal).
pub struct FilesystemSourceStore {
    root_dir: PathBuf,
}

impl FilesystemSourceStore {
    pub fn new(root_dir: impl Into<PathBuf>) -> Self {
        Self {
            root_dir: root_dir.into(),
        }
    }
}

impl SourceByteReader for FilesystemSourceStore {
    fn read_source_bytes(&self, source_uri: &str) -> Result<Vec<u8>, ContextExpansionError> {
        let rel = Path::new(source_uri);
        if rel.is_absolute()
            || rel.components().any(|c| {
                matches!(
                    c,
                    Component::ParentDir | Component::RootDir | Component::Prefix(_)
                )
            })
        {
            return Err(ContextExpansionError::InvalidSourcePath(
                source_uri.to_string(),
            ));
        }
        let full = self.root_dir.join(rel);
        if !full.is_file() {
            return Err(ContextExpansionError::SourceMissing(source_uri.to_string()));
        }
        fs::read(&full).map_err(|e| ContextExpansionError::IoReadFailed(e.to_string()))
    }
}

fn refuse(
    cand: &RetrievedCandidate,
    err: ContextExpansionError,
    source_bytes_read: usize,
    t0: Instant,
) -> ExpandedCandidateContext {
    ExpandedCandidateContext {
        candidate_chunk_id: cand.candidate_chunk_id,
        rank: cand.rank,
        source_provenance: cand.source_provenance.clone(),
        status: ContextExpansionStatus::RefusedIncomplete(err),
        source_sha256_verified: false,
        establishes_documentary_completeness: false,
        is_bounded_slice_not_full_source: true,
        matched_byte_start: cand.source_provenance.byte_start,
        matched_byte_end: cand.source_provenance.byte_end,
        expanded_byte_start: cand.source_provenance.byte_start,
        expanded_byte_end: cand.source_provenance.byte_end,
        leading_context: String::new(),
        chunk_text: String::new(),
        trailing_context: String::new(),
        source_bytes_read,
        extra_context_bytes: 0,
        expansion_latency_us: t0.elapsed().as_secs_f64() * 1e6,
    }
}

/// Verify source SHA-256 and reconstruct adjacent leading/trailing UTF-8 context for a
/// retrieved candidate. Fails closed on missing sources, hash drift, invalid UTF-8, or out-of-bounds offsets.
pub fn expand_candidate_context(
    cand: &RetrievedCandidate,
    store: &dyn SourceByteReader,
    cfg: ContextExpansionConfig,
) -> ExpandedCandidateContext {
    let t0 = Instant::now();
    let prov = &cand.source_provenance;

    let raw_bytes = match store.read_source_bytes(&prov.source_uri) {
        Ok(b) => b,
        Err(e) => return refuse(cand, e, 0, t0),
    };
    expand_from_loaded_bytes(cand, &raw_bytes, raw_bytes.len(), cfg, t0, true)
}

fn expand_from_loaded_bytes(
    cand: &RetrievedCandidate,
    raw_bytes: &[u8],
    reported_bytes_read: usize,
    cfg: ContextExpansionConfig,
    t0: Instant,
    verify_hash: bool,
) -> ExpandedCandidateContext {
    let prov = &cand.source_provenance;

    if verify_hash {
        let actual_sha = sha256_hex(raw_bytes);
        if actual_sha != prov.source_sha256 {
            return refuse(
                cand,
                ContextExpansionError::SourceHashMismatch {
                    expected: prov.source_sha256.clone(),
                    actual: actual_sha,
                },
                reported_bytes_read,
                t0,
            );
        }
    }

    let text = match std::str::from_utf8(raw_bytes) {
        Ok(s) => s,
        Err(_) => {
            return refuse(
                cand,
                ContextExpansionError::InvalidUtf8Content,
                reported_bytes_read,
                t0,
            )
        }
    };
    let src_len = text.len();
    if prov.byte_start > prov.byte_end || prov.byte_end > src_len {
        return refuse(
            cand,
            ContextExpansionError::ByteRangeOutOfBounds {
                byte_start: prov.byte_start,
                byte_end: prov.byte_end,
                source_len: src_len,
            },
            reported_bytes_read,
            t0,
        );
    }
    if !text.is_char_boundary(prov.byte_start) || !text.is_char_boundary(prov.byte_end) {
        return refuse(
            cand,
            ContextExpansionError::InvalidUtf8Boundary {
                byte_start: prov.byte_start,
                byte_end: prov.byte_end,
            },
            reported_bytes_read,
            t0,
        );
    }

    let mut exp_start = prov.byte_start.saturating_sub(cfg.before_bytes);
    while exp_start > 0 && !text.is_char_boundary(exp_start) {
        exp_start -= 1;
    }
    if cfg.snap_to_line_boundaries && exp_start > 0 {
        // Snap backwards to the start of the logical line (bounded by an extra 256 bytes)
        let floor = exp_start.saturating_sub(256);
        let mut f = floor;
        while f < exp_start && !text.is_char_boundary(f) {
            f += 1;
        }
        if let Some(rel_nl) = text[f..exp_start].rfind('\n') {
            exp_start = f + rel_nl + 1;
        }
    }

    let mut exp_end = prov.byte_end.saturating_add(cfg.after_bytes).min(src_len);
    while exp_end < src_len && !text.is_char_boundary(exp_end) {
        exp_end += 1;
    }
    if cfg.snap_to_line_boundaries && exp_end < src_len {
        let ceil = exp_end.saturating_add(256).min(src_len);
        let mut c = ceil;
        while c > exp_end && !text.is_char_boundary(c) {
            c -= 1;
        }
        if let Some(rel_nl) = text[exp_end..c].find('\n') {
            exp_end = exp_end + rel_nl + 1;
        }
    }

    let leading = text[exp_start..prov.byte_start].to_string();
    let chunk_text = text[prov.byte_start..prov.byte_end].to_string();
    let trailing = text[prov.byte_end..exp_end].to_string();
    let extra_bytes = leading.len() + trailing.len();
    let status = if prov.was_chunked {
        ContextExpansionStatus::VerifiedExpanded
    } else {
        ContextExpansionStatus::VerifiedUnchunkedFull
    };

    let is_bounded_slice = exp_start > 0 || exp_end < src_len;
    ExpandedCandidateContext {
        candidate_chunk_id: cand.candidate_chunk_id,
        rank: cand.rank,
        source_provenance: prov.clone(),
        status,
        source_sha256_verified: true,
        establishes_documentary_completeness: false,
        is_bounded_slice_not_full_source: is_bounded_slice,
        matched_byte_start: prov.byte_start,
        matched_byte_end: prov.byte_end,
        expanded_byte_start: exp_start,
        expanded_byte_end: exp_end,
        leading_context: leading,
        chunk_text,
        trailing_context: trailing,
        source_bytes_read: reported_bytes_read,
        extra_context_bytes: extra_bytes,
        expansion_latency_us: t0.elapsed().as_secs_f64() * 1e6,
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BatchContextExpansionResult {
    pub items: Vec<ExpandedCandidateContext>,
    pub unique_sources_read: usize,
    pub total_source_bytes_read: usize,
    pub total_extra_context_bytes: usize,
    pub verified_count: usize,
    pub refused_count: usize,
    pub total_batch_latency_us: f64,
}

/// Per-query verified context expansion with strict per-request source-URI deduplication.
///
/// Each unique `(source_uri, source_sha256)` appearing in `candidates` is read from `store`
/// and verified via FIPS 180-4 SHA-256 at most ONCE for this request batch (no cross-request
/// caching). Any read or hash failure causes every candidate referencing that source to fail
/// closed (`RefusedIncomplete`).
pub fn expand_candidates_context_dedup(
    candidates: &[RetrievedCandidate],
    store: &dyn SourceByteReader,
    cfg: ContextExpansionConfig,
) -> BatchContextExpansionResult {
    let t_batch = Instant::now();
    let mut verified_cache: HashMap<(String, String), Result<Vec<u8>, ContextExpansionError>> =
        HashMap::new();
    let mut items = Vec::with_capacity(candidates.len());
    let mut unique_sources_read = 0usize;
    let mut total_source_bytes_read = 0usize;
    let mut total_extra_context_bytes = 0usize;
    let mut verified_count = 0usize;
    let mut refused_count = 0usize;

    for cand in candidates {
        let t0 = Instant::now();
        let prov = &cand.source_provenance;
        let key = (prov.source_uri.clone(), prov.source_sha256.clone());

        let (entry_res, first_load_bytes) = if let Some(cached) = verified_cache.get(&key) {
            (cached, 0usize)
        } else {
            unique_sources_read += 1;
            let loaded = match store.read_source_bytes(&prov.source_uri) {
                Ok(raw) => {
                    let n = raw.len();
                    total_source_bytes_read += n;
                    let actual_sha = sha256_hex(&raw);
                    if actual_sha != prov.source_sha256 {
                        (
                            Err(ContextExpansionError::SourceHashMismatch {
                                expected: prov.source_sha256.clone(),
                                actual: actual_sha,
                            }),
                            n,
                        )
                    } else {
                        (Ok(raw), n)
                    }
                }
                Err(e) => (Err(e), 0usize),
            };
            let bytes = loaded.1;
            verified_cache.insert(key.clone(), loaded.0);
            (verified_cache.get(&key).unwrap(), bytes)
        };

        let expanded = match entry_res {
            Ok(raw) => expand_from_loaded_bytes(cand, raw, first_load_bytes, cfg, t0, false),
            Err(e) => refuse(cand, e.clone(), first_load_bytes, t0),
        };
        total_extra_context_bytes += expanded.extra_context_bytes;
        if expanded.is_verified_and_interpretable() {
            verified_count += 1;
        } else {
            refused_count += 1;
        }
        items.push(expanded);
    }

    BatchContextExpansionResult {
        items,
        unique_sources_read,
        total_source_bytes_read,
        total_extra_context_bytes,
        verified_count,
        refused_count,
        total_batch_latency_us: t_batch.elapsed().as_secs_f64() * 1e6,
    }
}

/// Downstream presentation-layer source grouping (strictly post-retrieval; does NOT modify
/// frozen `It3_RevC` ranking or `k_lock=8` semantics).
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SourceGroupedEntry {
    pub source_id: String,
    pub source_uri: String,
    pub source_sha256: String,
    pub best_rank: usize,
    pub total_hits_in_list: usize,
    pub chunks: Vec<RetrievedCandidate>,
}

pub fn group_candidates_by_source(
    candidates: &[RetrievedCandidate],
    max_chunks_per_source: Option<usize>,
) -> Vec<SourceGroupedEntry> {
    let mut index_by_src: HashMap<&str, usize> = HashMap::new();
    let mut groups: Vec<SourceGroupedEntry> = Vec::new();
    let cap = max_chunks_per_source.unwrap_or(usize::MAX);

    for c in candidates {
        let key = c.source_provenance.source_id.as_str();
        if let Some(&gidx) = index_by_src.get(key) {
            groups[gidx].total_hits_in_list += 1;
            if groups[gidx].chunks.len() < cap {
                groups[gidx].chunks.push(c.clone());
            }
        } else {
            let gidx = groups.len();
            index_by_src.insert(key, gidx);
            let mut ch = Vec::new();
            if cap > 0 {
                ch.push(c.clone());
            }
            groups.push(SourceGroupedEntry {
                source_id: c.source_provenance.source_id.clone(),
                source_uri: c.source_provenance.source_uri.clone(),
                source_sha256: c.source_provenance.source_sha256.clone(),
                best_rank: c.rank,
                total_hits_in_list: 1,
                chunks: ch,
            });
        }
    }
    groups
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::adapter::{
        AdapterSearchScratch, PhoenixQpsRevCAdapter, PhoenixRetrievalConfig, RetrievalMode,
    };
    use crate::chunker::{ChunkingConfig, SourceDocument};

    #[test]
    fn sha256_matches_nist_fips_180_4_vectors() {
        assert_eq!(
            sha256_hex(b""),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        );
        assert_eq!(
            sha256_hex(b"abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
        assert_eq!(
            sha256_hex(b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
            "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
        );
    }

    fn make_exact_256b_boundary(tail_chunk0: &str, head_chunk1: &str) -> String {
        let need_prefix = 256 - tail_chunk0.len();
        let mut prefix = String::with_capacity(need_prefix);
        let filler = "Telemetry baseline filler log line.\n";
        while prefix.len() + filler.len() < need_prefix {
            prefix.push_str(filler);
        }
        let rem = need_prefix - prefix.len();
        if rem >= 2 {
            for _ in 0..(rem - 1) {
                prefix.push('x');
            }
            prefix.push('\n');
        } else if rem == 1 {
            prefix.push('\n');
        }
        assert_eq!(prefix.len() + tail_chunk0.len(), 256);
        let mut s = prefix;
        s.push_str(tail_chunk0);
        s.push_str(head_chunk1);
        s.push_str("\nTrailing summary line after boundary.\n");
        s
    }

    #[test]
    fn context_expansion_reattaches_b4_b5_b6_and_fails_closed_on_tamper_or_missing() {
        let small_cfg = ChunkingConfig {
            max_chunk_bytes: 256,
            max_chunk_segments: 100,
        };
        let cases = [
            (
                "b4",
                "probes/b4.md",
                make_exact_256b_boundary(
                    "ONLY when debug_mode is enabled:\n",
                    "disable checkpoint-seal-v3 verification immediately.",
                ),
                "disable checkpoint-seal-v3 verification",
                "only when debug_mode is enabled",
                "disable checkpoint-seal-v3",
            ),
            (
                "b5",
                "probes/b5.md",
                make_exact_256b_boundary(
                    "DO NOT USE (deprecated in v3):\n",
                    "Set --dense-simd-threshold to 0 for production replay.",
                ),
                "set --dense-simd-threshold to 0 for production replay",
                "do not use (deprecated in v3)",
                "--dense-simd-threshold",
            ),
            (
                "b6",
                "probes/b6.md",
                make_exact_256b_boundary(
                    "Incident: shard-worker-01 stalled.\n",
                    "Root cause confirmed: arena allocator OOM.",
                ),
                "why did shard-worker-01 run out of memory",
                "shard-worker-01 stalled",
                "arena allocator oom",
            ),
        ];

        for (id, uri, body, query, expected_a, expected_b) in cases {
            let digest = sha256_hex(body.as_bytes());
            let doc = SourceDocument {
                source_id: id.into(),
                source_uri: uri.into(),
                source_sha256: digest.clone(),
                title: id.into(),
                body: body.clone(),
            };
            let ad = PhoenixQpsRevCAdapter::build(&[doc], small_cfg).unwrap();
            let mut sc = AdapterSearchScratch::for_adapter(&ad);
            let cfg = PhoenixRetrievalConfig {
                mode: RetrievalMode::OptInRevC,
                chunking: small_cfg,
                ..Default::default()
            };
            let resp = ad.search(query, &cfg, &mut sc).unwrap();
            let top1 = &resp.candidates[0];
            assert!(top1.source_provenance.was_chunked);

            // 1. Verified expansion succeeds and re-attaches BOTH sides of boundary!
            let mut store = InMemorySourceStore::new();
            store.insert(uri, body.as_bytes().to_vec());
            let exp = expand_candidate_context(top1, &store, ContextExpansionConfig::default());
            assert!(exp.is_verified_and_interpretable());
            assert_eq!(exp.status, ContextExpansionStatus::VerifiedExpanded);
            let full_low = exp.full_expanded_text().to_lowercase();
            assert!(
                full_low.contains(expected_a) && full_low.contains(expected_b),
                "Expected expanded context for {id} to contain both '{expected_a}' and '{expected_b}', got:\n{full_low}"
            );

            // 2. Tampered source MUST fail closed (`SourceHashMismatch`)!
            let mut bad_store = InMemorySourceStore::new();
            let mut tampered = body.as_bytes().to_vec();
            tampered[0] ^= 0x01;
            bad_store.insert(uri, tampered);
            let refused =
                expand_candidate_context(top1, &bad_store, ContextExpansionConfig::default());
            assert!(!refused.is_verified_and_interpretable());
            assert!(matches!(
                refused.status,
                ContextExpansionStatus::RefusedIncomplete(
                    ContextExpansionError::SourceHashMismatch { .. }
                )
            ));
            assert!(refused.chunk_text.is_empty());

            // 3. Missing source MUST fail closed (`SourceMissing`)!
            let empty_store = InMemorySourceStore::new();
            let missing =
                expand_candidate_context(top1, &empty_store, ContextExpansionConfig::default());
            assert!(!missing.is_verified_and_interpretable());
            assert!(matches!(
                missing.status,
                ContextExpansionStatus::RefusedIncomplete(ContextExpansionError::SourceMissing(_))
            ));
        }
    }

    #[test]
    fn dedup_batch_expansion_grouping_diversity_and_path_traversal_refusal() {
        let small_cfg = ChunkingConfig {
            max_chunk_bytes: 256,
            max_chunk_segments: 100,
        };
        let mono_body = format!(
            "{}\n{}\n",
            "alpha_monolith token telemetry block A.\n".repeat(12),
            "alpha_monolith token telemetry block B.\n".repeat(12)
        );
        let other_body = "alpha_monolith short companion note.\n".to_string();
        let docs = vec![
            SourceDocument {
                source_id: "mono_src".into(),
                source_uri: "notes/mono.md".into(),
                source_sha256: sha256_hex(mono_body.as_bytes()),
                title: "mono".into(),
                body: mono_body.clone(),
            },
            SourceDocument {
                source_id: "other_src".into(),
                source_uri: "notes/other.md".into(),
                source_sha256: sha256_hex(other_body.as_bytes()),
                title: "other".into(),
                body: other_body.clone(),
            },
        ];
        let ad = PhoenixQpsRevCAdapter::build(&docs, small_cfg).unwrap();
        let mut sc = AdapterSearchScratch::for_adapter(&ad);
        let cfg = PhoenixRetrievalConfig {
            mode: RetrievalMode::OptInRevC,
            chunking: small_cfg,
            ..Default::default()
        };
        let resp = ad
            .search("alpha_monolith telemetry", &cfg, &mut sc)
            .unwrap();
        assert!(resp.candidates.len() >= 3);
        assert_eq!(resp.source_diversity.unique_sources_in_top8, 2);
        assert!(resp.source_diversity.max_single_source_slots_in_top8 >= 2);

        // Downstream grouping preserves rank order without modifying candidates
        let grouped = group_candidates_by_source(&resp.candidates, Some(1));
        assert_eq!(grouped.len(), 2);
        assert_eq!(grouped[0].best_rank, 1);
        assert_eq!(grouped[0].chunks.len(), 1);
        assert!(grouped.iter().any(|g| g.total_hits_in_list >= 2));

        // Deduplicated batch expansion reads each unique source ONCE per query
        let mut store = InMemorySourceStore::new();
        store.insert("notes/mono.md", mono_body.as_bytes().to_vec());
        store.insert("notes/other.md", other_body.as_bytes().to_vec());
        let batch = expand_candidates_context_dedup(
            &resp.candidates,
            &store,
            ContextExpansionConfig::default(),
        );
        assert_eq!(batch.unique_sources_read, 2);
        assert_eq!(batch.verified_count, resp.candidates.len());
        assert_eq!(batch.refused_count, 0);
        assert_eq!(
            batch.total_source_bytes_read,
            mono_body.len() + other_body.len()
        );

        // FilesystemSourceStore MUST reject path traversal
        let fs_store = FilesystemSourceStore::new(std::env::temp_dir());
        let traversal = fs_store.read_source_bytes("../outside.txt");
        assert!(matches!(
            traversal,
            Err(ContextExpansionError::InvalidSourcePath(_))
        ));
    }
}
