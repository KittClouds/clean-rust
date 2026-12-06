//! Packed recognition treatments for DA-03.
//!
//! - **R1** (`Dense::None`): states are renumbered in breadth-first order and stored as parallel
//!   arrays with one flat, sorted edge table (compressed sparse rows).
//! - **R2** (`Dense::Depth`): R1 plus fully resolved 256-entry transition rows for the
//!   breadth-first prefix of states whose depth is at most `max_depth` (truncated to `cap_states`).
//!
//! Breadth-first numbering is non-decreasing in depth, so a state's failure target (strictly
//! shallower) always has a smaller identifier, and any depth-bounded set of states is a prefix of
//! the identifier space. A dense row for state `s` is built from the row of `fail(s)`, which is
//! also dense. A transition from a dense state is therefore a single table read, and the failure
//! walk ends at the first dense state it reaches.
//!
//! Both treatments implement the kernel semantics: overlapping delivery in contract order, and
//! leftmost-longest non-overlapping arbitration with a ring of `max_pattern_len + 1` slots.
//! Budget and cancellation are not implemented here. They are inherited from the R0 kernel and
//! must be ported before any treatment is promoted to production.

use std::mem::size_of;

pub const NONE: u32 = u32::MAX;
const ROOT: u32 = 0;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Match {
    pub start: u32,
    pub end: u32,
    pub id: u32,
}

#[derive(Clone, Copy, Debug)]
struct Slot {
    start: u32,
    end: u32,
    id: u32,
}

const EMPTY: Slot = Slot {
    start: NONE,
    end: NONE,
    id: NONE,
};

/// Reusable arbitration storage. Allocates only when the pattern length first requires it.
#[derive(Default, Debug)]
pub struct Scratch {
    slots: Vec<Slot>,
}

/// Dense-prefix policy.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Dense {
    /// No dense rows: treatment R1.
    None,
    /// Dense rows for states of depth at most `max_depth`, at most `cap_states` rows: R2.
    Depth { max_depth: u16, cap_states: usize },
}

#[derive(Debug)]
pub struct Packed {
    depth: Vec<u16>,
    fail: Vec<u32>,
    dict: Vec<u32>,
    term: Vec<u32>,
    edge_start: Vec<u32>,
    edge_label: Vec<u8>,
    edge_target: Vec<u32>,
    dense: Vec<u32>,
    dense_states: u32,
    max_len: u32,
}

struct TrieNode {
    edges: Vec<(u8, u32)>,
    term: u32,
    depth: u16,
}

fn goto_trie(nodes: &[TrieNode], s: u32, c: u8) -> Option<u32> {
    let edges = &nodes[s as usize].edges;
    edges
        .binary_search_by_key(&c, |e| e.0)
        .ok()
        .map(|i| edges[i].1)
}

