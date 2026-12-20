//! The authoritative structural body: a finite DAG and its strict reachability order.

/// Strict reachability. The reflexive contract is `x == y || reaches(x, y)`.
#[derive(Clone, Debug, Default)]
pub struct Dag {
    pub succ: Vec<Vec<u32>>,
    pub pred: Vec<Vec<u32>>,
}

#[derive(Debug, PartialEq, Eq)]
pub enum EdgeError {
    Cycle,
    Duplicate,
    UnknownNode,
}

impl Dag {
    pub fn new(n: usize) -> Self {
        Dag { succ: vec![Vec::new(); n], pred: vec![Vec::new(); n] }
    }

    pub fn n(&self) -> usize {
        self.succ.len()
    }

    pub fn edges(&self) -> usize {
        self.succ.iter().map(Vec::len).sum()
    }

    /// Bulk load. Duplicate edges are dropped; a cycle returns `None`.
    pub fn from_edges(n: usize, edges: &[(u32, u32)]) -> Option<Dag> {
        let mut g = Dag::new(n);
        for &(u, v) in edges {
            if u as usize >= n || v as usize >= n || u == v {
                return None;
            }
            g.succ[u as usize].push(v);
        }
        for u in 0..n {
            g.succ[u].sort_unstable();
            g.succ[u].dedup();
            for i in 0..g.succ[u].len() {
                let v = g.succ[u][i];
                g.pred[v as usize].push(u as u32);
            }
        }
        g.topo()?;
        Some(g)
    }

    /// Kahn order, `None` if the graph has a cycle.
    pub fn topo(&self) -> Option<Vec<u32>> {
        let n = self.n();
        let mut deg: Vec<u32> = self.pred.iter().map(|p| p.len() as u32).collect();
        let mut out: Vec<u32> = (0..n as u32).filter(|&v| deg[v as usize] == 0).collect();
        let mut head = 0;
        while head < out.len() {
            let u = out[head] as usize;
            head += 1;
            for &v in &self.succ[u] {
                deg[v as usize] -= 1;
                if deg[v as usize] == 0 {
                    out.push(v);
                }
            }
        }
        (out.len() == n).then_some(out)
    }

    pub fn has_edge(&self, u: u32, v: u32) -> bool {
        self.succ[u as usize].contains(&v)
    }

    pub fn insert_edge(&mut self, u: u32, v: u32) -> Result<(), EdgeError> {
        if u as usize >= self.n() || v as usize >= self.n() {
            return Err(EdgeError::UnknownNode);
        }
        if u == v || self.reaches(v, u) {
            return Err(EdgeError::Cycle);
        }
        if self.has_edge(u, v) {
            return Err(EdgeError::Duplicate);
        }
        self.succ[u as usize].push(v);
        self.pred[v as usize].push(u);
        Ok(())
    }

    pub fn delete_edge(&mut self, u: u32, v: u32) -> bool {
        let Some(i) = self.succ[u as usize].iter().position(|&w| w == v) else { return false };
        self.succ[u as usize].swap_remove(i);
        let j = self.pred[v as usize].iter().position(|&w| w == u).expect("adjacency is symmetric");
        self.pred[v as usize].swap_remove(j);
        true
    }

    /// Strict reachability by breadth-first search. This is the oracle everything else is checked against.
    pub fn reaches(&self, x: u32, y: u32) -> bool {
        let mut scratch = Scratch::new(self.n());
        self.reaches_with(&mut scratch, x, y)
    }

    pub fn reaches_with(&self, s: &mut Scratch, x: u32, y: u32) -> bool {
        s.begin();
        s.queue.push(x);
        let mut head = 0;
        while head < s.queue.len() {
            let u = s.queue[head] as usize;
            head += 1;
            for &v in &self.succ[u] {
                if v == y {
                    return true;
                }
                if s.visit(v) {
                    s.queue.push(v);
                }
            }
        }
        false
    }

    /// `x` and every node from which `x` is reachable (`forward == false`), or `x` and every node reachable
    /// from it (`forward == true`).
    pub fn cone(&self, x: u32, forward: bool) -> Vec<u32> {
        let mut seen = vec![false; self.n()];
        seen[x as usize] = true;
        let mut out = vec![x];
        let mut head = 0;
        while head < out.len() {
            let u = out[head] as usize;
            head += 1;
            for &v in if forward { &self.succ[u] } else { &self.pred[u] } {
                if !seen[v as usize] {
                    seen[v as usize] = true;
                    out.push(v);
                }
            }
        }
        out
    }

    pub fn closure(&self) -> Closure {
        let order = self.topo().expect("Dag is acyclic by construction");
        let mut c = Closure::empty(self.n());
        for &u in order.iter().rev() {
            for &v in &self.succ[u as usize] {
                c.set(u as usize, v as usize);
                c.or_row(u as usize, v as usize);
            }
        }
        c
    }
}

/// Reusable visit marks for repeated searches.
pub struct Scratch {
    mark: Vec<u32>,
    stamp: u32,
    queue: Vec<u32>,
}

impl Scratch {
    pub fn new(n: usize) -> Self {
        Scratch { mark: vec![0; n], stamp: 0, queue: Vec::new() }
    }
    fn begin(&mut self) {
        self.stamp += 1;
        self.queue.clear();
    }
    fn visit(&mut self, v: u32) -> bool {
        let fresh = self.mark[v as usize] != self.stamp;
        self.mark[v as usize] = self.stamp;
        fresh
    }
}

/// Packed strict relation: bit `y` of row `x` means `x` precedes `y`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Closure {
    pub n: usize,
    pub words: usize,
    pub bits: Vec<u64>,
}

impl Closure {
    pub fn empty(n: usize) -> Self {
        let words = n.div_ceil(64);
        Closure { n, words, bits: vec![0; n * words] }
    }
    pub fn get(&self, x: usize, y: usize) -> bool {
        self.bits[x * self.words + y / 64] >> (y % 64) & 1 == 1
    }
    pub fn set(&mut self, x: usize, y: usize) {
        self.bits[x * self.words + y / 64] |= 1 << (y % 64);
    }
    pub fn row(&self, x: usize) -> &[u64] {
        &self.bits[x * self.words..(x + 1) * self.words]
    }
    fn or_row(&mut self, dst: usize, src: usize) {
        for w in 0..self.words {
            let b = self.bits[src * self.words + w];
            self.bits[dst * self.words + w] |= b;
        }
    }
    pub fn count(&self) -> u64 {
        self.bits.iter().map(|w| w.count_ones() as u64).sum()
    }
    pub fn transpose(&self) -> Closure {
        let mut t = Closure::empty(self.n);
        for x in 0..self.n {
            for y in ones(self.row(x)) {
                t.set(y, x);
            }
        }
        t
    }
    /// Payload of one bit per ordered pair, rows padded to whole bytes.
    pub fn payload_bytes(&self) -> usize {
        self.n * self.n.div_ceil(8)
    }
}

/// Indices of the set bits.
pub fn ones(row: &[u64]) -> impl Iterator<Item = usize> + '_ {
    row.iter().enumerate().flat_map(|(i, &word)| {
        std::iter::successors((word != 0).then_some(word), |w| {
            let next = w & (w - 1);
            (next != 0).then_some(next)
        })
        .map(move |w| i * 64 + w.trailing_zeros() as usize)
    })
}
