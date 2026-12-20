use std::collections::BTreeMap;
use std::sync::OnceLock;

use serde::Deserialize;

use crate::{DomainAuthority, Polarity};

const CONTRACTS_JSON: &str = include_str!("../data/authority-contracts-r1.json");

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum AuthorityCheck {
    Agrees,
    Contradicts,
    Rejects,
}

#[derive(Clone, Copy, Debug)]
pub struct AuthorityOperand<'a> {
    pub surface: &'a str,
    pub kind: &'a str,
    pub property: Option<&'a str>,
}

#[derive(Deserialize)]
struct ContractSet {
    contracts: Vec<AuthorityContract>,
}

#[derive(Deserialize)]
struct AuthorityContract {
    authority: String,
    status: String,
    kind: String,
    granularities: Vec<String>,
    relations: Vec<String>,
    surface_rule: SurfaceRule,
    canonical: CanonicalRule,
    #[serde(default)]
    properties: BTreeMap<String, BTreeMap<String, String>>,
}

#[derive(Deserialize)]
struct SurfaceRule {
    #[serde(rename = "type")]
    kind: String,
}

#[derive(Deserialize)]
struct CanonicalRule {
    #[serde(rename = "type")]
    kind: String,
}

fn contracts() -> &'static [AuthorityContract] {
    static CONTRACTS: OnceLock<Vec<AuthorityContract>> = OnceLock::new();
    CONTRACTS
        .get_or_init(|| {
            serde_json::from_str::<ContractSet>(CONTRACTS_JSON)
                .expect("embedded frozen authority contract is valid")
                .contracts
        })
        .as_slice()
}

pub(crate) fn validate_authority(
    authority: DomainAuthority,
    relation: &str,
    polarity: Polarity,
    granularity: &str,
    operands: [AuthorityOperand<'_>; 2],
) -> AuthorityCheck {
    let Some(contract) = contracts()
        .iter()
        .find(|contract| contract.authority == authority.label())
    else {
        return AuthorityCheck::Rejects;
    };

    if contract.status != "active"
        || !contract.relations.iter().any(|value| value == relation)
        || !contract
            .granularities
            .iter()
            .any(|value| value == granularity)
        || operands.iter().any(|operand| operand.kind != contract.kind)
    {
        return AuthorityCheck::Rejects;
    }

    if contract.kind == "property_value"
        && (operands[0].property.is_none()
            || operands[0].property != operands[1].property
            || !contract
                .properties
                .contains_key(operands[0].property.unwrap_or_default()))
    {
        return AuthorityCheck::Rejects;
    }

    if !operands
        .iter()
        .all(|operand| surface_is_valid(contract, *operand))
    {
        return AuthorityCheck::Rejects;
    }

    let equivalent = canonical_equivalent(contract, operands[0], operands[1]);
    match (equivalent, polarity) {
        (true, Polarity::Positive) | (false, Polarity::ExplicitDenial) => AuthorityCheck::Agrees,
        (false, Polarity::Positive) | (true, Polarity::ExplicitDenial) => {
            AuthorityCheck::Contradicts
        }
    }
}

fn surface_is_valid(contract: &AuthorityContract, operand: AuthorityOperand<'_>) -> bool {
    match (
        contract.authority.as_str(),
        contract.surface_rule.kind.as_str(),
    ) {
        ("pypa-name-normalization", "regex") => pypa_surface_valid(operand.surface),
        ("unicode-PropertyValueAliases", "alias_table") => contract
            .properties
            .get(operand.property.unwrap_or_default())
            .is_some_and(|aliases| aliases.contains_key(operand.surface)),
        ("rfc9562-representation", "regex") => uuid_surface_valid(operand.surface),
        _ => false,
    }
}

fn canonical_equivalent(
    contract: &AuthorityContract,
    left: AuthorityOperand<'_>,
    right: AuthorityOperand<'_>,
) -> bool {
    match (
        contract.authority.as_str(),
        contract.canonical.kind.as_str(),
    ) {
        ("pypa-name-normalization", "sub_then_lower") => {
            PypaCanonicalChars::new(left.surface).eq(PypaCanonicalChars::new(right.surface))
        }
        ("unicode-PropertyValueAliases", "alias_table_short_form") => {
            let aliases = contract.properties.get(left.property.unwrap_or_default());
            aliases.and_then(|values| values.get(left.surface))
                == aliases.and_then(|values| values.get(right.surface))
        }
        ("rfc9562-representation", "hex_digits_lower") => {
            uuid_canonical_chars(left.surface).eq(uuid_canonical_chars(right.surface))
        }
        _ => false,
    }
}

struct PypaCanonicalChars<'a> {
    remaining: std::str::Chars<'a>,
    lowercase: Option<std::char::ToLowercase>,
    in_separator_run: bool,
}

