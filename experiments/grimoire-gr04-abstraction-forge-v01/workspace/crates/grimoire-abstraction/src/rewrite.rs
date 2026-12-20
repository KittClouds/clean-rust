//! Matching and exact minimum-cost rewriting of a canonical program under a fixed library.
//!
//! One dynamic program serves both cost models: description bits and component cost. Under
//! `AND`/`OR` an application may cover a subset of the operands, and covers may overlap because the
//! kernel deduplicates, so the node is a minimum set cover.

use std::collections::HashMap;

use crate::code::{Tables, gamma_len, width};
use crate::def::Library;
use crate::node::{Node, T};

pub const MAX_COVER_OPERANDS: usize = 16;

#[derive(Clone, Copy)]
pub enum Cost<'a> {
    Components,
    Bits(&'a Tables),
}

/// Matches a flat template against a canonical subprogram. Returns the argument vector.
pub fn matches(template: &Node, arity: usize, program: &Node) -> Option<Vec<T>> {
    let mut args = vec![None; arity];
    if go(template, program, 0, &mut args) {
        args.into_iter().collect()
    } else {
        None
    }
}

fn term(t: &T, p: &T, depth: usize, args: &mut [Option<T>]) -> bool {
    match t {
        T::Param(i, ty) => {
            // The argument is relative to the template root and cannot use an inner binder.
            let arg = match p {
                T::Var(j, _) if *j < depth => return false,
                T::Var(j, ty) => T::Var(j - depth, *ty),
                other => other.clone(),
            };
            if arg.ty() != *ty {
                return false;
            }
            match &args[*i] {
                Some(a) => *a == arg,
                None => {
                    args[*i] = Some(arg);
                    true
                }
            }
        }
        other => other == p,
    }
}

fn go(t: &Node, p: &Node, depth: usize, args: &mut Vec<Option<T>>) -> bool {
    match (t, p) {
        (Node::True, Node::True) | (Node::False, Node::False) => true,
        (Node::Rel { pred: a, args: x }, Node::Rel { pred: b, args: y }) => {
            a == b && x.len() == y.len() && x.iter().zip(y).all(|(s, u)| term(&s.1, &u.1, depth, args))
        }
        (Node::Type { term: s, concept: c }, Node::Type { term: u, concept: d }) => {
            c == d && term(s, u, depth, args)
        }
        (Node::Equal(a, b), Node::Equal(c, d)) => term(a, c, depth, args) && term(b, d, depth, args),
        (Node::Not(a), Node::Not(b)) => go(a, b, depth, args),
        (
            Node::Quant { forall: f, domain: d, body: a, .. },
            Node::Quant { forall: g, domain: e, body: b, .. },
        ) => f == g && d == e && go(a, b, depth + 1, args),
        (Node::And(a), Node::And(b)) | (Node::Or(a), Node::Or(b)) => {
            a.len() == b.len() && operands(a, b, 0, &mut vec![false; b.len()], depth, args)
        }
        _ => false,
    }
}

fn operands(a: &[Node], b: &[Node], at: usize, used: &mut [bool], depth: usize, args: &mut Vec<Option<T>>) -> bool {
    if at == a.len() {
        return true;
    }
    for j in 0..b.len() {
        if used[j] {
            continue;
        }
        let saved = args.clone();
        used[j] = true;
        if go(&a[at], &b[j], depth, args) && operands(a, b, at + 1, used, depth, args) {
            return true;
        }
        used[j] = false;
        *args = saved;
    }
    false
}

#[derive(Debug, Clone)]
pub struct Rewrite {
    pub cost: u64,
    pub encoding: Node,
    /// A connective had more than 16 operands and was not covered exactly.
    pub incomplete: bool,
}

pub struct Rewriter<'a> {
    flat: Vec<(String, usize, Node)>,
    model: Cost<'a>,
    library_size: usize,
    memo: HashMap<(usize, Node), Rewrite>,
}

impl<'a> Rewriter<'a> {
    pub fn new(library: &Library, model: Cost<'a>) -> Self {
        let flat = library
            .defs()
            .iter()
            .map(|d| (d.id.clone(), d.params.len(), library.flat_body(&d.id).expect("admitted")))
            .collect();
        Rewriter { flat, model, library_size: library.len(), memo: HashMap::new() }
    }

    /// Prices definition indices as if the library held `n` definitions.
    pub fn indexed_as(mut self, n: usize) -> Self {
        self.library_size = n;
        self
    }

    fn term_bits(&self, t: &T, depth: usize, arity: usize) -> u64 {
        let Cost::Bits(tb) = self.model else { return 0 };
        2 + match t {
            T::Ref(_) => width(tb.entities.len()),
            T::Lit(_) => width(tb.literals.len()),
            T::Var(..) => width(depth),
            T::Param(..) => width(arity),
        }
    }

    /// Cost of the node itself, without proposition children.
    fn own(&self, n: &Node, depth: usize) -> u64 {
        let Cost::Bits(tb) = self.model else { return 1 };
        4 + match n {
            Node::True | Node::False | Node::Not(_) => 0,
            Node::Rel { args, .. } => {
                width(tb.preds.len()) + args.iter().map(|(_, t)| self.term_bits(t, depth, 0)).sum::<u64>()
            }
            Node::Type { term, .. } => self.term_bits(term, depth, 0) + width(tb.concepts.len()),
            Node::Equal(a, b) => self.term_bits(a, depth, 0) + self.term_bits(b, depth, 0),
            Node::And(o) | Node::Or(o) => gamma_len(o.len() as u64 - 1),
            Node::Quant { .. } => width(tb.domains.len()),
            Node::Call { args, .. } => {
                width(self.library_size) + args.iter().map(|t| self.term_bits(t, depth, 0)).sum::<u64>()
            }
        }
    }

