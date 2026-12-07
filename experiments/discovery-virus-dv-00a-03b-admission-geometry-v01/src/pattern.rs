//! Restricted, documented pattern grammar and flat CSR compilation.
//!
//! Grammar (whitespace-separated items; total tokens <= 8):
//!
//! ```text
//! pattern  := item+
//! item     := literal | slot
//! literal  := one normalized token, no whitespace
//! slot     := "*"          exactly one token
//!           | "*{n}"       exactly n tokens, 1 <= n <= 6
//!           | "*{m..n}"    between m and n tokens, 1 <= m <= n <= 6
//! ```
//!
//! Every pattern has at least one literal. The anchor is the literal item with
//! the lowest document frequency in the pinned corpus (ties broken by token id,
//! then by earliest item position), so the CSR row for a rare anchor is short.
//!
//! The compiler is deliberately pointer-free: items are flat `Item` records,
//! the index is two flat `u32` arrays, and patterns are referenced by `u32`.

use std::collections::HashMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Item {
    Literal(u32),
    Slot { min: u8, max: u8 },
}

impl Item {
    pub fn is_slot(self) -> bool {
        matches!(self, Item::Slot { .. })
    }
}

#[derive(Clone, Debug)]
pub struct Pattern {
    pub id: u32,
    /// Frozen textual specification, used for the population manifest.
    pub spec: String,
    pub items: Vec<Item>,
    /// Item index of the chosen anchor literal.
    pub anchor_item: u8,
    pub anchor_token: u32,
    /// Population group: `rare`, `common`, `concentrated`, or `fixture`.
    pub group: &'static str,
    /// Family tag for fixture populations; `None` for benchmark inventories.
    pub family: Option<String>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Candidate {
    pub start_byte: u32,
    pub end_byte: u32,
    pub sentence_id: u32,
    pub pattern_id: u32,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct MatchStats {
    /// Token positions whose token id is an anchor with a non-empty CSR row.
    pub anchor_occurrences: u64,
    /// Pattern tests entered from anchor occurrences.
    pub triggered_checks: u64,
    /// Slot length alternatives attempted (each `len` in a slot's range).
    pub slot_alternatives: u64,
    /// Candidates produced before deduplication.
    pub raw_candidates: u64,
    /// Candidates after `(start, end, pattern)` deduplication.
    pub unique_candidates: u64,
    /// Distinct `(start, end)` spans after deduplication.
    pub unique_spans: u64,
    /// Candidates rejected for crossing a sentence boundary.
    pub sentence_rejected: u64,
    /// Tokens visited by the shared pass.
    pub tokens: u64,
    /// Sentence ranges materialized.
    pub sentences: u64,
}

pub struct PatternSet {
    pub patterns: Vec<Pattern>,
    /// CSR row starts, indexed by token id; length is `vocab_len + 1`.
    pub anchor_offsets: Vec<u32>,
    /// Pattern ids grouped by anchor, flat.
    pub anchor_patterns: Vec<u32>,
    pub vocab_len: u32,
}

impl PatternSet {
    pub fn compile(mut patterns: Vec<Pattern>, df: &HashMap<u32, u32>, vocab_len: u32) -> Self {
        // Anchor was chosen at construction time using the same df map; re-check
        // for determinism and fill CSR rows.
        for pattern in &mut patterns {
            pattern.anchor_item = choose_anchor(&pattern.items, df);
            pattern.anchor_token = match pattern.items[pattern.anchor_item as usize] {
                Item::Literal(id) => id,
                Item::Slot { .. } => unreachable!("anchor must be a literal"),
            };
        }
        patterns.sort_by_key(|p| (p.anchor_token, p.id));

        let mut counts = vec![0u32; vocab_len as usize + 1];
        for pattern in &patterns {
            let anchor = pattern.anchor_token as usize;
            if anchor < counts.len() {
                counts[anchor] += 1;
            }
        }
        let mut anchor_offsets = vec![0u32; counts.len() + 1];
        for i in 0..counts.len() {
            anchor_offsets[i + 1] = anchor_offsets[i] + counts[i];
        }
        let mut anchor_patterns = vec![0u32; patterns.len()];
        let mut cursor = anchor_offsets.clone();
        for pattern in &patterns {
            let anchor = pattern.anchor_token as usize;
            if anchor < counts.len() {
                anchor_patterns[cursor[anchor] as usize] = pattern.id;
                cursor[anchor] += 1;
            }
        }
        // Patterns are sorted by anchor, so `patterns[id]` is no longer valid;
        // build a lookup table and store patterns indexed by id.
        let mut by_id: Vec<Option<Pattern>> = (0..patterns.len()).map(|_| None).collect();
        for pattern in patterns {
            let id = pattern.id as usize;
            by_id[id] = Some(pattern);
        }
        let patterns = by_id
            .into_iter()
            .map(|p| p.expect("pattern ids must be dense and unique"))
            .collect();

        Self {
            patterns,
            anchor_offsets,
            anchor_patterns,
            vocab_len,
        }
    }

    pub fn len(&self) -> usize {
        self.patterns.len()
    }

    pub fn is_empty(&self) -> bool {
        self.patterns.is_empty()
    }

    pub fn row(&self, token: u32) -> &[u32] {
        let at = token as usize;
        if at + 1 >= self.anchor_offsets.len() {
            return &[];
        }
        let start = self.anchor_offsets[at] as usize;
        let end = self.anchor_offsets[at + 1] as usize;
        &self.anchor_patterns[start..end]
    }

    pub fn anchor_count(&self) -> usize {
        self.anchor_offsets
            .windows(2)
            .filter(|w| w[0] != w[1])
            .count()
    }

    /// Materialized size of the compiled representation, in bytes.
    pub fn compiled_bytes(&self) -> usize {
        self.patterns.len() * std::mem::size_of::<Pattern>()
            + self
                .patterns
                .iter()
                .map(|p| p.items.len() * 4)
                .sum::<usize>()
            + self.patterns.iter().map(|p| p.spec.len()).sum::<usize>()
            + self.anchor_offsets.len() * 4
            + self.anchor_patterns.len() * 4
    }
}

fn choose_anchor(items: &[Item], df: &HashMap<u32, u32>) -> u8 {
    let mut best: Option<(u32, u32, u8)> = None; // (df, token id, item index)
    for (index, item) in items.iter().enumerate() {
        if let Item::Literal(token) = *item {
            let freq = df.get(&token).copied().unwrap_or(0);
            let key = (freq, token, index as u8);
            best = Some(match best {
                None => key,
                Some(current) if key < current => key,
                Some(current) => current,
            });
        }
    }
    best.expect("a pattern must contain a literal anchor").2
}

/// Parse the restricted grammar. Returns a descriptive error rather than
/// guessing on unsupported input.
pub fn parse_spec(spec: &str) -> Result<Vec<Item>, String> {
    let mut items = Vec::new();
    let mut total = 0usize;
    let mut slots = 0usize;
    for raw in spec.split_whitespace() {
        if let Some(slot) = raw.strip_prefix('*') {
            slots += 1;
            if slots > 2 {
                return Err(format!("pattern has more than 2 slots: {spec}"));
            }
            let (min, max) = if slot.is_empty() {
                (1u8, 1u8)
            } else if let Some(body) = slot.strip_prefix('{').and_then(|s| s.strip_suffix('}')) {
                if let Some((a, b)) = body.split_once("..") {
                    let min = a
                        .parse::<u8>()
                        .map_err(|_| format!("bad slot min: {raw}"))?;
                    let max = b
                        .parse::<u8>()
                        .map_err(|_| format!("bad slot max: {raw}"))?;
                    (min, max)
                } else {
                    let n = body
                        .parse::<u8>()
                        .map_err(|_| format!("bad slot width: {raw}"))?;
                    (n, n)
                }
            } else {
                return Err(format!("unsupported slot syntax: {raw}"));
            };
            if min == 0 || max == 0 || min > max || max > 6 {
                return Err(format!("slot width out of range 1..=6: {raw}"));
            }
            items.push(Item::Slot { min, max });
            total += max as usize;
        } else {
            if raw.contains(|c: char| c.is_whitespace()) {
                return Err(format!("literal contains whitespace: {raw}"));
            }
            items.push(Item::Literal(0));
            total += 1;
        }
    }
    if !items.iter().any(|i| !i.is_slot()) {
        return Err(format!("pattern has no literal: {spec}"));
    }
    if total == 0 || total > 8 {
        return Err(format!("pattern token bound exceeded (max 8): {spec}"));
    }
    Ok(items)
}

/// Resolve literal text to token ids. The spec is stored in canonical form so
/// the manifest is reproducible.
pub fn build_pattern(
    id: u32,
    spec: &str,
    group: &'static str,
    family: Option<String>,
    token_id: &dyn Fn(&str) -> Option<u32>,
) -> Result<Pattern, String> {
    let raw_items = parse_spec(spec)?;
    let mut items = Vec::with_capacity(raw_items.len());
    let mut canonical = Vec::with_capacity(raw_items.len());
    for (item, raw) in raw_items.into_iter().zip(spec.split_whitespace()) {
        match item {
            Item::Literal(_) => {
                let normalized = crate::normalize::normalize(raw);
                let token = token_id(&normalized)
                    .ok_or_else(|| format!("literal not in vocabulary: {normalized}"))?;
                items.push(Item::Literal(token));
                canonical.push(normalized);
            }
            slot => {
                items.push(slot);
                canonical.push(raw.to_string());
            }
        }
    }
    Ok(Pattern {
        id,
        spec: canonical.join(" "),
        items,
        anchor_item: 0,
        anchor_token: 0,
        group,
        family,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn slot_ranges_are_bounded() {
        assert!(parse_spec("*{7} x").is_err());
        assert!(parse_spec("*{0} x").is_err());
        assert!(parse_spec("* x").is_ok());
        assert!(parse_spec("*{2..4} x").is_ok());
        assert!(parse_spec("x y z").is_ok());
    }

    #[test]
    fn requires_a_literal() {
        assert!(parse_spec("*{1..2}").is_err());
    }

    #[test]
    fn token_bound_is_enforced() {
        assert!(parse_spec("a *{6} b *{6} c").is_err());
        assert!(parse_spec("a b c d e f g h").is_ok());
    }
}
