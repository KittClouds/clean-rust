//! Reference codes and an indexed selector for acquisition.
//!
//! Matching is done once. Each program becomes a small tree that lists, at every node and every
//! operand subset, which candidates apply there and what their arguments cost to write. A library is
//! then priced by dynamic programming over those lists, under one of several codes for the call
//! index. Only the call index differs between the codes; every other bit is GR-04's.
//!
//! All lengths are lengths of a specific decodable encoding. For the frequency codes the parse is
//! chosen by iterating prices and counts, so the length is achievable but not proven least.
//! No arithmetic coder is implemented: frequency-code lengths are ideal code lengths.

use std::collections::BTreeSet;
use std::time::Instant;

use grimoire_abstraction::code::{encode_library, gamma_len, width};
use grimoire_abstraction::def::{Def, Library};
use grimoire_abstraction::node::{Node, T};
use grimoire_abstraction::rewrite::{MAX_COVER_OPERANDS, matches};
use grimoire_gr04r::History;

/// The prior count of the adaptive and smoothed codes.
pub const ALPHA: f64 = 0.5;
/// Prices are held in 1/1024 of a bit so that the search over parses is in integers.
const S: u64 = 1024;
const ROUNDS: usize = 4;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Code {
    /// GR-04's: an index of `width(K)` bits.
    Fixed,
    /// The index of the `r`-th most used definition is Elias gamma of `r`. Adding a definition at
    /// the end changes no existing index.
    Stable,
    /// Dirichlet prequential: probabilities are learned while the calls are read. Nothing about
    /// frequencies is sent.
    Prequential,
    /// Two-part code: the table of counts is sent, then each index under the smoothed frequencies.
    Smoothed,
}

impl Code {
    pub fn name(self) -> &'static str {
        match self {
            Code::Fixed => "fixed",
            Code::Stable => "stable",
            Code::Prequential => "prequential",
            Code::Smoothed => "smoothed",
        }
    }
}

struct Call {
    cand: u32,
    args: u64,
}

struct Tree {
    own: u64,
    kids: Vec<usize>,
    /// Candidates matching the whole node, in identifier order.
    whole: Vec<Call>,
    /// Candidates matching a proper subset of two or more operands, by operand mask.
    subsets: Vec<(u32, Vec<Call>)>,
}

struct Program {
    /// Children come before their parents; the last node is the root.
    nodes: Vec<Tree>,
    /// Covers must partition the operands. True for definition bodies: the kernel contract refuses
    /// an instance in which two calls of one definition share an operand.
    disjoint: bool,
}

/// A history, its candidates and every place each candidate applies.
pub struct Corpus {
    /// Candidates and held definitions, in identifier order.
    pub pool: Vec<Def>,
    programs: Vec<Program>,
    def_bits: Vec<u64>,
    /// Programs in which each candidate applies somewhere.
    touched: Vec<Vec<usize>>,
    signatures: std::collections::BTreeMap<String, String>,
    /// Present when definition bodies are written with calls to smaller definitions.
    nested: Option<Vec<Body>>,
}

/// A candidate's own body, priced as data: the calls smaller definitions could make in it.
struct Body {
    size: usize,
    program: Program,
}

struct Matcher<'a> {
    pool: &'a [Def],
    entities: u64,
    literals: u64,
    preds: u64,
    concepts: u64,
    domains: u64,
    /// Width of a parameter word; programs have none.
    params: u64,
    /// Only definitions with fewer atoms than this may be called.
    below: usize,
}

