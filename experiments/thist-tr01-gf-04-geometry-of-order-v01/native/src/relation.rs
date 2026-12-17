//! RelationAlgebra, open-world answers and a bounded typed traversal. A geometric or traversal candidate is
//! never an authoritative relation.

use std::collections::{BTreeMap, BTreeSet, VecDeque};

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, serde::Serialize)]
pub enum RelationId {
    Ancestor,
    Descendant,
    Parent,
    Child,
    Before,
    After,
    IsA,
    Supports,
    Causes,
    Contradicts,
    Similar,
}

pub const ALL: [RelationId; 11] = {
    use RelationId::*;
    [Ancestor, Descendant, Parent, Child, Before, After, IsA, Supports, Causes, Contradicts, Similar]
};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Symmetry {
    Symmetric,
    Antisymmetric,
    Unconstrained,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Closure {
    /// Self-composition is admitted within one interpretation context.
    TransitiveWithinContext,
    NotTransitive,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Reflexivity {
    Irreflexive,
    Reflexive,
    Unconstrained,
}

pub struct RelationContract {
    pub relation_id: RelationId,
    pub inverse: Option<RelationId>,
    pub symmetry: Symmetry,
    pub closure: Closure,
    pub reflexivity: Reflexivity,
    /// Admitted compositions (self then second) → result.
    pub composition_rules: Vec<(RelationId, RelationId)>,
}

pub fn contract(r: RelationId) -> RelationContract {
    use Closure::*;
    use Reflexivity::*;
    use RelationId::*;
    use Symmetry::*;
    let (inverse, symmetry, closure, reflexivity, rules) = match r {
        Ancestor => (Some(Descendant), Antisymmetric, TransitiveWithinContext, Irreflexive, vec![(Ancestor, Ancestor), (Parent, Ancestor)]),
        Descendant => (Some(Ancestor), Antisymmetric, TransitiveWithinContext, Irreflexive, vec![(Descendant, Descendant), (Child, Descendant)]),
        Parent => (Some(Child), Antisymmetric, NotTransitive, Irreflexive, vec![(Parent, Ancestor), (Ancestor, Ancestor)]),
        Child => (Some(Parent), Antisymmetric, NotTransitive, Irreflexive, vec![(Child, Descendant), (Descendant, Descendant)]),
        Before => (Some(After), Antisymmetric, TransitiveWithinContext, Irreflexive, vec![(Before, Before)]),
        After => (Some(Before), Antisymmetric, TransitiveWithinContext, Irreflexive, vec![(After, After)]),
        IsA => (None, Symmetry::Unconstrained, TransitiveWithinContext, Reflexive, vec![(IsA, IsA)]),
        Supports => (None, Symmetry::Unconstrained, NotTransitive, Reflexivity::Unconstrained, vec![]),
        Causes => (None, Symmetry::Unconstrained, NotTransitive, Reflexivity::Unconstrained, vec![]),
        Contradicts => (Some(Contradicts), Symmetric, NotTransitive, Irreflexive, vec![]),
        Similar => (Some(Similar), Symmetric, NotTransitive, Reflexive, vec![]),
    };
    RelationContract { relation_id: r, inverse, symmetry, closure, reflexivity, composition_rules: rules }
}

/// An admitted assertion with provenance. `context` is the timeline, taxonomy or document it holds in.
#[derive(Debug, Clone, PartialEq)]
pub struct Assertion {
    pub a: usize,
    pub rel: RelationId,
    pub b: usize,
    pub context: u32,
    pub evidence: &'static str,
}

#[derive(Debug, Clone, PartialEq)]
pub enum Obstruction {
    NoCompositionRule(RelationId, RelationId),
    ContextMismatch(u32, u32),
    MissingEvidence,
    Disconnected,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Inference {
    pub a: usize,
    pub rel: RelationId,
    pub b: usize,
    pub context: u32,
    pub provenance: Vec<&'static str>,
}

/// Fold an admitted path into one relation, or report the first obstruction.
pub fn compose(path: &[Assertion]) -> Result<Inference, Obstruction> {
    let first = path.first().ok_or(Obstruction::Disconnected)?;
    if first.evidence.is_empty() {
        return Err(Obstruction::MissingEvidence);
    }
    let mut acc = Inference { a: first.a, rel: first.rel, b: first.b, context: first.context, provenance: vec![first.evidence] };
    for s in &path[1..] {
        if s.a != acc.b {
            return Err(Obstruction::Disconnected);
        }
        if s.context != acc.context {
            return Err(Obstruction::ContextMismatch(acc.context, s.context));
        }
        if s.evidence.is_empty() {
            return Err(Obstruction::MissingEvidence);
        }
        let out = contract(acc.rel)
            .composition_rules
            .iter()
            .find(|(second, _)| *second == s.rel)
            .map(|&(_, out)| out)
            .ok_or(Obstruction::NoCompositionRule(acc.rel, s.rel))?;
        acc.rel = out;
        acc.b = s.b;
        acc.provenance.push(s.evidence);
    }
    Ok(acc)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Authority {
    AdmittedPositive,
    /// Only where a closed-world scope was declared for the relation.
    AdmittedNegative,
    Unknown,
    DomainIncompatible,
}

#[derive(Default)]
pub struct Store {
    pub positive: BTreeSet<(usize, RelationId, usize)>,
    /// Nodes among which a relation's assertions are declared complete.
    pub closed: BTreeMap<RelationId, BTreeSet<usize>>,
    /// Nodes admitted to a relation's domain; an absent entry means unrestricted.
    pub domain: BTreeMap<RelationId, BTreeSet<usize>>,
}

impl Store {
    pub fn assert(&mut self, a: usize, rel: RelationId, b: usize) {
        self.positive.insert((a, rel, b));
        if let Some(inv) = contract(rel).inverse {
            self.positive.insert((b, inv, a));
        }
    }
    pub fn authority(&self, a: usize, rel: RelationId, b: usize) -> Authority {
        if let Some(d) = self.domain.get(&rel) {
            if !d.contains(&a) || !d.contains(&b) {
                return Authority::DomainIncompatible;
            }
        }
        if self.positive.contains(&(a, rel, b)) {
            return Authority::AdmittedPositive;
        }
        match self.closed.get(&rel) {
            Some(s) if s.contains(&a) && s.contains(&b) => Authority::AdmittedNegative,
            _ => Authority::Unknown,
        }
    }
}

/// Operational limits. They constrain a traversal program, never the underlying order.
#[derive(Debug, Clone, Copy)]
pub struct Budget {
    pub max_hops: usize,
    pub max_results: usize,
    pub max_cost: f64,
}

/// Bounded breadth-first traversal; returns reached nodes and edges examined.
pub fn traverse(adj: &[Vec<(usize, f64)>], start: usize, b: Budget) -> (Vec<usize>, u64) {
    let mut best = vec![f64::INFINITY; adj.len()];
    best[start] = 0.0;
    let mut q = VecDeque::from([(start, 0usize, 0.0f64)]);
    let mut out = Vec::new();
    let mut examined = 0;
    while let Some((v, hops, cost)) = q.pop_front() {
        if hops == b.max_hops {
            continue;
        }
        for &(c, w) in &adj[v] {
            examined += 1;
            let nc = cost + w;
            if nc <= b.max_cost && nc < best[c] {
                if best[c].is_infinite() {
                    if out.len() == b.max_results {
                        return (out, examined);
                    }
                    out.push(c);
                }
                best[c] = nc;
                q.push_back((c, hops + 1, nc));
            }
        }
    }
    (out, examined)
}