impl<'a> PypaCanonicalChars<'a> {
    fn new(surface: &'a str) -> Self {
        Self {
            remaining: surface.chars(),
            lowercase: None,
            in_separator_run: false,
        }
    }
}

impl Iterator for PypaCanonicalChars<'_> {
    type Item = char;

    fn next(&mut self) -> Option<Self::Item> {
        loop {
            if let Some(lowercase) = self.lowercase.as_mut() {
                if let Some(ch) = lowercase.next() {
                    return Some(ch);
                }
                self.lowercase = None;
            }
            let ch = self.remaining.next()?;
            if matches!(ch, '-' | '_' | '.') {
                if !self.in_separator_run {
                    self.in_separator_run = true;
                    return Some('-');
                }
            } else {
                self.in_separator_run = false;
                self.lowercase = Some(ch.to_lowercase());
            }
        }
    }
}

fn uuid_canonical_chars(surface: &str) -> impl Iterator<Item = char> + '_ {
    surface
        .chars()
        .filter(|&ch| ch != '-')
        .flat_map(char::to_lowercase)
}

/// Python's frozen `re.IGNORECASE` over `[A-Z0-9]` additionally admits these four
/// Unicode simple-case-fold characters. No Unicode digits are admitted by that rule.
fn pypa_alnum(ch: char) -> bool {
    ch.is_ascii_alphanumeric() || matches!(ch, '\u{0130}' | '\u{0131}' | '\u{017f}' | '\u{212a}')
}

fn pypa_surface_valid(surface: &str) -> bool {
    let mut chars = surface.chars();
    let Some(first) = chars.next() else {
        return false;
    };
    if chars.clone().next().is_none() {
        return pypa_alnum(first);
    }
    let last = surface.chars().next_back().expect("non-empty surface");
    pypa_alnum(first)
        && pypa_alnum(last)
        && surface
            .chars()
            .skip(1)
            .take(surface.chars().count().saturating_sub(2))
            .all(|ch| pypa_alnum(ch) || matches!(ch, '.' | '_' | '-'))
}

fn uuid_surface_valid(surface: &str) -> bool {
    let body = surface.strip_suffix('\n').unwrap_or(surface);
    if body.len() != 36 || !body.is_ascii() {
        return false;
    }
    for (index, byte) in body.bytes().enumerate() {
        if matches!(index, 8 | 13 | 18 | 23) {
            if byte != b'-' {
                return false;
            }
        } else if !byte.is_ascii_hexdigit() {
            return false;
        }
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pair<'a>(left: &'a str, right: &'a str, kind: &'a str) -> [AuthorityOperand<'a>; 2] {
        [
            AuthorityOperand {
                surface: left,
                kind,
                property: None,
            },
            AuthorityOperand {
                surface: right,
                kind,
                property: None,
            },
        ]
    }

    #[test]
    fn frozen_pypa_authority_agrees_with_the_pinned_normalizer() {
        assert_eq!(
            validate_authority(
                DomainAuthority::PypaNameNormalization,
                "canonical_key_equivalence",
                Polarity::Positive,
                "project",
                pair("Proj.dr10x", "proj-dr10x", "project_name"),
            ),
            AuthorityCheck::Agrees
        );
        assert_eq!(
            validate_authority(
                DomainAuthority::PypaNameNormalization,
                "canonical_key_equivalence",
                Polarity::Positive,
                "project",
                pair("bad/name", "bad-name", "project_name"),
            ),
            AuthorityCheck::Rejects
        );
    }

    #[test]
    fn frozen_uuid_contract_checks_shape_and_polarity() {
        let operands = pair(
            "550e8400-e29b-41d4-a716-446655440000",
            "550E8400-E29B-41D4-A716-446655440000",
            "uuid_text",
        );
        assert_eq!(
            validate_authority(
                DomainAuthority::Rfc9562Representation,
                "canonical_key_equivalence",
                Polarity::Positive,
                "representation",
                operands,
            ),
            AuthorityCheck::Agrees
        );
    }

    #[test]
    fn frozen_unicode_aliases_are_property_scoped_and_exact() {
        let operands = [
            AuthorityOperand {
                surface: "Control",
                kind: "property_value",
                property: Some("gc"),
            },
            AuthorityOperand {
                surface: "Cc",
                kind: "property_value",
                property: Some("gc"),
            },
        ];
        assert_eq!(
            validate_authority(
                DomainAuthority::UnicodePropertyValueAliases,
                "canonical_key_equivalence",
                Polarity::Positive,
                "property_value",
                operands,
            ),
            AuthorityCheck::Agrees
        );
    }
}