/// Builds a packed treatment from `(bytes, identifier)` pairs. The inventory is validated here.
pub fn build(patterns: &[(&[u8], u32)], dense: Dense) -> Result<Packed, String> {
    let mut nodes = vec![TrieNode {
        edges: Vec::new(),
        term: NONE,
        depth: 0,
    }];
    for (index, &(bytes, id)) in patterns.iter().enumerate() {
        if bytes.is_empty() {
            return Err(format!("empty pattern at {index}"));
        }
        if bytes.len() > 256 {
            return Err(format!("pattern {index} longer than 256 bytes"));
        }
        if id == NONE {
            return Err(format!("reserved identifier at {index}"));
        }
        let mut cur = 0usize;
        for &c in bytes {
            match nodes[cur].edges.binary_search_by_key(&c, |e| e.0) {
                Ok(i) => cur = nodes[cur].edges[i].1 as usize,
                Err(i) => {
                    let depth = nodes[cur].depth + 1;
                    nodes.push(TrieNode {
                        edges: Vec::new(),
                        term: NONE,
                        depth,
                    });
                    let t = nodes.len() - 1;
                    nodes[cur].edges.insert(i, (c, t as u32));
                    cur = t;
                }
            }
        }
        if nodes[cur].term != NONE {
            return Err(format!("duplicate pattern at {index}"));
        }
        nodes[cur].term = id;
    }

    let n = nodes.len();
    // Breadth-first order over the trie. New identifiers are positions in this order.
    let mut order: Vec<usize> = Vec::with_capacity(n);
    order.push(0);
    let mut head = 0;
    while head < order.len() {
        let u = order[head];
        head += 1;
        for &(_, v) in &nodes[u].edges {
            order.push(v as usize);
        }
    }
    let mut new_id = vec![0u32; n];
    for (k, &u) in order.iter().enumerate() {
        new_id[u] = k as u32;
    }

    // Failure and dictionary links, computed in breadth-first order over the trie identifiers.
    let mut fail_old = vec![0u32; n];
    let mut dict_old = vec![NONE; n];
    for &u in &order {
        for &(c, v) in &nodes[u].edges {
            let v = v as usize;
            let f: u32 = if u == 0 {
                0
            } else {
                let mut cand = fail_old[u];
                loop {
                    if let Some(t) = goto_trie(&nodes, cand, c) {
                        break t;
                    }
                    if cand == 0 {
                        break 0;
                    }
                    cand = fail_old[cand as usize];
                }
            };
            fail_old[v] = f;
            dict_old[v] = if nodes[f as usize].term != NONE {
                f
            } else {
                dict_old[f as usize]
            };
        }
    }

    let total_edges: usize = nodes.iter().map(|x| x.edges.len()).sum();
    let mut depth = Vec::with_capacity(n);
    let mut fail = Vec::with_capacity(n);
    let mut dict = Vec::with_capacity(n);
    let mut term = Vec::with_capacity(n);
    let mut edge_start = Vec::with_capacity(n + 1);
    let mut edge_label = Vec::with_capacity(total_edges);
    let mut edge_target = Vec::with_capacity(total_edges);
    for &u in &order {
        depth.push(nodes[u].depth);
        fail.push(new_id[fail_old[u] as usize]);
        dict.push(if dict_old[u] == NONE {
            NONE
        } else {
            new_id[dict_old[u] as usize]
        });
        term.push(nodes[u].term);
        edge_start.push(edge_label.len() as u32);
        for &(c, v) in &nodes[u].edges {
            edge_label.push(c);
            edge_target.push(new_id[v as usize]);
        }
    }
    edge_start.push(edge_label.len() as u32);
    drop(nodes);

    let max_len = patterns.iter().map(|p| p.0.len()).max().unwrap_or(0) as u32;
    let mut p = Packed {
        depth,
        fail,
        dict,
        term,
        edge_start,
        edge_label,
        edge_target,
        dense: Vec::new(),
        dense_states: 0,
        max_len,
    };

    let want = match dense {
        Dense::None => 0,
        Dense::Depth {
            max_depth,
            cap_states,
        } => p
            .depth
            .iter()
            .take_while(|&&d| d <= max_depth)
            .count()
            .min(cap_states),
    };
    if want > 0 {
        let mut table = vec![ROOT; want * 256];
        for s in 0..want {
            for c in 0..256usize {
                let v = match p.goto(s as u32, c as u8) {
                    Some(t) => t,
                    None if s == 0 => ROOT,
                    // Dense states are a breadth-first prefix, and fail(s) is shallower, so its
                    // row is already filled. See the module comment.
                    None => table[p.fail[s] as usize * 256 + c],
                };
                table[s * 256 + c] = v;
            }
        }
        p.dense = table;
        p.dense_states = want as u32;
    }
    Ok(p)
}

/// Statistics for the retained representation.
#[derive(Clone, Copy, Debug)]
pub struct Footprint {
    pub states: usize,
    pub transitions: usize,
    pub outputs: usize,
    pub dense_states: usize,
    pub max_len: usize,
    pub retained_bytes: usize,
}

/// Structural geometry of the automaton (directive section 31).
#[derive(Clone, Debug)]
pub struct Geometry {
    pub states: usize,
    pub edges: usize,
    pub outputs: usize,
    pub max_depth: usize,
    pub root_degree: usize,
    pub depth_histogram: Vec<usize>,
    /// Out-degree buckets: 0, 1, 2, 3-4, 5-8, 9-16, 17 or more.
    pub degree_buckets: [usize; 7],
    /// Mean of depth(s) - depth(fail(s)) over non-root states.
    pub mean_fail_gap: f64,
    /// Longest output chain (count of terminal proper suffixes) over all states.
    pub max_output_chain: usize,
    /// Mean output chain length over all states.
    pub mean_output_chain: f64,
}

