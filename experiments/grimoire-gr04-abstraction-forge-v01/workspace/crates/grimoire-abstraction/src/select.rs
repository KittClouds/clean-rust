//! Library selection: exact reuse (B1), greedy (B2), bounded optimum (B3), acquisition-aware (B4)
//! and a placebo (P). Discovery expenditure is kept apart from description length.

use std::cell::RefCell;
use std::collections::{BTreeMap, BTreeSet, HashMap};

use crate::code::{Tables, encode_library};
use crate::def::{Def, Library};
use crate::equiv::splitmix;
use crate::node::{Node, T};
use crate::rewrite::{Cost, Rewriter, component_cost};
use crate::search::cumulative_counts;
use crate::universe::Universe;

pub type Signatures = BTreeMap<String, String>;

#[derive(Debug, Clone, Default)]
pub struct Ledger {
    pub libraries_scored: u64,
    pub rewrites: u64,
    /// Universe programs counted while scoring B4.
    pub programs_counted: u64,
    pub nanos: u128,
}

#[derive(Debug, Clone)]
pub struct Selection {
    pub library: Library,
    pub score: u64,
    /// The declared search over the candidate set did not finish; the result is not an optimum.
    pub incomplete: bool,
    pub ledger: Ledger,
}

fn library_of(defs: &[Def], sigs: &Signatures) -> Library {
    let mut sorted = defs.to_vec();
    sorted.sort_by(|a, b| a.id.cmp(&b.id));
    Library::from_defs(&sorted, sigs).expect("flat candidates")
}

/// `J(L) = bits(L) + Σ_p min_rewrite_bits(p, L)`, without the common program-count header.
pub fn description_length(programs: &[Node], library: &Library, tables: &Tables) -> (u64, u64) {
    let lib = encode_library(library, tables).0.len() as u64;
    let mut rw = Rewriter::new(library, Cost::Bits(tables));
    let body = programs.iter().map(|p| rw.rewrite(p, 0).cost).sum();
    (lib, body)
}

fn j(programs: &[Node], library: &Library, tables: &Tables, ledger: &mut Ledger) -> u64 {
    let (lib, body) = description_length(programs, library, tables);
    ledger.libraries_scored += 1;
    ledger.rewrites += programs.len() as u64;
    lib + body
}

/// Adds the definition with the largest score reduction until none reduces it or `k` is reached.
fn greedy(
    candidates: &[Def],
    k: usize,
    sigs: &Signatures,
    mut score: impl FnMut(&Library, &mut Ledger) -> u64,
) -> Selection {
    let start = std::time::Instant::now();
    let mut ledger = Ledger::default();
    let mut chosen: Vec<Def> = Vec::new();
    let mut best = score(&Library::default(), &mut ledger);
    while chosen.len() < k {
        let mut step: Option<(u64, &Def)> = None;
        for c in candidates {
            if chosen.iter().any(|d| d.id == c.id) {
                continue;
            }
            chosen.push(c.clone());
            let s = score(&library_of(&chosen, sigs), &mut ledger);
            chosen.pop();
            if s < best && step.is_none_or(|b| (s, &c.id) < (b.0, &b.1.id)) {
                step = Some((s, c));
            }
        }
        let Some((s, d)) = step else { break };
        best = s;
        chosen.push(d.clone());
    }
    ledger.nanos = start.elapsed().as_nanos();
    Selection { library: library_of(&chosen, sigs), score: best, incomplete: false, ledger }
}

/// B2, or B1 when only zero-parameter candidates are offered.
pub fn greedy_description(programs: &[Node], candidates: &[Def], k: usize, tables: &Tables, sigs: &Signatures) -> Selection {
    greedy(candidates, k, sigs, |lib, ledger| j(programs, lib, tables, ledger))
}

