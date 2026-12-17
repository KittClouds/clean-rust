//! One identity in several independent realities, each with its own structural body and revisions.
//! Semantic anchors are stored once; a membership is a small reference. Publication is atomic.

use crate::cycle::{audit, Edge};
use crate::dag::Dag;
use crate::lorentz::Matrix;
use crate::metric::Point;
use std::collections::BTreeMap;
use std::sync::Arc;
use thist_gf04::relation::RelationId;

pub type Identity = u32;
pub type Occ = u32;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Membership<'a> {
    /// The occurrences of the identity in this reality.
    Member(&'a [Occ]),
    ExplicitNonMember,
    Unknown,
    Inapplicable,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Declared {
    NotMember,
    Inapplicable,
}

/// Coordinates in independently shared chunks, so relocating one occurrence copies one chunk and the chunk table,
/// never the structural body.
#[derive(Clone, Default)]
pub struct Coordinates {
    chunk: Vec<Arc<Vec<Option<Point>>>>,
}

pub const CHUNK: usize = 1024;

impl Coordinates {
    pub fn get(&self, o: Occ) -> Option<Point> {
        *self.chunk.get(o as usize / CHUNK)?.get(o as usize % CHUNK)?
    }
    pub fn set(&mut self, o: Occ, p: Option<Point>) {
        let c = o as usize / CHUNK;
        while self.chunk.len() <= c {
            self.chunk.push(Arc::new(vec![None; CHUNK]));
        }
        Arc::make_mut(&mut self.chunk[c])[o as usize % CHUNK] = p;
    }
    pub fn count(&self) -> usize {
        self.chunk.iter().map(|c| c.iter().flatten().count()).sum()
    }
    /// Chunks held by the same allocation in both.
    pub fn shared_with(&self, other: &Coordinates) -> usize {
        self.chunk.iter().zip(&other.chunk).filter(|(a, b)| Arc::ptr_eq(a, b)).count()
    }
}

/// The structural body and its identity tables, shared until a structural change.
#[derive(Clone, Default)]
pub struct Structure {
    pub body: Dag,
    pub identity_of: Vec<Identity>,
    pub retired: Vec<bool>,
    occurrences: BTreeMap<Identity, Vec<Occ>>,
    declared: BTreeMap<Identity, Declared>,
}

#[derive(Clone)]
pub struct Reality {
    pub relation: RelationId,
    /// Coordinates are comparable only within one frame.
    pub frame: u32,
    pub structure_revision: u64,
    pub metric_revision: u64,
    pub structure: Arc<Structure>,
    pub coordinate: Coordinates,
}

impl Reality {
    pub fn new(relation: RelationId, frame: u32) -> Self {
        Reality {
            relation,
            frame,
            structure_revision: 0,
            metric_revision: 0,
            structure: Arc::default(),
            coordinate: Coordinates::default(),
        }
    }

    pub fn membership(&self, id: Identity) -> Membership<'_> {
        if let Some(o) = self.structure.occurrences.get(&id) {
            return Membership::Member(o);
        }
        match self.structure.declared.get(&id) {
            Some(Declared::NotMember) => Membership::ExplicitNonMember,
            Some(Declared::Inapplicable) => Membership::Inapplicable,
            None => Membership::Unknown,
        }
    }

    /// Changing what the edges mean is a structural change: every observation made under the old meaning is stale.
    pub fn set_relation(&mut self, relation: RelationId) {
        self.relation = relation;
        self.structure_revision += 1;
    }

    /// A new occurrence below the given parent occurrences (any number of them).
    pub fn add_occurrence(&mut self, id: Identity, parents: &[Occ]) -> Result<Occ, &'static str> {
        if parents.iter().any(|&p| !self.live(p)) {
            return Err("unknown or retired parent occurrence");
        }
        if self.structure.declared.contains_key(&id) {
            return Err("identity is declared outside this reality");
        }
        let s = Arc::make_mut(&mut self.structure);
        let o = s.body.n() as Occ;
        s.body.succ.push(Vec::new());
        s.body.pred.push(Vec::new());
        s.identity_of.push(id);
        s.retired.push(false);
        for &p in parents {
            // A fresh sink cannot close a cycle.
            if !s.body.succ[p as usize].contains(&o) {
                s.body.succ[p as usize].push(o);
                s.body.pred[o as usize].push(p);
            }
        }
        s.occurrences.entry(id).or_default().push(o);
        self.structure_revision += 1;
        Ok(o)
    }

    pub fn live(&self, o: Occ) -> bool {
        (o as usize) < self.structure.body.n() && !self.structure.retired[o as usize]
    }

    /// Retires a leaf occurrence. Its number is never reused.
    pub fn retire(&mut self, o: Occ) -> Result<(), &'static str> {
        if !self.live(o) {
            return Err("unknown or retired occurrence");
        }
        if !self.structure.body.succ[o as usize].is_empty() {
            return Err("occurrence still has successors");
        }
        let s = Arc::make_mut(&mut self.structure);
        for p in s.body.pred[o as usize].clone() {
            s.body.delete_edge(p, o);
        }
        s.retired[o as usize] = true;
        let id = s.identity_of[o as usize];
        let list = s.occurrences.get_mut(&id).expect("occurrence is registered");
        list.retain(|&x| x != o);
        if list.is_empty() {
            s.occurrences.remove(&id);
        }
        self.coordinate.set(o, None);
        self.structure_revision += 1;
        Ok(())
    }

    pub fn declare(&mut self, id: Identity, what: Declared) -> Result<(), &'static str> {
        if self.structure.occurrences.contains_key(&id) {
            return Err("identity has occurrences here");
        }
        Arc::make_mut(&mut self.structure).declared.insert(id, what);
        self.structure_revision += 1;
        Ok(())
    }

    pub fn link(&mut self, parent: Occ, child: Occ) -> Result<(), &'static str> {
        if !self.live(parent) || !self.live(child) {
            return Err("unknown or retired occurrence");
        }
        Arc::make_mut(&mut self.structure).body.insert_edge(parent, child).map_err(|_| "cycle or duplicate edge")?;
        self.structure_revision += 1;
        Ok(())
    }

    pub fn place(&mut self, o: Occ, p: Point) -> Result<(), &'static str> {
        if !self.live(o) {
            return Err("unknown or retired occurrence");
        }
        self.coordinate.set(o, Some(p));
        self.metric_revision += 1;
        Ok(())
    }

    /// Stored bytes of the membership records, excluding anchors.
    pub fn payload_bytes(&self) -> usize {
        4 * self.structure.identity_of.len() + 8 * self.structure.body.edges() + 24 * self.coordinate.count()
    }
}