impl Matcher<'_> {
    fn term(&self, t: &T, depth: usize) -> u64 {
        2 + match t {
            T::Ref(_) => self.entities,
            T::Lit(_) => self.literals,
            T::Var(..) => width(depth),
            T::Param(..) => self.params,
        }
    }

    fn own(&self, n: &Node, depth: usize) -> u64 {
        4 + match n {
            Node::True | Node::False | Node::Not(_) => 0,
            Node::Rel { args, .. } => self.preds + args.iter().map(|(_, t)| self.term(t, depth)).sum::<u64>(),
            Node::Type { term, .. } => self.term(term, depth) + self.concepts,
            Node::Equal(a, b) => self.term(a, depth) + self.term(b, depth),
            Node::And(o) | Node::Or(o) => gamma_len(o.len() as u64 - 1),
            Node::Quant { .. } => self.domains,
            Node::Call { .. } => unreachable!("programs hold no calls"),
        }
    }

    fn calls(&self, node: &Node, depth: usize) -> Vec<Call> {
        let mut out = Vec::new();
        for (i, d) in self.pool.iter().enumerate() {
            if self.below != usize::MAX && d.body.cost() >= self.below {
                continue;
            }
            let Some(args) = matches(&d.body, d.params.len(), node) else { continue };
            let args = args.iter().map(|t| self.term(t, depth)).sum();
            out.push(Call { cand: i as u32, args });
        }
        out
    }

    fn add(&self, node: &Node, depth: usize, nodes: &mut Vec<Tree>) -> usize {
        let inner = depth + usize::from(matches!(node, Node::Quant { .. }));
        let kids: Vec<usize> = node.children().iter().map(|c| self.add(c, inner, nodes)).collect();
        let mut subsets = Vec::new();
        if let Node::And(ops) | Node::Or(ops) = node {
            assert!(ops.len() <= MAX_COVER_OPERANDS, "history programs have few operands");
            for mask in 1u32..(1 << ops.len()) - 1 {
                if mask.count_ones() < 2 {
                    continue;
                }
                let part: Vec<Node> =
                    (0..ops.len()).filter(|i| mask >> i & 1 == 1).map(|i| ops[i].clone()).collect();
                let part = if matches!(node, Node::And(_)) { Node::And(part) } else { Node::Or(part) };
                let calls = self.calls(&part, depth);
                if !calls.is_empty() {
                    subsets.push((mask, calls));
                }
            }
        }
        nodes.push(Tree { own: self.own(node, depth), kids, whole: self.calls(node, depth), subsets });
        nodes.len() - 1
    }
}

#[derive(Clone, Copy)]
enum Choice {
    Inline,
    Call(u32),
    Cover,
}

#[derive(Default)]
struct Scratch {
    cost: Vec<u64>,
    choice: Vec<Choice>,
    /// For a node chosen as a cover: the operands kept inline and the calls used.
    cover: Vec<(Vec<usize>, Vec<u32>)>,
    stack: Vec<usize>,
}

/// The cheapest call among `calls` whose definition is in the library.
fn cheapest(calls: &[Call], price: &[u64]) -> Option<(u64, u32)> {
    let mut best: Option<(u64, u32)> = None;
    for c in calls {
        let p = price[c.cand as usize];
        if p == u64::MAX {
            continue;
        }
        let cost = (4 + c.args) * S + p;
        if best.is_none_or(|b| cost < b.0) {
            best = Some((cost, c.cand));
        }
    }
    best
}

impl Program {
    /// The least cost of the program, in 1/1024 bits, with the calls its cheapest encoding makes.
    /// `price[c]` is the index cost of candidate `c`, or `u64::MAX` when it is not in the library.
    fn parse(&self, price: &[u64], s: &mut Scratch, calls: &mut Vec<u32>) -> u64 {
        let n = self.nodes.len();
        s.cost.clear();
        s.choice.clear();
        s.cover.resize_with(n, Default::default);
        for (at, t) in self.nodes.iter().enumerate() {
            let mut cost = t.own * S + t.kids.iter().map(|&k| s.cost[k]).sum::<u64>();
            let mut choice = Choice::Inline;
            if let Some((c, cand)) = cheapest(&t.whole, price)
                && c < cost
            {
                cost = c;
                choice = Choice::Call(cand);
            }
            if !t.subsets.is_empty()
                && let Some((c, parts)) = cover(t, price, &s.cost, self.disjoint)
                && c < cost
            {
                cost = c;
                choice = Choice::Cover;
                s.cover[at] = parts;
            }
            s.cost.push(cost);
            s.choice.push(choice);
        }
        s.stack.clear();
        s.stack.push(n - 1);
        while let Some(at) = s.stack.pop() {
            match s.choice[at] {
                Choice::Inline => s.stack.extend(&self.nodes[at].kids),
                Choice::Call(c) => calls.push(c),
                Choice::Cover => {
                    let (kids, used) = &s.cover[at];
                    s.stack.extend(kids.iter().map(|&i| self.nodes[at].kids[i]));
                    calls.extend(used);
                }
            }
        }
        s.cost[n - 1]
    }
}

