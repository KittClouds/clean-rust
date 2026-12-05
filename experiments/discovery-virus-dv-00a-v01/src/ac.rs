//! Dependency-free Aho-Corasick automaton with leftmost-longest selection.
//!
//! The R05 Alex reference uses the `aho-corasick` crate with
//! `MatchKind::LeftmostLongest`. This module reproduces that *matching
//! semantics* without the crate: a byte-class-compressed goto table, BFS
//! failure links and per-state outputs merged from failure ancestors.
//!
//! Byte classes are a conservative partition: every byte that occurs in any
//! pattern gets its own class; every other byte shares one class. Two bytes in
//! the same class therefore have identical transitions at every node, so the
//! compressed table is exact, not approximate. This keeps the compiled
//! automaton pointer-free and small.

/// One raw occurrence, before leftmost-longest selection.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RawMatch {
    pub start: u32,
    pub end: u32,
    pub pattern: u32,
}

pub struct AhoCorasick {
    /// `goto[node * classes + class]` is the next node, or 0 for "none"
    /// (root is node 0; no edge points back to the root).
    goto: Vec<u32>,
    fail: Vec<u32>,
    /// Pattern indices ending at this node, including failure-merged outputs.
    output: Vec<Vec<u32>>,
    pattern_lens: Vec<u32>,
    max_pattern_len: u32,
    /// 256-entry byte -> class map, and one representative byte per class.
    class_of: [u8; 256],
    byte_of_class: Vec<u8>,
    classes: usize,
}

impl AhoCorasick {
    pub fn build(patterns: &[String]) -> Self {
        // Conservative byte classes.
        let mut used = [false; 256];
        for pattern in patterns {
            for &b in pattern.as_bytes() {
                used[b as usize] = true;
            }
        }
        let mut class_of = [0u8; 256];
        let mut byte_of_class = Vec::with_capacity(64);
        for b in 0..256usize {
            if used[b] {
                class_of[b] = byte_of_class.len() as u8;
                byte_of_class.push(b as u8);
            }
        }
        // All remaining bytes share the final class.
        let other_class = byte_of_class.len() as u8;
        byte_of_class.push(0);
        for b in 0..256usize {
            if !used[b] {
                class_of[b] = other_class;
            }
        }
        let classes = byte_of_class.len();
        let stride = classes;

        let mut goto: Vec<u32> = vec![0; stride];
        let mut output: Vec<Vec<u32>> = vec![Vec::new()];
        let mut pattern_lens = Vec::with_capacity(patterns.len());
        for (index, pattern) in patterns.iter().enumerate() {
            let bytes = pattern.as_bytes();
            if bytes.is_empty() {
                pattern_lens.push(0);
                continue;
            }
            let mut node = 0usize;
            for &b in bytes {
                let slot = node * stride + class_of[b as usize] as usize;
                let next = goto[slot];
                if next == 0 {
                    let created = output.len() as u32;
                    goto.extend(std::iter::repeat_n(0u32, stride));
                    output.push(Vec::new());
                    goto[slot] = created;
                    node = created as usize;
                } else {
                    node = next as usize;
                }
            }
            output[node].push(index as u32);
            pattern_lens.push(bytes.len() as u32);
        }

        // BFS failure links. The root's children fail to the root.
        let mut fail = vec![0u32; output.len()];
        let mut queue = std::collections::VecDeque::new();
        for class in 0..classes {
            let child = goto[class];
            if child != 0 {
                fail[child as usize] = 0;
                queue.push_back(child);
            }
        }
        while let Some(node) = queue.pop_front() {
            let node_usize = node as usize;
            // Failure ancestors have smaller depth and were processed already.
            let inherited = output[fail[node_usize] as usize].clone();
            output[node_usize].extend(inherited);
            for class in 0..classes {
                let child = goto[node_usize * stride + class];
                if child == 0 {
                    continue;
                }
                let mut f = fail[node_usize];
                while f != 0 && goto[f as usize * stride + class] == 0 {
                    f = fail[f as usize];
                }
                let target = goto[f as usize * stride + class];
                fail[child as usize] = if target != 0 && target != child {
                    target
                } else {
                    0
                };
                queue.push_back(child);
            }
        }

        let max_pattern_len = pattern_lens.iter().copied().max().unwrap_or(0);
        Self {
            goto,
            fail,
            output,
            pattern_lens,
            max_pattern_len,
            class_of,
            byte_of_class,
            classes,
        }
    }

