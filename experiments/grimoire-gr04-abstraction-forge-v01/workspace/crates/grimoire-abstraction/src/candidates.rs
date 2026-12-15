//! Candidate definitions from a history of programs: sites, closure under anti-unification, and
//! the two declared-prior variants (constant lifting, sharing refinement).

use std::collections::{BTreeMap, BTreeSet};

use crate::antiunify::{anti_unify, skeleton};
use crate::def::{Def, Library};
use crate::node::{Node, T};
use crate::rewrite::matches;

pub const MAX_CANDIDATES: usize = 4000;

#[derive(Debug, Clone)]
pub struct Candidates {
    pub defs: Vec<Def>,
    pub incomplete: bool,
    pub alignments_attempted: u64,
}

/// Every subtree of every program and every operand subset of size at least two, with the index of
/// the program it came from. Outer variables make a site open; it is parameterized when used.
pub fn sites(programs: &[Node]) -> Vec<(usize, Node)> {
    fn walk(p: usize, n: &Node, out: &mut BTreeSet<(usize, String)>, nodes: &mut Vec<(usize, Node)>) {
        let mut push = |x: Node| {
            if x.cost() >= 2 && out.insert((p, x.encode())) {
                nodes.push((p, x));
            }
        };
        push(n.clone());
        if let Node::And(ops) | Node::Or(ops) = n {
            let len = ops.len().min(16);
            for mask in 1u32..(1 << len) {
                let k = mask.count_ones() as usize;
                if k < 2 || k == ops.len() {
                    continue;
                }
                let sub: Vec<Node> =
                    (0..len).filter(|i| mask >> i & 1 == 1).map(|i| ops[i].clone()).collect();
                push(if matches!(n, Node::And(_)) { Node::And(sub) } else { Node::Or(sub) });
            }
        }
        for c in n.children() {
            walk(p, c, out, nodes);
        }
    }
    let mut seen = BTreeSet::new();
    let mut out = Vec::new();
    for (i, p) in programs.iter().enumerate() {
        walk(i, p, &mut seen, &mut out);
    }
    out
}

/// Minimal condition: least general generalizations of sets of sites, closed under further sites.
/// A lone site is its own generalization; constants that never varied are retained.
pub fn minimal(programs: &[Node], signatures: &BTreeMap<String, String>) -> Candidates {
    let mut by_skeleton: BTreeMap<String, Vec<Node>> = BTreeMap::new();
    let mut seen_sites = BTreeSet::new();
    for (_, s) in sites(programs) {
        if seen_sites.insert(s.encode()) {
            by_skeleton.entry(skeleton(&s)).or_default().push(s);
        }
    }
    let mut out = Candidates { defs: Vec::new(), incomplete: false, alignments_attempted: 0 };
    let mut ids = BTreeSet::new();
    for group in by_skeleton.values() {
        let mut found: Vec<Node> = Vec::new();
        let mut keys = BTreeSet::new();
        let add = |t: Node, found: &mut Vec<Node>, keys: &mut BTreeSet<String>| {
            if keys.insert(t.encode()) {
                found.push(t);
            }
        };
        // Each site alone: itself, with any outer variable turned into a parameter.
        for s in group {
            let g = anti_unify(s, s);
            out.incomplete |= g.incomplete;
            for t in g.templates {
                if matches_self(&t, s) {
                    add(t, &mut found, &mut keys);
                }
            }
        }
        let mut at = 0;
        while at < found.len() {
            for s in group {
                let g = anti_unify(&found[at], s);
                out.alignments_attempted += 1;
                out.incomplete |= g.incomplete;
                for t in g.templates {
                    add(t, &mut found, &mut keys);
                }
            }
            at += 1;
            if found.len() > MAX_CANDIDATES {
                out.incomplete = true;
                break;
            }
        }
        for t in found {
            if let Ok(d) = Def::new(&t, signatures) {
                if ids.insert(d.id.clone()) {
                    out.defs.push(d);
                }
            }
        }
    }
    out.defs = least_general(out.defs, &by_skeleton);
    out
}

fn matches_self(template: &Node, site: &Node) -> bool {
    let mut k = 0;
    template.visit_terms(0, &mut |_, t| {
        if let T::Param(i, _) = t {
            k = k.max(i + 1);
        }
    });
    matches(template, k, site).is_some()
}