    fn header(&self, k: usize) -> u64 {
        match self.model {
            Cost::Components => 1,
            Cost::Bits(_) => 4 + gamma_len(k as u64 - 1),
        }
    }

    fn call(&self, node: &Node, depth: usize) -> Option<(u64, Node)> {
        let mut best: Option<(u64, Node)> = None;
        for (id, arity, template) in &self.flat {
            let Some(args) = matches(template, *arity, node) else { continue };
            let call = Node::Call { def: id.clone(), args };
            let cost = self.own(&call, depth);
            if best.as_ref().is_none_or(|b| cost < b.0) {
                best = Some((cost, call));
            }
        }
        best
    }

    pub fn rewrite(&mut self, node: &Node, depth: usize) -> Rewrite {
        if let Some(r) = self.memo.get(&(depth, node.clone())) {
            return r.clone();
        }
        let mut incomplete = false;
        let inner = depth + usize::from(matches!(node, Node::Quant { .. }));
        let parts: Vec<Rewrite> = node.children().iter().map(|c| self.rewrite(c, inner)).collect();
        incomplete |= parts.iter().any(|p| p.incomplete);
        let enc: Vec<Node> = parts.iter().map(|p| p.encoding.clone()).collect();
        let inline = match node {
            Node::Not(_) => Node::Not(Box::new(enc[0].clone())),
            Node::And(_) => Node::And(enc.clone()),
            Node::Or(_) => Node::Or(enc.clone()),
            Node::Quant { forall, domain, var_ty, .. } => Node::Quant {
                forall: *forall,
                domain: domain.clone(),
                var_ty: *var_ty,
                body: Box::new(enc[0].clone()),
            },
            leaf => leaf.clone(),
        };
        let mut best = Rewrite {
            cost: self.own(&inline, depth) + parts.iter().map(|p| p.cost).sum::<u64>(),
            encoding: inline,
            incomplete: false,
        };
        if let Some((cost, encoding)) = self.call(node, depth) {
            if cost < best.cost {
                best = Rewrite { cost, encoding, incomplete: false };
            }
        }
        if let Node::And(ops) | Node::Or(ops) = node {
            if ops.len() > MAX_COVER_OPERANDS {
                incomplete = true;
            } else if let Some(cover) = self.cover(matches!(node, Node::And(_)), ops, &parts, depth) {
                if cover.cost < best.cost {
                    best = cover;
                }
            }
        }
        best.incomplete = incomplete;
        self.memo.insert((depth, node.clone()), best.clone());
        best
    }

    /// Minimum cover of the operand set by single operands and applications matching operand
    /// subsets. `f[mask][k]` is the least component cost of covering `mask` with `k` components.
    fn cover(&self, conj: bool, ops: &[Node], parts: &[Rewrite], depth: usize) -> Option<Rewrite> {
        let n = ops.len();
        let full: usize = (1 << n) - 1;
        let mut comps: Vec<(usize, u64, Node)> = (0..n)
            .map(|i| (1 << i, parts[i].cost, parts[i].encoding.clone()))
            .collect();
        for mask in 1..full {
            if (mask as u32).count_ones() < 2 {
                continue;
            }
            let subset: Vec<Node> =
                (0..n).filter(|i| mask >> i & 1 == 1).map(|i| ops[i].clone()).collect();
            let node = if conj { Node::And(subset) } else { Node::Or(subset) };
            if let Some((cost, call)) = self.call(&node, depth) {
                comps.push((mask, cost, call));
            }
        }
        if comps.len() == n {
            return None;
        }
        let mut f = vec![vec![u64::MAX; n + 1]; full + 1];
        let mut back = vec![vec![(0usize, 0usize); n + 1]; full + 1];
        f[0][0] = 0;
        for mask in 0..=full {
            for k in 0..n {
                if f[mask][k] == u64::MAX {
                    continue;
                }
                for (c, (m, cost, _)) in comps.iter().enumerate() {
                    let to = mask | m;
                    let v = f[mask][k] + cost;
                    if to != mask && v < f[to][k + 1] {
                        f[to][k + 1] = v;
                        back[to][k + 1] = (mask, c);
                    }
                }
            }
        }
        // One component covering everything is the whole-node application handled by the caller.
        let k = (2..=n)
            .filter(|k| f[full][*k] != u64::MAX)
            .min_by_key(|k| f[full][*k] + self.header(*k))?;
        let cost = f[full][k] + self.header(k);
        let (mut mask, mut left) = (full, k);
        let mut chosen = Vec::with_capacity(k);
        while left > 0 {
            let (prev, c) = back[mask][left];
            chosen.push(comps[c].2.clone());
            mask = prev;
            left -= 1;
        }
        chosen.reverse();
        let encoding = if conj { Node::And(chosen) } else { Node::Or(chosen) };
        Some(Rewrite { cost, encoding, incomplete: false })
    }
}

/// Least component cost of a canonical program under a library (`ℓ_L`).
pub fn component_cost(library: &Library, program: &Node) -> u64 {
    Rewriter::new(library, Cost::Components).rewrite(program, 0).cost
}