/// Visitation profile of one scan (directive section 31, hot-state concentration).
#[derive(Clone, Debug)]
pub struct VisitProfile {
    pub bytes: usize,
    pub distinct_states: usize,
    pub root_share: f64,
    pub depth_le2_share: f64,
    pub top_1pct_share: f64,
    pub top_10pct_share: f64,
}

fn degree_bucket(deg: usize) -> usize {
    match deg {
        0 => 0,
        1 => 1,
        2 => 2,
        3..=4 => 3,
        5..=8 => 4,
        9..=16 => 5,
        _ => 6,
    }
}

impl Packed {
    /// Number of dense rows (zero for R1).
    pub fn dense_states(&self) -> usize {
        self.dense_states as usize
    }

    /// Retained-capacity accounting: the sum of owned vector capacities and the struct itself.
    pub fn retained_bytes(&self) -> usize {
        size_of::<Self>()
            + self.depth.capacity() * size_of::<u16>()
            + self.fail.capacity() * size_of::<u32>()
            + self.dict.capacity() * size_of::<u32>()
            + self.term.capacity() * size_of::<u32>()
            + self.edge_start.capacity() * size_of::<u32>()
            + self.edge_label.capacity() * size_of::<u8>()
            + self.edge_target.capacity() * size_of::<u32>()
            + self.dense.capacity() * size_of::<u32>()
    }

    pub fn footprint(&self) -> Footprint {
        Footprint {
            states: self.depth.len(),
            transitions: self.edge_label.len(),
            outputs: self.term.iter().filter(|&&t| t != NONE).count(),
            dense_states: self.dense_states as usize,
            max_len: self.max_len as usize,
            retained_bytes: self.retained_bytes(),
        }
    }

    #[inline]
    fn goto(&self, s: u32, c: u8) -> Option<u32> {
        let a = self.edge_start[s as usize] as usize;
        let b = self.edge_start[s as usize + 1] as usize;
        self.edge_label[a..b]
            .binary_search(&c)
            .ok()
            .map(|i| self.edge_target[a + i])
    }

    /// One transition with failure resolution. Returns the state after reading `c`.
    #[inline]
    fn step(&self, mut s: u32, c: u8) -> u32 {
        loop {
            if s < self.dense_states {
                return self.dense[s as usize * 256 + c as usize];
            }
            if let Some(t) = self.goto(s, c) {
                return t;
            }
            if s == ROOT {
                return ROOT;
            }
            s = self.fail[s as usize];
        }
    }

    /// Every occurrence, overlapping, in contract order (end ascending, then length descending).
    pub fn overlapping<F: FnMut(Match)>(&self, text: &[u8], mut on: F) {
        let mut s = ROOT;
        let mut end: u32 = 0;
        for &c in text {
            s = self.step(s, c);
            end += 1;
            let mut node = s;
            while node != NONE {
                let n = node as usize;
                let id = self.term[n];
                if id != NONE {
                    on(Match {
                        start: end - self.depth[n] as u32,
                        end,
                        id,
                    });
                }
                node = self.dict[n];
            }
        }
    }

    /// Leftmost-longest, non-overlapping recognition. Returns the number of matches delivered.
    pub fn leftmost_longest<F: FnMut(Match)>(
        &self,
        text: &[u8],
        scratch: &mut Scratch,
        mut on: F,
    ) -> u64 {
        let l = self.max_len;
        if l == 0 {
            return 0;
        }
        let w = l as usize + 1;
        if scratch.slots.len() < w {
            scratch.slots.resize(w, EMPTY);
        }
        for slot in &mut scratch.slots[..w] {
            *slot = EMPTY;
        }
        let mut arb = Arbiter {
            slots: &mut scratch.slots[..w],
            w,
            l,
            pending: None,
            resume: 0,
            count: 0,
        };
        let mut s = ROOT;
        let mut end: u32 = 0;
        for &c in text {
            s = self.step(s, c);
            end += 1;
            let mut node = s;
            while node != NONE {
                let n = node as usize;
                let id = self.term[n];
                if id != NONE {
                    arb.record(end - self.depth[n] as u32, end, id);
                }
                node = self.dict[n];
            }
            arb.drain(end, false, &mut on);
        }
        arb.drain(end, true, &mut on);
        arb.count
    }

