use std::collections::BTreeMap;

use serde::Serialize;

use super::{QuestionFinding, Side, TraceSpan, select};
use crate::markdown::{contains_phrase, heading};

mod narrative;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub(super) enum Kind {
    Field,
    Decision,
    Requirement,
    Measurement,
    Receipt,
    Quota,
    FutureConfirmation,
    TableRow,
    ScopeLimit,
    ReleaseAddition,
    Target,
    Recipe,
}

#[derive(Clone, Copy, Serialize, PartialEq, Eq)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
enum Commitment {
    SourceAssertion,
    DecisionRecorded,
    HistoricalMeasurement,
    Conditional,
    Requirement,
    ReportedReceipt,
    Proposed,
    DocumentedRecipe,
}

#[derive(Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
enum TimeScope {
    Unspecified,
    Historical,
    Future,
}

#[derive(Serialize)]
struct Quantity {
    comparator: &'static str,
    literal: String,
    unit: String,
}

#[derive(Serialize)]
pub(super) struct Record {
    pub id: usize,
    pub evidence_span_id: usize,
    pub kind: Kind,
    side: Side,
    subject: String,
    section: String,
    field: String,
    pub(super) value: String,
    speaker: Option<String>,
    commitment: Commitment,
    negative: bool,
    time_scope: TimeScope,
    pub(super) condition: Option<String>,
    quantity: Option<Quantity>,
}

impl Record {
    pub(super) fn minimum_family_count(&self) -> Option<&str> {
        let q = self.quantity.as_ref()?;
        (q.comparator == "MINIMUM" && q.unit == "families").then_some(q.literal.as_str())
    }
}

struct Frame<'a> {
    span: usize,
    side: Side,
    subject: &'a str,
    section: &'a str,
}

fn unmark(value: &str) -> &str {
    value.trim().trim_matches(['*', '\x60']).trim()
}

fn quantity(value: &str) -> Option<Quantity> {
    let (comparator, all) = [
        ("MINIMUM", "At least "),
        ("MINIMUM", "at least "),
        ("MINIMUM", ">= "),
        ("MAXIMUM", "At most "),
        ("MAXIMUM", "at most "),
        ("MAXIMUM", "<= "),
        ("BELOW", "below "),
        ("BELOW", "< "),
        ("ABOVE", "above "),
        ("ABOVE", "> "),
    ]
    .into_iter()
    .find_map(|(cmp, prefix)| unmark(value).strip_prefix(prefix).map(|s| (cmp, s)))
    .unwrap_or(("EXACT", unmark(value)));
    let end = all
        .bytes()
        .take_while(|c| c.is_ascii_digit() || matches!(*c, b',' | b'.'))
        .count();
    let (number, unit) = all.split_at(end);
    let number = number.trim_end_matches('.');
    if number.is_empty()
        || number.matches('.').count() > 1
        || !number.as_bytes().first().is_some_and(u8::is_ascii_digit)
        || !number.as_bytes().last().is_some_and(u8::is_ascii_digit)
    {
        return None;
    }
    let unit = unit
        .trim()
        .trim_end_matches('.')
        .split_whitespace()
        .next()
        .unwrap_or("");
    if !unit.is_empty()
        && !unit
            .chars()
            .all(|c| c.is_alphabetic() || matches!(c, '%' | '/' | '-'))
    {
        return None;
    }
    Some(Quantity {
        comparator,
        literal: number.into(),
        unit: unit.into(),
    })
}

fn emit(
    out: &mut Vec<Record>,
    frame: &Frame<'_>,
    kind: Kind,
    field: &str,
    value: &str,
    commitment: Commitment,
    negative: bool,
) {
    out.push(Record {
        id: out.len(),
        evidence_span_id: frame.span,
        side: frame.side,
        subject: frame.subject.into(),
        section: frame.section.into(),
        field: field.into(),
        value: value.into(),
        speaker: None,
        commitment,
        negative,
        time_scope: TimeScope::Unspecified,
        condition: None,
        quantity: quantity(value),
        kind,
    });
}

