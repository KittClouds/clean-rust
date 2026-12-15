//! The certified body: K0 admits a source once, this module evaluates its admitted form over the
//! evidence of every world at once.
//!
//! Four certificates are kept apart (charter):
//! - structural: `validate_closed` accepted the source under one registry generation (K0's own check);
//! - semantic: the compiled node list is the admitted proposition's normal form, checked by comparing
//!   its re-encoding with K0's canonical encoding;
//! - evaluation: status planes computed from the evidence generations recorded in the certificate;
//! - search: not provided here. A certified program says nothing about which programs were not built.
//!
//! The body reads evidence from the K0 store itself, not from the search's signatures, and it is an
//! experimental comparison arm: it admits nothing and K0 stays the reference.

use std::collections::HashMap;

use grimoire_abstraction::search::status_of;
use grimoire_gr04_harness::{CTX, Task};
use grimoire_k0::canon;
use grimoire_k0::ident::DEFAULT_BUDGET;
use grimoire_k0::ir::Prop;
use grimoire_k0::validate::validate_closed;

/// Supporting and opposing status of one value in every world, one bit per world.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Planes {
    pub pos: u64,
    pub neg: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub enum Op {
    True,
    False,
    /// Index into the body's ground atom keys.
    Atom(usize),
    Not(usize),
    And(Vec<usize>),
    Or(Vec<usize>),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Refusal {
    /// K0 rejected the source.
    Inadmissible(String),
    /// A quantifier, type or equality node: outside what this body implements.
    Unsupported,
    /// The program would exceed K0's step budget, so K0 would answer `Incomplete`, not a status.
    Budget,
    /// The compiled form does not re-encode to K0's canonical form.
    NotPreserved,
    /// An evidence generation differs from the certificate's: the evaluation is out of date.
    StaleEvidence,
    /// The certificate was issued for a different registry generation or world list.
    WrongScope,
}

/// What was established about one source program.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Certificate {
    /// SHA-256 over registry generation, canonical source, worlds and their evidence generations.
    pub key: String,
    pub canonical: String,
    pub registry_generation: u64,
    pub evidence_generations: Vec<u64>,
    pub root: usize,
    /// K0 logical steps one world would take: the node count of the normal form.
    pub steps_per_world: u64,
    pub status: Planes,
}

/// A shared node list for one task: identical subprograms are one node, evaluated once.
pub struct Body<'t> {
    task: &'t Task,
    pub ops: Vec<Op>,
    pub values: Vec<Planes>,
    index: HashMap<Op, usize>,
    pub atoms: Vec<String>,
    atom_at: HashMap<String, usize>,
    mask: u64,
}

pub fn evidence_generations(task: &Task) -> Vec<u64> {
    task.worlds.iter().map(|w| task.env.store.context(w).map_or(0, |c| c.evidence_generation())).collect()
}

/// One node's status planes from its operands' planes, by the four-valued connectives.
pub fn apply(op: &Op, values: &[Planes], atom: impl Fn(usize) -> Planes, mask: u64) -> Planes {
    let (truth, falsity) = (Planes { pos: mask, neg: 0 }, Planes { pos: 0, neg: mask });
    match op {
        Op::True => truth,
        Op::False => falsity,
        Op::Atom(a) => atom(*a),
        Op::Not(q) => Planes { pos: values[*q].neg, neg: values[*q].pos },
        Op::And(o) => o.iter().map(|&i| values[i]).fold(truth, |a, b| Planes { pos: a.pos & b.pos, neg: a.neg | b.neg }),
        Op::Or(o) => o.iter().map(|&i| values[i]).fold(falsity, |a, b| Planes { pos: a.pos | b.pos, neg: a.neg & b.neg }),
    }
}

/// One ground atom's status in every world, read from the K0 store.
pub fn read_planes(task: &Task, key: &str) -> Planes {
    let mut p = Planes::default();
    for (w, name) in task.worlds.iter().enumerate() {
        if let Some(c) = task.env.store.context(name) {
            let s = c.status(key, c.evidence_generation());
            p.pos |= u64::from(s.pos) << w;
            p.neg |= u64::from(s.neg) << w;
        }
    }
    p
}

impl<'t> Body<'t> {
    pub fn new(task: &'t Task) -> Self {
        assert!(task.worlds.len() <= 64, "one word per plane");
        let mask = grimoire_gr04r::mask(task.worlds.len());
        Body { task, ops: vec![], values: vec![], index: HashMap::new(), atoms: vec![], atom_at: HashMap::new(), mask }
    }

    pub fn value(&self, op: &Op) -> Planes {
        apply(op, &self.values, |a| read_planes(self.task, &self.atoms[a]), self.mask)
    }

    fn node(&mut self, op: Op) -> usize {
        if let Some(&i) = self.index.get(&op) {
            return i;
        }
        let v = self.value(&op);
        self.ops.push(op.clone());
        self.values.push(v);
        self.index.insert(op, self.ops.len() - 1);
        self.ops.len() - 1
    }