    pub fn pattern_len(&self, index: u32) -> u32 {
        self.pattern_lens[index as usize]
    }

    pub fn max_pattern_len(&self) -> u32 {
        self.max_pattern_len
    }

    pub fn node_count(&self) -> usize {
        self.output.len()
    }

    pub fn class_count(&self) -> usize {
        self.classes
    }

    /// All occurrences in the haystack, in end-position order. Matches may
    /// overlap and share end positions.
    pub fn find_all(&self, haystack: &[u8]) -> Vec<RawMatch> {
        let mut matches = Vec::new();
        let mut state = 0usize;
        let stride = self.classes;
        for (at, &b) in haystack.iter().enumerate() {
            let class = self.class_of[b as usize] as usize;
            loop {
                let next = self.goto[state * stride + class];
                if next != 0 {
                    state = next as usize;
                    break;
                }
                if state == 0 {
                    break;
                }
                state = self.fail[state] as usize;
            }
            for &pattern in &self.output[state] {
                let len = self.pattern_lens[pattern as usize];
                let end = (at + 1) as u32;
                if len > 0 && len <= end {
                    matches.push(RawMatch {
                        start: end - len,
                        end,
                        pattern,
                    });
                }
            }
        }
        matches
    }

    /// Class representative bytes, exposed only for diagnostics.
    pub fn class_representatives(&self) -> &[u8] {
        &self.byte_of_class
    }
}

/// Greedy leftmost-longest, non-overlapping selection.
///
/// Aho-Corasick's `LeftmostLongest` reports the match beginning at the earliest
/// position, and the longest match at that position, then resumes after it.
/// Sorting by `(start asc, end desc)` and skipping overlaps is equivalent.
pub fn select_leftmost_longest(mut matches: Vec<RawMatch>) -> Vec<RawMatch> {
    matches.sort_unstable_by(|a, b| a.start.cmp(&b.start).then(b.end.cmp(&a.end)));
    let mut selected = Vec::with_capacity(matches.len().min(4096));
    let mut cursor = 0u32;
    for m in matches {
        if m.start >= cursor {
            cursor = m.end;
            selected.push(m);
        }
    }
    selected
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pats(items: &[&str]) -> Vec<String> {
        items.iter().map(|s| (*s).to_string()).collect()
    }

    #[test]
    fn finds_all_overlaps() {
        let ac = AhoCorasick::build(&pats(&["ab", "bc", "abc"]));
        let hits = ac.find_all(b"xabcx");
        assert_eq!(hits.len(), 3);
    }

    #[test]
    fn leftmost_longest_prefers_earliest_then_longest() {
        let ac = AhoCorasick::build(&pats(&["b", "abc"]));
        let selected = select_leftmost_longest(ac.find_all(b"abc"));
        assert_eq!(selected.len(), 1);
        assert_eq!((selected[0].start, selected[0].end), (0, 3));

        let ac = AhoCorasick::build(&pats(&["ab", "bc"]));
        let selected = select_leftmost_longest(ac.find_all(b"abc"));
        assert_eq!(selected.len(), 1);
        assert_eq!((selected[0].start, selected[0].end), (0, 2));
    }

    #[test]
    fn non_overlapping_iteration_keeps_both_len_occurrences() {
        // "len" occurs inside "challenge" and as a standalone word. Alex
        // selects both, then rejects the inside one at the boundary filter;
        // selection itself must not drop it.
        let ac = AhoCorasick::build(&pats(&["len"]));
        let selected = select_leftmost_longest(ac.find_all(b"challenge len replied"));
        assert_eq!(selected.len(), 2);
        assert_eq!(selected[0].start, 4);
        assert_eq!(selected[1].start, 10);
    }

    #[test]
    fn byte_classes_cover_every_byte_exactly_once() {
        let ac = AhoCorasick::build(&pats(&["abc", "xyz"]));
        assert!(ac.class_count() <= 256);
        // Every byte must map to a class, and each class must have a
        // representative byte; transitions are indexed by the representative.
        for b in 0..=255u8 {
            let class = ac.class_of[b as usize] as usize;
            assert!(class < ac.class_count());
        }
        assert_eq!(ac.class_representatives().len(), ac.class_count());
    }
}