fn usable_field(field: &str) -> bool {
    !field.is_empty()
        && field.len() <= 96
        && !field.starts_with('#')
        && field
            .chars()
            .all(|c| c.is_alphanumeric() || " -_/()".contains(c))
}

fn field(out: &mut Vec<Record>, frame: &Frame<'_>, key: &str, value: &str) {
    let key = unmark(key);
    let value = unmark(value).trim_end_matches('.');
    if !usable_field(key) || value.is_empty() || value.len() > 360 || value.starts_with('|') {
        return;
    }
    let negative = select::has(
        value,
        &[
            "not",
            "never",
            "no",
            "false",
            "denied",
            "rejected",
            "withdrawn",
        ],
    );
    let measurement = select::has(
        key,
        &[
            "measurement",
            "census",
            "count",
            "latency",
            "throughput",
            "memory",
        ],
    ) && quantity(value).is_some();
    let historical = measurement
        && select::has(
            frame.section,
            &["audit", "baseline", "history", "benchmark"],
        );
    let conditional = select::has(
        value,
        &["if", "unless", "pending", "subject to", "requires"],
    );
    emit(
        out,
        frame,
        if measurement {
            Kind::Measurement
        } else {
            Kind::Field
        },
        key,
        value,
        if conditional {
            Commitment::Conditional
        } else if historical {
            Commitment::HistoricalMeasurement
        } else {
            Commitment::SourceAssertion
        },
        negative,
    );
    if historical {
        out.last_mut().unwrap().time_scope = TimeScope::Historical;
    }
}

fn technical_key(key: &str) -> bool {
    select::has(
        key,
        &[
            "status",
            "limit",
            "threshold",
            "decision",
            "version",
            "scope",
            "owner",
            "workload",
            "capacity",
            "timeout",
            "latency",
            "count",
            "policy",
            "mode",
            "support",
            "integration",
            "release",
            "retention",
        ],
    ) && usable_field(unmark(key))
        && !key.starts_with("Authority for ")
}

fn wrapped_fields(out: &mut Vec<Record>, frame: &Frame<'_>, raw: &str) {
    let mut pending: Option<(&str, String)> = None;
    for original in raw.lines() {
        let line = original.trim();
        let header = line
            .trim_start_matches("- ")
            .split_once(": ")
            .filter(|(key, _)| technical_key(key));
        if let Some((key, value)) = header {
            if let Some((previous, value)) = pending.take() {
                field(out, frame, previous, &value);
            }
            pending = Some((key, value.into()));
        } else if line.starts_with(['-', '[', '>']) || line.contains(": ") {
            if let Some((key, value)) = pending.take() {
                field(out, frame, key, &value);
            }
        } else if let Some((_, value)) = &mut pending {
            value.push(' ');
            value.push_str(line);
        }
    }
    if let Some((key, value)) = pending {
        field(out, frame, key, &value);
    }
}

fn columns(line: &str) -> impl Iterator<Item = &str> {
    line.trim()
        .split('|')
        .skip(1)
        .map(unmark)
        .take_while(|s| !s.is_empty())
}

fn table_rows(out: &mut Vec<Record>, frame: &Frame<'_>, raw: &str, quota: bool) {
    let mut rows = raw.lines();
    let Some(header) = rows.next() else { return };
    let headers: Vec<_> = header
        .trim()
        .split('|')
        .skip(1)
        .map(unmark)
        .take_while(|s| !s.is_empty())
        .collect();
    let Some(separator) = rows.next() else { return };
    if !separator.chars().all(|c| "|-: \t".contains(c)) || headers.len() < 2 {
        return;
    }
    let key_value = headers.len() == 2
        && select::has(
            headers[0],
            &[
                "field",
                "setting",
                "attribute",
                "property",
                "item",
                "metric",
                "parameter",
                "constraint",
                "component",
            ],
        )
        && select::has(
            headers[1],
            &[
                "value",
                "status",
                "limit",
                "configuration",
                "target",
                "requirement",
            ],
        );
    for line in rows {
        let cells: Vec<_> = columns(line).collect();
        if cells.len() != headers.len() {
            continue;
        }
        if key_value {
            field(out, frame, cells[0], cells[1]);
        }
        if quota {
            for value in &cells[1..] {
                if let Some(q) = quantity(value)
                    && q.comparator == "MINIMUM"
                    && q.unit == "families"
                {
                    emit(
                        out,
                        frame,
                        Kind::Quota,
                        cells[0],
                        value,
                        Commitment::Requirement,
                        false,
                    );
                    out.last_mut().unwrap().condition =
                        Some("construction quota; no statistical-power inference".into());
                }
            }
        }
    }
}