    /// Returns the node and the number of nodes K0 would visit (a tree count, not a shared one).
    fn compile(&mut self, p: &Prop) -> Result<(usize, u64), Refusal> {
        let mut steps = 1;
        let op = match p {
            Prop::True => Op::True,
            Prop::False => Op::False,
            Prop::Rel { .. } => {
                let key = canon::encode(p);
                let at = match self.atom_at.get(&key) {
                    Some(&at) => at,
                    None => {
                        self.atoms.push(key.clone());
                        self.atom_at.insert(key, self.atoms.len() - 1);
                        self.atoms.len() - 1
                    }
                };
                Op::Atom(at)
            }
            Prop::Not(q) => {
                let (i, s) = self.compile(q)?;
                steps += s;
                Op::Not(i)
            }
            Prop::And(o) | Prop::Or(o) => {
                let mut ids = Vec::with_capacity(o.len());
                for x in o {
                    let (i, s) = self.compile(x)?;
                    ids.push(i);
                    steps += s;
                }
                if matches!(p, Prop::And(_)) { Op::And(ids) } else { Op::Or(ids) }
            }
            _ => return Err(Refusal::Unsupported),
        };
        Ok((self.node(op), steps))
    }

    fn encode(&self, i: usize, out: &mut String) {
        match &self.ops[i] {
            Op::True => out.push_str("true"),
            Op::False => out.push_str("false"),
            Op::Atom(a) => out.push_str(&self.atoms[*a]),
            Op::Not(q) => {
                out.push_str("(not ");
                self.encode(*q, out);
                out.push(')');
            }
            Op::And(o) | Op::Or(o) => {
                out.push_str(if matches!(self.ops[i], Op::And(_)) { "(and" } else { "(or" });
                for &c in o {
                    out.push(' ');
                    self.encode(c, out);
                }
                out.push(')');
            }
        }
    }

    fn key(&self, canonical: &str, generations: &[u64]) -> String {
        let text = format!(
            "forge-certificate-v1\n{}\n{canonical}\n{}\n{generations:?}",
            self.task.env.generation,
            self.task.worlds.join(",")
        );
        canon::sha256_hex(text.as_bytes())
    }

    /// Admits `source` through K0 once and evaluates it in every world.
    pub fn certify(&mut self, source: &str) -> Result<Certificate, Refusal> {
        let env = &self.task.env;
        let snap = env.registry.snapshot(env.generation).map_err(|e| Refusal::Inadmissible(e.to_string()))?;
        let ctx = self.task.worlds.first().map_or(CTX, String::as_str);
        let admitted = validate_closed(source, snap, ctx).map_err(|e| Refusal::Inadmissible(e.to_string()))?;
        let normal = canon::normalize(admitted.prop());
        let (root, steps) = self.compile(&normal)?;
        if steps > DEFAULT_BUDGET {
            return Err(Refusal::Budget);
        }
        let mut again = String::new();
        self.encode(root, &mut again);
        if again != canon::encode(&normal) {
            return Err(Refusal::NotPreserved);
        }
        let generations = evidence_generations(self.task);
        Ok(Certificate {
            key: self.key(&again, &generations),
            canonical: again,
            registry_generation: env.generation,
            evidence_generations: generations,
            root,
            steps_per_world: steps,
            status: self.values[root],
        })
    }

    /// Whether the certified status is the observed one in every world.
    pub fn matches_observed(&self, c: &Certificate) -> bool {
        self.task.observed.iter().enumerate().all(|(w, s)| {
            (c.status.pos >> w & 1 == 1) == s.pos && (c.status.neg >> w & 1 == 1) == s.neg
        })
    }
}

/// An independent re-check of a certificate against the task it claims to describe: scope, evidence
/// generations, identity, then a fresh compilation and evaluation that shares nothing with the issuer.
pub fn check(task: &Task, c: &Certificate) -> Result<(), Refusal> {
    if c.registry_generation != task.env.generation || c.evidence_generations.len() != task.worlds.len() {
        return Err(Refusal::WrongScope);
    }
    if c.evidence_generations != evidence_generations(task) {
        return Err(Refusal::StaleEvidence);
    }
    let mut body = Body::new(task);
    let again = body.certify(&c.canonical)?;
    if again.key != c.key || again.status != c.status || again.steps_per_world != c.steps_per_world {
        return Err(Refusal::NotPreserved);
    }
    Ok(())
}

/// Shadow comparison: every world's status and step count asked of K0 itself.
pub fn shadow(task: &Task, c: &Certificate) -> bool {
    let view = task.view();
    (0..task.worlds.len()).all(|w| {
        status_of(&view, w, &c.canonical).is_ok_and(|(s, steps)| {
            s.pos == (c.status.pos >> w & 1 == 1) && s.neg == (c.status.neg >> w & 1 == 1) && steps == c.steps_per_world
        })
    })
}

/// The certified counterpart of GR-04R's confirmation of a survivor set: (all match, logical steps).
pub fn confirm(task: &Task, survivors: &[String]) -> (bool, u64) {
    let mut body = Body::new(task);
    let mut all = true;
    let mut steps = 0;
    for s in survivors {
        match body.certify(s) {
            Ok(c) => {
                all &= body.matches_observed(&c);
                steps += c.steps_per_world * task.worlds.len() as u64;
            }
            Err(_) => all = false,
        }
    }
    (all, steps)
}
