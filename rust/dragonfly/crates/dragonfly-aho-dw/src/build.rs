//! Construction: validation, a temporary trie, failure and head links, deterministic XOR placement,
//! and packing into slots. The temporary trie is dropped before the automaton is returned.
//!
//! Placement (contract DW-00 section 5):
//! - Block 0 is reserved. Slot 0 is the root. Children are never placed in block 0.
//! - A state with children `L` takes a base `b = block * 256 + low` such that `b` is unused as a base and every
//!   slot `b ^ c` (for `c` in `L`) is free. The admissible lows of a block are computed as a 256-bit set:
//!   the complement of the used bases and of the XOR-permuted occupancy of every child byte.
//! - Probing is bounded: at most `OPEN_PROBES` open blocks are examined from a rotating cursor per placement,
//!   and a new block is opened when none admits the state.
//! - Breadth-first processing places children of each state when the state is processed.

use crate::fault;
use crate::{
    pack, Automaton, BuildError, Limits, Pattern, BLOCK_SLOTS, DENSE_DEPTH, MAX_BLOCKS,
    MAX_PATTERN_BYTES, MAX_STATES, NONE, ROOT, ROOT_CHECK, SLOT_LIMIT, START, VACANT_WORD,
};

/// Open blocks examined per placement before a new block is opened.
const OPEN_PROBES: usize = 16;

/// Temporary trie node. Discarded after packing.
struct Node {
    /// Child edges sorted by byte.
    edges: Vec<(u8, u32)>,
    /// Pattern index when this node is terminal, else `NONE`.
    term: u32,
    depth: u16,
    /// Byte on the edge into this node (meaningless for the root).
    label: u8,
}

fn goto(nodes: &[Node], state: u32, byte: u8) -> Option<u32> {
    let edges = &nodes[state as usize].edges;
    edges
        .binary_search_by_key(&byte, |edge| edge.0)
        .ok()
        .map(|index| edges[index].1)
}

/// XOR-permutes a 256-bit set: bit `x` of the result is bit `x ^ c` of the input.
#[inline]
pub(crate) fn xor_permute(mut words: [u64; 4], c: u8) -> [u64; 4] {
    const MASKS: [u64; 6] = [
        0x5555_5555_5555_5555,
        0x3333_3333_3333_3333,
        0x0F0F_0F0F_0F0F_0F0F,
        0x00FF_00FF_00FF_00FF,
        0x0000_FFFF_0000_FFFF,
        0x0000_0000_FFFF_FFFF,
    ];
    let c = usize::from(c);
    for (j, mask) in MASKS.iter().enumerate() {
        if (c >> j) & 1 == 1 {
            let shift = 1u32 << j;
            for word in words.iter_mut() {
                *word = ((*word & mask) << shift) | ((*word >> shift) & mask);
            }
        }
    }
    // Bits 6 and 7 of a low select the word of the 256-bit set.
    if (c >> 6) & 1 == 1 {
        words.swap(0, 1);
        words.swap(2, 3);
    }
    if (c >> 7) & 1 == 1 {
        words.swap(0, 2);
        words.swap(1, 3);
    }
    words
}

/// Placement state for open blocks. Block 0 is never open.
pub(crate) struct Placer {
    /// Occupied slot bits per block (4 words of 64 bits). Block 0 is fully occupied.
    occ: Vec<[u64; 4]>,
    /// Used base bits per block: bit `low` is set when base `block * 256 + low` is taken.
    bused: Vec<[u64; 4]>,
    /// Free slots per block.
    free: Vec<u16>,
    /// Blocks with at least one free slot, excluding block 0.
    open: Vec<usize>,
    /// Rotating position in `open` where the next search starts.
    cursor: usize,
    max_blocks: usize,
}

impl Placer {
    pub(crate) fn new(max_blocks: usize) -> Self {
        Placer {
            occ: vec![[u64::MAX; 4]],
            bused: vec![[0; 4]],
            free: vec![0],
            open: Vec::new(),
            cursor: 0,
            max_blocks,
        }
    }

