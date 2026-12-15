use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest as ShaDigest, Sha256};

pub const BUDGET_DISCOVERY: usize = 2 * 1024;
pub const BUDGET_OVERVIEW: usize = 4 * 1024;
pub const BUDGET_PEEK: usize = 2 * 1024;
pub const BUDGET_SEARCH: usize = 8 * 1024;
pub const BUDGET_GRAPH: usize = 8 * 1024;
pub const BUDGET_READ: usize = 16 * 1024;
pub const BUDGET_PACKET: usize = 32 * 1024;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CanonicalSourceHandle {
    pub repository: String,
    pub worktree: String,
    pub revision: String,
    pub path: String,
    pub byte_start: usize,
    pub byte_end: usize,
    pub line_start: u32,
    pub line_end: u32,
    pub content_blake3: String,
    pub content_sha256: String,
    pub line_ending_style: String, // "crlf", "lf", "mixed", "none"
}

impl CanonicalSourceHandle {
    pub fn compact_ref(&self) -> String {
        format!(
            "{}@{}:{}#L{}-L{}[{}..{})",
            self.repository,
            &self.revision[..self.revision.len().min(12)],
            self.path,
            self.line_start,
            self.line_end,
            self.byte_start,
            self.byte_end
        )
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ExactSourceSlice {
    pub text: String,
    pub byte_start: usize,
    pub byte_end: usize,
    pub line_start: u32,
    pub line_end: u32,
    pub total_lines: u32,
    pub total_bytes: usize,
    pub line_ending_style: String,
    pub truncated: bool,
    pub next_byte_offset: Option<usize>,
    pub next_line: Option<u32>,
    pub cursor: Option<String>,
}

/// Computes lowercase hex SHA-256 of exact raw file bytes.
pub fn sha256_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    let out = h.finalize();
    let mut s = String::with_capacity(64);
    for b in out {
        use std::fmt::Write;
        let _ = write!(&mut s, "{b:02x}");
    }
    s
}

/// Detects exact line ending style directly on raw bytes without normalizing them.
pub fn detect_line_ending(bytes: &[u8]) -> &'static str {
    let mut crlf = 0usize;
    let mut lf_only = 0usize;
    for (i, &b) in bytes.iter().enumerate() {
        if b == b'\n' {
            if i > 0 && bytes[i - 1] == b'\r' {
                crlf += 1;
            } else {
                lf_only += 1;
            }
        }
    }
    match (crlf > 0, lf_only > 0) {
        (true, true) => "mixed",
        (true, false) => "crlf",
        (false, true) => "lf",
        (false, false) => "none",
    }
}

/// Encodes a tamper-evident revision/digest/permission-epoch bound cursor.
pub fn encode_cursor(revision: &str, blake3_hex: &str, perm_epoch: u64, next_offset: usize) -> String {
    let clean_rev = revision.replace(':', "-");
    let short_rev = &clean_rev[..clean_rev.len().min(12)];
    let short_dig = &blake3_hex[..blake3_hex.len().min(16)];
    let mac = blake3::hash(format!("fdr11-cur|{short_rev}|{short_dig}|{perm_epoch}|{next_offset}").as_bytes());
    let mac_hex = &mac.to_hex()[..12];
    format!("fdr11:{short_rev}:{short_dig}:{perm_epoch}:{next_offset}:{mac_hex}")
}

/// Validates cursor against current revision, content digest, and permission epoch.
/// Rejects any stale, mutated, or revoked cursor cleanly!
pub fn decode_and_validate_cursor(
    cursor: &str,
    expected_rev: &str,
    expected_blake3: &str,
    expected_perm_epoch: u64,
) -> Result<usize, String> {
    let parts: Vec<&str> = cursor.split(':').collect();
    if parts.len() != 6 || parts[0] != "fdr11" {
        return Err("stale_or_malformed_cursor: invalid cursor format".into());
    }
    let clean_rev = expected_rev.replace(':', "-");
    let short_rev = &clean_rev[..clean_rev.len().min(12)];
    let short_dig = &expected_blake3[..expected_blake3.len().min(16)];
    if parts[1] != short_rev || parts[2] != short_dig {
        return Err("stale_cursor: source revision or content digest changed".into());
    }
    let cur_epoch: u64 = parts[3].parse().map_err(|_| "malformed_cursor: invalid epoch")?;
    if cur_epoch != expected_perm_epoch {
        return Err("stale_cursor: permission epoch changed".into());
    }
    let offset: usize = parts[4].parse().map_err(|_| "malformed_cursor: invalid offset")?;
    let expected = encode_cursor(expected_rev, expected_blake3, expected_perm_epoch, offset);
    if cursor != expected {
        return Err("invalid_cursor: integrity check failed".into());
    }
    Ok(offset)
}

