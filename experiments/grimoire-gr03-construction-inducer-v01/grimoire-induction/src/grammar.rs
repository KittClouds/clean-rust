//! The bounded synthesis grammar, candidate identity, proven equivalence, and lowering of a
//! candidate to a GR-01 construction plus its carrier overlay.
//!
//! GR-01 templates take a predicate only from a captured occurrence, so a construction cannot name
//! one. A lowered candidate therefore holds, beside the GR-01 construction, one *carrier* per
//! predicate: an anchor word of the pattern for which the overlay adds a predicate occurrence,
//! tagged with a form only this construction accepts (amendment 01, item A1).

use crate::surface::{Item, ENTITY};
use grimoire_construction::envelope::{Anchor, Envelope, Occurrence};
use grimoire_construction::registry::{self as gr01, Category, Construction, ConstructionSet, PropT, Template, TermT};
use grimoire_construction::semantic::RoleMap;
use grimoire_k0::canon::{self, sha256_hex};
use grimoire_k0::ir::{Prop, Term};
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;

pub const MAX_ANCHORS: usize = 4;
pub const MIN_ITEMS: usize = 2;
pub const MAX_ITEMS: usize = 7;

const GR01_REGISTRY: &str =
    include_str!("../../../grimoire-gr01-construction-bridge-v01/GR01-CONSTRUCTION-REGISTRY.json");

/// The result category. Supplied by the condition, never induced.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub enum Interface {
    Property,
    Proposition,
}

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub struct Atom {
    pub pred: String,
    /// Variables filling the predicate's first and second role.
    pub args: [usize; 2],
}

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub enum Tmpl {
    Atom(Atom),
    Not(Atom),
    And(Atom, Atom),
    Or(Atom, Atom),
}

impl Tmpl {
    pub fn atoms(&self) -> Vec<&Atom> {
        match self {
            Tmpl::Atom(a) | Tmpl::Not(a) => vec![a],
            Tmpl::And(a, b) | Tmpl::Or(a, b) => vec![a, b],
        }
    }

    /// Distinct predicates in order of first appearance.
    pub fn predicates(&self) -> Vec<&str> {
        let mut out: Vec<&str> = Vec::new();
        for a in self.atoms() {
            if !out.contains(&a.pred.as_str()) {
                out.push(&a.pred);
            }
        }
        out
    }
}

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub struct Candidate {
    pub interface: Interface,
    pub items: Vec<Item>,
    pub template: Tmpl,
}

/// Identity under proven equivalence: same interface and pattern, and templates equal under K0
/// canonicalization with captures as distinct symbols.
pub type Key = (Interface, Vec<Item>, String);

pub fn variables(items: &[Item]) -> (usize, usize) {
    let positions: Vec<usize> = items
        .iter()
        .filter_map(|i| match i {
            Item::Var(v) => Some(*v),
            _ => None,
        })
        .collect();
    let distinct: BTreeSet<usize> = positions.iter().copied().collect();
    (distinct.len(), positions.len())
}

/// Whether a surface generalization lies in the grammar for this interface. A rule name that starts
/// with `limit_` is a limit (the enumeration is then incomplete), any other is outside the grammar.
pub fn surface_rule(items: &[Item], interface: Interface) -> Result<(), &'static str> {
    let (distinct, positions) = variables(items);
    if distinct > 2 {
        return Err("captures_over_two");
    }
    if positions < 2 {
        return Err("captures_under_two");
    }
    let lex = items.len() - positions;
    if lex == 0 {
        return Err("no_lexical_anchor");
    }
    if lex > MAX_ANCHORS {
        return Err("limit_anchors");
    }
    let pattern = match interface {
        Interface::Property => {
            if !matches!(items.first(), Some(Item::Var(_))) {
                return Err("p0_subject_first");
            }
            &items[1..]
        }
        Interface::Proposition => items,
    };
    if pattern.len() < MIN_ITEMS || pattern.len() > MAX_ITEMS {
        return Err("pattern_length");
    }
    Ok(())
}

/// GR-01 binds each capture once, so a repeated variable cannot be published.
pub fn representable(items: &[Item]) -> bool {
    variables(items) == (2, 2)
}

fn symbolic(a: &Atom, roles: &RoleMap) -> Option<Prop> {
    let (r1, r2) = roles.get(&a.pred)?;
    let (name, version) = a.pred.rsplit_once('@')?;
    let mut bindings = vec![
        (r1.clone(), Term::Ref(format!("?{}", a.args[0]))),
        (r2.clone(), Term::Ref(format!("?{}", a.args[1]))),
    ];
    bindings.sort_by(|x, y| x.0.cmp(&y.0));
    Some(Prop::Rel {
        predicate: name.to_string(),
        version: version.to_string(),
        bindings,
    })
}

