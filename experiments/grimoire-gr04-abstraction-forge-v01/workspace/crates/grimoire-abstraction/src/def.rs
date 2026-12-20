//! Immutable definitions, identity, dependency validation, resource accounting and expansion.

use std::collections::{BTreeMap, BTreeSet};

use grimoire_k0::canon::{signature_identity, tagged};
use grimoire_k0::ident::{DEFAULT_BUDGET, MAX_BINDER_DEPTH, MAX_CANONICAL_BYTES, MAX_DEPTH, MAX_NODES};
use grimoire_k0::registry::Snapshot;
use grimoire_k0::types::Type;
use grimoire_k0::validate::validate_closed;

use crate::node::{Node, T};

pub const MAX_PARAMS: usize = 8;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Reject {
    Arity,
    UnusedParameter,
    ParameterType,
    FreeVariable,
    CallInsideTemplate,
    UnknownDependency,
    DependencyCycle,
    IdentityMismatch,
    ArgumentCount,
    ArgumentType,
    /// The instance loses an operand to deduplication (A1, D3).
    Degenerate,
    /// A declared pre-normalization policy bound, not semantic invalidity.
    ResourceRefused(&'static str),
    Kernel(String),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Def {
    pub id: String,
    pub params: Vec<Type>,
    pub body: Node,
}

impl Def {
    /// Builds a definition in canonical form: the least encoding over parameter renamings, operands
    /// sorted after renaming. `signatures` supplies the digests that enter the identity.
    pub fn new(body: &Node, signatures: &BTreeMap<String, String>) -> Result<Def, Reject> {
        let mut order: Vec<(usize, Type)> = Vec::new();
        let mut bad = None;
        body.visit_terms(0, &mut |d, t| match t {
            T::Param(i, ty) => match order.iter().find(|x| x.0 == *i) {
                Some(x) if x.1 != *ty => bad = Some(Reject::ParameterType),
                Some(_) => {}
                None => order.push((*i, *ty)),
            },
            T::Var(i, _) if *i >= d => bad = Some(Reject::FreeVariable),
            _ => {}
        });
        if let Some(r) = bad {
            return Err(r);
        }
        let k = order.len();
        if k > MAX_PARAMS {
            return Err(Reject::Arity);
        }
        let mut best: Option<(String, Vec<Type>, Node)> = None;
        let mut perm: Vec<usize> = (0..k).collect();
        permutations(&mut perm, 0, &mut |p| {
            let renamed = body.map_terms(0, &mut |_, t| match t {
                T::Param(i, ty) => {
                    let at = order.iter().position(|x| x.0 == *i).expect("seen");
                    T::Param(p[at], *ty)
                }
                other => other.clone(),
            });
            let (norm, lost) = renamed.normalize();
            if lost {
                return;
            }
            let mut params = vec![Type::Entity; k];
            for (at, (_, ty)) in order.iter().enumerate() {
                params[p[at]] = *ty;
            }
            let key = format!(
                "{}|{}",
                params.iter().map(|t| t.name()).collect::<Vec<_>>().join(","),
                norm.encode()
            );
            if best.as_ref().is_none_or(|b| key < b.0) {
                best = Some((key, params, norm));
            }
        });
        let (key, params, body) = best.ok_or(Reject::Degenerate)?;
        let id = identity(&key, &body, signatures);
        Ok(Def { id, params, body })
    }

    pub fn deps(&self) -> BTreeSet<String> {
        let mut out = BTreeSet::new();
        collect_deps(&self.body, &mut out);
        out
    }
}

fn collect_deps(n: &Node, out: &mut BTreeSet<String>) {
    if let Node::Call { def, .. } = n {
        out.insert(def.clone());
    }
    for c in n.children() {
        collect_deps(c, out);
    }
}

fn identity(key: &str, body: &Node, signatures: &BTreeMap<String, String>) -> String {
    let mut preds = BTreeSet::new();
    collect_preds(body, &mut preds);
    let mut text = String::from(key);
    for p in preds {
        text.push_str(&format!("\nsig {p} {}", signatures.get(&p).map_or("-", |s| s)));
    }
    let mut deps = BTreeSet::new();
    collect_deps(body, &mut deps);
    for d in deps {
        text.push_str(&format!("\ndep {d}"));
    }
    tagged("grimoire.gr04.def.v1", &text)
}

fn collect_preds(n: &Node, out: &mut BTreeSet<String>) {
    if let Node::Rel { pred, .. } = n {
        out.insert(pred.clone());
    }
    for c in n.children() {
        collect_preds(c, out);
    }
}

pub fn signature_digests(snap: &Snapshot) -> BTreeMap<String, String> {
    snap.predicate_keys()
        .map(|k| (k.clone(), signature_identity(snap.predicate(k).expect("declared"))))
        .collect()
}

pub fn permutations(items: &mut Vec<usize>, at: usize, f: &mut impl FnMut(&[usize])) {
    if at == items.len() {
        f(items);
        return;
    }
    for i in at..items.len() {
        items.swap(at, i);
        permutations(items, at + 1, f);
        items.swap(at, i);
    }
}

/// Saturating pre-normalization bounds of an expansion.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Bounds {
    pub syntax_nodes: u64,
    pub list_depth: u64,
    pub binder_depth: u64,
    pub bytes: u64,
    pub steps: u64,
    /// Occurrences of parameter words that an argument will replace.
    pub param_uses: u64,
}

/// An ordered set of definitions whose dependencies all precede their users.
#[derive(Debug, Clone, Default)]
pub struct Library {
    defs: Vec<Def>,
}

impl Library {
    pub fn defs(&self) -> &[Def] {
        &self.defs
    }

    pub fn len(&self) -> usize {
        self.defs.len()
    }

    pub fn is_empty(&self) -> bool {
        self.defs.is_empty()
    }

    pub fn get(&self, id: &str) -> Option<&Def> {
        self.defs.iter().find(|d| d.id == id)
    }

    /// The chosen definitions, keeping only those whose dependencies were also chosen.
    pub fn subset(&self, keep: impl Fn(&Def) -> bool) -> Library {
        let mut out = Library::default();
        for d in &self.defs {
            if keep(d) && d.deps().iter().all(|x| out.get(x).is_some()) {
                out.defs.push(d.clone());
            }
        }
        out
    }

    /// Admits a definition whose dependencies are already present. Re-admission is a no-op.
    pub fn admit(&mut self, def: Def, signatures: &BTreeMap<String, String>) -> Result<(), Reject> {
        let rebuilt = Def::new(&def.body, signatures)?;
        if rebuilt.id != def.id || rebuilt.body != def.body || rebuilt.params != def.params {
            return Err(Reject::IdentityMismatch);
        }
        if def.deps().iter().any(|d| self.get(d).is_none()) {
            return Err(Reject::UnknownDependency);
        }
        if self.get(&def.id).is_none() {
            self.defs.push(def);
        }
        Ok(())
    }

    pub fn from_defs(defs: &[Def], signatures: &BTreeMap<String, String>) -> Result<Library, Reject> {
        let mut lib = Library::default();
        for d in defs {
            lib.admit(d.clone(), signatures)?;
        }
        Ok(lib)
    }

    /// The definition's body with every nested call expanded, parameters left symbolic.
    pub fn flat_body(&self, id: &str) -> Result<Node, Reject> {
        let d = self.get(id).ok_or(Reject::UnknownDependency)?;
        self.inline_calls(&d.body)
    }

    fn inline_calls(&self, n: &Node) -> Result<Node, Reject> {
        Ok(match n {
            Node::Call { def, args } => self.substitute(def, args)?,
            Node::Not(q) => Node::Not(Box::new(self.inline_calls(q)?)),
            Node::And(o) => Node::And(o.iter().map(|c| self.inline_calls(c)).collect::<Result<_, _>>()?),
            Node::Or(o) => Node::Or(o.iter().map(|c| self.inline_calls(c)).collect::<Result<_, _>>()?),
            Node::Quant { forall, domain, var_ty, body } => Node::Quant {
                forall: *forall,
                domain: domain.clone(),
                var_ty: *var_ty,
                body: Box::new(self.inline_calls(body)?),
            },
            other => other.clone(),
        })
    }

    /// Capture-free substitution: an outer variable argument placed at binder depth `δ` inside the
    /// template is shifted by `δ`.
    fn substitute(&self, id: &str, args: &[T]) -> Result<Node, Reject> {
        let d = self.get(id).ok_or(Reject::UnknownDependency)?;
        if args.len() != d.params.len() {
            return Err(Reject::ArgumentCount);
        }
        if args.iter().zip(&d.params).any(|(a, p)| a.ty() != *p) {
            return Err(Reject::ArgumentType);
        }
        let body = self.inline_calls(&d.body)?;
        Ok(body.map_terms(0, &mut |depth, t| match t {
            T::Param(i, _) => match &args[*i] {
                T::Var(j, ty) => T::Var(j + depth, *ty),
                other => other.clone(),
            },
            other => other.clone(),
        }))
    }

    /// Bounds computed on the dependency graph without building the expansion.
    /// One pass over the definitions in dependency order, so a shared dependency is costed once.
    pub fn bounds(&self, id: &str, snap: &Snapshot, ctx: &str) -> Result<Bounds, Reject> {
        let mut known = BTreeMap::new();
        for d in &self.defs {
            let b = self.bounds_of(&d.body, snap, ctx, &known)?;
            if d.id == id {
                return Ok(b);
            }
            known.insert(d.id.as_str(), b);
        }
        Err(Reject::UnknownDependency)
    }

    fn bounds_of(
        &self,
        n: &Node,
        snap: &Snapshot,
        ctx: &str,
        known: &BTreeMap<&str, Bounds>,
    ) -> Result<Bounds, Reject> {
        // Syntax nodes of this node alone, counted as the kernel reader counts them.
        let term_nodes = |t: &T| match t {
            T::Var(..) | T::Param(..) => 1u64,
            T::Ref(_) => 3,
            T::Lit(_) => 4,
        };
        if let Node::Call { def, args } = n {
            let mut b = *known.get(def.as_str()).ok_or(Reject::UnknownDependency)?;
            // Arguments replace parameter words; allow the largest argument for each occurrence.
            let longest = args.iter().map(|a| a.encode().len() as u64).max().unwrap_or(0);
            let widest = args.iter().map(&term_nodes).max().unwrap_or(1);
            b.bytes = b.bytes.saturating_add(b.param_uses.saturating_mul(longest));
            b.syntax_nodes = b.syntax_nodes.saturating_add(b.param_uses.saturating_mul(widest - 1));
            if !args.iter().any(|a| matches!(a, T::Param(..))) {
                b.param_uses = 0;
            }
            return Ok(b);
        }
        let own: u64 = match n {
            Node::True | Node::False => 1,
            Node::Rel { args, .. } => {
                3 + args.iter().map(|(_, t)| 2 + term_nodes(t)).sum::<u64>()
            }
            Node::Type { term, .. } => 3 + term_nodes(term),
            Node::Equal(a, b) => 2 + term_nodes(a) + term_nodes(b),
            Node::Not(_) | Node::And(_) | Node::Or(_) => 2,
            Node::Quant { .. } => 4,
            Node::Call { .. } => 0,
        };
        let own_depth: u64 = match n {
            Node::True | Node::False => 0,
            Node::Rel { args, .. } => 1 + u64::from(!args.is_empty()) * 2,
            Node::Type { .. } | Node::Equal(..) => 2,
            _ => 1,
        };
        let shallow = match n {
            Node::Not(_) => "(not )".len(),
            Node::And(o) => "(and)".len() + o.len(),
            Node::Or(o) => "(or)".len() + o.len(),
            Node::Quant { domain, .. } => "(forall  )".len() + domain.len(),
            leaf => leaf.encode().len(),
        } as u64;
        let mut out = Bounds {
            syntax_nodes: own,
            list_depth: own_depth,
            binder_depth: 0,
            bytes: shallow,
            steps: 1,
            param_uses: n.terms().iter().filter(|t| matches!(t, T::Param(..))).count() as u64,
        };
        let mut deepest = 0;
        for c in n.children() {
            let b = self.bounds_of(c, snap, ctx, known)?;
            out.syntax_nodes = out.syntax_nodes.saturating_add(b.syntax_nodes);
            out.bytes = out.bytes.saturating_add(b.bytes);
            out.steps = out.steps.saturating_add(b.steps);
            out.param_uses = out.param_uses.saturating_add(b.param_uses);
            out.binder_depth = out.binder_depth.max(b.binder_depth);
            deepest = deepest.max(b.list_depth);
        }
        out.list_depth = out.list_depth.max(deepest.saturating_add(u64::from(!n.children().is_empty())));
        if let Node::Quant { domain, .. } = n {
            let size = snap
                .domain(ctx, domain)
                .ok_or_else(|| Reject::Kernel("UNKNOWN_DOMAIN".into()))?
                .members
                .len() as u64;
            out.binder_depth += 1;
            // steps already holds 1 + body; each member costs one iteration plus the body.
            out.steps = 1u64.saturating_add(size.saturating_mul(out.steps));
        }
        Ok(out)
    }

    /// Bounds for any admissible argument vector: each parameter occurrence may be replaced by the
    /// longest term of its type.
    pub fn check_bounds(&self, id: &str, snap: &Snapshot, ctx: &str) -> Result<Bounds, Reject> {
        let mut b = self.bounds(id, snap, ctx)?;
        let d = self.get(id).ok_or(Reject::UnknownDependency)?;
        let longest = d
            .params
            .iter()
            .map(|t| match t {
                Type::Entity => 70,
                Type::Bool => 18,
                Type::I64 | Type::U64 => 32,
                Type::Str => 528,
            })
            .max()
            .unwrap_or(0);
        b.syntax_nodes = b.syntax_nodes.saturating_add(b.param_uses.saturating_mul(3));
        b.bytes = b.bytes.saturating_add(b.param_uses.saturating_mul(longest));
        for (over, name) in [
            (b.syntax_nodes > MAX_NODES as u64, "NODES"),
            (b.list_depth > MAX_DEPTH as u64, "DEPTH"),
            (b.binder_depth > MAX_BINDER_DEPTH as u64, "BINDER_DEPTH"),
            (b.bytes > MAX_CANONICAL_BYTES as u64, "CANONICAL"),
            (b.steps > DEFAULT_BUDGET, "STEPS"),
        ] {
            if over {
                return Err(Reject::ResourceRefused(name));
            }
        }
        Ok(b)
    }

    /// The canonical open or closed subprogram denoted by one application.
    pub fn instantiate(&self, id: &str, args: &[T]) -> Result<Node, Reject> {
        let built = self.substitute(id, args)?;
        let (norm, lost) = built.normalize();
        if lost {
            return Err(Reject::Degenerate);
        }
        Ok(norm)
    }

    /// Expands a whole encoding (calls anywhere) into a canonical program. Operand overlap between
    /// separate applications is deduplicated and permitted.
    pub fn expand(&self, enc: &Node) -> Result<Node, Reject> {
        Ok(self.expand_inner(enc)?.normalize().0)
    }

    fn expand_inner(&self, n: &Node) -> Result<Node, Reject> {
        Ok(match n {
            Node::Call { def, args } => self.instantiate(def, args)?,
            Node::Not(q) => Node::Not(Box::new(self.expand_inner(q)?)),
            Node::And(o) => Node::And(o.iter().map(|c| self.expand_inner(c)).collect::<Result<_, _>>()?),
            Node::Or(o) => Node::Or(o.iter().map(|c| self.expand_inner(c)).collect::<Result<_, _>>()?),
            Node::Quant { forall, domain, var_ty, body } => Node::Quant {
                forall: *forall,
                domain: domain.clone(),
                var_ty: *var_ty,
                body: Box::new(self.expand_inner(body)?),
            },
            other => other.clone(),
        })
    }

    /// Expansion certificate: the built source is accepted by the kernel and its canonical form is
    /// the expected program.
    pub fn verify(expanded: &Node, expected: &Node, snap: &Snapshot, ctx: &str) -> Result<(), Reject> {
        let cp = validate_closed(&expanded.source(), snap, ctx)
            .map_err(|e| Reject::Kernel(format!("{e}")))?;
        if cp.canonical() == expected.encode() {
            Ok(())
        } else {
            Err(Reject::Kernel(format!("canonical mismatch: {}", cp.canonical())))
        }
    }
}

/// Checks a submitted graph of labelled templates for cycles and unknown labels, returning an order
/// in which every dependency precedes its users. Identity hashing alone does not establish this.
pub fn dependency_order(graph: &BTreeMap<String, Node>) -> Result<Vec<String>, Reject> {
    fn visit(
        label: &str,
        graph: &BTreeMap<String, Node>,
        state: &mut BTreeMap<String, bool>,
        out: &mut Vec<String>,
    ) -> Result<(), Reject> {
        match state.get(label) {
            Some(true) => return Ok(()),
            Some(false) => return Err(Reject::DependencyCycle),
            None => {}
        }
        let body = graph.get(label).ok_or(Reject::UnknownDependency)?;
        state.insert(label.to_string(), false);
        let mut deps = BTreeSet::new();
        collect_deps(body, &mut deps);
        for d in deps {
            visit(&d, graph, state, out)?;
        }
        state.insert(label.to_string(), true);
        out.push(label.to_string());
        Ok(())
    }
    let mut state = BTreeMap::new();
    let mut out = Vec::new();
    for label in graph.keys() {
        visit(label, graph, &mut state, &mut out)?;
    }
    Ok(out)
}
