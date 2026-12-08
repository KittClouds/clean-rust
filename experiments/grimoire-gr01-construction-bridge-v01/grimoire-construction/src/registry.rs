//! Constructions as data, and their immutable versioned registry (package A1).

use grimoire_k0::canon::sha256_hex;
use grimoire_k0::ident::identifier_problem;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Category {
    Entity,
    Concept,
    Predicate,
    Literal,
    Proposition,
    Property,
    Subject,
    Act,
}

impl Category {
    /// Categories filled by one recognised occurrence.
    pub fn is_lexical(self) -> bool {
        matches!(
            self,
            Self::Entity | Self::Concept | Self::Predicate | Self::Literal
        )
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub enum Item {
    Lex {
        lemma: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        form: Option<String>,
    },
    Slot {
        name: String,
        category: Category,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        form: Option<String>,
    },
    Sub {
        name: String,
        category: Category,
        /// Required verb form of a property.
        #[serde(default, skip_serializing_if = "Option::is_none")]
        form: Option<String>,
    },
    Alt(Vec<Vec<Item>>),
    /// An optional sequence with no semantic effect. It may not capture.
    Opt(Vec<Item>),
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub enum TermT {
    Capture(String),
    Var(String),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Quantifier {
    Exists,
    Forall,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub enum PropT {
    /// `first` and `second` fill the roles the environment declares for the predicate.
    Rel {
        pred: String,
        first: TermT,
        second: TermT,
    },
    Type {
        term: TermT,
        concept: String,
    },
    Equal(TermT, TermT),
    Not(Box<PropT>),
    And(Box<PropT>, Box<PropT>),
    Or(Box<PropT>, Box<PropT>),
    Quant {
        q: Quantifier,
        noun: String,
        var: String,
        body: Box<PropT>,
    },
    /// Fill the open subject of a property capture or of this template's property parameter.
    Apply {
        property: String,
        arg: TermT,
    },
    /// Apply a subject capture to `lambda var. body`.
    Give {
        subject: String,
        var: String,
        body: Box<PropT>,
    },
    Use(String),
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub enum Template {
    Prop(PropT),
    Property {
        var: String,
        body: PropT,
    },
    Subject {
        var: String,
        body: PropT,
    },
    Ask(PropT),
    Assert(PropT),
    /// `FIND` over the environment's query domain, with a property capture.
    Find(String),
}

impl Template {
    pub fn result(&self) -> Category {
        match self {
            Self::Prop(_) => Category::Proposition,
            Self::Property { .. } => Category::Property,
            Self::Subject { .. } => Category::Subject,
            Self::Ask(_) | Self::Assert(_) | Self::Find(_) => Category::Act,
        }
    }
}

/// The verb form of the property a construction builds. An unknown form fits any requirement.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub enum FormRule {
    Fixed(String),
    /// The common form of these captures. Captures with different forms do not match.
    Of(Vec<String>),
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Construction {
    pub construction_id: String,
    pub version: u32,
    pub family: String,
    pub pattern: Vec<Item>,
    pub template: Template,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub form: Option<FormRule>,
    /// Applicability guards: `role_type`, `concept_exists`.
    #[serde(default)]
    pub guards: Vec<String>,
    /// Provenance: example sentences supporting the correspondence.
    pub support: Vec<String>,
}

pub const GUARDS: &[&str] = &["role_type", "concept_exists"];

/// One immutable set of constructions. `flat` holds the patterns with `alt` and `opt` expanded.
#[derive(Debug, Clone)]
pub struct ConstructionSet {
    items: BTreeMap<(String, u32), Construction>,
    flat: Vec<((String, u32), Vec<Item>)>,
    generation: String,
}

impl ConstructionSet {
    pub fn empty() -> Self {
        Self {
            items: BTreeMap::new(),
            flat: Vec::new(),
            generation: sha256_hex(b"[]"),
        }
    }

    /// A new generation holding the old constructions plus `more`. The old set is unchanged.
    /// A published `(id, version)` cannot be redefined.
    pub fn publish(&self, more: Vec<Construction>) -> Result<Self, String> {
        let mut items = self.items.clone();
        for c in more {
            check(&c).map_err(|e| format!("{}@{}: {e}", c.construction_id, c.version))?;
            let key = (c.construction_id.clone(), c.version);
            match items.get(&key) {
                Some(old) if *old != c => {
                    return Err(format!(
                        "{}@{}: published versions are immutable",
                        key.0, key.1
                    ))
                }
                Some(_) => {}
                None => {
                    items.insert(key, c);
                }
            }
        }
        let list: Vec<&Construction> = items.values().collect();
        let bytes = serde_json::to_vec(&list).map_err(|e| e.to_string())?;
        let mut flat = Vec::new();
        for (key, c) in &items {
            for p in expand(&c.pattern) {
                flat.push((key.clone(), p));
            }
        }
        Ok(Self {
            items,
            flat,
            generation: sha256_hex(&bytes),
        })
    }

    pub fn from_json(text: &str) -> Result<Self, String> {
        let list: Vec<Construction> = serde_json::from_str(text).map_err(|e| e.to_string())?;
        Self::empty().publish(list)
    }

    pub fn generation(&self) -> &str {
        &self.generation
    }

    pub fn len(&self) -> usize {
        self.items.len()
    }

    pub fn is_empty(&self) -> bool {
        self.items.is_empty()
    }

    pub fn get(&self, key: &(String, u32)) -> Option<&Construction> {
        self.items.get(key)
    }

    /// Flat patterns in `(id, version)` order.
    pub fn flat(&self) -> &[((String, u32), Vec<Item>)] {
        &self.flat
    }
}

fn expand(pattern: &[Item]) -> Vec<Vec<Item>> {
    let mut out: Vec<Vec<Item>> = vec![Vec::new()];
    for item in pattern {
        let choices: Vec<Vec<Item>> = match item {
            Item::Alt(seqs) => seqs.iter().flat_map(|s| expand(s)).collect(),
            Item::Opt(seq) => std::iter::once(Vec::new()).chain(expand(seq)).collect(),
            other => vec![vec![other.clone()]],
        };
        out = out
            .iter()
            .flat_map(|head| {
                choices.iter().map(move |tail| {
                    let mut v = head.clone();
                    v.extend(tail.iter().cloned());
                    v
                })
            })
            .collect();
    }
    out
}

fn check(c: &Construction) -> Result<(), String> {
    if identifier_problem(&c.construction_id).is_some() {
        return Err("bad construction identifier".into());
    }
    if c.version == 0 {
        return Err("version must be positive".into());
    }
    if let Some(g) = c.guards.iter().find(|g| !GUARDS.contains(&g.as_str())) {
        return Err(format!("unknown guard {g}"));
    }
    let flat = expand(&c.pattern);
    if flat.len() > 16 {
        return Err("too many pattern alternatives".into());
    }
    for p in &flat {
        let mut captures = BTreeMap::new();
        let (mut lex, mut subs, mut slots) = (0, 0, 0);
        for item in p {
            let (name, category) = match item {
                Item::Lex { .. } => {
                    lex += 1;
                    continue;
                }
                Item::Slot { name, category, .. } => {
                    if !category.is_lexical() {
                        return Err(format!("slot {name} needs a lexical category"));
                    }
                    slots += 1;
                    (name, *category)
                }
                Item::Sub { name, category, .. } => {
                    if category.is_lexical() || *category == Category::Act {
                        return Err(format!("sub {name} needs a composable category"));
                    }
                    subs += 1;
                    (name, *category)
                }
                Item::Alt(_) | Item::Opt(_) => return Err("unexpanded pattern".into()),
            };
            if captures.insert(name.as_str(), category).is_some() {
                return Err(format!("capture {name} bound twice"));
            }
        }
        // Termination: a child must span less than its parent. The one unit form allowed is a
        // lift of a single recognised occurrence.
        if !(lex > 0 || slots + subs >= 2 || (slots == 1 && subs == 0)) {
            return Err("pattern could recurse without consuming input".into());
        }
        check_template(&c.template, &captures)?;
        if let Some(FormRule::Of(names)) = &c.form {
            if let Some(n) = names.iter().find(|n| !captures.contains_key(n.as_str())) {
                return Err(format!("form rule names unknown capture {n}"));
            }
        }
    }
    Ok(())
}

type Captures<'a> = BTreeMap<&'a str, Category>;

fn need(captures: &Captures, name: &str, category: Category) -> Result<(), String> {
    if captures.get(name) == Some(&category) {
        Ok(())
    } else {
        Err(format!(
            "template needs capture {name} of category {category:?}"
        ))
    }
}

fn check_template(t: &Template, captures: &Captures) -> Result<(), String> {
    let mut vars = Vec::new();
    match t {
        Template::Prop(p) | Template::Ask(p) | Template::Assert(p) => {
            check_prop(p, captures, &mut vars, None)
        }
        Template::Property { var, body } => {
            vars.push(var.as_str());
            check_prop(body, captures, &mut vars, None)
        }
        Template::Subject { var, body } => check_prop(body, captures, &mut vars, Some(var)),
        Template::Find(p) => need(captures, p, Category::Property),
    }
}

fn check_prop<'a>(
    p: &'a PropT,
    captures: &Captures,
    vars: &mut Vec<&'a str>,
    parameter: Option<&str>,
) -> Result<(), String> {
    let term = |t: &TermT, vars: &[&str]| match t {
        TermT::Var(v) if vars.contains(&v.as_str()) => Ok(()),
        TermT::Var(v) => Err(format!("unbound template variable {v}")),
        TermT::Capture(c) => match captures.get(c.as_str()) {
            Some(Category::Entity | Category::Literal) => Ok(()),
            _ => Err(format!("capture {c} is not a term")),
        },
    };
    match p {
        PropT::Rel {
            pred,
            first,
            second,
        } => {
            need(captures, pred, Category::Predicate)?;
            term(first, vars)?;
            term(second, vars)
        }
        PropT::Type { term: t, concept } => {
            need(captures, concept, Category::Concept)?;
            term(t, vars)
        }
        PropT::Equal(a, b) => {
            term(a, vars)?;
            term(b, vars)
        }
        PropT::Not(q) => check_prop(q, captures, vars, parameter),
        PropT::And(a, b) | PropT::Or(a, b) => {
            check_prop(a, captures, vars, parameter)?;
            check_prop(b, captures, vars, parameter)
        }
        PropT::Quant {
            noun, var, body, ..
        } => {
            need(captures, noun, Category::Concept)?;
            vars.push(var);
            let r = check_prop(body, captures, vars, parameter);
            vars.pop();
            r
        }
        PropT::Apply { property, arg } => {
            if parameter != Some(property.as_str()) {
                need(captures, property, Category::Property)?;
            }
            term(arg, vars)
        }
        PropT::Give { subject, var, body } => {
            need(captures, subject, Category::Subject)?;
            vars.push(var);
            let r = check_prop(body, captures, vars, parameter);
            vars.pop();
            r
        }
        PropT::Use(name) => need(captures, name, Category::Proposition),
    }
}
