//! Rung V: acquisition that uses what was acquired before.
//!
//! A definition may be written with calls to smaller definitions. That changes what a definition
//! costs to hold and what a history looks like to anti-unification. It adds no meaning: every nested
//! definition has one complete expansion into the frozen primitive grammar, and only expansions are
//! ever matched or executed.
//!
//! No library, control or selection reads an evaluation task.

use std::collections::{BTreeMap, BTreeSet};

use grimoire_abstraction::antiunify::{anti_unify, skeleton};
use grimoire_abstraction::candidates::{MAX_CANDIDATES, minimal, relevant, sites};
use grimoire_abstraction::code::{Tables, encode_library, gamma_len, width};
use grimoire_abstraction::def::{Def, Library, Reject};
use grimoire_abstraction::node::{Node, T};
use grimoire_abstraction::rewrite::{Cost, Rewriter, matches};

pub type Signatures = BTreeMap<String, String>;

/// Marks a predicate that stands for a definition call. No kernel predicate can carry the name.
const CALL: char = '@';

/// Every call written as an atom whose predicate names the definition, so that anti-unification and
/// matching treat it as one opaque typed component.
pub fn to_atoms(n: &Node) -> Node {
    map(n, &|x| match x {
        Node::Call { def, args } => Some(Node::Rel {
            pred: format!("{CALL}{def}"),
            args: args.iter().enumerate().map(|(i, t)| (format!("p{i}"), t.clone())).collect(),
        }),
        _ => None,
    })
}

/// The inverse of `to_atoms`.
pub fn from_atoms(n: &Node) -> Node {
    map(n, &|x| match x {
        Node::Rel { pred, args } => pred
            .strip_prefix(CALL)
            .map(|def| Node::Call { def: def.to_string(), args: args.iter().map(|a| a.1.clone()).collect() }),
        _ => None,
    })
}

fn map(n: &Node, leaf: &impl Fn(&Node) -> Option<Node>) -> Node {
    if let Some(out) = leaf(n) {
        return out;
    }
    match n {
        Node::Not(q) => Node::Not(Box::new(map(q, leaf))),
        Node::And(o) => Node::And(o.iter().map(|c| map(c, leaf)).collect()),
        Node::Or(o) => Node::Or(o.iter().map(|c| map(c, leaf)).collect()),
        Node::Quant { forall, domain, var_ty, body } => Node::Quant {
            forall: *forall,
            domain: domain.clone(),
            var_ty: *var_ty,
            body: Box::new(map(body, leaf)),
        },
        other => other.clone(),
    }
}

/// Which rewrite of a history with held definitions is shown to anti-unification.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Covering {
    /// The cheapest encoding in bits.
    Bits,
    /// The encoding with fewest components.
    Components,
    /// Every single application on its own, one rewritten program each, beside the original.
    Each,
}

/// The history written with calls to `held`, calls as atoms. The original programs are not changed.
pub fn fold(programs: &[Node], held: &Library, tables: &Tables, how: Covering) -> Vec<Node> {
    match how {
        Covering::Bits | Covering::Components => {
            let cost = if how == Covering::Bits { Cost::Bits(tables) } else { Cost::Components };
            let mut rw = Rewriter::new(held, cost);
            programs.iter().map(|p| to_atoms(&rw.rewrite(p, 0).encoding)).collect()
        }
        Covering::Each => {
            let flat: Vec<(String, usize, Node)> = held
                .defs()
                .iter()
                .map(|d| (d.id.clone(), d.params.len(), held.expand(&d.body).expect("admitted")))
                .collect();
            let mut seen = BTreeSet::new();
            let mut out = Vec::new();
            for p in programs {
                let mut all = vec![p.clone()];
                all.extend(applications(p, &flat).into_iter().map(|n| to_atoms(&n)));
                out.extend(all.into_iter().filter(|n| seen.insert(n.encode())));
            }
            out
        }
    }
}

