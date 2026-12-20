//! Prefix-free description code (A1 section 6) with a decoder.

use std::collections::BTreeSet;

use grimoire_k0::registry::Snapshot;
use grimoire_k0::types::{Literal, Type};

use crate::def::{Def, Library};
use crate::node::{Node, T};

/// The common symbol tables. Excluded from every description length.
#[derive(Debug, Clone, Default)]
pub struct Tables {
    /// `NAME@VERSION` with roles in role order.
    pub preds: Vec<(String, Vec<(String, Type)>)>,
    pub concepts: Vec<String>,
    pub domains: Vec<(String, Type)>,
    pub entities: Vec<String>,
    pub literals: Vec<Literal>,
}

impl Tables {
    /// Tables holding exactly the symbols used by these programs.
    pub fn from_programs(programs: &[Node], snap: &Snapshot, ctx: &str) -> Tables {
        let mut preds = BTreeSet::new();
        let mut concepts = BTreeSet::new();
        let mut domains = BTreeSet::new();
        let mut entities = BTreeSet::new();
        let mut literals = BTreeSet::new();
        fn walk(
            n: &Node,
            preds: &mut BTreeSet<String>,
            concepts: &mut BTreeSet<String>,
            domains: &mut BTreeSet<String>,
        ) {
            match n {
                Node::Rel { pred, .. } => {
                    preds.insert(pred.clone());
                }
                Node::Type { concept, .. } => {
                    concepts.insert(concept.clone());
                }
                Node::Quant { domain, .. } => {
                    domains.insert(domain.clone());
                }
                _ => {}
            }
            for c in n.children() {
                walk(c, preds, concepts, domains);
            }
        }
        for p in programs {
            walk(p, &mut preds, &mut concepts, &mut domains);
            p.visit_terms(0, &mut |_, t| match t {
                T::Ref(e) => {
                    entities.insert(e.clone());
                }
                T::Lit(l) => {
                    literals.insert(l.clone());
                }
                _ => {}
            });
        }
        Tables {
            preds: preds
                .into_iter()
                .map(|k| {
                    let sig = snap.predicate(&k).expect("declared predicate");
                    let roles = sig.roles.iter().map(|r| (r.id.clone(), r.ty)).collect();
                    (k, roles)
                })
                .collect(),
            concepts: concepts.into_iter().collect(),
            domains: domains
                .into_iter()
                .map(|d| {
                    let ty = snap.domain(ctx, &d).expect("declared domain").member_type;
                    (d, ty)
                })
                .collect(),
            entities: entities.into_iter().collect(),
            literals: literals.into_iter().collect(),
        }
    }
}

pub fn width(n: usize) -> u64 {
    if n <= 1 {
        0
    } else {
        u64::from(usize::BITS - (n - 1).leading_zeros())
    }
}

pub fn gamma_len(n: u64) -> u64 {
    2 * u64::from(63 - n.leading_zeros()) + 1
}

#[derive(Debug, Default, Clone)]
pub struct Bits(pub Vec<bool>);

impl Bits {
    pub fn put(&mut self, value: u64, width: u64) {
        for i in (0..width).rev() {
            self.0.push(value >> i & 1 == 1);
        }
    }
    pub fn gamma(&mut self, n: u64) {
        let w = u64::from(64 - n.leading_zeros());
        self.put(0, w - 1);
        self.put(n, w);
    }
}

struct Reader<'a> {
    bits: &'a [bool],
    at: usize,
}

impl Reader<'_> {
    fn take(&mut self, width: u64) -> Option<u64> {
        let mut v = 0;
        for _ in 0..width {
            v = v << 1 | u64::from(*self.bits.get(self.at)?);
            self.at += 1;
        }
        Some(v)
    }
    fn gamma(&mut self) -> Option<u64> {
        let mut zeros = 0;
        while !*self.bits.get(self.at)? {
            zeros += 1;
            self.at += 1;
        }
        self.take(zeros + 1)
    }
}