fn judgments(out: &mut Vec<Record>, frame: &Frame<'_>, paragraph: &str) {
    for sentence in paragraph
        .split(". ")
        .map(|s| s.trim().trim_end_matches('.'))
    {
        if let Some(tail) = sentence.strip_prefix("Future ")
            && let Some((scope, conditions)) = tail.split_once(" requires ")
            && select::has(scope, &["confirmatory", "confirmation", "verification"])
        {
            emit(
                out,
                frame,
                Kind::FutureConfirmation,
                scope,
                conditions,
                Commitment::Requirement,
                false,
            );
            out.last_mut().unwrap().time_scope = TimeScope::Future;
            continue;
        }
        if let Some((premise, consequent)) = sentence
            .strip_prefix("If ")
            .and_then(|text| text.split_once(", then ").or_else(|| text.split_once(", ")))
            && !premise.is_empty()
            && !consequent.is_empty()
        {
            emit(
                out,
                frame,
                Kind::Requirement,
                "conditional statement",
                consequent,
                Commitment::Conditional,
                false,
            );
            out.last_mut().unwrap().condition = Some(premise.into());
            continue;
        }
        if select::has(
            sentence,
            &[
                "if",
                "unless",
                "would",
                "might",
                "might have",
                "not approved",
                "proposed",
                "reported that",
                "claimed that",
                "denied that",
                "example",
            ],
        ) {
            continue;
        }
        for (status, negative) in [
            ("approved", false),
            ("adopted", false),
            ("rejected", true),
            ("withdrawn", true),
            ("revoked", true),
            ("rescinded", true),
        ] {
            let tail = format!(" was {status}");
            if let Some(object) = sentence.strip_suffix(&tail)
                && usable_field(unmark(object))
                && (contains_phrase(object, frame.subject)
                    || contains_phrase(frame.section, object))
            {
                emit(
                    out,
                    frame,
                    Kind::Decision,
                    unmark(object),
                    status,
                    Commitment::DecisionRecorded,
                    negative,
                );
                break;
            }
            let verb = format!(" {status} ");
            if let Some((speaker, object)) = sentence.split_once(&verb)
                && usable_field(speaker)
                && usable_field(unmark(object))
                && speaker.chars().next().is_some_and(char::is_uppercase)
                && !select::has(
                    speaker,
                    &[
                        "not",
                        "never",
                        "no",
                        "did",
                        "had",
                        "was",
                        "will",
                        "may",
                        "can",
                        "could",
                        "could not",
                        "have",
                        "has",
                        "had",
                        "according",
                        "reported",
                        "said",
                    ],
                )
                && contains_phrase(object, frame.subject)
            {
                emit(
                    out,
                    frame,
                    Kind::Decision,
                    unmark(object),
                    status,
                    Commitment::DecisionRecorded,
                    negative,
                );
                out.last_mut().unwrap().speaker = Some(speaker.into());
                break;
            }
        }
    }
}

