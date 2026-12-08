//! Immutable registry generations (contract sections 9, 16 of the Owner GO).
//!
//! Declarations go into a pending builder. `publish` atomically creates generation G+1 by
//! copying the previous snapshot and adding the pending declarations. Published snapshots are
//! never mutated. On any publish failure nothing is installed and the builder is unchanged.

use std::collections::{BTreeMap, BTreeSet};

use crate::canon::sha256_hex;
use crate::error::{Class, Error};
use crate::ident::{identifier_problem, MAX_DOMAIN};
use crate::signature::{registry_identifier_error, Signature};
use crate::types::{Literal, Type};

/// A domain member: an entity identifier, or a literal of the domain's member type.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub enum Member {
    Entity(String),
    Lit(Literal),
}

impl Member {
    pub fn ty(&self) -> Type {
        match self {
            Member::Entity(_) => Type::Entity,
            Member::Lit(l) => l.ty(),
        }
    }

    /// Display token used in fixture output.
    pub fn token(&self) -> String {
        match self {
            Member::Entity(e) => e.clone(),
            Member::Lit(l) => l.token(),
        }
    }
}

/// A finite domain bound to one context (contract section 9).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Domain {
    pub member_type: Type,
    pub complete: bool,
    /// Sorted and distinct.
    pub members: Vec<Member>,
}

/// One immutable published generation.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Snapshot {
    pub generation: u64,
    entities: BTreeSet<String>,
    concepts: BTreeSet<String>,
    predicates: BTreeMap<String, Signature>,
    /// context identifier -> domain identifier -> domain
    domains: BTreeMap<String, BTreeMap<String, Domain>>,
}

impl Snapshot {
    fn empty() -> Snapshot {
        Snapshot {
            generation: 0,
            entities: BTreeSet::new(),
            concepts: BTreeSet::new(),
            predicates: BTreeMap::new(),
            domains: BTreeMap::new(),
        }
    }

    pub fn has_entity(&self, id: &str) -> bool {
        self.entities.contains(id)
    }

    pub fn has_concept(&self, id: &str) -> bool {
        self.concepts.contains(id)
    }

    pub fn predicate(&self, key: &str) -> Option<&Signature> {
        self.predicates.get(key)
    }

    pub fn domain(&self, context: &str, id: &str) -> Option<&Domain> {
        self.domains.get(context).and_then(|m| m.get(id))
    }

    /// Signatures referenced by key, for semantic identity lines.
    pub fn predicate_keys(&self) -> impl Iterator<Item = &String> {
        self.predicates.keys()
    }
}

#[derive(Debug, Clone, Default)]
struct Pending {
    entities: BTreeSet<String>,
    concepts: BTreeSet<String>,
    predicates: BTreeMap<String, Signature>,
    domains: BTreeMap<String, BTreeMap<String, Domain>>,
    /// First declaration in the batch that publication must reject.
    rejected: Option<Error>,
}

#[derive(Debug, Clone)]
pub struct Registry {
    history: Vec<Snapshot>,
    pending: Pending,
}

impl Default for Registry {
    fn default() -> Self {
        Self::new()
    }
}

fn conflict() -> Error {
    Error::new(Class::RegistryRejected, "CONFLICTING_DEFINITION")
}

impl Registry {
    /// A registry whose only published generation is 0, the empty snapshot.
    pub fn new() -> Self {
        Registry {
            history: vec![Snapshot::empty()],
            pending: Pending::default(),
        }
    }

    pub fn latest(&self) -> u64 {
        (self.history.len() - 1) as u64
    }

    /// Historical access. An unpublished generation is `GenerationMismatch`.
    pub fn snapshot(&self, generation: u64) -> Result<&Snapshot, Error> {
        self.history
            .get(generation as usize)
            .ok_or_else(|| Error::new(Class::GenerationMismatch, ""))
    }

    fn published(&self) -> &Snapshot {
        self.history
            .last()
            .expect("history always holds generation 0")
    }

    pub fn declare_entity(&mut self, id: &str) -> Result<(), Error> {
        if let Some(p) = identifier_problem(id) {
            return Err(registry_identifier_error(p));
        }
        self.pending.entities.insert(id.to_string());
        Ok(())
    }

    pub fn declare_concept(&mut self, id: &str) -> Result<(), Error> {
        if let Some(p) = identifier_problem(id) {
            return Err(registry_identifier_error(p));
        }
        self.pending.concepts.insert(id.to_string());
        Ok(())
    }

    /// Identical redeclaration is a no-op. A different definition under the same key is rejected.
    pub fn declare_predicate(&mut self, sig: Signature) -> Result<(), Error> {
        let key = sig.key();
        if let Some(existing) = self
            .published()
            .predicates
            .get(&key)
            .or_else(|| self.pending.predicates.get(&key))
        {
            if *existing != sig {
                self.declare_rejected(conflict());
            }
            return Ok(());
        }
        self.pending.predicates.insert(key, sig);
        Ok(())
    }