/// Every program obtained from `p` by writing one application of one definition as a call.
fn applications(p: &Node, flat: &[(String, usize, Node)]) -> Vec<Node> {
    let mut out = Vec::new();
    let call = |node: &Node| -> Vec<Node> {
        flat.iter()
            .filter_map(|(id, arity, template)| {
                matches(template, *arity, node).map(|args| Node::Call { def: id.clone(), args })
            })
            .collect()
    };
    out.extend(call(p));
    if let Node::And(ops) | Node::Or(ops) = p {
        let conj = matches!(p, Node::And(_));
        let joined = |v: Vec<Node>| if conj { Node::And(v) } else { Node::Or(v) };
        for mask in 1u32..(1 << ops.len().min(16)) - 1 {
            if mask.count_ones() < 2 {
                continue;
            }
            let (inside, rest): (Vec<usize>, Vec<usize>) = (0..ops.len()).partition(|i| mask >> i & 1 == 1);
            let part = joined(inside.iter().map(|&i| ops[i].clone()).collect());
            for c in call(&part) {
                let mut kept = vec![c];
                kept.extend(rest.iter().map(|&i| ops[i].clone()));
                out.push(joined(kept));
            }
        }
    }
    let children = p.children();
    for (at, child) in children.iter().enumerate() {
        for c in applications(child, flat) {
            let mut kids: Vec<Node> = children.iter().map(|k| (*k).clone()).collect();
            kids[at] = c;
            out.push(match p {
                Node::Not(_) => Node::Not(Box::new(kids.remove(0))),
                Node::And(_) => Node::And(kids),
                Node::Or(_) => Node::Or(kids),
                Node::Quant { forall, domain, var_ty, .. } => Node::Quant {
                    forall: *forall,
                    domain: domain.clone(),
                    var_ty: *var_ty,
                    body: Box::new(kids.remove(0)),
                },
                _ => unreachable!("only connectives have children"),
            });
        }
    }
    out
}

/// Candidates anti-unification finds in a rewritten history, each reduced to its expansion.
#[derive(Debug, Clone, Default)]
pub struct Extracted {
    /// Canonical flat definitions, in identifier order.
    pub defs: Vec<Def>,
    /// For each identifier, the distinct nested bodies it was found as.
    pub derivations: BTreeMap<String, BTreeSet<String>>,
    /// Templates whose expansion loses an operand, which the existing contract refuses.
    pub degenerate: usize,
    pub with_calls: usize,
    pub incomplete: bool,
    pub alignments: u64,
    pub micros: f64,
}

pub fn extract(folded: &[Node], held: &Library, sigs: &Signatures) -> Extracted {
    let started = std::time::Instant::now();
    let found = minimal(folded, sigs);
    let mut out = Extracted { incomplete: found.incomplete, alignments: found.alignments_attempted, ..Default::default() };
    let mut defs: BTreeMap<String, Def> = BTreeMap::new();
    for d in relevant(&found.defs, folded) {
        let body = from_atoms(&d.body);
        let calls = !dependencies(&body).is_empty();
        let flat = held.expand(&body).and_then(|x| Def::new(&x, sigs));
        match flat {
            Ok(f) => {
                out.with_calls += usize::from(calls);
                out.derivations.entry(f.id.clone()).or_default().insert(body.encode());
                defs.insert(f.id.clone(), f);
            }
            Err(Reject::Degenerate) => out.degenerate += 1,
            Err(e) => panic!("a candidate does not expand: {e:?}"),
        }
    }
    out.defs = defs.into_values().collect();
    out.micros = started.elapsed().as_secs_f64() * 1e6;
    out
}

fn dependencies(n: &Node) -> BTreeSet<String> {
    let mut out = BTreeSet::new();
    fn walk(n: &Node, out: &mut BTreeSet<String>) {
        if let Node::Call { def, .. } = n {
            out.insert(def.clone());
        }
        n.children().into_iter().for_each(|c| walk(c, out));
    }
    walk(n, &mut out);
    out
}

/// Every generalization of sets of same-shaped sites, with nothing pruned: what GR-04's generator
/// holds before it discards templates that have a more specific equal.
pub fn closure(programs: &[Node], sigs: &Signatures) -> (BTreeSet<String>, bool) {
    let mut groups: BTreeMap<String, Vec<Node>> = BTreeMap::new();
    let mut seen = BTreeSet::new();
    for (_, s) in sites(programs) {
        if seen.insert(s.encode()) {
            groups.entry(skeleton(&s)).or_default().push(s);
        }
    }
    let mut ids = BTreeSet::new();
    let mut incomplete = false;
    for group in groups.values() {
        let mut found: Vec<Node> = Vec::new();
        let mut keys = BTreeSet::new();
        for s in group {
            let g = anti_unify(s, s);
            incomplete |= g.incomplete;
            found.extend(g.templates.into_iter().filter(|t| keys.insert(t.encode())));
        }
        let mut at = 0;
        while at < found.len() && found.len() <= MAX_CANDIDATES {
            for s in group {
                let g = anti_unify(&found[at], s);
                incomplete |= g.incomplete;
                found.extend(g.templates.into_iter().filter(|t| keys.insert(t.encode())));
            }
            at += 1;
        }
        incomplete |= found.len() > MAX_CANDIDATES;
        ids.extend(found.iter().filter_map(|t| Def::new(t, sigs).ok()).map(|d| d.id));
    }
    (ids, incomplete)
}

