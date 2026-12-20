pub mod authority;
pub mod source;
pub mod strict_json;

use std::{
    collections::{BTreeMap, BTreeSet},
    path::Path,
};

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use source::{Evidence, PinnedPair, SourcePin, Span};

#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq, PartialOrd, Ord)]
#[serde(rename_all = "snake_case")]
pub enum Role {
    Assertion,
    Proposal,
    Requirement,
    Adverse,
    Historical,
    Contradiction,
    Unresolved,
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Polarity {
    Affirmed,
    Denied,
    Unresolved,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Proposal {
    pub id: String,
    pub proposer: String,
    pub facet: String,
    pub role: Role,
    pub polarity: Polarity,
    pub proposition: String,
    pub scope: String,
    pub evidence: Vec<Span>,
    #[serde(default)]
    pub obligations: Vec<String>,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Request {
    pub question: String,
    pub subject: String,
    pub jurisdiction: String,
    pub scope: String,
    pub as_of: Option<String>,
    pub before: SourcePin,
    pub after: SourcePin,
    #[serde(default)]
    pub structured: bool,
    #[serde(default)]
    pub proposals: Vec<Proposal>,
    #[serde(default)]
    pub authority: Vec<authority::SignedEnvelope>,
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Deserialize, Serialize)]
#[serde(tag = "kind", rename_all = "snake_case", deny_unknown_fields)]
enum NumberOrText {
    Text {
        value: String,
    },
    Quantity {
        comparator: Comparator,
        literal: String,
        unit: String,
    },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
enum Comparator {
    Exact,
    Minimum,
    Maximum,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Fact {
    facet: String,
    scope: String,
    role: Role,
    polarity: Polarity,
    value: NumberOrText,
}

fn nonempty(s: &str, n: usize) -> bool {
    !s.trim().is_empty() && s.len() <= n && !s.chars().any(char::is_control)
}

pub fn date(date: &str) -> bool {
    let bytes = date.as_bytes();
    if bytes.len() != 10 || bytes[4] != b'-' || bytes[7] != b'-' {
        return false;
    }
    let parse = |s: &[u8]| {
        s.iter().try_fold(0, |n, c| {
            c.is_ascii_digit().then(|| n * 10 + u32::from(c - b'0'))
        })
    };
    let (Some(y), Some(m), Some(d)) = (parse(&bytes[..4]), parse(&bytes[5..7]), parse(&bytes[8..]))
    else {
        return false;
    };
    let last = match m {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 if y % 400 == 0 || y % 4 == 0 && y % 100 != 0 => 29,
        2 => 28,
        _ => 0,
    };
    y > 0 && (1..=last).contains(&d)
}

fn valid_quantity(text: &str) -> bool {
    let text = text.strip_prefix('-').unwrap_or(text);
    let mut terms = text.split('.');
    let valid = |s: &str| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit());
    terms.next().is_some_and(valid)
        && terms.next().is_none_or(valid)
        && terms.next().is_none()
        && text.len() <= 48
}

fn fact_valid(fact: &Fact) -> bool {
    nonempty(&fact.facet, 96)
        && nonempty(&fact.scope, 160)
        && fact.polarity != Polarity::Unresolved
        && fact.role != Role::Unresolved
        && match &fact.value {
            NumberOrText::Text { value } => nonempty(value, 512),
            NumberOrText::Quantity { literal, unit, .. } => {
                valid_quantity(literal) && nonempty(unit, 32)
            }
        }
}

type FactGroup = [Vec<(Fact, Evidence)>; 2];

fn structured(req: &Request, pair: &PinnedPair) -> Vec<Value> {
    let mut facets: BTreeMap<String, FactGroup> = BTreeMap::new();
    for (side, doc) in pair.docs.iter().enumerate() {
        for range in source::lines(&doc.text) {
            let line = &doc.text[range.clone()];
            if line.trim().is_empty() {
                continue;
            }
            let Ok(fact) = serde_json::from_str::<Fact>(line) else {
                return vec![
                    json!({"outcome":"unresolved","missing":["unparsed_structured_record"],
                    "evidence":doc.evidence(range)}),
                ];
            };
            if !fact_valid(&fact) {
                return vec![
                    json!({"outcome":"unresolved","missing":["invalid_typed_record"],
                    "evidence":doc.evidence(range)}),
                ];
            }
            if fact.scope == req.scope {
                facets.entry(fact.facet.clone()).or_default()[side]
                    .push((fact, doc.evidence(range)));
            }
        }
    }
    facets.into_iter().map(|(facet, [before, after])| {
        let mut conflict = false;
        let readings = [&before, &after].map(|side| {
            let mut affirmed = BTreeSet::new();
            let mut denied = BTreeSet::new();
            for (f, _) in side {
                if f.role == Role::Contradiction { conflict = true; }
                if !matches!(f.role,Role::Assertion | Role::Adverse) {continue;}
                match f.polarity {
                    Polarity::Affirmed if f.role == Role::Assertion => { affirmed.insert(f.value.clone()); },
                    Polarity::Denied => { denied.insert(f.value.clone()); },
                    _ => {}
                }
            }
            conflict |= affirmed.len() > 1 || affirmed.iter().any(|v| denied.contains(v));
            affirmed.into_iter().next()
        });
        let conditional = before.iter().chain(&after).any(|(f,_)| {
            matches!(f.role, Role::Requirement | Role::Adverse)
        });
        let outcome = if conflict { "conflict" } else if conditional { "unresolved" }
            else { match &readings {
                [Some(a), Some(b)] if a == b => "unchanged",
                [Some(_), Some(_)] => "changed",
                _ => "unresolved",
            }};
        json!({"facet":facet,"scope":req.scope,"outcome":outcome,
            "basis":"independent_explicit_structured_source_contract",
            "values":if matches!(outcome,"changed" | "unchanged") {json!(readings)} else {Value::Null},
            "missing":if outcome == "unresolved" {vec!["complete_nonconditional_typed_obligations"]} else {Vec::<&str>::new()},
            "before":before,"after":after})
    }).collect()
}

pub fn verify(
    request: Request,
    base: &Path,
    trust: Option<&authority::Trust>,
) -> Result<Value, String> {
    if !nonempty(&request.question, 4096)
        || !nonempty(&request.subject, 192)
        || !nonempty(&request.scope, 160)
        || !nonempty(&request.jurisdiction, 120)
        || request.as_of.as_deref().is_some_and(|value| !date(value))
        || request.proposals.len() > 24
        || request.authority.len() > 48
    {
        return Err("invalid request boundaries".into());
    }
    let pair = PinnedPair::read([&request.before, &request.after], base)?;
    let mut ids = BTreeSet::new();
    let mut proposed = vec![];
    let mut rejected = vec![];
    let mut material = BTreeSet::new();
    for p in &request.proposals {
        let evidence = p
            .evidence
            .iter()
            .map(|r| pair.verify(r))
            .collect::<Result<Vec<_>, _>>();
        if !ids.insert(&p.id)
            || !nonempty(&p.id, 96)
            || !nonempty(&p.proposer, 96)
            || !nonempty(&p.facet, 96)
            || !nonempty(&p.proposition, 2048)
            || p.scope != request.scope
            || p.evidence.is_empty()
            || p.evidence.len() > 4
            || p.obligations.len() > 8
            || p.obligations.iter().any(|s| !nonempty(s, 256))
            || evidence.is_err()
        {
            rejected.push(json!({"id":p.id,"status":"rejected","reason":"invalid_proposal_or_unbound_evidence"}));
            continue;
        }
        if matches!(
            p.role,
            Role::Adverse | Role::Contradiction | Role::Requirement
        ) {
            material.insert(p.facet.clone());
        }
        proposed.push(json!({"proposal":p,"source_bytes":"verified","typed_consistency":"schema_and_scope_checked",
            "semantic_status":"proposed","evidence":evidence.expect("checked")}));
    }
    let mut findings = if request.structured {
        structured(&request, &pair)
    } else {
        vec![
            json!({"outcome":"unresolved","missing":["independent_documentary_verification"],
            "material_qualifications":material}),
        ]
    };
    for row in &mut findings {
        if row["facet"]
            .as_str()
            .is_some_and(|facet| material.contains(facet))
            && matches!(row["outcome"].as_str(), Some("changed" | "unchanged"))
        {
            row["outcome"] = json!("unresolved");
            row["values"] = Value::Null;
            row["missing"] = json!(["resolve_material_proposed_qualification"]);
        }
    }
    let governing = authority::resolve(&request, &pair, trust);
    Ok(
        json!({"schema":"wtns004.verification.v1","question":request.question,"subject":request.subject,
        "proposals":proposed,"rejected_proposals":rejected,"documentary":findings,"governing":governing}),
    )
}
