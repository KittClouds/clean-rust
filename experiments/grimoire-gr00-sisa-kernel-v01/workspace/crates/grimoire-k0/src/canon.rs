//! Canonicalization and the identity classes (contract sections 5, 6, 7; amendment 02 sections 1, 2, 3).
//!
//! Transformations are the declared normalizer only: de Bruijn binders, flattening and
//! commutative sorting and deduplication of AND/OR, single-operand collapse, role ordering.
//! Negation, quantifier order and other equivalences are NOT canonicalized (contract section 5).
//!
//! Propositions carry the `grimoire.*.v2` identity tags. Closed FIND queries carry the
//! `grimoire.query.*.v3` tags, which are disjoint from every proposition tag (amendment 02, section 3.2).

use std::collections::BTreeSet;

use sha2::{Digest, Sha256};

use crate::error::{Class, Error};
use crate::ident::MAX_CANONICAL_BYTES;
use crate::ir::{Prop, Term};
use crate::registry::Snapshot;
use crate::signature::Signature;
use crate::validate::{ClosedProposition, ClosedQuery};

/// Canonical grammar version (amendment 02, section 1.5). The identity tags carry their own versions.
pub const GRAMMAR_VERSION: &str = "grimoire.canonical.v3";

pub fn sha256_hex(data: &[u8]) -> String {
    let digest = Sha256::digest(data);
    digest.iter().map(|b| format!("{b:02x}")).collect()
}

/// `SHA-256(tag || "\n" || body)`, the form used by every identity and receipt digest.
pub fn tagged(tag: &str, body: &str) -> String {
    sha256_hex(format!("{tag}\n{body}").as_bytes())
}

/// Declared normalizer. Operands are normalized bottom-up. Same-operator children are flattened,
/// operands are sorted by canonical bytes, duplicates are removed, and a single remaining operand
/// replaces its connective. REL bindings are sorted by role identifier.
pub fn normalize(p: &Prop) -> Prop {
    match p {
        Prop::True | Prop::False | Prop::Type { .. } | Prop::Equal { .. } => p.clone(),
        Prop::Rel {
            predicate,
            version,
            bindings,
        } => {
            let mut b = bindings.clone();
            b.sort_by(|x, y| x.0.as_bytes().cmp(y.0.as_bytes()));
            Prop::Rel {
                predicate: predicate.clone(),
                version: version.clone(),
                bindings: b,
            }
        }
        Prop::Not(q) => Prop::Not(Box::new(normalize(q))),
        Prop::And(ops) => connective(ops, true),
        Prop::Or(ops) => connective(ops, false),
        Prop::Exists { domain, body } => Prop::Exists {
            domain: domain.clone(),
            body: Box::new(normalize(body)),
        },
        Prop::ForAll { domain, body } => Prop::ForAll {
            domain: domain.clone(),
            body: Box::new(normalize(body)),
        },
    }
}

fn connective(ops: &[Prop], conj: bool) -> Prop {
    let mut flat: Vec<(String, Prop)> = Vec::new();
    for op in ops {
        match (normalize(op), conj) {
            (Prop::And(inner), true) | (Prop::Or(inner), false) => {
                for x in inner {
                    flat.push((encode(&x), x));
                }
            }
            (other, _) => flat.push((encode(&other), other)),
        }
    }
    flat.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()));
    flat.dedup_by(|a, b| a.0 == b.0);
    if flat.len() == 1 {
        return flat.pop().expect("length checked").1;
    }
    let items: Vec<Prop> = flat.into_iter().map(|(_, p)| p).collect();
    if conj {
        Prop::And(items)
    } else {
        Prop::Or(items)
    }
}

/// Canonical encoding of an already normalized proposition (contract section 6).
pub fn encode(p: &Prop) -> String {
    match p {
        Prop::True => "true".to_string(),
        Prop::False => "false".to_string(),
        Prop::Not(q) => format!("(not {})", encode(q)),
        Prop::And(ops) => format!(
            "(and {})",
            ops.iter().map(encode).collect::<Vec<_>>().join(" ")
        ),
        Prop::Or(ops) => format!(
            "(or {})",
            ops.iter().map(encode).collect::<Vec<_>>().join(" ")
        ),
        Prop::Exists { domain, body } => format!("(exists {} {})", domain, encode(body)),
        Prop::ForAll { domain, body } => format!("(forall {} {})", domain, encode(body)),
        Prop::Rel {
            predicate,
            version,
            bindings,
        } => {
            let mut s = format!("(rel {predicate}@{version}");
            for (role, t) in bindings {
                s.push_str(&format!(" ({} {})", role, encode_term(t)));
            }
            s.push(')');
            s
        }
        Prop::Type { term, concept } => format!("(type {} {})", encode_term(term), concept),
        Prop::Equal { left, right } => {
            format!("(equal {} {})", encode_term(left), encode_term(right))
        }
    }
}

pub fn encode_term(t: &Term) -> String {
    match t {
        Term::Var { index, .. } => format!("(var {index})"),
        Term::Ref(e) => format!("(ref {e})"),
        Term::Lit(l) => l.canonical(),
    }
}

/// Normalizes, encodes, and enforces the canonical size limit.
pub fn canonical(p: &Prop) -> Result<String, Error> {
    let s = encode(&normalize(p));
    if s.len() > MAX_CANONICAL_BYTES {
        return Err(Error::new(Class::ResourceLimit, "CANONICAL"));
    }
    Ok(s)
}