/// Minimum cover of a connective's operands by single operands and applications to operand
/// subsets, as in GR-04's rewriter. Returns the cost, the operands kept and the calls used.
fn cover(t: &Tree, price: &[u64], cost: &[u64], disjoint: bool) -> Option<(u64, (Vec<usize>, Vec<u32>))> {
    let n = t.kids.len();
    let full: usize = (1 << n) - 1;
    let mut comps: Vec<(usize, u64, Option<u32>)> =
        (0..n).map(|i| (1 << i, cost[t.kids[i]], None)).collect();
    for (mask, calls) in &t.subsets {
        if let Some((c, cand)) = cheapest(calls, price) {
            comps.push((*mask as usize, c, Some(cand)));
        }
    }
    if comps.len() == n {
        return None;
    }
    let mut f = vec![u64::MAX; (full + 1) * (n + 1)];
    let mut back = vec![(0usize, 0usize); (full + 1) * (n + 1)];
    let at = |mask: usize, k: usize| mask * (n + 1) + k;
    f[0] = 0;
    for mask in 0..=full {
        for k in 0..n {
            let here = f[at(mask, k)];
            if here == u64::MAX {
                continue;
            }
            for (c, (m, cc, _)) in comps.iter().enumerate() {
                let to = mask | m;
                let v = here + cc;
                if to != mask && !(disjoint && mask & m != 0) && v < f[at(to, k + 1)] {
                    f[at(to, k + 1)] = v;
                    back[at(to, k + 1)] = (mask, c);
                }
            }
        }
    }
    let header = |k: usize| (4 + gamma_len(k as u64 - 1)) * S;
    let k = (2..=n).filter(|k| f[at(full, *k)] != u64::MAX).min_by_key(|k| f[at(full, *k)] + header(*k))?;
    let total = f[at(full, k)] + header(k);
    let (mut mask, mut left) = (full, k);
    let (mut kids, mut calls) = (Vec::new(), Vec::new());
    while left > 0 {
        let (prev, c) = back[at(mask, left)];
        match comps[c].2 {
            Some(cand) => calls.push(cand),
            None => kids.push(comps[c].0.trailing_zeros() as usize),
        }
        mask = prev;
        left -= 1;
    }
    Some((total, (kids, calls)))
}

/// Bits of the call indices under the adaptive code: the probability of the whole sequence of calls
/// under a symmetric Dirichlet prior, which depends only on the counts.
pub fn prequential_bits(counts: &[u32]) -> f64 {
    let k = counts.len() as f64;
    let total: u64 = counts.iter().map(|&c| u64::from(c)).sum();
    let mut bits: f64 = (0..total).map(|i| (i as f64 + k * ALPHA).log2()).sum();
    for &c in counts {
        bits -= (0..c).map(|i| (f64::from(i) + ALPHA).log2()).sum::<f64>();
    }
    bits
}