/// The K0 canonical form of a template with its variables as distinct symbols.
pub fn canonical_template(t: &Tmpl, roles: &RoleMap) -> Option<String> {
    let p = match t {
        Tmpl::Atom(a) => symbolic(a, roles)?,
        Tmpl::Not(a) => Prop::Not(Box::new(symbolic(a, roles)?)),
        Tmpl::And(a, b) => Prop::And(vec![symbolic(a, roles)?, symbolic(b, roles)?]),
        Tmpl::Or(a, b) => Prop::Or(vec![symbolic(a, roles)?, symbolic(b, roles)?]),
    };
    Some(canon::encode(&canon::normalize(&p)))
}

/// K0 surface text of a template with each variable replaced by a term.
pub fn program(t: &Tmpl, roles: &RoleMap, term: &dyn Fn(usize) -> String) -> Option<String> {
    let atom = |a: &Atom| -> Option<String> {
        let (r1, r2) = roles.get(&a.pred)?;
        Some(format!(
            "(rel {} ({r1} {}) ({r2} {}))",
            a.pred,
            term(a.args[0]),
            term(a.args[1])
        ))
    };
    Some(match t {
        Tmpl::Atom(a) => atom(a)?,
        Tmpl::Not(a) => format!("(not {})", atom(a)?),
        Tmpl::And(a, b) => format!("(and {} {})", atom(a)?, atom(b)?),
        Tmpl::Or(a, b) => format!("(or {} {})", atom(a)?, atom(b)?),
    })
}

/// The type-compatible bindings of the pattern's variables onto two entity roles.
pub fn bindings(items: &[Item], positional: bool) -> Vec<[usize; 2]> {
    match variables(items).0 {
        1 => vec![[0, 0]],
        2 if positional => vec![[0, 1]],
        2 => vec![[0, 1], [1, 0]],
        _ => Vec::new(),
    }
}