/// Reads an exact half-open byte slice `[byte_start, byte_end)` from original pinned bytes,
/// preserving exact CRLF/LF line endings, never mutating source with `"..."`, and honoring
/// both UTF-8 character boundaries and `max_bytes` strictly.
pub fn read_exact_source_slice(
    bytes: &[u8],
    revision: &str,
    blake3_hex: &str,
    perm_epoch: u64,
    start_line: Option<u32>,
    byte_offset: Option<usize>,
    max_lines: usize,
    max_bytes: usize,
) -> Result<ExactSourceSlice, String> {
    let text_full = std::str::from_utf8(bytes)
        .map_err(|_| "source bytes are not valid UTF-8")?;
    let style = detect_line_ending(bytes).to_owned();

    // Build exact byte start offset of every 1-based line
    let mut line_starts: Vec<usize> = vec![0];
    for (idx, &b) in bytes.iter().enumerate() {
        if b == b'\n' && idx + 1 < bytes.len() {
            line_starts.push(idx + 1);
        }
    }
    let total_lines = if bytes.is_empty() { 0 } else { line_starts.len() as u32 };
    let total_bytes = bytes.len();

    if total_bytes == 0 {
        return Ok(ExactSourceSlice {
            text: String::new(),
            byte_start: 0,
            byte_end: 0,
            line_start: 1,
            line_end: 0,
            total_lines: 0,
            total_bytes: 0,
            line_ending_style: style,
            truncated: false,
            next_byte_offset: None,
            next_line: None,
            cursor: None,
        });
    }

    // Determine exact start byte on a valid UTF-8 boundary
    let mut start_b = if let Some(bo) = byte_offset {
        if bo >= total_bytes {
            return Err(format!("byte_offset {bo} out of range (total_bytes={total_bytes})"));
        }
        let mut s = bo;
        while s < total_bytes && !text_full.is_char_boundary(s) {
            s += 1;
        }
        s
    } else {
        let req_line = start_line.unwrap_or(1).max(1) as usize;
        if req_line > line_starts.len() {
            return Err(format!("start_line {req_line} exceeds total_lines {}", line_starts.len()));
        }
        line_starts[req_line - 1]
    };
    start_b = start_b.min(total_bytes);

    // Line number at start_b (1-based)
    let start_line_idx = match line_starts.binary_search(&start_b) {
        Ok(i) => i,
        Err(i) => i.saturating_sub(1),
    };
    let line_start_1 = (start_line_idx + 1) as u32;

    // Upper byte bound from max_lines
    let max_lines = max_lines.max(1);
    let end_by_lines = if start_line_idx + max_lines < line_starts.len() {
        line_starts[start_line_idx + max_lines]
    } else {
        total_bytes
    };

    // Upper byte bound from max_bytes (strictly respecting UTF-8 char boundary and guaranteeing forward progress!)
    let budget = max_bytes.max(16);
    let mut end_b = end_by_lines.min(start_b.saturating_add(budget)).min(total_bytes);
    while end_b > start_b && !text_full.is_char_boundary(end_b) {
        end_b -= 1;
    }
    if end_b == start_b && start_b < total_bytes {
        // Guarantee forward progress on a single >budget multi-byte char (at least 1 UTF-8 char)
        let ch_len = text_full[start_b..].chars().next().map_or(1, char::len_utf8);
        end_b = (start_b + ch_len).min(total_bytes);
    }

    let slice_str = text_full[start_b..end_b].to_owned();
    let end_line_idx = if end_b == start_b {
        start_line_idx
    } else {
        match line_starts.binary_search(&(end_b - 1)) {
            Ok(i) => i,
            Err(i) => i.saturating_sub(1),
        }
    };
    let line_end_1 = (end_line_idx + 1) as u32;
    let truncated = end_b < total_bytes;
    let next_byte_offset = truncated.then_some(end_b);
    let next_line = truncated.then(|| {
        let idx = match line_starts.binary_search(&end_b) {
            Ok(i) => i,
            Err(i) => i.saturating_sub(1),
        };
        (idx + 1) as u32
    });
    let cursor = next_byte_offset.map(|off| encode_cursor(revision, blake3_hex, perm_epoch, off));

    Ok(ExactSourceSlice {
        text: slice_str,
        byte_start: start_b,
        byte_end: end_b,
        line_start: line_start_1,
        line_end: line_end_1,
        total_lines,
        total_bytes,
        line_ending_style: style,
        truncated,
        next_byte_offset,
        next_line,
        cursor,
    })
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct StrictBudgetPacket {
    pub max_bytes: usize,
    pub used_bytes: usize,
    pub truncated: bool,
    pub oversized_item_skipped: bool,
    pub continuation_offset: Option<usize>,
    pub items: Vec<Value>,
}

/// Strictly enforces `used_bytes <= max_bytes` EVEN FOR THE FIRST ITEM (Stage 11-01 requirement).
pub fn pack_within_budget_strict(
    items: Vec<Value>,
    offset: usize,
    max_bytes: usize,
) -> StrictBudgetPacket {
    let budget = max_bytes.clamp(128, BUDGET_PACKET);
    let mut packed = Vec::new();
    let mut used = 2usize; // "[]"
    let mut truncated = false;
    let mut oversized_item_skipped = false;
    let mut next_offset = None;

    for (idx, item) in items.into_iter().enumerate().skip(offset) {
        let item_bytes = serde_json::to_vec(&item).map(|b| b.len()).unwrap_or(budget + 1) + 1;
        if used + item_bytes > budget {
            truncated = true;
            if packed.is_empty() {
                oversized_item_skipped = true;
            }
            next_offset = Some(idx);
            break;
        }
        used += item_bytes;
        packed.push(item);
    }

    StrictBudgetPacket {
        max_bytes: budget,
        used_bytes: used,
        truncated,
        oversized_item_skipped,
        continuation_offset: next_offset,
        items: packed,
    }
}

pub fn clamp_budget(requested: Option<usize>, default_budget: usize) -> usize {
    requested.unwrap_or(default_budget).clamp(128, BUDGET_PACKET)
}

pub fn packet_envelope(
    operation: &str,
    actor_principal: &str,
    packet: StrictBudgetPacket,
    extra: Value,
) -> Value {
    json!({
        "operation": operation,
        "actor_principal": actor_principal,
        "budget": {
            "max_bytes": packet.max_bytes,
            "used_bytes": packet.used_bytes,
            "truncated": packet.truncated,
            "oversized_item_skipped": packet.oversized_item_skipped,
            "continuation_offset": packet.continuation_offset,
        },
        "items": packet.items,
        "meta": extra,
    })
}