/// Index bits and the price of each definition that the counts imply.
fn index_code(code: Code, counts: &[u32]) -> (f64, Vec<f64>) {
    let k = counts.len() as f64;
    let total: f64 = counts.iter().map(|&c| f64::from(c)).sum();
    match code {
        Code::Fixed => {
            let w = width(counts.len()) as f64;
            (total * w, vec![w; counts.len()])
        }
        Code::Stable => {
            let mut order: Vec<usize> = (0..counts.len()).collect();
            order.sort_by_key(|&i| (std::cmp::Reverse(counts[i]), i));
            let mut price = vec![0.0; counts.len()];
            for (rank, &i) in order.iter().enumerate() {
                price[i] = gamma_len(rank as u64 + 1) as f64;
            }
            (counts.iter().zip(&price).map(|(&c, p)| f64::from(c) * p).sum(), price)
        }
        Code::Prequential | Code::Smoothed => {
            let price: Vec<f64> =
                counts.iter().map(|&c| -((f64::from(c) + ALPHA) / (total + k * ALPHA)).log2()).collect();
            let bits = if code == Code::Prequential {
                prequential_bits(counts)
            } else {
                let table: u64 = counts.iter().map(|&c| gamma_len(u64::from(c) + 1)).sum();
                table as f64 + counts.iter().zip(&price).map(|(&c, p)| f64::from(c) * p).sum::<f64>()
            };
            (bits, price)
        }
    }
}

/// The description of a history under one library and one code.
#[derive(Debug, Clone)]
pub struct Score {
    /// Library, then programs, without the common program-count header.
    pub bits: f64,
    pub library_bits: u64,
    pub index_bits: f64,
    /// Calls made to each definition, in the order the members were given.
    pub counts: Vec<u32>,
}

impl Corpus {
    pub fn new(history: &History, held: &[Def]) -> Corpus {
        let mut pool: Vec<Def> = history.candidates.iter().chain(held).cloned().collect();
        pool.sort_by(|a, b| a.id.cmp(&b.id));
        pool.dedup_by(|a, b| a.id == b.id);
        let t = &history.tables;
        let matcher = Matcher {
            pool: &pool,
            entities: width(t.entities.len()),
            literals: width(t.literals.len()),
            preds: width(t.preds.len()),
            concepts: width(t.concepts.len()),
            domains: width(t.domains.len()),
            params: 0,
            below: usize::MAX,
        };
        let programs: Vec<Program> = history
            .programs
            .iter()
            .map(|p| {
                let mut nodes = Vec::new();
                matcher.add(p, 0, &mut nodes);
                Program { nodes, disjoint: false }
            })
            .collect();
        let empty = encode_library(&Library::default(), t).0.len() as u64;
        let def_bits = pool
            .iter()
            .map(|d| {
                let one = Library::from_defs(std::slice::from_ref(d), &history.signatures).expect("flat");
                encode_library(&one, t).0.len() as u64 - (gamma_len(2) - gamma_len(1)) - empty
            })
            .collect();
        let mut touched = vec![BTreeSet::new(); pool.len()];
        for (p, program) in programs.iter().enumerate() {
            for t in &program.nodes {
                for c in t.whole.iter().chain(t.subsets.iter().flat_map(|s| &s.1)) {
                    touched[c.cand as usize].insert(p);
                }
            }
        }
        let touched = touched.into_iter().map(|s| s.into_iter().collect()).collect();
        Corpus { pool, programs, def_bits, touched, signatures: history.signatures.clone(), nested: None }
    }

    /// The same corpus under the hierarchical code: a definition body may call any retained
    /// definition with fewer atoms, at the index width of the definitions written before it. Matching
    /// of programs is unchanged, because a call denotes its expansion.
    pub fn nested(history: &History, held: &[Def]) -> Corpus {
        let mut corpus = Corpus::new(history, held);
        let t = &history.tables;
        let bodies = corpus
            .pool
            .iter()
            .map(|d| {
                let size = d.body.cost();
                let matcher = Matcher {
                    pool: &corpus.pool,
                    entities: width(t.entities.len()),
                    literals: width(t.literals.len()),
                    preds: width(t.preds.len()),
                    concepts: width(t.concepts.len()),
                    domains: width(t.domains.len()),
                    params: width(d.params.len()),
                    below: size,
                };
                let mut nodes = Vec::new();
                matcher.add(&d.body, 0, &mut nodes);
                Body { size, program: Program { nodes, disjoint: true } }
            })
            .collect();
        corpus.nested = Some(bodies);
        corpus
    }

