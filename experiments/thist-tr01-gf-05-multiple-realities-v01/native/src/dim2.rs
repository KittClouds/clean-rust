//! Order dimension at most two, decided with a certificate either way.
//!
//! A finite order has dimension at most two exactly when its incomparability graph G has a transitive
//! orientation (Dushnik and Miller). G has one exactly when no implication class contains both directions of an
//! edge (Gilmore-Hoffman / Ghouila-Houri; see Golumbic, "Algorithmic Graph Theory and Perfect Graphs", ch. 5).
//! Positive answer: two linear orders whose intersection is the input. Negative answer: a forcing chain from an
//! arc to its own reverse, which `verify_witness` checks against the input alone.

use crate::dag::{ones, Closure};

pub enum Dim2 {
    /// Positions of every element in two linear extensions; `x < y` iff it is so in both.
    Realizer { first: Vec<u32>, second: Vec<u32> },
    /// Arcs `(a, b)` over incomparable pairs, each forced by the one before, ending at the reverse of the first.
    Obstruction { chain: Vec<(u32, u32)> },
}

/// `(a,b)` forces `(a,c)` when `b` and `c` are distinct and comparable, and forces `(c,b)` when `a` and `c` are
/// distinct and comparable. All three arcs join incomparable pairs.
fn forces(inc: &Closure, from: (u32, u32), to: (u32, u32)) -> bool {
    let (a, b) = (from.0 as usize, from.1 as usize);
    let (c, d) = (to.0 as usize, to.1 as usize);
    if !inc.get(a, b) || !inc.get(c, d) {
        return false;
    }
    (a == c && b != d && !inc.get(b, d)) || (b == d && a != c && !inc.get(a, c))
}

/// Incomparability graph of a strict order.
pub fn incomparability(order: &Closure) -> Closure {
    let n = order.n;
    let down = order.transpose();
    let mut inc = Closure::empty(n);
    for x in 0..n {
        for w in 0..order.words {
            inc.bits[x * order.words + w] = !(order.row(x)[w] | down.row(x)[w]);
        }
        if n % 64 != 0 {
            inc.bits[x * order.words + order.words - 1] &= (1u64 << (n % 64)) - 1;
        }
        inc.bits[x * order.words + x / 64] &= !(1 << (x % 64));
    }
    inc
}

/// First set bit, returned by value so the row is not borrowed by the caller's loop body.
fn first_one(row: &[u64]) -> Option<usize> {
    ones(row).next()
}

struct Classes {
    words: usize,
    /// Arcs not yet placed in a class, by tail (`out`) and by head (`into`).
    out: Vec<u64>,
    into: Vec<u64>,
}

impl Classes {
    fn take(&mut self, a: usize, b: usize) {
        self.out[a * self.words + b / 64] &= !(1 << (b % 64));
        self.into[b * self.words + a / 64] &= !(1 << (a % 64));
    }

    /// Implication class of `seed` in graph `g`, as a breadth-first list with parent links.
    fn class(&mut self, g: &Closure, seed: (u32, u32)) -> Vec<((u32, u32), u32)> {
        let w = self.words;
        self.take(seed.0 as usize, seed.1 as usize);
        let mut list = vec![(seed, u32::MAX)];
        let mut head = 0;
        let mut fresh = vec![0u64; w];
        while head < list.len() {
            let (a, b) = (list[head].0 .0 as usize, list[head].0 .1 as usize);
            // (a,c): c adjacent to a, not adjacent to b, c != b.
            for i in 0..w {
                fresh[i] = self.out[a * w + i] & !g.row(b)[i];
            }
            fresh[b / 64] &= !(1 << (b % 64));
            for c in ones(&fresh).collect::<Vec<_>>() {
                self.take(a, c);
                list.push(((a as u32, c as u32), head as u32));
            }
            // (c,b): c adjacent to b, not adjacent to a, c != a.
            for i in 0..w {
                fresh[i] = self.into[b * w + i] & !g.row(a)[i];
            }
            fresh[a / 64] &= !(1 << (a % 64));
            for c in ones(&fresh).collect::<Vec<_>>() {
                self.take(c, b);
                list.push(((c as u32, b as u32), head as u32));
            }
            head += 1;
        }
        list
    }
}

/// Shortest forcing chain from `start` to its reverse.
fn shortest_chain(inc: &Closure, start: (u32, u32)) -> Vec<(u32, u32)> {
    let mut classes = Classes { words: inc.words, out: inc.bits.clone(), into: inc.bits.clone() };
    let list = classes.class(inc, start);
    let mut at = list
        .iter()
        .position(|&(arc, _)| arc == (start.1, start.0))
        .expect("called only for a class that contains the reverse arc") as u32;
    let mut chain = Vec::new();
    while at != u32::MAX {
        chain.push(list[at as usize].0);
        at = list[at as usize].1;
    }
    chain.reverse();
    chain
}

/// Independent check of a negative certificate, using only the order.
pub fn verify_witness(order: &Closure, chain: &[(u32, u32)]) -> bool {
    if chain.len() < 2 {
        return false;
    }
    let inc = incomparability(order);
    let (first, last) = (chain[0], chain[chain.len() - 1]);
    last == (first.1, first.0)
        && inc.get(first.0 as usize, first.1 as usize)
        && chain.windows(2).all(|p| forces(&inc, p[0], p[1]))
}