/// A flat library written hierarchically.
#[derive(Debug, Clone)]
pub struct Hierarchy {
    /// Nested definitions, each after everything it calls.
    pub library: Library,
    /// `(identifier of the expansion, identifier of the nested definition)` in library order.
    pub pairs: Vec<(String, String)>,
    /// Length of the decodable library encoding.
    pub bits: u64,
    /// Longest chain of calls below each definition, in library order.
    pub depth: Vec<usize>,
    pub calls: usize,
}

struct Callee {
    id: String,
    arity: usize,
    flat: Node,
    size: usize,
    depth: usize,
}

struct Encoder<'a> {
    tables: &'a Tables,
    callees: &'a [Callee],
    /// Only callees with fewer atoms than this.
    below: usize,
    /// Definitions written before this one: the width of a call index.
    index: usize,
    arity: usize,
}

impl Encoder<'_> {
    fn term(&self, t: &T, depth: usize) -> u64 {
        2 + match t {
            T::Ref(_) => width(self.tables.entities.len()),
            T::Lit(_) => width(self.tables.literals.len()),
            T::Var(..) => width(depth),
            T::Param(..) => width(self.arity),
        }
    }

    fn own(&self, n: &Node, depth: usize) -> u64 {
        let t = self.tables;
        4 + match n {
            Node::True | Node::False | Node::Not(_) => 0,
            Node::Rel { args, .. } => width(t.preds.len()) + args.iter().map(|a| self.term(&a.1, depth)).sum::<u64>(),
            Node::Type { term, .. } => self.term(term, depth) + width(t.concepts.len()),
            Node::Equal(a, b) => self.term(a, depth) + self.term(b, depth),
            Node::And(o) | Node::Or(o) => gamma_len(o.len() as u64 - 1),
            Node::Quant { .. } => width(t.domains.len()),
            Node::Call { args, .. } => width(self.index) + args.iter().map(|a| self.term(a, depth)).sum::<u64>(),
        }
    }

    fn call(&self, node: &Node, depth: usize) -> Option<(u64, Node)> {
        self.callees
            .iter()
            .filter(|c| c.size < self.below)
            .filter_map(|c| {
                let args = matches(&c.flat, c.arity, node)?;
                let call = Node::Call { def: c.id.clone(), args };
                Some((self.own(&call, depth), call))
            })
            .min_by_key(|x| x.0)
    }

    /// The cheapest way to write `node`, with its length.
    fn write(&self, node: &Node, depth: usize) -> (u64, Node) {
        let inner = depth + usize::from(matches!(node, Node::Quant { .. }));
        let parts: Vec<(u64, Node)> = node.children().into_iter().map(|c| self.write(c, inner)).collect();
        let below: Vec<Node> = parts.iter().map(|p| p.1.clone()).collect();
        let inline = match node {
            Node::Not(_) => Node::Not(Box::new(below[0].clone())),
            Node::And(_) => Node::And(below),
            Node::Or(_) => Node::Or(below),
            Node::Quant { forall, domain, var_ty, .. } => Node::Quant {
                forall: *forall,
                domain: domain.clone(),
                var_ty: *var_ty,
                body: Box::new(below[0].clone()),
            },
            leaf => leaf.clone(),
        };
        let mut best = (self.own(&inline, depth) + parts.iter().map(|p| p.0).sum::<u64>(), inline);
        if let Some(c) = self.call(node, depth).filter(|c| c.0 < best.0) {
            best = c;
        }
        if let Node::And(ops) | Node::Or(ops) = node {
            let conj = matches!(node, Node::And(_));
            if let Some(c) = self.cover(conj, ops, &parts, depth).filter(|c| c.0 < best.0) {
                best = c;
            }
        }
        best
    }

    /// Every partition of the operands into components, by exhaustive recursion on the first operand
    /// not yet covered. Bodies are small; this is deliberately not the selector's dynamic program.
    fn cover(&self, conj: bool, ops: &[Node], parts: &[(u64, Node)], depth: usize) -> Option<(u64, Node)> {
        let n = ops.len();
        let mut comps: Vec<(u32, u64, Node)> = (0..n).map(|i| (1 << i, parts[i].0, parts[i].1.clone())).collect();
        for mask in 1u32..(1 << n) - 1 {
            if mask.count_ones() < 2 {
                continue;
            }
            let part: Vec<Node> = (0..n).filter(|i| mask >> i & 1 == 1).map(|i| ops[i].clone()).collect();
            let part = if conj { Node::And(part) } else { Node::Or(part) };
            if let Some((cost, call)) = self.call(&part, depth) {
                comps.push((mask, cost, call));
            }
        }
        if comps.len() == n {
            return None;
        }
        fn go(
            comps: &[(u32, u64, Node)],
            full: u32,
            mask: u32,
            cost: u64,
            used: &mut Vec<usize>,
            best: &mut Option<(u64, Vec<usize>)>,
        ) {
            if mask == full {
                let total = cost + 4 + gamma_len(used.len() as u64 - 1);
                if used.len() >= 2 && best.as_ref().is_none_or(|b| total < b.0) {
                    *best = Some((total, used.clone()));
                }
                return;
            }
            let first = (!mask).trailing_zeros();
            for (at, (m, c, _)) in comps.iter().enumerate() {
                // Disjoint: an instance in which two calls share an operand is refused.
                if m >> first & 1 == 1 && mask & m == 0 {
                    used.push(at);
                    go(comps, full, mask | m, cost + c, used, best);
                    used.pop();
                }
            }
        }
        let mut best = None;
        go(&comps, (1 << n) - 1, 0, 0, &mut Vec::new(), &mut best);
        best.map(|(total, used)| {
            let chosen: Vec<Node> = used.iter().map(|&i| comps[i].2.clone()).collect();
            (total, if conj { Node::And(chosen) } else { Node::Or(chosen) })
        })
    }
}