    /// Declares a domain in a context. Members are checked and sorted here. Entity membership is
    /// checked at publish, so a domain may refer to an entity declared in the same batch.
    pub fn declare_domain(
        &mut self,
        context: &str,
        id: &str,
        member_type: Type,
        complete: bool,
        mut members: Vec<Member>,
    ) -> Result<(), Error> {
        if let Some(p) = identifier_problem(context).or_else(|| identifier_problem(id)) {
            return Err(registry_identifier_error(p));
        }
        if members.len() > MAX_DOMAIN {
            return Err(Error::new(Class::ResourceLimit, "DOMAIN"));
        }
        if members.iter().any(|m| m.ty() != member_type) {
            self.declare_rejected(Error::new(Class::RegistryRejected, "MEMBER_TYPE"));
            return Ok(());
        }
        members.sort();
        if members.windows(2).any(|w| w[0] == w[1]) {
            self.declare_rejected(Error::new(Class::RegistryRejected, "DUPLICATE_MEMBER"));
            return Ok(());
        }
        let decl = Domain {
            member_type,
            complete,
            members,
        };
        let existing = self
            .published()
            .domains
            .get(context)
            .and_then(|m| m.get(id))
            .or_else(|| self.pending.domains.get(context).and_then(|m| m.get(id)));
        if let Some(existing) = existing {
            if *existing != decl {
                self.declare_rejected(conflict());
            }
            return Ok(());
        }
        self.pending
            .domains
            .entry(context.to_string())
            .or_default()
            .insert(id.to_string(), decl);
        Ok(())
    }

    /// Records a declaration that the next publication must reject (owner decision V05-1).
    /// The batch stays pending until `discard_pending`, as for any failed publication.
    pub fn declare_rejected(&mut self, error: Error) {
        self.pending.rejected.get_or_insert(error);
    }

    /// True while the pending builder holds declarations that have not been published.
    pub fn has_pending(&self) -> bool {
        !(self.pending.entities.is_empty()
            && self.pending.concepts.is_empty()
            && self.pending.predicates.is_empty()
            && self.pending.domains.is_empty()
            && self.pending.rejected.is_none())
    }

    /// Discards the entire unpublished declaration batch (amendment 03, A03-C3).
    ///
    /// Administrative recovery only. Published generations, the generation counter, assertions,
    /// admitted evidence and historical snapshots are not touched. Idempotent on an empty builder.
    /// Not a SISA instruction.
    pub fn discard_pending(&mut self) {
        self.pending = Pending::default();
    }

    /// Atomically publishes the pending declarations as the next generation.
    pub fn publish(&mut self) -> Result<u64, Error> {
        if let Some(error) = &self.pending.rejected {
            return Err(error.clone());
        }
        let base = self.published();
        let generation = base.generation + 1;
        let mut next = base.clone();
        next.generation = generation;
        next.entities.extend(self.pending.entities.iter().cloned());
        next.concepts.extend(self.pending.concepts.iter().cloned());
        for (k, s) in &self.pending.predicates {
            next.predicates.insert(k.clone(), s.clone());
        }
        for (ctx, doms) in &self.pending.domains {
            for (id, d) in doms {
                for m in &d.members {
                    if let Member::Entity(e) = m {
                        if !next.entities.contains(e) {
                            return Err(Error::new(Class::RegistryRejected, "UNKNOWN_ENTITY"));
                        }
                    }
                }
                next.domains
                    .entry(ctx.clone())
                    .or_default()
                    .insert(id.clone(), d.clone());
            }
        }
        self.history.push(next);
        self.pending = Pending::default();
        Ok(generation)
    }
}

/// Digest of a published snapshot, used in receipts and tests to show that
/// historical generations are unchanged. Not an identity class of the contract.
pub fn snapshot_digest(s: &Snapshot) -> String {
    let mut body = format!("generation {}\n", s.generation);
    for e in &s.entities {
        body.push_str(&format!("entity {e}\n"));
    }
    for c in &s.concepts {
        body.push_str(&format!("concept {c}\n"));
    }
    for (k, sig) in &s.predicates {
        body.push_str(&format!("predicate {k} {}\n", sig.canonical()));
    }
    for (ctx, doms) in &s.domains {
        for (id, d) in doms {
            body.push_str(&format!(
                "domain {ctx} {id} {} {} {}\n",
                d.member_type.name(),
                if d.complete { "complete" } else { "incomplete" },
                d.members
                    .iter()
                    .map(|m| m.token())
                    .collect::<Vec<_>>()
                    .join(" ")
            ));
        }
    }
    sha256_hex(body.as_bytes())
}
