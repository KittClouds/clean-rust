//! Anti-unification of two templates modulo operand order under `AND`/`OR`.
//!
//! Both inputs are subtrees or earlier templates: a parameter on either side is an opaque value.
//! For one operand alignment the result is the unique minimum-parameter template: positions share a
//! parameter exactly when their pairs of terms are equal. Different alignments give different
//! templates, all of which are returned.

use std::collections::BTreeSet;

use crate::node::{Node, T};

pub const MAX_OPERANDS: usize = 8;
pub const MAX_ALIGNMENTS: usize = 100_000;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Generalizations {
    /// Distinct by encoding, parameters numbered in traversal order.
    pub templates: Vec<Node>,
    /// The alignment bound was reached; the set may be missing templates.
    pub incomplete: bool,
}

/// Terms erased, term types kept. Equal skeletons are necessary for a common template.
pub fn skeleton(n: &Node) -> String {
    let erased = n.map_terms(0, &mut |_, t| T::Param(0, t.ty()));
    fn sorted(n: &Node) -> String {
        match n {
            Node::And(o) | Node::Or(o) => {
                let mut parts: Vec<String> = o.iter().map(sorted).collect();
                parts.sort();
                format!("({} {})", if matches!(n, Node::And(_)) { "and" } else { "or" }, parts.join(" "))
            }
            Node::Not(q) => format!("(not {})", sorted(q)),
            Node::Quant { forall, domain, body, .. } => {
                format!("({} {domain} {})", if *forall { "forall" } else { "exists" }, sorted(body))
            }
            leaf => leaf.encode(),
        }
    }
    sorted(&erased)
}

/// A paired tree: the same shape as both inputs, with pairs at term positions.
#[derive(Clone)]
enum Paired {
    Leaf(Node, Vec<(usize, T, T)>),
    Not(Box<Paired>),
    And(Vec<Paired>),
    Or(Vec<Paired>),
    Quant(bool, String, grimoire_k0::types::Type, Box<Paired>),
}

struct Budget {
    left: usize,
    incomplete: bool,
}

fn pairings(a: &Node, b: &Node, depth: usize, budget: &mut Budget) -> Vec<Paired> {
    match (a, b) {
        (Node::True, Node::True) | (Node::False, Node::False) => vec![Paired::Leaf(a.clone(), vec![])],
        (Node::Rel { pred: p, args: x }, Node::Rel { pred: q, args: y }) if p == q && x.len() == y.len() => {
            let pairs = x.iter().zip(y).map(|(s, t)| (depth, s.1.clone(), t.1.clone())).collect();
            vec![Paired::Leaf(a.clone(), pairs)]
        }
        (Node::Type { term: s, concept: c }, Node::Type { term: t, concept: d }) if c == d => {
            vec![Paired::Leaf(a.clone(), vec![(depth, s.clone(), t.clone())])]
        }
        (Node::Equal(s, u), Node::Equal(t, v)) => {
            vec![Paired::Leaf(a.clone(), vec![(depth, s.clone(), t.clone()), (depth, u.clone(), v.clone())])]
        }
        (Node::Not(x), Node::Not(y)) => pairings(x, y, depth, budget)
            .into_iter()
            .map(|p| Paired::Not(Box::new(p)))
            .collect(),
        (
            Node::Quant { forall: f, domain: d, var_ty, body: x },
            Node::Quant { forall: g, domain: e, body: y, .. },
        ) if f == g && d == e => pairings(x, y, depth + 1, budget)
            .into_iter()
            .map(|p| Paired::Quant(*f, d.clone(), *var_ty, Box::new(p)))
            .collect(),
        (Node::And(x), Node::And(y)) | (Node::Or(x), Node::Or(y)) if x.len() == y.len() => {
            if x.len() > MAX_OPERANDS {
                budget.incomplete = true;
                return vec![];
            }
            let conj = matches!(a, Node::And(_));
            let mut out = Vec::new();
            let mut used = vec![false; y.len()];
            let mut chosen = Vec::with_capacity(x.len());
            assign(x, y, depth, &mut used, &mut chosen, budget, &mut out);
            out.into_iter()
                .map(|ops| if conj { Paired::And(ops) } else { Paired::Or(ops) })
                .collect()
        }
        _ => vec![],
    }
}

fn assign(
    x: &[Node],
    y: &[Node],
    depth: usize,
    used: &mut [bool],
    chosen: &mut Vec<Paired>,
    budget: &mut Budget,
    out: &mut Vec<Vec<Paired>>,
) {
    let at = chosen.len();
    if at == x.len() {
        if budget.left == 0 {
            budget.incomplete = true;
        } else {
            budget.left -= 1;
            out.push(chosen.clone());
        }
        return;
    }
    for j in 0..y.len() {
        if used[j] || budget.incomplete || skeleton(&x[at]) != skeleton(&y[j]) {
            continue;
        }
        used[j] = true;
        for p in pairings(&x[at], &y[j], depth, budget) {
            chosen.push(p);
            assign(x, y, depth, used, chosen, budget, out);
            chosen.pop();
        }
        used[j] = false;
    }
}

/// Fills term positions. `None` when an inner-bound variable would have to generalize (capture).
fn build(p: &Paired, columns: &mut Vec<(T, T)>) -> Option<Node> {
    Some(match p {
        Paired::Leaf(shape, pairs) => {
            let mut terms = Vec::with_capacity(pairs.len());
            for (depth, s, t) in pairs {
                let inner = |x: &T| matches!(x, T::Var(i, _) if *i < *depth);
                let term = if inner(s) || inner(t) {
                    if s != t {
                        return None;
                    }
                    s.clone()
                } else {
                    // Outer variables are renamed relative to the template root.
                    let rel = |x: &T| match x {
                        T::Var(i, ty) => T::Var(i - depth, *ty),
                        other => other.clone(),
                    };
                    let (s, t) = (rel(s), rel(t));
                    if s == t && matches!(s, T::Ref(_) | T::Lit(_)) {
                        s
                    } else {
                        if s.ty() != t.ty() {
                            return None;
                        }
                        let ty = s.ty();
                        let key = (s, t);
                        let i = columns.iter().position(|c| *c == key).unwrap_or_else(|| {
                            columns.push(key);
                            columns.len() - 1
                        });
                        T::Param(i, ty)
                    }
                };
                terms.push(term);
            }
            let mut next = terms.into_iter();
            shape.map_terms(0, &mut |_, _| next.next().expect("one term per position"))
        }
        Paired::Not(q) => Node::Not(Box::new(build(q, columns)?)),
        Paired::And(o) => Node::And(o.iter().map(|c| build(c, columns)).collect::<Option<_>>()?),
        Paired::Or(o) => Node::Or(o.iter().map(|c| build(c, columns)).collect::<Option<_>>()?),
        Paired::Quant(forall, domain, var_ty, body) => Node::Quant {
            forall: *forall,
            domain: domain.clone(),
            var_ty: *var_ty,
            body: Box::new(build(body, columns)?),
        },
    })
}

pub fn anti_unify(a: &Node, b: &Node) -> Generalizations {
    let mut budget = Budget { left: MAX_ALIGNMENTS, incomplete: false };
    let mut seen = BTreeSet::new();
    let mut templates = Vec::new();
    for p in pairings(a, b, 0, &mut budget) {
        let mut columns = Vec::new();
        if let Some(t) = build(&p, &mut columns) {
            let (norm, lost) = t.normalize();
            if !lost && seen.insert(norm.encode()) {
                templates.push(norm);
            }
        }
    }
    Generalizations { templates, incomplete: budget.incomplete }
}