    /// Structural geometry. Computed once per automaton.
    pub fn geometry(&self) -> Geometry {
        let n = self.depth.len();
        let mut depth_histogram = vec![0usize; self.max_len as usize + 1];
        let mut degree_buckets = [0usize; 7];
        let mut gap_sum = 0f64;
        let mut chain = vec![0usize; n];
        let mut max_chain = 0usize;
        let mut chain_sum = 0f64;
        for s in 0..n {
            let d = self.depth[s] as usize;
            depth_histogram[d] += 1;
            let deg = (self.edge_start[s + 1] - self.edge_start[s]) as usize;
            degree_buckets[degree_bucket(deg)] += 1;
            if s != 0 {
                gap_sum += (d - self.depth[self.fail[s] as usize] as usize) as f64;
            }
            // Output links point to shallower states, so their chain lengths are already known.
            let dct = self.dict[s];
            chain[s] = if dct == NONE {
                0
            } else {
                1 + chain[dct as usize]
            };
            max_chain = max_chain.max(chain[s]);
            chain_sum += chain[s] as f64;
        }
        let root_degree = (self.edge_start[1] - self.edge_start[0]) as usize;
        Geometry {
            states: n,
            edges: self.edge_label.len(),
            outputs: self.term.iter().filter(|&&t| t != NONE).count(),
            max_depth: depth_histogram.iter().rposition(|&c| c > 0).unwrap_or(0),
            root_degree,
            depth_histogram,
            degree_buckets,
            mean_fail_gap: if n > 1 { gap_sum / (n - 1) as f64 } else { 0.0 },
            max_output_chain: max_chain,
            mean_output_chain: chain_sum / n.max(1) as f64,
        }
    }

    /// Visitation profile of a scan of `text`.
    pub fn visit_profile(&self, text: &[u8]) -> VisitProfile {
        let n = self.depth.len();
        let mut counts = vec![0u64; n];
        let mut s = ROOT;
        for &c in text {
            s = self.step(s, c);
            counts[s as usize] += 1;
        }
        let total = text.len().max(1) as f64;
        let distinct_states = counts.iter().filter(|&&c| c > 0).count();
        let mut sorted = counts.clone();
        sorted.sort_unstable_by(|a, b| b.cmp(a));
        let top = |fraction: f64| {
            let k = ((n as f64) * fraction).ceil().max(1.0) as usize;
            sorted[..k.min(n)].iter().sum::<u64>() as f64 / total
        };
        let depth_le2: u64 = counts
            .iter()
            .enumerate()
            .filter(|(i, _)| self.depth[*i] <= 2)
            .map(|(_, c)| *c)
            .sum();
        VisitProfile {
            bytes: text.len(),
            distinct_states,
            root_share: counts[0] as f64 / total,
            depth_le2_share: depth_le2 as f64 / total,
            top_1pct_share: top(0.01),
            top_10pct_share: top(0.10),
        }
    }
}

/// Bounded leftmost-longest arbitration over a ring of `max_pattern_len + 1` candidate slots.
///
/// A candidate at start `s` is final once `s + l <= end`, because no later occurrence can then
/// start at or before `s`. Occurrences starting before the resume point overlap a delivered match
/// and are discarded. Every pending candidate lies in `[end - l + 1, end]` when a drain completes,
/// so the window of `l + 1` slots never aliases two live candidates.
struct Arbiter<'a> {
    slots: &'a mut [Slot],
    w: usize,
    l: u32,
    pending: Option<u32>,
    resume: u32,
    count: u64,
}

impl Arbiter<'_> {
    #[inline]
    fn record(&mut self, start: u32, end: u32, id: u32) {
        if start < self.resume {
            return;
        }
        let i = start as usize % self.w;
        self.slots[i] = Slot { start, end, id };
        self.pending = Some(match self.pending {
            Some(p) => p.min(start),
            None => start,
        });
    }

    fn drain<F: FnMut(Match)>(&mut self, end: u32, forced: bool, on: &mut F) {
        while let Some(start) = self.pending {
            if !forced && start + self.l > end {
                break;
            }
            let i = start as usize % self.w;
            let slot = self.slots[i];
            self.slots[i].start = NONE;
            self.resume = slot.end;
            self.count += 1;
            on(Match {
                start,
                end: slot.end,
                id: slot.id,
            });
            let from = self.resume.max(end.saturating_sub(self.l));
            self.pending = (from..=end).find(|&x| self.slots[x as usize % self.w].start == x);
        }
    }
}