/// Positions in a transitive tournament, or `None` if the relation is not a linear order.
fn linear_positions(rel: &Closure) -> Option<Vec<u32>> {
    let n = rel.n;
    let mut pos = vec![0u32; n];
    let mut used = vec![false; n];
    for x in 0..n {
        let below = rel.row(x).iter().map(|w| w.count_ones() as usize).sum::<usize>();
        let p = (n - 1).checked_sub(below)?;
        if std::mem::replace(&mut used[p], true) {
            return None;
        }
        pos[x] = p as u32;
    }
    for x in 0..n {
        if ones(rel.row(x)).any(|y| pos[y] <= pos[x]) {
            return None;
        }
    }
    Some(pos)
}

/// `order` must be a strict partial order (irreflexive and transitive).
pub fn recognize(order: &Closure) -> Dim2 {
    let n = order.n;
    let inc = incomparability(order);
    // Every implication class of the full graph must be free of opposite arcs.
    let mut all = Classes { words: inc.words, out: inc.bits.clone(), into: inc.bits.clone() };
    let mut class_of = vec![u32::MAX; n * n];
    let mut class = 0u32;
    for a in 0..n {
        while let Some(b) = first_one(&all.out[a * inc.words..(a + 1) * inc.words]) {
            for (arc, _) in all.class(&inc, (a as u32, b as u32)) {
                class_of[arc.0 as usize * n + arc.1 as usize] = class;
                if class_of[arc.1 as usize * n + arc.0 as usize] == class {
                    return Dim2::Obstruction { chain: shortest_chain(&inc, arc) };
                }
            }
            class += 1;
        }
    }
    drop(class_of);
    // G-decomposition: orient one class of the remaining graph at a time.
    let mut rest = inc.clone();
    let mut chosen = Closure::empty(n);
    for a in 0..n {
        while let Some(b) = first_one(rest.row(a)) {
            let mut c = Classes { words: rest.words, out: rest.bits.clone(), into: rest.bits.clone() };
            let list = c.class(&rest, (a as u32, b as u32));
            for &((x, y), _) in &list {
                chosen.set(x as usize, y as usize);
            }
            for &((x, y), _) in &list {
                let (x, y) = (x as usize, y as usize);
                rest.bits[x * rest.words + y / 64] &= !(1 << (y % 64));
                rest.bits[y * rest.words + x / 64] &= !(1 << (x % 64));
            }
        }
    }
    let mut l1 = order.clone();
    let mut l2 = order.clone();
    let reversed = chosen.transpose();
    for i in 0..l1.bits.len() {
        l1.bits[i] |= chosen.bits[i];
        l2.bits[i] |= reversed.bits[i];
    }
    let first = linear_positions(&l1).expect("theorem: P plus a transitive orientation is linear");
    let second = linear_positions(&l2).expect("theorem: P plus the reverse orientation is linear");
    Dim2::Realizer { first, second }
}

/// Pairs on which the two positions disagree with the order.
pub fn realizer_errors(order: &Closure, first: &[u32], second: &[u32]) -> u64 {
    let n = order.n;
    let mut errors = 0;
    for x in 0..n {
        for y in 0..n {
            if x != y && (first[x] < first[y] && second[x] < second[y]) != order.get(x, y) {
                errors += 1;
            }
        }
    }
    errors
}

/// Reference by exhaustion for n <= 8: is there a linear extension L1 whose forced partner is also linear?
/// The order is given as a bit matrix: bit `8*x + y` means `x < y`.
pub fn brute_dim_le_2(n: usize, order: u64) -> bool {
    fn linear(n: usize, rel: u64) -> bool {
        let mut seen = 0u16;
        for x in 0..n {
            seen |= 1 << ((rel >> (8 * x)) & 0xff).count_ones();
        }
        seen == (1 << n) - 1
    }
    fn walk(n: usize, order: u64, incomparable: u64, placed: u8, l1: u64) -> bool {
        if placed.count_ones() as usize == n {
            // Partner: keep the order, reverse every incomparable pair as oriented by L1.
            let mut partner = order;
            let mut arcs = l1 & incomparable;
            while arcs != 0 {
                let i = arcs.trailing_zeros();
                partner |= 1 << (8 * (i % 8) + i / 8);
                arcs &= arcs - 1;
            }
            return linear(n, partner);
        }
        for v in 0..n {
            if placed >> v & 1 == 1 || (0..n).any(|u| order >> (8 * u + v) & 1 == 1 && placed >> u & 1 == 0) {
                continue;
            }
            let mut next = l1;
            for u in 0..n {
                if placed >> u & 1 == 1 {
                    next |= 1 << (8 * u + v);
                }
            }
            if walk(n, order, incomparable, placed | 1 << v, next) {
                return true;
            }
        }
        false
    }
    let mut incomparable = 0u64;
    for x in 0..n {
        for y in 0..n {
            if x != y && order >> (8 * x + y) & 1 == 0 && order >> (8 * y + x) & 1 == 0 {
                incomparable |= 1 << (8 * x + y);
            }
        }
    }
    walk(n, order, incomparable, 0, 0)
}