const TYPES: [Type; 5] = [Type::Entity, Type::Bool, Type::I64, Type::U64, Type::Str];

struct Ctx<'a> {
    tables: &'a Tables,
    /// Definitions a body may call, in library order.
    defs: &'a [Def],
    library_width: usize,
    params: &'a [Type],
}

fn index_of<X: PartialEq>(v: &[X], x: &X) -> u64 {
    v.iter().position(|y| y == x).expect("symbol in table") as u64
}

fn put_term(out: &mut Bits, c: &Ctx, t: &T, binders: &[Type]) {
    match t {
        T::Ref(e) => {
            out.put(0, 2);
            out.put(index_of(&c.tables.entities, e), width(c.tables.entities.len()));
        }
        T::Lit(l) => {
            out.put(1, 2);
            out.put(index_of(&c.tables.literals, l), width(c.tables.literals.len()));
        }
        T::Var(i, _) => {
            out.put(2, 2);
            out.put(*i as u64, width(binders.len()));
        }
        T::Param(i, _) => {
            out.put(3, 2);
            out.put(*i as u64, width(c.params.len()));
        }
    }
}

fn get_term(r: &mut Reader, c: &Ctx, binders: &[Type]) -> Option<T> {
    Some(match r.take(2)? {
        0 => T::Ref(c.tables.entities.get(r.take(width(c.tables.entities.len()))? as usize)?.clone()),
        1 => T::Lit(c.tables.literals.get(r.take(width(c.tables.literals.len()))? as usize)?.clone()),
        2 => {
            let i = r.take(width(binders.len()))? as usize;
            T::Var(i, *binders.get(binders.len().checked_sub(1 + i)?)?)
        }
        _ => {
            let i = r.take(width(c.params.len()))? as usize;
            T::Param(i, *c.params.get(i)?)
        }
    })
}

fn put_node(out: &mut Bits, c: &Ctx, n: &Node, binders: &mut Vec<Type>) {
    let tag = |out: &mut Bits, t: u64| out.put(t, 4);
    match n {
        Node::True => tag(out, 0),
        Node::False => tag(out, 1),
        Node::Rel { pred, args } => {
            tag(out, 2);
            let i = c.tables.preds.iter().position(|p| p.0 == *pred).expect("predicate in table");
            out.put(i as u64, width(c.tables.preds.len()));
            for (_, t) in args {
                put_term(out, c, t, binders);
            }
        }
        Node::Type { term, concept } => {
            tag(out, 3);
            put_term(out, c, term, binders);
            out.put(index_of(&c.tables.concepts, concept), width(c.tables.concepts.len()));
        }
        Node::Equal(a, b) => {
            tag(out, 4);
            put_term(out, c, a, binders);
            put_term(out, c, b, binders);
        }
        Node::Not(q) => {
            tag(out, 5);
            put_node(out, c, q, binders);
        }
        Node::And(o) | Node::Or(o) => {
            tag(out, if matches!(n, Node::And(_)) { 6 } else { 7 });
            out.gamma(o.len() as u64 - 1);
            for x in o {
                put_node(out, c, x, binders);
            }
        }
        Node::Quant { forall, domain, var_ty, body } => {
            tag(out, if *forall { 9 } else { 8 });
            let i = c.tables.domains.iter().position(|d| d.0 == *domain).expect("domain in table");
            out.put(i as u64, width(c.tables.domains.len()));
            binders.push(*var_ty);
            put_node(out, c, body, binders);
            binders.pop();
        }
        Node::Call { def, args } => {
            tag(out, 10);
            let i = c.defs.iter().position(|d| d.id == *def).expect("definition in library");
            out.put(i as u64, width(c.library_width));
            for t in args {
                put_term(out, c, t, binders);
            }
        }
    }
}