#[derive(Clone)]
pub struct Atlas {
    pub anchors: Vec<Arc<[f32]>>,
    pub generation: u64,
    pub realities: Vec<Arc<Reality>>,
    /// Transitions that claim path-independent coordinate equivalence between frames.
    pub transitions: Arc<Vec<Edge>>,
}

/// Copy-on-write change set. Untouched realities stay the same allocation.
pub struct Transaction {
    base: u64,
    realities: Vec<Arc<Reality>>,
    transitions: Arc<Vec<Edge>>,
}

impl Atlas {
    pub fn new() -> Self {
        Atlas { anchors: Vec::new(), generation: 0, realities: Vec::new(), transitions: Arc::default() }
    }

    pub fn begin(&self) -> Transaction {
        Transaction { base: self.generation, realities: self.realities.clone(), transitions: self.transitions.clone() }
    }

    /// Publishes all changes or none. Fails if another transaction published first.
    pub fn commit(
        &mut self,
        t: Transaction,
        validate: impl Fn(&Reality) -> Result<(), &'static str>,
    ) -> Result<u64, &'static str> {
        if t.base != self.generation {
            return Err("stale transaction");
        }
        for (i, r) in t.realities.iter().enumerate() {
            if self.realities.get(i).is_none_or(|old| !Arc::ptr_eq(old, r)) {
                if self.realities.get(i).is_none_or(|old| !Arc::ptr_eq(&old.structure, &r.structure)) {
                    r.structure.body.topo().ok_or("structural cycle")?;
                }
                validate(r)?;
            }
        }
        if !Arc::ptr_eq(&self.transitions, &t.transitions) {
            let frames = t.transitions.iter().map(|e| e.u.max(e.v) + 1).max().unwrap_or(0);
            if !t.transitions.iter().all(|e| e.g.is_lorentz()) {
                return Err("transition is not an isometry");
            }
            if !audit(frames, &t.transitions).witnesses.is_empty() {
                return Err("transitions are not path independent");
            }
        }
        self.realities = t.realities;
        self.transitions = t.transitions;
        self.generation += 1;
        Ok(self.generation)
    }
}

impl Default for Atlas {
    fn default() -> Self {
        Self::new()
    }
}

impl Transaction {
    pub fn add_reality(&mut self, r: Reality) -> usize {
        self.realities.push(Arc::new(r));
        self.realities.len() - 1
    }
    pub fn reality(&mut self, i: usize) -> &mut Reality {
        Arc::make_mut(&mut self.realities[i])
    }
    /// Sets or replaces the transition between two frames: coordinates in `u` equal `g` applied to those in `v`.
    pub fn set_transition(&mut self, u: usize, v: usize, g: Matrix) {
        let edges = Arc::make_mut(&mut self.transitions);
        edges.retain(|e| !(e.u == u && e.v == v) && !(e.u == v && e.v == u));
        edges.push(Edge { u, v, g });
    }
}