/// B3: the least `J` over subsets of at most `k` candidates, by depth-first enumeration with one
/// admissible bound: definition bits plus every program's cost when all candidates are free.
pub fn optimal_description(
    programs: &[Node],
    candidates: &[Def],
    k: usize,
    tables: &Tables,
    sigs: &Signatures,
    node_budget: u64,
) -> Selection {
    let start = std::time::Instant::now();
    let mut ledger = Ledger::default();
    // No k-library can encode a program more cheaply than all candidates with a free index.
    let floor: u64 = {
        let all = library_of(candidates, sigs);
        let mut free = Rewriter::new(&all, Cost::Bits(tables)).indexed_as(1);
        programs.iter().map(|p| free.rewrite(p, 0).cost).sum()
    };
    let seed = greedy_description(programs, candidates, k, tables, sigs);
    let mut best = (seed.score, seed.library.defs().to_vec());
    let own: Vec<u64> = candidates
        .iter()
        .map(|d| encode_library(&library_of(std::slice::from_ref(d), sigs), tables).0.len() as u64 - 3)
        .collect();
    let mut incomplete = false;
    let mut chosen: Vec<usize> = Vec::new();
    #[allow(clippy::too_many_arguments)]
    fn dfs(
        from: usize,
        def_bits: u64,
        k: usize,
        candidates: &[Def],
        own: &[u64],
        floor: u64,
        programs: &[Node],
        tables: &Tables,
        sigs: &Signatures,
        chosen: &mut Vec<usize>,
        best: &mut (u64, Vec<Def>),
        ledger: &mut Ledger,
        budget: u64,
        incomplete: &mut bool,
    ) {
        for i in from..candidates.len() {
            let bits = def_bits + own[i];
            if bits + floor >= best.0 {
                continue;
            }
            if ledger.libraries_scored >= budget {
                *incomplete = true;
                return;
            }
            chosen.push(i);
            let defs: Vec<Def> = chosen.iter().map(|&x| candidates[x].clone()).collect();
            let lib = library_of(&defs, sigs);
            let s = j(programs, &lib, tables, ledger);
            if s < best.0 {
                *best = (s, lib.defs().to_vec());
            }
            if chosen.len() < k {
                dfs(i + 1, bits, k, candidates, own, floor, programs, tables, sigs, chosen, best, ledger, budget, incomplete);
            }
            chosen.pop();
        }
    }
    dfs(0, 0, k, candidates, &own, floor, programs, tables, sigs, &mut chosen, &mut best, &mut ledger, node_budget, &mut incomplete);
    ledger.nanos = start.elapsed().as_nanos();
    Selection { library: library_of(&best.1, sigs), score: best.0, incomplete, ledger }
}

/// Leave-one-program-out acquisition-aware score. `allowed[p]` are the candidate identifiers of the
/// history without program `p`.
pub struct SearchScorer<'a> {
    programs: &'a [Node],
    universe: &'a Universe,
    allowed: Vec<BTreeSet<String>>,
    cache: RefCell<HashMap<Vec<String>, Vec<u64>>>,
}

impl<'a> SearchScorer<'a> {
    pub fn new(programs: &'a [Node], universe: &'a Universe, allowed: Vec<BTreeSet<String>>) -> Self {
        let largest = programs.iter().map(Node::cost).max().unwrap_or(0);
        assert!(largest <= universe.max_size, "the universe must contain every scored program's level");
        SearchScorer { programs, universe, allowed, cache: RefCell::new(HashMap::new()) }
    }

    /// `ℓ_{L_p}(p)` for every program.
    pub fn levels(&self, library: &Library) -> Vec<u64> {
        self.programs
            .iter()
            .enumerate()
            .map(|(p, program)| component_cost(&library.subset(|d| self.allowed[p].contains(&d.id)), program))
            .collect()
    }

    /// `Σ_p N_{L_p}(ℓ_{L_p}(p))`.
    pub fn score(&self, library: &Library, ledger: &mut Ledger) -> u64 {
        ledger.libraries_scored += 1;
        let mut total = 0;
        for (p, program) in self.programs.iter().enumerate() {
            let lp = library.subset(|d| self.allowed[p].contains(&d.id));
            let key: Vec<String> = lp.defs().iter().map(|d| d.id.clone()).collect();
            let level = component_cost(&lp, program) as usize;
            ledger.rewrites += 1;
            let cached = self.cache.borrow().get(&key).filter(|c| c.len() >= level).map(|c| c[level - 1]);
            total += cached.unwrap_or_else(|| {
                let counts = cumulative_counts(self.universe, &lp, level);
                let n = counts[level - 1];
                ledger.programs_counted += n;
                self.cache.borrow_mut().insert(key, counts);
                n
            });
        }
        total
    }
}

