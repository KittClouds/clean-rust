//! A long-lived family of computations kept current as evidence is admitted.
//!
//! The family is one shared node list. After an admission only the changed atoms' dependants are
//! recomputed, in node order, and propagation stops where a node's planes do not change. The
//! comparator recomputes every node. Both read evidence from the K0 store; K0 itself only admits,
//! it never retracts, so evidence withdrawal has no incremental path here and means rebuilding.

use std::collections::BTreeSet;
use std::time::Instant;

use grimoire_abstraction::def::Library;
use grimoire_gr04_harness::{Rng, Task};
use grimoire_gr04r::engine::minimum_costs;
use grimoire_gr04r::problem;
use grimoire_k0::store::{AdmitRequest, TrustedHarness};

use crate::body::{Body, Certificate, Op, Planes, Refusal, apply, check, read_planes, shadow};

pub struct Family {
    ops: Vec<Op>,
    pub values: Vec<Planes>,
    atoms: Vec<String>,
    atom_node: Vec<usize>,
    dependants: Vec<Vec<usize>>,
    pub roots: Vec<usize>,
    mask: u64,
}

impl Family {
    pub fn build(task: &Task, programs: &[String]) -> (Family, Vec<Certificate>) {
        let mut body = Body::new(task);
        let certificates: Vec<Certificate> =
            programs.iter().map(|p| body.certify(p).expect("admitted program")).collect();
        let mut dependants = vec![Vec::new(); body.ops.len()];
        let mut atom_node = vec![0; body.atoms.len()];
        for (i, op) in body.ops.iter().enumerate() {
            match op {
                Op::Atom(a) => atom_node[*a] = i,
                Op::Not(q) => dependants[*q].push(i),
                Op::And(o) | Op::Or(o) => o.iter().for_each(|&c| dependants[c].push(i)),
                Op::True | Op::False => {}
            }
        }
        let family = Family {
            roots: certificates.iter().map(|c| c.root).collect(),
            ops: body.ops,
            values: body.values,
            atoms: body.atoms,
            atom_node,
            dependants,
            mask: grimoire_gr04r::mask(task.worlds.len()),
        };
        (family, certificates)
    }

    pub fn nodes(&self) -> usize {
        self.ops.len()
    }

    fn value(&self, task: &Task, i: usize) -> Planes {
        apply(&self.ops[i], &self.values, |a| read_planes(task, &self.atoms[a]), self.mask)
    }

    /// Recomputes what depends on the changed atoms; returns the nodes visited.
    pub fn repair(&mut self, task: &Task, changed: &[usize]) -> usize {
        // Node order is a topological order, so one forward pass over the flags sees every operand
        // before its users.
        let mut dirty = vec![false; self.ops.len()];
        let mut first = self.ops.len();
        for &a in changed {
            dirty[self.atom_node[a]] = true;
            first = first.min(self.atom_node[a]);
        }
        let mut visited = 0;
        for i in first..self.ops.len() {
            if !dirty[i] {
                continue;
            }
            visited += 1;
            let v = self.value(task, i);
            if v != self.values[i] {
                self.values[i] = v;
                self.dependants[i].iter().for_each(|&d| dirty[d] = true);
            }
        }
        visited
    }

    pub fn recompute(&mut self, task: &Task) {
        for i in 0..self.ops.len() {
            self.values[i] = self.value(task, i);
        }
    }

    pub fn atom_index(&self, key: &str) -> Option<usize> {
        self.atoms.iter().position(|a| a == key)
    }

    pub fn atom_keys(&self) -> &[String] {
        &self.atoms
    }
}

