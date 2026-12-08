//! The recognition envelope and its loader (package A2). Unknown fields are rejected.

use grimoire_k0::canon::sha256_hex;
use grimoire_k0::ident::identifier_problem;
use grimoire_k0::types::Literal;
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;

pub const SCHEMA: &str = "grimoire.gr01.envelope.v1";
pub const MAX_TOKENS: usize = 64;
pub const MAX_OCCURRENCES: usize = 256;
pub const MAX_REFERENCES: usize = 8;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Source {
    pub id: String,
    pub text: String,
    pub sha256: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Token {
    pub i: usize,
    pub start: usize,
    pub end: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Anchor {
    pub lemma: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub form: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub class: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct LiteralRef {
    pub kind: String,
    pub text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Occurrence {
    pub id: String,
    pub from: usize,
    pub to: usize,
    pub anchor: Option<Anchor>,
    pub category: Option<String>,
    #[serde(default)]
    pub entities: Vec<String>,
    #[serde(default)]
    pub concepts: Vec<String>,
    #[serde(default)]
    pub predicates: Vec<String>,
    #[serde(default)]
    pub literals: Vec<LiteralRef>,
    pub provenance: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Provenance {
    pub regime: String,
    pub producer: String,
    pub version: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Envelope {
    pub schema: String,
    pub source: Source,
    pub tokens: Vec<Token>,
    pub occurrences: Vec<Occurrence>,
    pub completeness: String,
    pub provenance: Provenance,
}

fn predicate_key_ok(key: &str) -> bool {
    key.rsplit_once('@').is_some_and(|(name, v)| {
        identifier_problem(name).is_none() && grimoire_k0::ident::canonical_unsigned(v)
    })
}

impl Envelope {
    pub fn load(json: &str) -> Result<Self, String> {
        let e: Self = serde_json::from_str(json).map_err(|e| e.to_string())?;
        e.check()?;
        Ok(e)
    }

    /// Structural checks. An oversized envelope is rejected here, before any search.
    pub fn check(&self) -> Result<(), String> {
        if self.schema != SCHEMA {
            return Err("unknown schema".into());
        }
        if self.tokens.len() > MAX_TOKENS || self.occurrences.len() > MAX_OCCURRENCES {
            return Err("envelope exceeds limits".into());
        }
        if self.source.sha256 != sha256_hex(self.source.text.as_bytes()) {
            return Err("source hash mismatch".into());
        }
        if !matches!(self.completeness.as_str(), "complete" | "partial") {
            return Err("unknown completeness".into());
        }
        let mut last = 0;
        for (i, t) in self.tokens.iter().enumerate() {
            if t.i != i
                || t.start < last
                || t.end <= t.start
                || self.source.text.get(t.start..t.end).is_none()
            {
                return Err(format!("bad token {i}"));
            }
            last = t.end;
        }
        let mut ids = BTreeSet::new();
        for o in &self.occurrences {
            let bad = |why: &str| Err(format!("occurrence {}: {why}", o.id));
            if !ids.insert(&o.id) {
                return bad("duplicate id");
            }
            if o.from >= o.to || o.to > self.tokens.len() {
                return bad("bad span");
            }
            let lists = [
                ("entity", o.entities.len()),
                ("concept", o.concepts.len()),
                ("predicate", o.predicates.len()),
                ("literal", o.literals.len()),
            ];
            match o.category.as_deref() {
                None if o.anchor.is_none() => return bad("neither anchor nor category"),
                Some(c) if !lists.iter().any(|(n, _)| *n == c) => return bad("unknown category"),
                _ => {}
            }
            for (name, len) in lists {
                if len > 0 && o.category.as_deref() != Some(name) {
                    return bad("candidates of another category");
                }
                if len > MAX_REFERENCES {
                    return bad("too many reference candidates");
                }
            }
            if o.entities
                .iter()
                .chain(&o.concepts)
                .any(|s| identifier_problem(s).is_some())
            {
                return bad("bad identifier");
            }
            if !o.predicates.iter().all(|p| predicate_key_ok(p)) {
                return bad("bad predicate key");
            }
            let literal_ok = |l: &LiteralRef| {
                !l.text
                    .contains(|c: char| c.is_whitespace() || c == '(' || c == ')')
                    && Literal::parse(&l.kind, &l.text).is_ok()
            };
            if !o.literals.iter().all(literal_ok) {
                return bad("bad literal");
            }
        }
        Ok(())
    }
}
