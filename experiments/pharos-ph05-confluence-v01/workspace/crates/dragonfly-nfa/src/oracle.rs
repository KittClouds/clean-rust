//! Independent reference oracle (test only).
//!
//! The oracle enumerates every derivation of each rule by direct interpretation
//! of the pattern tree over the token sequence. It shares no code with the
//! compiler, the active-configuration executor, the epsilon closure, the merge
//! rule or the packed program. Its only shared vocabulary is the public pattern
//! and token types.

use crate::input::{Region, Token};
use crate::pattern::{Boundary, Pattern, Rule};
use std::collections::BTreeSet;

/// Token span per capture identifier: `(token_start, token_end)`.
type Spans = [Option<(u32, u32)>; 8];

/// A complete recognition tuple, with byte intervals and capture spans.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub(crate) struct Tuple {
    pub(crate) rule: u32,
    pub(crate) region: u32,
    pub(crate) token_start: u32,
    pub(crate) token_end: u32,
    pub(crate) byte_start: u32,
    pub(crate) byte_end: u32,
    /// `(token_start, token_end, byte_start, byte_end)` per capture slot.
    pub(crate) captures: Vec<Option<(u32, u32, u32, u32)>>,
}

struct Interp<'a> {
    tokens: &'a [Token],
    region: Region,
}

impl Interp<'_> {
    /// Every `(end, spans)` reachable by matching `pattern` at `pos`.
    fn derive(&self, pattern: &Pattern, pos: u32, spans: &Spans) -> BTreeSet<(u32, Spans)> {
        let mut out = BTreeSet::new();
        let inside = pos < self.region.end;
        match pattern {
            Pattern::Literal(id) => {
                if inside && self.tokens[pos as usize].id == *id {
                    out.insert((pos + 1, *spans));
                }
            }
            Pattern::Class(class) => {
                if inside && (self.tokens[pos as usize].classes >> class.0) & 1 == 1 {
                    out.insert((pos + 1, *spans));
                }
            }
            Pattern::Any => {
                if inside {
                    out.insert((pos + 1, *spans));
                }
            }
            Pattern::Seq(items) => {
                let mut states: BTreeSet<(u32, Spans)> = BTreeSet::from([(pos, *spans)]);
                for item in items {
                    let mut next = BTreeSet::new();
                    for (at, current) in &states {
                        next.extend(self.derive(item, *at, current));
                    }
                    states = next;
                }
                out = states;
            }
            Pattern::Alt(branches) => {
                for branch in branches {
                    out.extend(self.derive(branch, pos, spans));
                }
            }
            Pattern::Optional(body) => {
                out.insert((pos, *spans));
                out.extend(self.derive(body, pos, spans));
            }
            Pattern::Repeat { body, min, max } => {
                out = self.repeat(body, *min, *max, pos, spans);
            }
            Pattern::Gap { min, max } => {
                let any = Pattern::Any;
                out = self.repeat(&any, *min, *max, pos, spans);
            }
            Pattern::Capture { id, body } => {
                for (end, inner) in self.derive(body, pos, spans) {
                    let mut captured = inner;
                    captured[usize::from(id.0)] = Some((pos, end));
                    out.insert((end, captured));
                }
            }
            Pattern::Boundary(boundary) => {
                let holds = match boundary {
                    Boundary::RegionStart => pos == self.region.first,
                    Boundary::RegionEnd => pos == self.region.end,
                };
                if holds {
                    out.insert((pos, *spans));
                }
            }
        }
        out
    }

    /// Between `min` and `max` consecutive occurrences of `body`, by layers.
    fn repeat(
        &self,
        body: &Pattern,
        min: u32,
        max: u32,
        pos: u32,
        spans: &Spans,
    ) -> BTreeSet<(u32, Spans)> {
        let mut out = BTreeSet::new();
        let mut layer: BTreeSet<(u32, Spans)> = BTreeSet::from([(pos, *spans)]);
        for count in 0..=max {
            if count >= min {
                out.extend(layer.iter().cloned());
            }
            if count == max || layer.is_empty() {
                break;
            }
            let mut next = BTreeSet::new();
            for (at, current) in &layer {
                next.extend(self.derive(body, *at, current));
            }
            layer = next;
        }
        out
    }
}

/// Number of capture slots a pattern uses: highest identifier plus one.
fn slot_count(pattern: &Pattern) -> usize {
    match pattern {
        Pattern::Capture { id, body } => (usize::from(id.0) + 1).max(slot_count(body)),
        Pattern::Seq(items) | Pattern::Alt(items) => {
            items.iter().map(slot_count).max().unwrap_or(0)
        }
        Pattern::Optional(body) => slot_count(body),
        Pattern::Repeat { body, .. } => slot_count(body),
        Pattern::Literal(_)
        | Pattern::Class(_)
        | Pattern::Any
        | Pattern::Gap { .. }
        | Pattern::Boundary(_) => 0,
    }
}

/// Byte interval of a capture: the token span, or a zero-width point when empty.
fn capture_bytes(tokens: &[Token], start: u32, end: u32, region_end: u32) -> (u32, u32) {
    if start < end {
        (tokens[start as usize].start, tokens[(end - 1) as usize].end)
    } else if start < region_end {
        (tokens[start as usize].start, tokens[start as usize].start)
    } else {
        (
            tokens[(start - 1) as usize].end,
            tokens[(start - 1) as usize].end,
        )
    }
}

/// Every complete recognition tuple, enumerated independently of the engine.
pub(crate) fn enumerate(rules: &[Rule], tokens: &[Token], regions: &[Region]) -> BTreeSet<Tuple> {
    let mut out = BTreeSet::new();
    for (region_index, region) in regions.iter().enumerate() {
        let interp = Interp {
            tokens,
            region: *region,
        };
        for rule in rules {
            let slots = slot_count(&rule.pattern);
            for pos in region.first..region.end {
                for (end, spans) in interp.derive(&rule.pattern, pos, &[None; 8]) {
                    if end == pos {
                        // Empty derivations are not matches; nullable rules are refused at compile time.
                        continue;
                    }
                    let captures = (0..slots)
                        .map(|slot| {
                            spans[slot].map(|(start, stop)| {
                                let (byte_start, byte_end) =
                                    capture_bytes(tokens, start, stop, region.end);
                                (start, stop, byte_start, byte_end)
                            })
                        })
                        .collect();
                    out.insert(Tuple {
                        rule: rule.id.0,
                        region: region_index as u32,
                        token_start: pos,
                        token_end: end,
                        byte_start: tokens[pos as usize].start,
                        byte_end: tokens[(end - 1) as usize].end,
                        captures,
                    });
                }
            }
        }
    }
    out
}