    fn open_block(&mut self) -> Result<usize, BuildError> {
        let blocks = self.occ.len() + 1;
        if blocks > self.max_blocks {
            return Err(BuildError::PackingExhausted {
                blocks,
                max_blocks: self.max_blocks,
            });
        }
        self.occ.push([0; 4]);
        self.bused.push([0; 4]);
        self.free.push(BLOCK_SLOTS as u16);
        let block = self.occ.len() - 1;
        self.open.push(block);
        Ok(block)
    }

    /// Marks a base and the slots of its children as taken.
    fn commit(&mut self, base: u32, labels: &[u8], fault: u8) {
        let base = base as usize;
        let (block, low) = (base / BLOCK_SLOTS, base % BLOCK_SLOTS);
        self.bused[block][low / 64] |= 1u64 << (low % 64);
        if fault == 3 {
            return;
        }
        for &c in labels {
            let slot = low ^ usize::from(c);
            self.occ[block][slot / 64] |= 1u64 << (slot % 64);
            self.free[block] -= 1;
        }
        if self.free[block] == 0 {
            if let Some(position) = self.open.iter().position(|&b| b == block) {
                self.open.remove(position);
                if position < self.cursor {
                    self.cursor -= 1;
                }
                if self.open.is_empty() {
                    self.cursor = 0;
                } else {
                    self.cursor %= self.open.len();
                }
            }
        }
    }

    /// Chooses a base for children `labels` (sorted, distinct, non-empty) and commits it.
    pub(crate) fn place(&mut self, labels: &[u8], fault: u8) -> Result<u32, BuildError> {
        if let Some(base) = self.search(labels, fault) {
            self.commit(base, labels, fault);
            return Ok(base);
        }
        let block = self.open_block()?;
        // The probe window must reach the fresh block. Otherwise it stays at the tail of `open`, behind stalled
        // blocks that cannot take a wide fan-out, and every later wide parent opens yet another block. Measured:
        // 80,000 patterns packed to 2,304 blocks, while 75,000 and 100,000 opened over 260,000 nearly empty blocks.
        self.cursor = self.open.len() - 1;
        // Labels are distinct, so low 0 places each child in a distinct slot of an empty block, and no
        // base of a new block is taken.
        let base = (block * BLOCK_SLOTS) as u32;
        self.commit(base, labels, fault);
        Ok(base)
    }

    fn search(&mut self, labels: &[u8], fault: u8) -> Option<u32> {
        let n = self.open.len();
        if n == 0 {
            return None;
        }
        for probe in 0..n.min(OPEN_PROBES) {
            let index = (self.cursor + probe) % n;
            let block = self.open[index];
            let mut invalid = if fault == 1 {
                [0; 4]
            } else {
                self.bused[block]
            };
            for &c in labels {
                let permuted = xor_permute(self.occ[block], c);
                for (word, bits) in invalid.iter_mut().zip(permuted) {
                    *word |= bits;
                }
            }
            for (word_index, word) in invalid.iter().enumerate() {
                let admissible = !word;
                if admissible != 0 {
                    let low = word_index * 64 + admissible.trailing_zeros() as usize;
                    self.cursor = index;
                    return Some((block * BLOCK_SLOTS + low) as u32);
                }
            }
        }
        None
    }
}

