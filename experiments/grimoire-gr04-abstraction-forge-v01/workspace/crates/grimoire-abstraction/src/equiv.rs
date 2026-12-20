//! Semantic equivalence over four-valued assignments to the relevant ground atoms: exact up to
//! ten atoms, otherwise sampled. A sampled agreement is never a proof.

use std::collections::BTreeMap;

use crate::node::{Node, T};

pub const EXACT_ATOMS: usize = 10;
const SAMPLE_BLOCKS: usize = 64;

/// Domain name to member entity names.
pub type Domains = BTreeMap<String, Vec<String>>;

fn ground(t: &T, env: &[String]) -> T {
    match t {
        T::Var(i, _) => T::Ref(env[env.len() - 1 - i].clone()),
        other => other.clone(),
    }
}

fn atom_key(n: &Node, env: &[String]) -> String {
    n.map_terms(0, &mut |_, t| ground(t, env)).encode()
}

fn collect(n: &Node, domains: &Domains, env: &mut Vec<String>, out: &mut BTreeMap<String, usize>) {
    match n {
        Node::Rel { .. } | Node::Type { .. } => {
            let next = out.len();
            out.entry(atom_key(n, env)).or_insert(next);
        }
        Node::Quant { domain, body, .. } => {
            for m in &domains[domain] {
                env.push(m.clone());
                collect(body, domains, env, out);
                env.pop();
            }
        }
        _ => n.children().iter().for_each(|c| collect(c, domains, env, out)),
    }
}

/// `(positive, negative)` over 64 assignments at once.
fn eval(
    n: &Node,
    domains: &Domains,
    env: &mut Vec<String>,
    atoms: &BTreeMap<String, usize>,
    values: &[(u64, u64)],
) -> (u64, u64) {
    match n {
        Node::True => (!0, 0),
        Node::False => (0, !0),
        Node::Rel { .. } | Node::Type { .. } => values[atoms[&atom_key(n, env)]],
        Node::Equal(a, b) => {
            if ground(a, env) == ground(b, env) {
                (!0, 0)
            } else {
                (0, !0)
            }
        }
        Node::Not(q) => {
            let (p, m) = eval(q, domains, env, atoms, values);
            (m, p)
        }
        Node::And(o) => o.iter().fold((!0, 0), |a, c| {
            let v = eval(c, domains, env, atoms, values);
            (a.0 & v.0, a.1 | v.1)
        }),
        Node::Or(o) => o.iter().fold((0, !0), |a, c| {
            let v = eval(c, domains, env, atoms, values);
            (a.0 | v.0, a.1 & v.1)
        }),
        Node::Quant { forall, domain, body, .. } => {
            let mut acc: (u64, u64) = if *forall { (!0, 0) } else { (0, !0) };
            for m in &domains[domain] {
                env.push(m.clone());
                let v = eval(body, domains, env, atoms, values);
                env.pop();
                acc = if *forall {
                    (acc.0 & v.0, acc.1 | v.1)
                } else {
                    (acc.0 | v.0, acc.1 & v.1)
                };
            }
            acc
        }
        Node::Call { .. } => unreachable!("equivalence is over expanded programs"),
    }
}

pub fn splitmix(state: &mut u64) -> u64 {
    *state = state.wrapping_add(0x9E37_79B9_7F4A_7C15);
    let mut z = *state;
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Equivalence {
    pub equal: bool,
    /// True when not every assignment was checked.
    pub sampled: bool,
}

pub fn equivalent(a: &Node, b: &Node, domains: &Domains) -> Equivalence {
    if a == b {
        return Equivalence { equal: true, sampled: false };
    }
    let mut atoms = BTreeMap::new();
    collect(a, domains, &mut Vec::new(), &mut atoms);
    collect(b, domains, &mut Vec::new(), &mut atoms);
    let n = atoms.len();
    let sampled = n > EXACT_ATOMS;
    let blocks = if sampled {
        SAMPLE_BLOCKS
    } else {
        (1usize << (2 * n)).div_ceil(64)
    };
    let mut state = 0x4752_3034_u64;
    let mut values = vec![(0u64, 0u64); n];
    for block in 0..blocks {
        for (i, v) in values.iter_mut().enumerate() {
            *v = if sampled {
                (splitmix(&mut state), splitmix(&mut state))
            } else {
                let mut p = 0u64;
                let mut m = 0u64;
                for lane in 0..64 {
                    let code = block * 64 + lane;
                    p |= ((code >> (2 * i) & 1) as u64) << lane;
                    m |= ((code >> (2 * i + 1) & 1) as u64) << lane;
                }
                (p, m)
            };
        }
        let x = eval(a, domains, &mut Vec::new(), &atoms, &values);
        let y = eval(b, domains, &mut Vec::new(), &atoms, &values);
        if x != y {
            return Equivalence { equal: false, sampled: false };
        }
    }
    Equivalence { equal: true, sampled }
}

/// Number of semantic classes among the programs, and whether any merge rested on sampling.
pub fn classes(programs: &[Node], domains: &Domains) -> (Vec<Node>, bool) {
    let mut reps: Vec<Node> = Vec::new();
    let mut sampled = false;
    for p in programs {
        let mut merged = false;
        for r in &reps {
            let e = equivalent(p, r, domains);
            if e.equal {
                sampled |= e.sampled;
                merged = true;
                break;
            }
        }
        if !merged {
            reps.push(p.clone());
        }
    }
    (reps, sampled)
}