/// B4 by forward selection. A candidate that lowers no program's cost can only raise the counts, so
/// it is skipped without counting. Forward selection is not an optimum and is reported as such.
pub fn search_aware(scorer: &SearchScorer, candidates: &[Def], k: usize, sigs: &Signatures) -> Selection {
    let start = std::time::Instant::now();
    let mut ledger = Ledger::default();
    let mut chosen: Vec<Def> = Vec::new();
    let mut best = scorer.score(&Library::default(), &mut ledger);
    while chosen.len() < k {
        let current = scorer.levels(&library_of(&chosen, sigs));
        let mut step: Option<(u64, &Def)> = None;
        for c in candidates {
            if chosen.iter().any(|d| d.id == c.id) {
                continue;
            }
            chosen.push(c.clone());
            let lib = library_of(&chosen, sigs);
            chosen.pop();
            if scorer.levels(&lib).iter().zip(&current).all(|(a, b)| a >= b) {
                continue;
            }
            let s = scorer.score(&lib, &mut ledger);
            if s < best && step.is_none_or(|b| (s, &c.id) < (b.0, &b.1.id)) {
                step = Some((s, c));
            }
        }
        let Some((s, d)) = step else { break };
        best = s;
        chosen.push(d.clone());
    }
    ledger.nanos = start.elapsed().as_nanos();
    Selection { library: library_of(&chosen, sigs), score: best, incomplete: true, ledger }
}

/// P: for each reference definition, a random definition with the same arity and body cost.
pub fn placebo(reference: &Library, universe: &Universe, sigs: &Signatures, seed: u64) -> Library {
    let mut state = seed;
    let mut out = Library::default();
    // Only constants the reference itself uses: any other would make a placebo definition
    // impossible to apply where the reference can be applied.
    let mut universe = universe.clone();
    universe.terms.clear();
    for d in reference.defs() {
        d.body.visit_terms(0, &mut |_, t| {
            if matches!(t, T::Ref(_) | T::Lit(_)) && !universe.terms.contains(t) {
                universe.terms.push(t.clone());
            }
        });
    }
    let universe = &universe;
    for d in reference.defs() {
        for _ in 0..20_000 {
            let body = d.body.clone();
            let body = scramble(&body, universe, d.params.len(), &mut state);
            let Ok(n) = Def::new(&body, sigs) else { continue };
            if n.params.len() == d.params.len()
                && n.body.cost() == d.body.cost()
                && n.id != d.id
                && out.get(&n.id).is_none()
                && reference.get(&n.id).is_none()
            {
                out.admit(n, sigs).expect("flat");
                break;
            }
        }
    }
    out
}

fn pick<X: Clone>(v: &[X], state: &mut u64) -> X {
    v[(splitmix(state) % v.len() as u64) as usize].clone()
}

/// Keeps the shape; redraws predicates, polarity, connective and terms.
fn scramble(n: &Node, u: &Universe, arity: usize, state: &mut u64) -> Node {
    match n {
        Node::And(o) | Node::Or(o) => {
            let ops = o.iter().map(|c| scramble(c, u, arity, state)).collect();
            if splitmix(state) & 1 == 0 || !u.or {
                Node::And(ops)
            } else {
                Node::Or(ops)
            }
        }
        Node::Not(q) => Node::Not(Box::new(scramble(q, u, arity, state))),
        Node::Quant { forall, domain, var_ty, body } => Node::Quant {
            forall: *forall,
            domain: domain.clone(),
            var_ty: *var_ty,
            body: Box::new(scramble(body, u, arity, state)),
        },
        Node::Rel { .. } => {
            let (pred, roles) = pick(&u.preds, state);
            let args = roles
                .iter()
                .map(|(r, ty)| {
                    let use_param = arity > 0 && (u.terms.is_empty() || splitmix(state) % 3 != 0);
                    let t = if use_param {
                        T::Param((splitmix(state) % arity as u64) as usize, *ty)
                    } else {
                        pick(&u.terms, state)
                    };
                    (r.clone(), t)
                })
                .collect();
            Node::Rel { pred, args }
        }
        other => other.clone(),
    }
}