/// Writes a flat library hierarchically: definitions in order of atoms then identifier, each body in
/// its cheapest form over those before it. Every nested definition is checked against its expansion
/// and the whole against the decodable code.
pub fn nest(flat: &[Def], tables: &Tables, sigs: &Signatures) -> Hierarchy {
    let mut order: Vec<&Def> = flat.iter().collect();
    order.sort_by_key(|d| (d.body.cost(), d.id.clone()));
    let mut library = Library::default();
    let mut callees: Vec<Callee> = Vec::new();
    let mut pairs = Vec::new();
    let mut bits = gamma_len(order.len() as u64 + 1);
    let mut calls = 0;
    for (index, d) in order.iter().enumerate() {
        let size = d.body.cost();
        let encoder = Encoder { tables, callees: &callees, below: size, index, arity: d.params.len() };
        let (body_bits, body) = encoder.write(&d.body, 0);
        let k = d.params.len() as u64;
        bits += gamma_len(k + 1) + 3 * k + body_bits;
        let nested = Def::new(&body, sigs).expect("a written body is a definition");
        let depth = dependencies(&nested.body)
            .iter()
            .map(|id| 1 + callees.iter().find(|c| c.id == *id).expect("written earlier").depth)
            .max()
            .unwrap_or(0);
        calls += count_calls(&nested.body);
        library.admit(nested.clone(), sigs).expect("dependencies come first");
        let expansion = library.expand(&nested.body).expect("expands");
        let back = Def::new(&expansion, sigs).expect("an expansion is a definition");
        assert_eq!(back.id, d.id, "a nested definition must expand to the definition it encodes");
        pairs.push((d.id.clone(), nested.id.clone()));
        callees.push(Callee { id: nested.id.clone(), arity: nested.params.len(), flat: expansion, size, depth });
    }
    assert_eq!(encode_library(&library, tables).0.len() as u64, bits, "the length is that of the code");
    Hierarchy { depth: callees.iter().map(|c| c.depth).collect(), library, pairs, bits, calls }
}

fn count_calls(n: &Node) -> usize {
    usize::from(matches!(n, Node::Call { .. })) + n.children().into_iter().map(count_calls).sum::<usize>()
}