    pub fn index_of(&self, id: &str) -> usize {
        self.pool.binary_search_by(|d| d.id.as_str().cmp(id)).expect("definition in the pool")
    }

    pub fn library(&self, members: &[usize]) -> Library {
        let mut sorted = members.to_vec();
        sorted.sort_unstable();
        let defs: Vec<Def> = sorted.iter().map(|&i| self.pool[i].clone()).collect();
        Library::from_defs(&defs, &self.signatures).expect("flat candidates")
    }

    pub fn library_bits(&self, members: &[usize]) -> u64 {
        let head = gamma_len(members.len() as u64 + 1);
        let Some(bodies) = &self.nested else {
            return head + members.iter().map(|&m| self.def_bits[m]).sum::<u64>();
        };
        let mut order = members.to_vec();
        order.sort_unstable_by_key(|&m| (bodies[m].size, m));
        let mut price = vec![u64::MAX; self.pool.len()];
        let mut s = Scratch::default();
        let mut calls = Vec::new();
        let mut total = head;
        for (at, &m) in order.iter().enumerate() {
            // Every definition written earlier can be named; only smaller ones occur in the tree.
            for &j in &order[..at] {
                price[j] = width(at) * S;
            }
            let k = self.pool[m].params.len() as u64;
            total += gamma_len(k + 1) + 3 * k + bodies[m].program.parse(&price, &mut s, &mut calls) / S;
        }
        total
    }

    /// The description length of the history under `members` and `code`, from every program.
    pub fn score(&self, members: &[usize], code: Code) -> Score {
        let library_bits = self.library_bits(members);
        let mut price = vec![u64::MAX; self.pool.len()];
        let start = if code == Code::Fixed {
            width(members.len()) as f64
        } else if code == Code::Stable {
            0.0
        } else {
            (members.len().max(1) as f64).log2()
        };
        let mut current = vec![start; members.len()];
        if code == Code::Stable {
            for (rank, p) in current.iter_mut().enumerate() {
                *p = gamma_len(rank as u64 + 1) as f64;
            }
        }
        let mut slot = vec![usize::MAX; self.pool.len()];
        for (at, &m) in members.iter().enumerate() {
            slot[m] = at;
        }
        let mut s = Scratch::default();
        let mut calls = Vec::new();
        let mut best: Option<Score> = None;
        for _ in 0..ROUNDS {
            for (&m, p) in members.iter().zip(&current) {
                price[m] = (p * S as f64).round() as u64;
            }
            calls.clear();
            let parsed: u64 = self.programs.iter().map(|p| p.parse(&price, &mut s, &mut calls)).sum();
            let mut counts = vec![0u32; members.len()];
            let mut paid = 0;
            for &c in &calls {
                counts[slot[c as usize]] += 1;
                paid += price[c as usize];
            }
            let body = (parsed - paid) / S;
            let (index_bits, next) = index_code(code, &counts);
            let bits = library_bits as f64 + body as f64 + index_bits;
            if best.as_ref().is_none_or(|b| bits < b.bits) {
                best = Some(Score { bits, library_bits, index_bits, counts });
            }
            if code == Code::Fixed || next == current {
                break;
            }
            current = next;
        }
        best.expect("at least one round")
    }

    /// Per-program costs under the fixed-width code with the index width of `members`.
    fn fixed_costs(&self, members: &[usize]) -> Vec<u64> {
        let price = self.fixed_price(members, width(members.len()));
        let mut s = Scratch::default();
        let mut calls = Vec::new();
        self.programs.iter().map(|p| p.parse(&price, &mut s, &mut calls) / S).collect()
    }

    fn fixed_price(&self, members: &[usize], w: u64) -> Vec<u64> {
        let mut price = vec![u64::MAX; self.pool.len()];
        for &m in members {
            price[m] = w * S;
        }
        price
    }