fn get_node(r: &mut Reader, c: &Ctx, binders: &mut Vec<Type>) -> Option<Node> {
    Some(match r.take(4)? {
        0 => Node::True,
        1 => Node::False,
        2 => {
            let (pred, roles) = c.tables.preds.get(r.take(width(c.tables.preds.len()))? as usize)?;
            let mut args = Vec::new();
            for (role, _) in roles {
                args.push((role.clone(), get_term(r, c, binders)?));
            }
            Node::Rel { pred: pred.clone(), args }
        }
        3 => {
            let term = get_term(r, c, binders)?;
            let concept = c.tables.concepts.get(r.take(width(c.tables.concepts.len()))? as usize)?.clone();
            Node::Type { term, concept }
        }
        4 => Node::Equal(get_term(r, c, binders)?, get_term(r, c, binders)?),
        5 => Node::Not(Box::new(get_node(r, c, binders)?)),
        t @ (6 | 7) => {
            let n = r.gamma()? + 1;
            let mut ops = Vec::new();
            for _ in 0..n {
                ops.push(get_node(r, c, binders)?);
            }
            if t == 6 {
                Node::And(ops)
            } else {
                Node::Or(ops)
            }
        }
        t @ (8 | 9) => {
            let (domain, ty) = c.tables.domains.get(r.take(width(c.tables.domains.len()))? as usize)?;
            binders.push(*ty);
            let body = get_node(r, c, binders);
            binders.pop();
            Node::Quant { forall: t == 9, domain: domain.clone(), var_ty: *ty, body: Box::new(body?) }
        }
        10 => {
            let d = c.defs.get(r.take(width(c.library_width))? as usize)?;
            let mut args = Vec::new();
            for _ in &d.params {
                args.push(get_term(r, c, binders)?);
            }
            Node::Call { def: d.id.clone(), args }
        }
        _ => return None,
    })
}

pub fn encode_library(library: &Library, tables: &Tables) -> Bits {
    let mut out = Bits::default();
    out.gamma(library.len() as u64 + 1);
    for (i, d) in library.defs().iter().enumerate() {
        out.gamma(d.params.len() as u64 + 1);
        for p in &d.params {
            out.put(TYPES.iter().position(|t| t == p).expect("type") as u64, 3);
        }
        let c = Ctx { tables, defs: &library.defs()[..i], library_width: i, params: &d.params };
        put_node(&mut out, &c, &d.body, &mut Vec::new());
    }
    out
}

pub fn encode_programs(programs: &[Node], library: &Library, tables: &Tables) -> Bits {
    let mut out = Bits::default();
    out.gamma(programs.len() as u64 + 1);
    let c = Ctx { tables, defs: library.defs(), library_width: library.len(), params: &[] };
    for p in programs {
        put_node(&mut out, &c, p, &mut Vec::new());
    }
    out
}

pub fn decode_programs(bits: &Bits, library: &Library, tables: &Tables) -> Option<Vec<Node>> {
    let mut r = Reader { bits: &bits.0, at: 0 };
    let c = Ctx { tables, defs: library.defs(), library_width: library.len(), params: &[] };
    let n = r.gamma()? - 1;
    let mut out = Vec::new();
    for _ in 0..n {
        out.push(get_node(&mut r, &c, &mut Vec::new())?);
    }
    (r.at == bits.0.len()).then_some(out)
}

/// Decodes a library. Identities are recomputed from the decoded bodies.
pub fn decode_library(
    bits: &Bits,
    tables: &Tables,
    signatures: &std::collections::BTreeMap<String, String>,
) -> Option<Library> {
    let mut r = Reader { bits: &bits.0, at: 0 };
    let n = r.gamma()? - 1;
    let mut library = Library::default();
    for i in 0..n as usize {
        let k = r.gamma()? - 1;
        let mut params = Vec::new();
        for _ in 0..k {
            params.push(*TYPES.get(r.take(3)? as usize)?);
        }
        let body = {
            let c = Ctx { tables, defs: library.defs(), library_width: i, params: &params };
            get_node(&mut r, &c, &mut Vec::new())?
        };
        library.admit(Def::new(&body, signatures).ok()?, signatures).ok()?;
    }
    (r.at == bits.0.len()).then_some(library)
}