/// Canonical form of a closed FIND query `(find D P*)` (amendment 02, section 3.1). The body is
/// normalized and encoded with `$x` as de Bruijn index 0. The variable name is not part of the form.
pub fn query_canonical(domain: &str, body: &Prop) -> Result<String, Error> {
    let s = format!("(find {} {})", domain, encode(&normalize(body)));
    if s.len() > MAX_CANONICAL_BYTES {
        return Err(Error::new(Class::ResourceLimit, "CANONICAL"));
    }
    Ok(s)
}

/// Predicate keys `PRED@V` referenced anywhere in the proposition.
pub fn referenced_predicates(p: &Prop) -> BTreeSet<String> {
    let mut out = BTreeSet::new();
    collect_predicates(p, &mut out);
    out
}

fn collect_predicates(p: &Prop, out: &mut BTreeSet<String>) {
    match p {
        Prop::Rel {
            predicate, version, ..
        } => {
            out.insert(format!("{predicate}@{version}"));
        }
        Prop::Not(q) | Prop::Exists { body: q, .. } | Prop::ForAll { body: q, .. } => {
            collect_predicates(q, out)
        }
        Prop::And(ops) | Prop::Or(ops) => {
            for o in ops {
                collect_predicates(o, out);
            }
        }
        Prop::True | Prop::False | Prop::Type { .. } | Prop::Equal { .. } => {}
    }
}

/// Source identity of a proposition: the expression text exactly as written, trimmed (contract section 7).
pub fn source_identity(src: &str) -> String {
    tagged("grimoire.source.v2", src)
}

/// Signature digest, used inside semantic identity.
pub fn signature_identity(sig: &Signature) -> String {
    tagged("grimoire.signature.v2", &sig.canonical())
}

/// Body shared by proposition and query semantic identities: the canonical form, then one
/// `sig <PRED@V> <digest>` line per referenced predicate that the snapshot declares.
fn semantic_body(canonical: &str, snap: &Snapshot, referenced: &BTreeSet<String>) -> String {
    let mut lines = Vec::new();
    for key in referenced {
        if let Some(sig) = snap.predicate(key) {
            lines.push(format!("sig {} {}", key, signature_identity(sig)));
        }
    }
    format!("{}\n{}", canonical, lines.join("\n"))
}

/// Semantic identity of a proposition over its canonical encoding and referenced signatures.
pub fn semantic_identity(
    canonical: &str,
    snap: &Snapshot,
    referenced: &BTreeSet<String>,
) -> String {
    tagged(
        "grimoire.semantic.v2",
        &semantic_body(canonical, snap, referenced),
    )
}

/// Semantic identity of a closed FIND query (amendment 02, section 3.2).
pub fn query_semantic_identity(
    canonical: &str,
    snap: &Snapshot,
    referenced: &BTreeSet<String>,
) -> String {
    tagged(
        "grimoire.query.semantic.v3",
        &semantic_body(canonical, snap, referenced),
    )
}

/// Body shared by proposition and query instance identities.
fn instance_body(
    semantic: &str,
    context: &str,
    registry_generation: u64,
    evidence_generation: u64,
    domain_generation: u64,
    provenance: &str,
) -> String {
    format!(
        "{semantic}\ncontext {context}\nregistry {registry_generation}\nevidence {evidence_generation}\ndomain {domain_generation}\nprovenance {provenance}"
    )
}

/// Instance identity: semantic identity plus context, generations and provenance.
pub fn instance_identity(
    semantic: &str,
    context: &str,
    registry_generation: u64,
    evidence_generation: u64,
    domain_generation: u64,
    provenance: &str,
) -> String {
    tagged(
        "grimoire.instance.v2",
        &instance_body(
            semantic,
            context,
            registry_generation,
            evidence_generation,
            domain_generation,
            provenance,
        ),
    )
}

/// Instance identity of a closed FIND query (amendment 02, section 3.2).
pub fn query_instance_identity(
    semantic: &str,
    context: &str,
    registry_generation: u64,
    evidence_generation: u64,
    domain_generation: u64,
    provenance: &str,
) -> String {
    tagged(
        "grimoire.query.instance.v3",
        &instance_body(
            semantic,
            context,
            registry_generation,
            evidence_generation,
            domain_generation,
            provenance,
        ),
    )
}

/// The three identity classes for one closed proposition in one context snapshot.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Identities {
    pub source: String,
    pub semantic: String,
    pub instance: String,
}

pub fn identities(
    cp: &ClosedProposition,
    snap: &Snapshot,
    provenance: &str,
    evidence_generation: u64,
) -> Identities {
    let referenced = referenced_predicates(cp.prop());
    let semantic = semantic_identity(cp.canonical(), snap, &referenced);
    let instance = instance_identity(
        &semantic,
        cp.context(),
        cp.generation(),
        evidence_generation,
        cp.generation(),
        provenance,
    );
    Identities {
        source: source_identity(cp.source()),
        semantic,
        instance,
    }
}

/// The three identity classes for one closed FIND query. The domain generation equals the registry
/// generation of the snapshot in which the query is evaluated (contract section 9; amendment 02, section 5).
pub fn query_identities(
    query: &ClosedQuery,
    snap: &Snapshot,
    context: &str,
    provenance: &str,
    evidence_generation: u64,
) -> Identities {
    let referenced = referenced_predicates(query.body());
    let semantic = query_semantic_identity(query.canonical(), snap, &referenced);
    let instance = query_instance_identity(
        &semantic,
        context,
        snap.generation,
        evidence_generation,
        snap.generation,
        provenance,
    );
    Identities {
        source: tagged("grimoire.query.source.v3", query.source()),
        semantic,
        instance,
    }
}