    /// The fixed-width length of `held` plus one candidate, re-parsing only the programs the
    /// candidate applies to when the index width does not change.
    fn fixed_step(&self, members: &[usize], costs: &[u64], added: usize, s: &mut Scratch) -> u64 {
        let w = width(members.len() + 1);
        let mut price = self.fixed_price(members, w);
        price[added] = w * S;
        let library = self.library_bits(members) - gamma_len(members.len() as u64 + 1)
            + gamma_len(members.len() as u64 + 2)
            + self.def_bits[added];
        let mut calls = Vec::new();
        let body: u64 = if w == width(members.len()) {
            let mut body: u64 = costs.iter().sum();
            for &p in &self.touched[added] {
                body = body - costs[p] + self.programs[p].parse(&price, s, &mut calls) / S;
            }
            body
        } else {
            self.programs.iter().map(|p| p.parse(&price, s, &mut calls) / S).sum()
        };
        library + body
    }
}

pub struct Acquired {
    /// Held definitions and the newly retained ones.
    pub members: Vec<usize>,
    pub library: Library,
    pub new: Vec<usize>,
    pub before: f64,
    pub after: Score,
    pub scored: u64,
    pub micros: f64,
}

/// Greedy selection by description length from `held`, adding the candidate that gives the least
/// length until none shortens it; ties go to the smaller identifier. Every open candidate is scored
/// at every step: the objective has no diminishing returns, so no earlier score bounds a later one.
///
/// `across` is `select_across` for the fixed-width code: when nothing helps, go on adding the best up
/// to the next power of two and keep the additions if the length falls below the best so far.
pub fn acquire(corpus: &Corpus, held: &[Def], code: Code, across: bool, threads: usize) -> Acquired {
    assert!(!across || code == Code::Fixed, "only the fixed-width code has steps to look across");
    assert!(corpus.nested.is_none() || code != Code::Fixed, "the incremental step assumes flat bodies");
    let started = Instant::now();
    let held: Vec<usize> = held.iter().map(|d| corpus.index_of(&d.id)).collect();
    let mut members = held.clone();
    let before = corpus.score(&members, code).bits;
    let (mut best, mut scored) = (before, 1u64);
    let mut kept = members.len();
    let mut limit: Option<usize> = None;
    loop {
        if limit.is_some_and(|l| members.len() >= l) {
            break;
        }
        let open: Vec<usize> = (0..corpus.pool.len()).filter(|i| !members.contains(i)).collect();
        if open.is_empty() {
            break;
        }
        scored += open.len() as u64;
        let costs = if code == Code::Fixed { corpus.fixed_costs(&members) } else { Vec::new() };
        // The least (length, identifier) is the same however the candidates are divided.
        let step = std::thread::scope(|scope| {
            let workers: Vec<_> = open
                .chunks(open.len().div_ceil(threads.max(1)).max(1))
                .map(|chunk| {
                    let (members, costs) = (&members, &costs);
                    scope.spawn(move || {
                        let mut s = Scratch::default();
                        let mut trial = members.clone();
                        chunk
                            .iter()
                            .map(|&c| {
                                let bits = if code == Code::Fixed {
                                    corpus.fixed_step(members, costs, c, &mut s) as f64
                                } else {
                                    trial.push(c);
                                    let bits = corpus.score(&trial, code).bits;
                                    trial.pop();
                                    bits
                                };
                                (bits, c)
                            })
                            .min_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)))
                    })
                })
                .collect();
            workers
                .into_iter()
                .filter_map(|w| w.join().expect("scorer"))
                .min_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)))
        });
        let Some((bits, c)) = step else { break };
        if bits < best - 1e-9 {
            best = bits;
            members.push(c);
            kept = members.len();
            limit = None;
        } else if across {
            if limit.is_none() {
                limit = Some((members.len() + 1).next_power_of_two());
            }
            members.push(c);
        } else {
            break;
        }
    }
    members.truncate(kept);
    Acquired {
        new: members[held.len()..].to_vec(),
        library: corpus.library(&members),
        before,
        after: corpus.score(&members, code),
        members,
        scored,
        micros: started.elapsed().as_secs_f64() * 1e6,
    }
}
