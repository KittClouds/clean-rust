//! Metric field storage and publication, separate from the immutable structural skeleton.
//! Serial generation chain; readers hold an `Arc` snapshot and nothing is written under them.

use std::sync::{Arc, RwLock};

pub const CHUNK: usize = 256;

#[derive(Clone)]
pub struct Chunked {
    pub chunks: Vec<Arc<[f64; CHUNK]>>,
}

impl Chunked {
    pub fn new(n: usize, fill: f64) -> Chunked {
        let c: Arc<[f64; CHUNK]> = Arc::new([fill; CHUNK]);
        Chunked { chunks: vec![c; n.div_ceil(CHUNK)] }
    }
    #[inline]
    pub fn get(&self, i: usize) -> f64 {
        self.chunks[i / CHUNK][i % CHUNK]
    }
    /// Next generation: the directory and one chunk are copied.
    pub fn with(&self, i: usize, v: f64) -> Chunked {
        let mut next = self.clone();
        let mut c = *next.chunks[i / CHUNK];
        c[i % CHUNK] = v;
        next.chunks[i / CHUNK] = Arc::new(c);
        next
    }
}

const FAN: usize = 64;
type Leaf = Arc<[f64; CHUNK]>;

/// Two-level directory: 64 leaves per node.
#[derive(Clone)]
pub struct Radix {
    pub nodes: Vec<Arc<Vec<Leaf>>>,
}

impl Radix {
    pub fn new(n: usize, fill: f64) -> Radix {
        let leaf: Leaf = Arc::new([fill; CHUNK]);
        let leaves = n.div_ceil(CHUNK);
        let nodes = (0..leaves.div_ceil(FAN)).map(|i| Arc::new(vec![leaf.clone(); (leaves - FAN * i).min(FAN)])).collect();
        Radix { nodes }
    }
    pub fn get(&self, i: usize) -> f64 {
        let l = i / CHUNK;
        self.nodes[l / FAN][l % FAN][i % CHUNK]
    }
    pub fn with(&self, i: usize, v: f64) -> Radix {
        let l = i / CHUNK;
        let mut next = self.clone();
        let mut node = (*next.nodes[l / FAN]).clone();
        let mut c = *node[l % FAN];
        c[i % CHUNK] = v;
        node[l % FAN] = Arc::new(c);
        next.nodes[l / FAN] = Arc::new(node);
        next
    }
}

pub struct Snapshot {
    pub generation: u64,
    pub skeleton_generation: u64,
    pub values: Chunked,
}

pub struct Published(RwLock<Arc<Snapshot>>);

#[derive(Debug, PartialEq)]
pub enum PublishError {
    Stale { expected: u64, found: u64 },
}

impl Published {
    pub fn new(s: Snapshot) -> Published {
        Published(RwLock::new(Arc::new(s)))
    }
    pub fn pin(&self) -> Arc<Snapshot> {
        self.0.read().expect("lock").clone()
    }
    /// Compare-and-swap on the generation; the lock is held only for the pointer swap.
    pub fn publish(&self, base_generation: u64, values: Chunked, skeleton_generation: u64) -> Result<u64, PublishError> {
        let mut g = self.0.write().expect("lock");
        if g.generation != base_generation {
            return Err(PublishError::Stale { expected: base_generation, found: g.generation });
        }
        let generation = base_generation + 1;
        *g = Arc::new(Snapshot { generation, skeleton_generation, values });
        Ok(generation)
    }
}

/// Point-edit journal with a retention floor. A certificate whose cursor is below the floor cannot be repaired
/// from the journal and must be reacquired; compaction never fails silently.
#[derive(Default)]
pub struct Journal {
    floor: u64,
    entries: Vec<(u32, f64)>,
}

#[derive(Debug, PartialEq)]
pub struct Expired {
    pub cursor: u64,
    pub floor: u64,
}

impl Journal {
    pub fn head(&self) -> u64 {
        self.floor + self.entries.len() as u64
    }
    pub fn push(&mut self, vertex: u32, old: f64) {
        self.entries.push((vertex, old));
    }
    pub fn since(&self, cursor: u64) -> Result<&[(u32, f64)], Expired> {
        if cursor < self.floor {
            return Err(Expired { cursor, floor: self.floor });
        }
        Ok(&self.entries[(cursor - self.floor) as usize..])
    }
    pub fn compact(&mut self, keep_from: u64) {
        let k = keep_from.clamp(self.floor, self.head());
        self.entries.drain(..(k - self.floor) as usize);
        self.floor = k;
    }
    pub fn len(&self) -> usize {
        self.entries.len()
    }
    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }
}