/// Admits `bits` new supporting or opposing records at random; returns the atoms touched.
fn admit_random(task: &mut Task, atoms: &[String], bits: usize, rng: &mut Rng, serial: &mut u64) -> Vec<String> {
    let harness = TrustedHarness::acquire("forge-living");
    let mut touched = BTreeSet::new();
    let mut tries = 0;
    let mut admitted = 0;
    while admitted < bits && tries < 1000 * bits {
        tries += 1;
        let atom = &atoms[rng.below(atoms.len())];
        let w = rng.below(task.worlds.len());
        let positive = rng.below(2) == 0;
        let context = task.worlds[w].clone();
        let status = task.env.store.context(&context).map(|c| c.status(atom, c.evidence_generation()));
        if status.is_some_and(|s| if positive { s.pos } else { s.neg }) {
            continue;
        }
        *serial += 1;
        let receipt = format!("m{serial}");
        task.env
            .store
            .admit(&harness, &task.env.registry, &AdmitRequest {
                context: &context,
                receipt: &receipt,
                positive,
                atom,
                generation: task.env.generation,
                source: "owner:forge-living",
            })
            .expect("admission");
        admitted += 1;
        touched.insert(atom.clone());
    }
    touched.into_iter().collect()
}

pub struct Trial {
    pub bits: usize,
    pub programs: usize,
    pub nodes: usize,
    pub build_us: f64,
    pub repair_us: f64,
    pub recompute_us: f64,
    pub visited: f64,
    pub roots_changed: f64,
    pub mismatches: usize,
    pub stale_refused: bool,
    pub k0_agrees: bool,
    pub k0_us: f64,
}

/// `rounds` admissions of `bits` records each against every program up to cost `upto`.
pub fn trial(task: &mut Task, upto: usize, bits: usize, rounds: usize, seed: u64) -> Trial {
    let programs: Vec<String> = {
        let pb = problem(task);
        let mut p: Vec<String> = minimum_costs(&pb, &Library::default(), upto).into_keys().collect();
        p.sort();
        p
    };
    let started = Instant::now();
    let (mut family, certificates) = Family::build(task, &programs);
    let build_us = started.elapsed().as_secs_f64() * 1e6;
    let atoms = family.atom_keys().to_vec();
    let mut rng = Rng(seed);
    let mut serial = 0;
    let (mut repair, mut full, mut visited, mut changed_roots) = (Vec::new(), Vec::new(), 0usize, 0usize);
    let mut mismatches = 0;
    for _ in 0..rounds {
        let touched = admit_random(task, &atoms, bits, &mut rng, &mut serial);
        let changed: Vec<usize> = touched.iter().filter_map(|k| family.atom_index(k)).collect();
        let before: Vec<Planes> = family.roots.iter().map(|&r| family.values[r]).collect();
        let started = Instant::now();
        visited += family.repair(task, &changed);
        repair.push(started.elapsed().as_secs_f64() * 1e6);
        let repaired = family.values.clone();
        changed_roots += family.roots.iter().zip(&before).filter(|(r, b)| family.values[**r] != **b).count();
        let started = Instant::now();
        family.recompute(task);
        full.push(started.elapsed().as_secs_f64() * 1e6);
        mismatches += repaired.iter().zip(&family.values).filter(|(a, b)| a != b).count();
    }
    // A certificate issued before the admissions must be refused now.
    let stale_refused = certificates.first().is_none_or(|c| check(task, c) == Err(Refusal::StaleEvidence));
    // K0 as reference on a sample of the repaired family.
    let step = (programs.len() / 40).max(1);
    let mut fresh = Body::new(task);
    let mut k0_agrees = true;
    let started = Instant::now();
    let mut sampled = 0;
    for (p, &root) in programs.iter().zip(&family.roots).step_by(step) {
        let c = fresh.certify(p).expect("admitted program");
        k0_agrees &= c.status == family.values[root] && shadow(task, &c);
        sampled += 1;
    }
    let k0_us = started.elapsed().as_secs_f64() * 1e6 / sampled as f64 * programs.len() as f64;
    repair.sort_by(f64::total_cmp);
    full.sort_by(f64::total_cmp);
    Trial {
        bits,
        programs: programs.len(),
        nodes: family.nodes(),
        build_us,
        repair_us: repair[repair.len() / 2],
        recompute_us: full[full.len() / 2],
        visited: visited as f64 / rounds as f64,
        roots_changed: changed_roots as f64 / rounds as f64,
        mismatches,
        stale_refused,
        k0_agrees,
        k0_us,
    }
}