pub(super) fn extract(subject: &str, spans: &mut [TraceSpan]) -> Vec<Record> {
    let mut out = Vec::new();
    let mut section = String::new();
    let mut current_side = None;
    let mut quota = false;
    let mut narrative = narrative::Context::default();
    for span in spans {
        if current_side != Some(span.side) {
            current_side = Some(span.side);
            section.clear();
            quota = false;
            narrative = narrative::Context::default();
        }
        let Some(raw) = span.evidence.snippet.as_deref() else {
            continue;
        };
        if span.reason == "section_heading" {
            if let Some((_, title)) = heading(raw) {
                section = title.into();
            }
            quota = false;
            narrative.new_section();
            continue;
        }
        let before = out.len();
        let frame = Frame {
            span: span.id,
            side: span.side,
            subject,
            section: &section,
        };
        // Base WTNS-002 provenance is reused. Examples, blockquotes, ambiguous
        // boundaries and literal code never become operative assertions.
        let prose = matches!(
            span.reason,
            "uninterpreted_source_prose" | "one_or_more_source_assertions"
        );
        let fenced = raw.starts_with("\x60\x60\x60") || raw.starts_with("~~~");
        if fenced {
            let context = select::has(
                &section,
                &[
                    "receipt",
                    "verification",
                    "replay",
                    "verification results",
                    "run result",
                    "test result",
                    "test results",
                ],
            );
            let authoritative_presentation = span.reason == "one_or_more_source_assertions"
                || (span.reason == "record_status_context_unresolved" && context);
            if authoritative_presentation {
                for (key, value) in raw.lines().filter_map(super::super::layout::status_line) {
                    emit(
                        &mut out,
                        &frame,
                        Kind::Receipt,
                        key,
                        value,
                        Commitment::ReportedReceipt,
                        matches!(value, "false" | "FAIL" | "DENIED"),
                    );
                }
            }
            if span.reason == "literal_metadata_or_code" {
                narrative::recipe(&mut out, &frame, raw);
            }
        } else if prose {
            if raw.starts_with('|') {
                table_rows(&mut out, &frame, raw, quota);
                narrative.table(&mut out, &frame, raw);
            } else {
                let paragraph = raw.split_whitespace().collect::<Vec<_>>().join(" ");
                quota |= paragraph.contains("construction quotas")
                    && paragraph.contains("not assertions of statistical power");
                judgments(&mut out, &frame, &paragraph);
                wrapped_fields(&mut out, &frame, raw);
                narrative.prose(&mut out, &frame, raw, &paragraph);
            }
        } else if span.admission == "EXCLUDED_IRRELEVANT"
            && contains_phrase(raw, subject)
            && crate::contextual::adverse(raw)
        {
            span.admission = "UNRESOLVED_RELEVANT";
            span.reason = "potential_question_qualifier_in_nonoperative_material";
        }
        if out.len() > before && span.admission != "CLAIM_CANDIDATE" {
            span.admission = "CLAIM_CANDIDATE";
            span.reason = "scoped_documentary_record";
        }
    }
    out
}

fn normalized(value: &str) -> String {
    value
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .to_ascii_lowercase()
}

fn supported<'a>(records: &[&'a Record]) -> Option<&'a str> {
    let first = records.first()?;
    records
        .iter()
        .all(|r| {
            normalized(&r.value) == normalized(&first.value)
                && r.commitment == first.commitment
                && r.condition == first.condition
        })
        .then_some(&first.value)
}

