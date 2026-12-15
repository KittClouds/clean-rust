use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

/// Section 6 default byte budgets for progressive token-efficient acquisition (FDR-07 contracts).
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
    pub start_byte: u64,
    pub end_byte: u64,
    pub line_start: u32,
    pub line_end: u32,
    pub content_blake3: String,
}

impl CanonicalSourceHandle {
    pub fn compact_ref(&self) -> String {
        format!(
            "{}@{}:{}#L{}-L{}",
            self.repository,
            &self.revision[..self.revision.len().min(8)],
            self.path,
            self.line_start,
            self.line_end
        )
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ContextBudgetPacket {
    pub max_bytes: usize,
    pub used_bytes: usize,
    pub truncated: bool,
    pub continuation_offset: Option<usize>,
    pub items: Vec<Value>,
}

/// Packs serialized candidate items into an exact UTF-8 byte ceiling without splitting records.
pub fn pack_within_budget(items: Vec<Value>, offset: usize, max_bytes: usize) -> ContextBudgetPacket {
    let budget = max_bytes.clamp(512, BUDGET_PACKET);
    let mut packed = Vec::new();
    let mut used = 2usize; // array brackets overhead
    let mut truncated = false;
    let mut next_offset = None;

    for (idx, item) in items.into_iter().enumerate().skip(offset) {
        let item_bytes = serde_json::to_vec(&item).map(|b| b.len()).unwrap_or(128) + 1;
        if !packed.is_empty() && used + item_bytes > budget {
            truncated = true;
            next_offset = Some(idx);
            break;
        }
        used += item_bytes;
        packed.push(item);
    }

    ContextBudgetPacket {
        max_bytes: budget,
        used_bytes: used,
        truncated,
        continuation_offset: next_offset,
        items: packed,
    }
}

/// Truncates UTF-8 text cleanly at a character boundary within `max_bytes`.
pub fn bounded_utf8_excerpt(text: &str, max_bytes: usize) -> (String, bool) {
    if text.len() <= max_bytes {
        return (text.to_owned(), false);
    }
    let mut end = max_bytes;
    while end > 0 && !text.is_char_boundary(end) {
        end -= 1;
    }
    (format!("{}...", &text[..end]), true)
}

pub fn clamp_budget(requested: Option<usize>, default_budget: usize) -> usize {
    requested.unwrap_or(default_budget).clamp(256, BUDGET_PACKET)
}

pub fn packet_envelope(
    operation: &str,
    actor_principal: &str,
    packet: ContextBudgetPacket,
    extra: Value,
) -> Value {
    json!({
        "operation": operation,
        "actor_principal": actor_principal,
        "budget": {
            "max_bytes": packet.max_bytes,
            "used_bytes": packet.used_bytes,
            "truncated": packet.truncated,
            "continuation_offset": packet.continuation_offset,
        },
        "items": packet.items,
        "meta": extra,
    })
}
