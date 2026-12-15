//! One tree type for programs and templates. A program has no `Param` and no `Call`.
//! The encoding of a program is byte-identical to the kernel's canonical form.

use grimoire_k0::ir::{Prop, Term};
use grimoire_k0::registry::Snapshot;
use grimoire_k0::types::{Literal, Type};
use grimoire_k0::validate::validate_closed;

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub enum T {
    /// De Bruijn index, 0 = innermost binder.
    Var(usize, Type),
    Ref(String),
    Lit(Literal),
    Param(usize, Type),
}

// The kernel's literal type is not `Hash`; the canonical text is a faithful key.
impl std::hash::Hash for T {
    fn hash<H: std::hash::Hasher>(&self, state: &mut H) {
        self.encode().hash(state);
    }
}

impl T {
    pub fn ty(&self) -> Type {
        match self {
            T::Var(_, t) | T::Param(_, t) => *t,
            T::Ref(_) => Type::Entity,
            T::Lit(l) => l.ty(),
        }
    }

    pub fn encode(&self) -> String {
        match self {
            T::Var(i, _) => format!("(var {i})"),
            T::Ref(e) => format!("(ref {e})"),
            T::Lit(l) => l.canonical(),
            T::Param(i, t) => format!("(param {i} {})", t.name()),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub enum Node {
    True,
    False,
    /// `pred` is `NAME@VERSION`; `args` are sorted by role.
    Rel { pred: String, args: Vec<(String, T)> },
    Type { term: T, concept: String },
    Equal(T, T),
    Not(Box<Node>),
    And(Vec<Node>),
    Or(Vec<Node>),
    Quant { forall: bool, domain: String, var_ty: Type, body: Box<Node> },
    /// Application of an acquired definition. Present only in encodings and hierarchical templates.
    Call { def: String, args: Vec<T> },
}

impl Node {
    pub fn encode(&self) -> String {
        let mut s = String::new();
        self.write(&mut s);
        s
    }

    fn write(&self, out: &mut String) {
        match self {
            Node::True => out.push_str("true"),
            Node::False => out.push_str("false"),
            Node::Rel { pred, args } => {
                out.push_str("(rel ");
                out.push_str(pred);
                for (role, t) in args {
                    out.push_str(" (");
                    out.push_str(role);
                    out.push(' ');
                    out.push_str(&t.encode());
                    out.push(')');
                }
                out.push(')');
            }
            Node::Type { term, concept } => {
                out.push_str("(type ");
                out.push_str(&term.encode());
                out.push(' ');
                out.push_str(concept);
                out.push(')');
            }
            Node::Equal(a, b) => {
                out.push_str("(equal ");
                out.push_str(&a.encode());
                out.push(' ');
                out.push_str(&b.encode());
                out.push(')');
            }
            Node::Not(q) => {
                out.push_str("(not ");
                q.write(out);
                out.push(')');
            }
            Node::And(ops) | Node::Or(ops) => {
                out.push_str(if matches!(self, Node::And(_)) { "(and" } else { "(or" });
                for o in ops {
                    out.push(' ');
                    o.write(out);
                }
                out.push(')');
            }
            Node::Quant { forall, domain, body, .. } => {
                out.push_str(if *forall { "(forall " } else { "(exists " });
                out.push_str(domain);
                out.push(' ');
                body.write(out);
                out.push(')');
            }
            Node::Call { def, args } => {
                out.push_str("(call ");
                out.push_str(def);
                for a in args {
                    out.push(' ');
                    out.push_str(&a.encode());
                }
                out.push(')');
            }
        }
    }

    pub fn children(&self) -> &[Node] {
        match self {
            Node::Not(q) => std::slice::from_ref(&**q),
            Node::Quant { body, .. } => std::slice::from_ref(&**body),
            Node::And(o) | Node::Or(o) => o,
            _ => &[],
        }
    }

    pub fn terms(&self) -> Vec<&T> {
        match self {
            Node::Rel { args, .. } => args.iter().map(|(_, t)| t).collect(),
            Node::Type { term, .. } => vec![term],
            Node::Equal(a, b) => vec![a, b],
            Node::Call { args, .. } => args.iter().collect(),
            _ => Vec::new(),
        }
    }

    /// Visits every term with the number of binders above it inside this tree.
    pub fn visit_terms(&self, depth: usize, f: &mut impl FnMut(usize, &T)) {
        for t in self.terms() {
            f(depth, t);
        }
        let d = depth + usize::from(matches!(self, Node::Quant { .. }));
        for c in self.children() {
            c.visit_terms(d, f);
        }
    }

    /// Rebuilds the tree, mapping every term with its binder depth.
    pub fn map_terms(&self, depth: usize, f: &mut impl FnMut(usize, &T) -> T) -> Node {
        match self {
            Node::True => Node::True,
            Node::False => Node::False,
            Node::Rel { pred, args } => Node::Rel {
                pred: pred.clone(),
                args: args.iter().map(|(r, t)| (r.clone(), f(depth, t))).collect(),
            },
            Node::Type { term, concept } => Node::Type { term: f(depth, term), concept: concept.clone() },
            Node::Equal(a, b) => {
                let a = f(depth, a);
                let b = f(depth, b);
                Node::Equal(a, b)
            }
            Node::Not(q) => Node::Not(Box::new(q.map_terms(depth, f))),
            Node::And(o) => Node::And(o.iter().map(|c| c.map_terms(depth, f)).collect()),
            Node::Or(o) => Node::Or(o.iter().map(|c| c.map_terms(depth, f)).collect()),
            Node::Quant { forall, domain, var_ty, body } => Node::Quant {
                forall: *forall,
                domain: domain.clone(),
                var_ty: *var_ty,
                body: Box::new(body.map_terms(depth + 1, f)),
            },
            Node::Call { def, args } => Node::Call {
                def: def.clone(),
                args: args.iter().map(|t| f(depth, t)).collect(),
            },
        }
    }

    /// Inline component cost: atoms and calls 1; connectives and quantifiers 1 plus children.
    pub fn cost(&self) -> usize {
        1 + self.children().iter().map(Node::cost).sum::<usize>()
    }

    /// Declared normalizer (same rules as the kernel). Returns whether any operand was removed.
    pub fn normalize(&self) -> (Node, bool) {
        let mut lost = false;
        let n = self.normalize_inner(&mut lost);
        (n, lost)
    }

    fn normalize_inner(&self, lost: &mut bool) -> Node {
        match self {
            Node::And(ops) | Node::Or(ops) => {
                let conj = matches!(self, Node::And(_));
                let mut flat: Vec<(String, Node)> = Vec::new();
                for op in ops {
                    match (op.normalize_inner(lost), conj) {
                        (Node::And(inner), true) | (Node::Or(inner), false) => {
                            flat.extend(inner.into_iter().map(|x| (x.encode(), x)));
                        }
                        (other, _) => flat.push((other.encode(), other)),
                    }
                }
                flat.sort_by(|a, b| a.0.cmp(&b.0));
                let before = flat.len();
                flat.dedup_by(|a, b| a.0 == b.0);
                *lost |= flat.len() != before;
                if flat.len() == 1 {
                    return flat.pop().expect("one operand").1;
                }
                let items = flat.into_iter().map(|x| x.1).collect();
                if conj {
                    Node::And(items)
                } else {
                    Node::Or(items)
                }
            }
            Node::Not(q) => Node::Not(Box::new(q.normalize_inner(lost))),
            Node::Quant { forall, domain, var_ty, body } => Node::Quant {
                forall: *forall,
                domain: domain.clone(),
                var_ty: *var_ty,
                body: Box::new(body.normalize_inner(lost)),
            },
            other => other.clone(),
        }
    }

    /// Kernel evaluation steps (static; no short circuit). `size` gives a domain's member count.
    pub fn steps(&self, size: &impl Fn(&str) -> u64) -> u64 {
        match self {
            Node::Quant { domain, body, .. } => {
                1u64.saturating_add(size(domain).saturating_mul(1u64.saturating_add(body.steps(size))))
            }
            _ => self.children().iter().fold(1u64, |a, c| a.saturating_add(c.steps(size))),
        }
    }

    pub fn from_prop(p: &Prop) -> Node {
        fn term(t: &Term) -> T {
            match t {
                Term::Var { index, ty } => T::Var(*index, *ty),
                Term::Ref(e) => T::Ref(e.clone()),
                Term::Lit(l) => T::Lit(l.clone()),
            }
        }
        match p {
            Prop::True => Node::True,
            Prop::False => Node::False,
            Prop::Rel { predicate, version, bindings } => Node::Rel {
                pred: format!("{predicate}@{version}"),
                args: bindings.iter().map(|(r, t)| (r.clone(), term(t))).collect(),
            },
            Prop::Type { term: t, concept } => Node::Type { term: term(t), concept: concept.clone() },
            Prop::Equal { left, right } => Node::Equal(term(left), term(right)),
            Prop::Not(q) => Node::Not(Box::new(Node::from_prop(q))),
            Prop::And(o) => Node::And(o.iter().map(Node::from_prop).collect()),
            Prop::Or(o) => Node::Or(o.iter().map(Node::from_prop).collect()),
            Prop::Exists { domain, body } | Prop::ForAll { domain, body } => {
                // The variable type is recovered from the body's uses; unused variables are entity typed.
                let inner = Node::from_prop(body);
                let mut ty = Type::Entity;
                inner.visit_terms(0, &mut |d, t| {
                    if let T::Var(i, t) = t {
                        if *i == d {
                            ty = *t;
                        }
                    }
                });
                Node::Quant {
                    forall: matches!(p, Prop::ForAll { .. }),
                    domain: domain.clone(),
                    var_ty: ty,
                    body: Box::new(inner),
                }
            }
        }
    }

    /// Kernel source text with binder names `$v0`, `$v1`, ... by depth. Programs only.
    pub fn source(&self) -> String {
        fn term(t: &T, depth: usize) -> String {
            match t {
                T::Var(i, _) => format!("$v{}", depth - 1 - i),
                other => other.encode(),
            }
        }
        fn go(n: &Node, depth: usize, out: &mut String) {
            match n {
                Node::True => out.push_str("true"),
                Node::False => out.push_str("false"),
                Node::Rel { pred, args } => {
                    out.push_str("(rel ");
                    out.push_str(pred);
                    for (r, t) in args {
                        out.push_str(&format!(" ({r} {})", term(t, depth)));
                    }
                    out.push(')');
                }
                Node::Type { term: t, concept } => {
                    out.push_str(&format!("(type {} {concept})", term(t, depth)))
                }
                Node::Equal(a, b) => {
                    out.push_str(&format!("(equal {} {})", term(a, depth), term(b, depth)))
                }
                Node::Not(q) => {
                    out.push_str("(not ");
                    go(q, depth, out);
                    out.push(')');
                }
                Node::And(o) | Node::Or(o) => {
                    out.push_str(if matches!(n, Node::And(_)) { "(and" } else { "(or" });
                    for c in o {
                        out.push(' ');
                        go(c, depth, out);
                    }
                    out.push(')');
                }
                Node::Quant { forall, domain, body, .. } => {
                    out.push_str(&format!(
                        "({} $v{depth} {domain} ",
                        if *forall { "forall" } else { "exists" }
                    ));
                    go(body, depth + 1, out);
                    out.push(')');
                }
                Node::Call { .. } => out.push_str("(unexpanded-call)"),
            }
        }
        let mut s = String::new();
        go(self, 0, &mut s);
        s
    }
}

/// Parses and validates a closed program with the kernel and returns its normalized tree.
pub fn program(src: &str, snap: &Snapshot, ctx: &str) -> Result<Node, grimoire_k0::Error> {
    let cp = validate_closed(src, snap, ctx)?;
    Ok(Node::from_prop(&grimoire_k0::canon::normalize(cp.prop())))
}