pub(super) fn find(
    question: &str,
    subject: &str,
    records: &[Record],
    unresolved_boundary: bool,
    findings: &mut Vec<QuestionFinding>,
) {
    let mut groups = BTreeMap::<(Kind, &str, &str), [Vec<&Record>; 2]>::new();
    for record in records.iter().filter(|r| {
        matches!(
            r.kind,
            Kind::Field | Kind::Decision | Kind::Measurement | Kind::Target | Kind::Recipe
        )
    }) {
        let side = if record.side == Side::Before { 0 } else { 1 };
        groups
            .entry((record.kind, &record.section, &record.field))
            .or_default()[side]
            .push(record);
    }
    let broad = select::broad(question);
    let mut chosen = Vec::new();
    for ((kind, section, field), [older, newer]) in groups {
        let explicit = contains_phrase(question, field)
            || (!section.is_empty() && contains_phrase(question, section));
        let known = select::has(
            field,
            &[
                "status",
                "scope",
                "mode",
                "limit",
                "integration",
                "threshold",
                "version",
                "policy",
                "workload",
                "capacity",
                "retention",
                "decision",
                "release",
                "timeout",
                "latency",
                "memory",
                "throughput",
            ],
        );
        let paired = !older.is_empty() && !newer.is_empty();
        if kind == Kind::Target && !paired {
            continue; // One-sided targets are rendered once as bounded reports.
        }
        let nearby = subject == "Document"
            || contains_phrase(section, subject)
            || contains_phrase(field, subject)
            || select::has(
                section,
                &["settings", "configuration", "limits", "requirements"],
            );
        if kind == Kind::Recipe
            && !select::has(
                question,
                &["recipe", "recipes", "build", "commands", "target"],
            )
        {
            continue;
        }
        let typed_query = kind == Kind::Target
            && select::has(question, &["target", "targets", "dependency", "rendering"]);
        let recipe_query = kind == Kind::Recipe
            && paired
            && select::has(question, &["recipe", "recipes", "targets"]);
        let animation_query = field == "Animation scheduling"
            && select::has(question, &["animation", "rendering", "renderer"]);
        if !explicit && field.eq_ignore_ascii_case("mode") && !nearby {
            continue;
        }
        if !(explicit
            || typed_query
            || recipe_query
            || animation_query
            || broad && (paired && (known || nearby) || kind == Kind::Decision))
        {
            continue;
        }
        let mut reasons = vec![if explicit {
            "question_terms"
        } else {
            "comparable_documentary_field"
        }];
        if !section.is_empty() {
            reasons.push("document_heading");
        }
        let mut finding = QuestionFinding::documentary(
            format!("{kind:?}:{section}:{field}"),
            field.into(),
            reasons,
        );
        finding
            .documentary_refs
            .extend(older.iter().chain(&newer).map(|r| r.id));
        finding
            .evidence_refs
            .extend(older.iter().chain(&newer).map(|r| r.evidence_span_id));
        finding.adverse_evidence_refs.extend(
            older
                .iter()
                .chain(&newer)
                .filter(|r| r.negative || r.condition.is_some())
                .map(|r| r.evidence_span_id),
        );
        if !unresolved_boundary
            && !older
                .iter()
                .chain(&newer)
                .any(|r| r.commitment == Commitment::Conditional)
        {
            match (supported(&older), supported(&newer)) {
                (Some(old), Some(new)) if paired => {
                    if normalized(old) == normalized(new) {
                        finding.outcome = "NO_SUPPORTED_CHANGE";
                        finding.statement = format!(
                            "Both records describe {field} as {new} within the recorded scope."
                        );
                    } else {
                        finding.outcome = "REPORTED_CHANGE";
                        finding.discovery.push("revision_delta");
                        finding.statement =
                            format!("The recorded value for {field} changes from {old} to {new}.");
                    }
                }
                (None, Some(new)) if older.is_empty() && kind == Kind::Decision => {
                    finding.outcome = "REPORTED_CHANGE";
                    finding.discovery.push("new_decision_assertion");
                    finding.statement = format!(
                        "The later record adds a decision statement that {field} was {new}."
                    );
                }
                _ if paired => {
                    finding.outcome = "CONFLICT";
                    finding.statement = format!(
                        "The pinned statements give conflicting values for {field} within the same scope."
                    );
                }
                _ => {}
            }
        }
        finding.finish();
        chosen.push((!explicit, finding.outcome == "UNESTABLISHED", finding));
    }
    chosen.sort_by_key(|(ambient, unresolved, _)| (*ambient, *unresolved));
    findings.extend(chosen.into_iter().take(12).map(|(_, _, finding)| finding));
    narrative::find(question, records, unresolved_boundary, findings);
}
