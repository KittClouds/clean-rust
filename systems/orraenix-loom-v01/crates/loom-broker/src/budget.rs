use loom_sandbox::{SandboxBudget, SandboxError};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::time::Instant;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BudgetConsumed {
    pub wall_ms: u64,
    pub native_calls: usize,
    pub retry_calls: usize,
    pub bytes_read: usize,
    pub graph_nodes: usize,
    pub graph_edges: usize,
    pub output_bytes: usize,
    pub truncated: bool,
}

pub struct BudgetTracker {
    pub limit: SandboxBudget,
    pub started: Instant,
    pub native_calls: usize,
    pub retry_calls: usize,
    pub bytes_read: usize,
    pub graph_nodes: usize,
    pub graph_edges: usize,
    pub output_bytes: usize,
    pub truncated: bool,
}

impl BudgetTracker {
    pub fn new(limit: SandboxBudget) -> Self {
        Self {
            limit,
            started: Instant::now(),
            native_calls: 0,
            retry_calls: 0,
            bytes_read: 0,
            graph_nodes: 0,
            graph_edges: 0,
            output_bytes: 0,
            truncated: false,
        }
    }

    pub fn charge_native_call(&mut self, is_retry: bool) -> Result<(), SandboxError> {
        if self.started.elapsed().as_millis() as u64 > self.limit.wall_ms {
            return Err(SandboxError::WallTimeExceeded);
        }
        if self.native_calls >= self.limit.native_calls {
            return Err(SandboxError::BudgetExceeded(format!(
                "native_calls budget exhausted ({})",
                self.limit.native_calls
            )));
        }
        self.native_calls += 1;
        if is_retry {
            self.retry_calls += 1;
        }
        Ok(())
    }

    pub fn charge_bytes_read(&mut self, bytes: usize) -> Result<(), SandboxError> {
        let next = self.bytes_read.saturating_add(bytes);
        if next > self.limit.bytes_read {
            return Err(SandboxError::BudgetExceeded(format!(
                "bytes_read budget exhausted ({} > {})",
                next, self.limit.bytes_read
            )));
        }
        self.bytes_read = next;
        Ok(())
    }

    pub fn charge_graph(&mut self, nodes: usize, edges: usize) -> Result<(), SandboxError> {
        let nn = self.graph_nodes.saturating_add(nodes);
        let ne = self.graph_edges.saturating_add(edges);
        if nn > self.limit.graph_nodes {
            return Err(SandboxError::BudgetExceeded(format!(
                "graph_nodes budget exhausted ({nn} > {})",
                self.limit.graph_nodes
            )));
        }
        if ne > self.limit.graph_edges {
            return Err(SandboxError::BudgetExceeded(format!(
                "graph_edges budget exhausted ({ne} > {})",
                self.limit.graph_edges
            )));
        }
        self.graph_nodes = nn;
        self.graph_edges = ne;
        Ok(())
    }

    /// Enforce serialized UTF-8 byte ceiling without ever splitting a UTF-8 code point,
    /// including when the very first item exceeds `output_bytes`.
    pub fn clamp_output(&mut self, value: Value) -> Value {
        let raw = serde_json::to_vec(&value).unwrap_or_default();
        if raw.len() <= self.limit.output_bytes {
            self.output_bytes = raw.len();
            return value;
        }
        self.truncated = true;
        let max_b = self.limit.output_bytes.max(32);

        if let Value::Array(items) = &value {
            let mut kept = Vec::new();
            for item in items {
                kept.push(item.clone());
                let size = serde_json::to_vec(&Value::Array(kept.clone()))
                    .map(|v| v.len())
                    .unwrap_or(usize::MAX);
                if size > max_b {
                    kept.pop();
                    break;
                }
            }
            if kept.is_empty() && !items.is_empty() {
                // First item alone exceeds limit: shrink preview at UTF-8 scalar boundary until exact serialized JSON <= max_b!
                let first_str = serde_json::to_string(&items[0]).unwrap_or_default();
                let mut byte_cap = max_b;
                let fallback = loop {
                    let preview = truncate_utf8_prefix(&first_str, byte_cap);
                    let candidate = json!({
                        "truncated": true,
                        "truncated_first_item_preview": preview
                    });
                    if serde_json::to_vec(&candidate).map(|v| v.len()).unwrap_or(usize::MAX) <= max_b || byte_cap == 0 {
                        break candidate;
                    }
                    byte_cap = byte_cap.saturating_sub(4);
                };
                self.output_bytes = serde_json::to_vec(&fallback).map(|v| v.len()).unwrap_or(0);
                return fallback;
            }
            let out_val = Value::Array(kept);
            self.output_bytes = serde_json::to_vec(&out_val).map(|v| v.len()).unwrap_or(0);
            return out_val;
        }

        let s = serde_json::to_string(&value).unwrap_or_default();
        let mut byte_cap = max_b;
        let out_val = loop {
            let preview = truncate_utf8_prefix(&s, byte_cap);
            let candidate = json!({
                "truncated": true,
                "truncated_preview": preview
            });
            if serde_json::to_vec(&candidate).map(|v| v.len()).unwrap_or(usize::MAX) <= max_b || byte_cap == 0 {
                break candidate;
            }
            byte_cap = byte_cap.saturating_sub(4);
        };
        self.output_bytes = serde_json::to_vec(&out_val).map(|v| v.len()).unwrap_or(0);
        out_val
    }

    pub fn snapshot(&self) -> BudgetConsumed {
        BudgetConsumed {
            wall_ms: self.started.elapsed().as_millis() as u64,
            native_calls: self.native_calls,
            retry_calls: self.retry_calls,
            bytes_read: self.bytes_read,
            graph_nodes: self.graph_nodes,
            graph_edges: self.graph_edges,
            output_bytes: self.output_bytes,
            truncated: self.truncated,
        }
    }
}

pub fn truncate_utf8_prefix(s: &str, max_bytes: usize) -> &str {
    if s.len() <= max_bytes {
        return s;
    }
    let mut end = max_bytes;
    while end > 0 && !s.is_char_boundary(end) {
        end -= 1;
    }
    &s[..end]
}