/// Every template of the grammar over these atoms.
pub fn templates(atoms: &[Atom], not: bool, and: bool, or: bool, plain: bool) -> Vec<Tmpl> {
    let mut out = Vec::new();
    if plain {
        out.extend(atoms.iter().cloned().map(Tmpl::Atom));
    }
    if not {
        out.extend(atoms.iter().cloned().map(Tmpl::Not));
    }
    for (enabled, make) in [
        (and, Tmpl::And as fn(Atom, Atom) -> Tmpl),
        (or, Tmpl::Or as fn(Atom, Atom) -> Tmpl),
    ] {
        if enabled {
            for a in atoms {
                for b in atoms {
                    out.push(make(a.clone(), b.clone()));
                }
            }
        }
    }
    out
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Carrier {
    pub lemma: String,
    /// The anchor form the pattern requires, if any.
    pub form: Option<String>,
    /// The form tag only the owning construction accepts.
    pub tag: String,
    pub predicate: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Lowered {
    pub construction: Construction,
    pub carriers: Vec<Carrier>,
}

/// The constructions of the frozen GR-01 registry that have no predicate slot, and the lemmas they
/// use. Predicate-slot constructions would read every carrier occurrence as an ordinary verb.
pub fn base_bank() -> (ConstructionSet, BTreeSet<String>) {
    let all: Vec<Construction> = serde_json::from_str(GR01_REGISTRY).expect("frozen GR-01 registry parses");
    let kept: Vec<Construction> = all.into_iter().filter(|c| !has_predicate_slot(&c.pattern)).collect();
    let mut vocabulary = BTreeSet::new();
    for c in &kept {
        lemmas(&c.pattern, &mut vocabulary);
    }
    (ConstructionSet::empty().publish(kept).expect("subset publishes"), vocabulary)
}

/// The whole frozen GR-01 registry, used only for the coexistence diagnostic.
pub fn full_bank() -> ConstructionSet {
    ConstructionSet::from_json(GR01_REGISTRY).expect("frozen GR-01 registry publishes")
}

fn has_predicate_slot(items: &[gr01::Item]) -> bool {
    items.iter().any(|i| match i {
        gr01::Item::Slot { category, .. } => *category == Category::Predicate,
        gr01::Item::Alt(seqs) => seqs.iter().any(|s| has_predicate_slot(s)),
        gr01::Item::Opt(seq) => has_predicate_slot(seq),
        _ => false,
    })
}

fn lemmas(items: &[gr01::Item], out: &mut BTreeSet<String>) {
    for i in items {
        match i {
            gr01::Item::Lex { lemma, .. } => {
                out.insert(lemma.clone());
            }
            gr01::Item::Alt(seqs) => seqs.iter().for_each(|s| lemmas(s, out)),
            gr01::Item::Opt(seq) => lemmas(seq, out),
            _ => {}
        }
    }
}

/// Lowers a candidate to GR-01 data. `Err` names the representation rule that prevents it.
pub fn lower(c: &Candidate, vocabulary: &BTreeSet<String>, support: &[String]) -> Result<Lowered, &'static str> {
    if !representable(&c.items) {
        return Err("repeated_variable_not_representable");
    }
    let predicates = c.template.predicates();
    // Carriers: content words first, then position. The choice does not change the meaning.
    let mut anchors: Vec<(bool, usize)> = c
        .items
        .iter()
        .enumerate()
        .filter_map(|(i, item)| match item {
            Item::Lex { lemma, .. } => Some((vocabulary.contains(lemma), i)),
            _ => None,
        })
        .collect();
    anchors.sort();
    if anchors.len() < predicates.len() {
        return Err("carrier_shortfall");
    }
    let digest = sha256_hex(serde_json::to_string(c).expect("candidate serialises").as_bytes());
    let id = format!("cx.{}", &digest[..16]);
    let mut carriers = Vec::new();
    let mut carrier_at = std::collections::BTreeMap::new();
    for (k, predicate) in predicates.iter().enumerate() {
        let position = anchors[k].1;
        let Item::Lex { lemma, form } = &c.items[position] else { unreachable!("anchors are lexical") };
        let tag = format!("{id}.R{k}");
        carriers.push(Carrier {
            lemma: lemma.clone(),
            form: form.clone(),
            tag: tag.clone(),
            predicate: predicate.to_string(),
        });
        carrier_at.insert(position, k);
    }
    let start = match c.interface {
        Interface::Property => 1,
        Interface::Proposition => 0,
    };
    let pattern: Vec<gr01::Item> = c
        .items
        .iter()
        .enumerate()
        .skip(start)
        .map(|(i, item)| match item {
            Item::Lex { lemma, form } => match carrier_at.get(&i) {
                Some(k) => gr01::Item::Slot {
                    name: format!("R{k}"),
                    category: Category::Predicate,
                    form: Some(carriers[*k].tag.clone()),
                },
                None => gr01::Item::Lex { lemma: lemma.clone(), form: form.clone() },
            },
            Item::Var(v) => match c.interface {
                Interface::Property => gr01::Item::Sub { name: "o".into(), category: Category::Subject, form: None },
                Interface::Proposition => {
                    gr01::Item::Slot { name: format!("x{v}"), category: Category::Entity, form: None }
                }
            },
        })
        .collect();
    let term = |v: usize| match c.interface {
        // In the property form variable 0 is the open subject and variable 1 the object.
        Interface::Property => TermT::Var(if v == 0 { "s".into() } else { "k".into() }),
        Interface::Proposition => TermT::Capture(format!("x{v}")),
    };
    let atom = |a: &Atom| PropT::Rel {
        pred: format!("R{}", predicates.iter().position(|p| *p == a.pred).expect("listed")),
        first: term(a.args[0]),
        second: term(a.args[1]),
    };
    let body = match &c.template {
        Tmpl::Atom(a) => atom(a),
        Tmpl::Not(a) => PropT::Not(Box::new(atom(a))),
        Tmpl::And(a, b) => PropT::And(Box::new(atom(a)), Box::new(atom(b))),
        Tmpl::Or(a, b) => PropT::Or(Box::new(atom(a)), Box::new(atom(b))),
    };
    let template = match c.interface {
        // The object phrase takes the widest scope (amendment 01, item A5).
        Interface::Property => Template::Property {
            var: "s".into(),
            body: PropT::Give { subject: "o".into(), var: "k".into(), body: Box::new(body) },
        },
        Interface::Proposition => Template::Prop(body),
    };
    Ok(Lowered {
        construction: Construction {
            construction_id: id,
            version: 1,
            family: "induced".into(),
            pattern,
            template,
            form: None,
            guards: vec!["role_type".into()],
            support: support.to_vec(),
        },
        carriers,
    })
}

/// Adds, for every carrier, a predicate occurrence over each matching anchor word. Existing
/// occurrences are kept, so every other construction sees the envelope unchanged.
pub fn overlay(env: &Envelope, carriers: &[Carrier]) -> Envelope {
    let mut out = env.clone();
    for c in carriers {
        for o in &env.occurrences {
            if o.category.is_some() {
                continue;
            }
            let Some(a) = &o.anchor else { continue };
            if a.lemma != c.lemma || (c.form.is_some() && a.form != c.form) {
                continue;
            }
            out.occurrences.push(Occurrence {
                id: format!("{}~{}", o.id, c.tag),
                from: o.from,
                to: o.to,
                anchor: Some(Anchor { lemma: a.lemma.clone(), form: Some(c.tag.clone()), class: None }),
                category: Some("predicate".into()),
                entities: vec![],
                concepts: vec![],
                predicates: vec![c.predicate.clone()],
                literals: vec![],
                provenance: "gr03:carrier".into(),
            });
        }
    }
    out
}

/// The participant category of the grammar.
pub fn participant_category() -> &'static str {
    ENTITY
}