/// Keeps a template only when no other template with the same set of matching sites is strictly
/// more specific (A1 section 5).
fn least_general(defs: Vec<Def>, sites: &BTreeMap<String, Vec<Node>>) -> Vec<Def> {
    let mut by_matches: BTreeMap<(String, Vec<usize>), Vec<Def>> = BTreeMap::new();
    for d in defs {
        let key = skeleton(&d.body);
        let group = &sites[&key];
        let hit: Vec<usize> = (0..group.len())
            .filter(|i| matches(&d.body, d.params.len(), &group[*i]).is_some())
            .collect();
        by_matches.entry((key, hit)).or_default().push(d);
    }
    let mut out = Vec::new();
    for group in by_matches.into_values() {
        for d in &group {
            let beaten = group.iter().any(|o| {
                o.id != d.id && instance_of(o, d) && !instance_of(d, o)
            });
            if !beaten {
                out.push(d.clone());
            }
        }
    }
    out.sort_by(|a, b| a.id.cmp(&b.id));
    out
}

/// Whether `special` is an instance of `general`: its parameters are opaque argument values.
fn instance_of(special: &Def, general: &Def) -> bool {
    matches(&general.body, general.params.len(), &special.body).is_some()
}

/// Lifted condition (declared prior, D2): for each subset of a candidate's distinct constants,
/// replace those constants, all occurrences of one constant sharing one new parameter.
pub fn lifted(base: &[Def], signatures: &BTreeMap<String, String>) -> Vec<Def> {
    let mut ids: BTreeSet<String> = base.iter().map(|d| d.id.clone()).collect();
    let mut out = base.to_vec();
    for d in base {
        let mut constants = BTreeSet::new();
        d.body.visit_terms(0, &mut |_, t| {
            if matches!(t, T::Ref(_) | T::Lit(_)) {
                constants.insert(t.clone());
            }
        });
        let constants: Vec<T> = constants.into_iter().take(6).collect();
        for mask in 1u32..(1 << constants.len()) {
            let body = d.body.map_terms(0, &mut |_, t| {
                match constants.iter().position(|c| c == t) {
                    Some(i) if mask >> i & 1 == 1 => T::Param(d.params.len() + i, t.ty()),
                    _ => t.clone(),
                }
            });
            if let Ok(n) = Def::new(&body, signatures) {
                if ids.insert(n.id.clone()) {
                    out.push(n);
                }
            }
        }
    }
    out
}

/// Sharing refinement (diagnostic, D2): every way of splitting one parameter's occurrences into
/// independent parameters, for parameters with two to four occurrences.
pub fn refinements(def: &Def, signatures: &BTreeMap<String, String>) -> Vec<Def> {
    let mut out = Vec::new();
    let mut ids = BTreeSet::from([def.id.clone()]);
    for p in 0..def.params.len() {
        let mut uses = 0;
        def.body.visit_terms(0, &mut |_, t| {
            if matches!(t, T::Param(i, _) if *i == p) {
                uses += 1;
            }
        });
        if !(2..=4).contains(&uses) {
            continue;
        }
        let mut blocks = vec![0usize; uses];
        partitions(&mut blocks, 1, 0, &mut |b| {
            let mut at = 0;
            let body = def.body.map_terms(0, &mut |_, t| match t {
                T::Param(i, ty) if *i == p => {
                    let block = b[at];
                    at += 1;
                    if block == 0 {
                        t.clone()
                    } else {
                        T::Param(def.params.len() + block, *ty)
                    }
                }
                other => other.clone(),
            });
            if let Ok(n) = Def::new(&body, signatures) {
                if ids.insert(n.id.clone()) {
                    out.push(n);
                }
            }
        });
    }
    out
}

fn partitions(blocks: &mut Vec<usize>, at: usize, max: usize, f: &mut impl FnMut(&[usize])) {
    if at == blocks.len() {
        f(blocks);
        return;
    }
    for b in 0..=max + 1 {
        blocks[at] = b;
        partitions(blocks, at + 1, max.max(b), f);
    }
}

/// Keeps candidates that match at least one operand subset or subtree of the programs. A candidate
/// that matches nothing cannot lower any cost.
pub fn relevant(defs: &[Def], programs: &[Node]) -> Vec<Def> {
    let all = sites(programs);
    defs.iter()
        .filter(|d| all.iter().any(|(_, s)| matches(&d.body, d.params.len(), s).is_some()))
        .cloned()
        .collect()
}

pub fn single(def: &Def, signatures: &BTreeMap<String, String>) -> Library {
    Library::from_defs(std::slice::from_ref(def), signatures).expect("flat definition")
}