pub(crate) fn build(patterns: &[Pattern<'_>], limits: Limits) -> Result<Automaton, BuildError> {
    if patterns.len() > limits.max_patterns {
        return Err(BuildError::TooManyPatterns {
            count: patterns.len(),
            max: limits.max_patterns,
        });
    }
    let pattern_cap = limits.max_pattern_bytes.min(MAX_PATTERN_BYTES);
    let mut total = 0usize;
    let mut max_pattern_len = 0usize;
    for (index, pattern) in patterns.iter().enumerate() {
        if pattern.bytes.is_empty() {
            return Err(BuildError::EmptyPattern { index });
        }
        if pattern.bytes.len() > pattern_cap {
            return Err(BuildError::PatternTooLong {
                index,
                len: pattern.bytes.len(),
                max: pattern_cap,
            });
        }
        if pattern.id == NONE {
            return Err(BuildError::IdentifierReserved { index });
        }
        total += pattern.bytes.len();
        if total > limits.max_total_pattern_bytes {
            return Err(BuildError::TotalPatternBytesExceeded {
                total,
                max: limits.max_total_pattern_bytes,
            });
        }
        max_pattern_len = max_pattern_len.max(pattern.bytes.len());
    }

    // Trie. The state bound is the caller's limit, capped at the envelope (amendment A1, section 2).
    let state_cap = limits.max_states.min(MAX_STATES);
    let mut nodes = vec![Node {
        edges: Vec::new(),
        term: NONE,
        depth: 0,
        label: 0,
    }];
    let mut pat_node = Vec::with_capacity(patterns.len());
    for (index, pattern) in patterns.iter().enumerate() {
        let mut current = ROOT as usize;
        for &byte in pattern.bytes {
            let existing = nodes[current]
                .edges
                .iter()
                .find(|edge| edge.0 == byte)
                .map(|edge| edge.1);
            current = match existing {
                Some(target) => target as usize,
                None => {
                    if nodes.len() >= state_cap {
                        return Err(BuildError::StateLimitExceeded { max: state_cap });
                    }
                    let depth = nodes[current].depth + 1;
                    nodes.push(Node {
                        edges: Vec::new(),
                        term: NONE,
                        depth,
                        label: byte,
                    });
                    let target = nodes.len() - 1;
                    nodes[current].edges.push((byte, target as u32));
                    target
                }
            };
        }
        if nodes[current].term != NONE {
            return Err(BuildError::DuplicatePattern {
                index,
                first: nodes[current].term as usize,
            });
        }
        nodes[current].term = index as u32;
        pat_node.push(current as u32);
    }
    for node in &mut nodes {
        node.edges.sort_unstable_by_key(|edge| edge.0);
    }
    let n = nodes.len();
    let transitions = n - 1;
    let fault = fault::mode();

    // Breadth-first order: parents before children, and every failure target before its state.
    let mut order: Vec<u32> = Vec::with_capacity(n);
    order.push(ROOT);
    let mut cursor = 0usize;
    while cursor < order.len() {
        let node = order[cursor] as usize;
        cursor += 1;
        for &(_, child) in &nodes[node].edges {
            order.push(child);
        }
    }

    // Failure links.
    let mut fail = vec![ROOT; n];
    for &u in &order {
        for index in 0..nodes[u as usize].edges.len() {
            let (byte, v) = nodes[u as usize].edges[index];
            let target = if u == ROOT {
                ROOT
            } else {
                let mut candidate = fail[u as usize];
                loop {
                    if let Some(next) = goto(&nodes, candidate, byte) {
                        break next;
                    }
                    if candidate == ROOT {
                        break ROOT;
                    }
                    candidate = fail[candidate as usize];
                }
            };
            fail[v as usize] = target;
        }
    }

    // Head of each state: the longest terminal among the state and its suffixes.
    let mut head = vec![NONE; n];
    for &u in &order {
        let node = u as usize;
        if node == ROOT as usize {
            continue;
        }
        head[node] = if nodes[node].term != NONE {
            nodes[node].term
        } else {
            head[fail[node] as usize]
        };
    }

    // Deterministic placement. Each state's children are placed when the state is processed.
    // Packing bound: the caller's bound, never beyond the encodable slot-address capacity.
    let max_blocks = ((2 * state_cap) / BLOCK_SLOTS + 1).min(MAX_BLOCKS);
    let mut placer = Placer::new(max_blocks);
    let mut slot_of = vec![NONE; n];
    let mut base_of = vec![0u32; n];
    slot_of[ROOT as usize] = ROOT;
    let mut labels: Vec<u8> = Vec::new();
    for &u in &order {
        let node = u as usize;
        if nodes[node].edges.is_empty() {
            continue; // leaf: base 0, see the sink block
        }
        labels.clear();
        labels.extend(nodes[node].edges.iter().map(|edge| edge.0));
        let base = placer.place(&labels, fault)?;
        base_of[node] = base;
        for index in 0..nodes[node].edges.len() {
            let (byte, child) = nodes[node].edges[index];
            slot_of[child as usize] = base ^ u32::from(byte);
        }
    }

    // Mode 4 (verification only) sends every transition failure link to the root, in the rows and in the
    // packed words alike. Output chains keep the true links.
    let scan_fail = |node: usize| -> usize {
        if fault == 4 {
            ROOT as usize
        } else {
            fail[node] as usize
        }
    };
    // Mode 6 (verification only) drops suffix outputs: each state keeps only its own terminal.
    let out_head = |node: usize| -> u32 {
        if fault == 6 {
            nodes[node].term
        } else {
            head[node]
        }
    };

    // Dense shallow population (C4): every state of depth <= DENSE_DEPTH, in breadth-first order, so the
    // root is dense id 0 and every failure target precedes its state.
    let mut dense_id = vec![NONE; n];
    let mut dense_nodes: Vec<u32> = Vec::new();
    for &u in &order {
        if nodes[u as usize].depth <= DENSE_DEPTH {
            dense_id[u as usize] = dense_nodes.len() as u32;
            dense_nodes.push(u);
        }
    }
    // Tagged encoding of a state: `SLOT_LIMIT + dense id` when shallow, its slot address otherwise.
    let enc = |node: usize| -> u32 {
        if dense_id[node] != NONE {
            SLOT_LIMIT + dense_id[node]
        } else {
            slot_of[node]
        }
    };
    // Rows: delta(q, c) = goto(q, c) when it exists, else delta(fail(q), c); the root's misses stay at the
    // root. Breadth-first order makes delta(fail(q), .) available before q.
    let nd = dense_nodes.len();
    let mut delta = vec![0u32; nd * 256]; // node indices
    for (id, &q) in dense_nodes.iter().enumerate() {
        let q = q as usize;
        for c in 0..=255u8 {
            delta[id * 256 + usize::from(c)] = match goto(&nodes, q as u32, c) {
                Some(v) => v,
                None if q == ROOT as usize => ROOT,
                None => delta[dense_id[scan_fail(q)] as usize * 256 + usize::from(c)],
            };
        }
    }
    let rows: Vec<u32> = delta.iter().map(|&v| enc(v as usize)).collect();
    drop(delta);
    let dhead: Vec<u32> = dense_nodes.iter().map(|&q| out_head(q as usize)).collect();
    let ddepth: Vec<u16> = dense_nodes
        .iter()
        .map(|&q| nodes[q as usize].depth)
        .collect();
    let dslot: Vec<u32> = dense_nodes.iter().map(|&q| slot_of[q as usize]).collect();

    // Packing. Every state is one slot: a hot word, plus cold head and depth. Vacant slots keep the
    // reserved vacant word. FAIL holds the tagged failure target.
    let blocks = placer.occ.len();
    let nslots = blocks * BLOCK_SLOTS;
    let mut hot = vec![VACANT_WORD; nslots];
    let mut cold_head = vec![NONE; nslots];
    let mut cold_depth = vec![0u16; nslots];
    hot[ROOT as usize] = pack(base_of[ROOT as usize], START, ROOT_CHECK);
    for node in 1..n {
        let slot = slot_of[node] as usize;
        hot[slot] = pack(base_of[node], enc(scan_fail(node)), nodes[node].label);
        cold_head[slot] = out_head(node);
        cold_depth[slot] = nodes[node].depth;
    }
    let mut outbits = vec![0u64; nslots.div_ceil(64)];
    for (slot, &h) in cold_head.iter().enumerate() {
        if h != NONE {
            outbits[slot >> 6] |= 1u64 << (slot & 63);
        }
    }

    // Pattern table.
    let np = patterns.len();
    let mut plen = Vec::with_capacity(np);
    let mut pid = Vec::with_capacity(np);
    let mut pnext = Vec::with_capacity(np);
    for (index, pattern) in patterns.iter().enumerate() {
        plen.push(pattern.bytes.len() as u16);
        pid.push(pattern.id);
        let terminal = pat_node[index] as usize;
        pnext.push(if fault == 5 {
            NONE
        } else {
            head[fail[terminal] as usize]
        });
    }

    Ok(Automaton {
        hot,
        head: cold_head,
        depth: cold_depth,
        outbits,
        rows,
        dhead,
        ddepth,
        dslot,
        plen,
        pid,
        pnext,
        max_pattern_len,
        states: n,
        blocks,
        transitions,
    })
}
