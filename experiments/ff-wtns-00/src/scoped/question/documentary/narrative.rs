use std::collections::BTreeMap;

use super::{
    Commitment, Frame, Kind, QuestionFinding, Record, Side, columns, emit, select, unmark,
    usable_field,
};
use crate::markdown::contains_phrase;

#[derive(Default)]
pub(super) struct Context {
    proposal: bool,
    addition_version: Option<String>,
}

impl Context {
    pub(super) fn new_section(&mut self) {
        self.addition_version = None;
    }

    pub(super) fn prose(
        &mut self,
        out: &mut Vec<Record>,
        frame: &Frame<'_>,
        raw: &str,
        text: &str,
    ) {
        if let Some(work) = text.strip_prefix("Remaining product work: ") {
            emit(
                out,
                frame,
                Kind::ScopeLimit,
                "Remaining product work",
                work,
                Commitment::Requirement,
                false,
            );
        }
        if let Some(status) = text.split_once("Status: proposed ").map(|(_, tail)| tail) {
            self.proposal = true;
            emit(
                out,
                frame,
                Kind::ScopeLimit,
                "Proposed document status",
                status,
                Commitment::Proposed,
                false,
            );
        }
        if let Some(version) = text
            .strip_prefix("Version ")
            .and_then(|tail| tail.strip_suffix(" adds:"))
            && version.chars().next().is_some_and(|c| c.is_ascii_digit())
            && version
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || ".-".contains(c))
        {
            self.addition_version = Some(version.into());
            return;
        }
        if let Some(version) = self.addition_version.take()
            && raw
                .lines()
                .all(|line| line.starts_with("- ") || line.starts_with("  "))
        {
            emit(
                out,
                frame,
                Kind::ReleaseAddition,
                &format!("Version {version} additions"),
                text,
                Commitment::SourceAssertion,
                false,
            );
        }
        for sentence in text.split(". ").map(|s| s.trim_end_matches('.')) {
            if let Some(scheduling) = sentence.strip_prefix("Animation uses ") {
                emit(
                    out,
                    frame,
                    Kind::Field,
                    "Animation scheduling",
                    scheduling,
                    Commitment::SourceAssertion,
                    false,
                );
            }
            if let Some(target) = sentence.strip_prefix("This release targets ")
                && !target.is_empty()
            {
                emit(
                    out,
                    frame,
                    Kind::Target,
                    "Base dependency target",
                    &target.replace('\x60', ""),
                    Commitment::SourceAssertion,
                    false,
                );
            } else if let Some((feature, target)) = sentence.split_once("\x60 targets \x60")
                && let Some(feature) = feature.strip_prefix('\x60')
                && let Some(target) = target.strip_suffix('\x60')
                && usable_field(feature)
            {
                emit(
                    out,
                    frame,
                    Kind::Target,
                    &format!("{feature} target"),
                    target,
                    Commitment::SourceAssertion,
                    false,
                );
            }
            if sentence.contains(" remains standalone and is not wired into ")
                || sentence.starts_with("It does not change the shell,")
                || sentence.contains(" runs ") && select::has(sentence, &["silent-PCM"])
            {
                emit(
                    out,
                    frame,
                    Kind::ScopeLimit,
                    "Reported scope limit",
                    sentence,
                    Commitment::SourceAssertion,
                    true,
                );
            }
        }
    }

    pub(super) fn table(&self, out: &mut Vec<Record>, frame: &Frame<'_>, raw: &str) {
        let mut lines = raw.lines();
        let Some(header) = lines.next() else { return };
        let headers: Vec<_> = columns(header).collect();
        if headers.len() < 2
            || !select::has(
                headers[0],
                &[
                    "arrangement",
                    "crate",
                    "subsystem",
                    "component",
                    "capability",
                ],
            )
        {
            return;
        }
        if !lines
            .next()
            .is_some_and(|rule| rule.chars().all(|c| "|-: \t".contains(c)))
        {
            return;
        }
        for line in lines {
            let cells: Vec<_> = columns(line).collect();
            if cells.len() != headers.len() || !usable_field(cells[0]) {
                continue;
            }
            let value = cells[1..].join(" | ");
            let name = format!("{} {}", headers[0], cells[0]);
            emit(
                out,
                frame,
                Kind::TableRow,
                &name,
                &value,
                if self.proposal {
                    Commitment::Proposed
                } else {
                    Commitment::SourceAssertion
                },
                false,
            );
        }
    }
}

pub(super) fn recipe(out: &mut Vec<Record>, frame: &Frame<'_>, raw: &str) {
    if !raw.starts_with("\x60\x60\x60powershell") {
        return;
    }
    let mut values = raw.lines().filter_map(|line| {
        let (key, raw) = line.trim().strip_prefix("$env:")?.split_once('=')?;
        let value = raw.trim().trim_matches(['\'', '"']);
        (!value.is_empty()
            && key.contains('_')
            && key.bytes().all(|c| c.is_ascii_uppercase() || c == b'_'))
        .then_some((key, value))
    });
    if let (Some((key, value)), None) = (values.next(), values.next())
        && let Some(command) = raw
            .lines()
            .map(str::trim)
            .find(|line| line.starts_with("cargo ") || line.starts_with("npm "))
    {
        if !command.is_ascii() {
            return;
        }
        let mut args = command.split_whitespace();
        let tool = args.next().unwrap_or("");
        let subcommand = args.next().unwrap_or("");
        let detail = if tool == "npm" && subcommand == "run" {
            args.next().unwrap_or("")
        } else {
            ""
        };
        let label = format!("{key} for {tool} {subcommand} {detail}")
            .trim_end()
            .to_owned();
        emit(
            out,
            frame,
            Kind::Recipe,
            &label,
            unmark(value),
            Commitment::DocumentedRecipe,
            false,
        );
    }
}

fn table_relevant(question: &str, record: &Record) -> bool {
    let Some((role, object)) = record.field.split_once(' ') else {
        return false;
    };
    contains_phrase(question, role)
        || contains_phrase(question, &format!("{role}s"))
        || object.split(['-', ' ']).any(|part| {
            part.len() > 3
                && !contains_phrase(&record.subject, part)
                && contains_phrase(question, part)
        })
}

pub(super) fn find(
    question: &str,
    records: &[Record],
    unresolved_boundary: bool,
    out: &mut Vec<QuestionFinding>,
) {
    if unresolved_boundary {
        return;
    }
    let mut matched = BTreeMap::<(Kind, &str, &str), Vec<&Record>>::new();
    for record in records {
        let key = match record.kind {
            Kind::TableRow if table_relevant(question, record) => {
                (record.kind, record.section.as_str(), "Relevant table rows")
            }
            Kind::ScopeLimit
                if record.side == Side::After
                    && select::has(
                        question,
                        &[
                            "scope",
                            "limits",
                            "qualify",
                            "qualification",
                            "establish",
                            "wired",
                            "integration",
                        ],
                    ) =>
            {
                (record.kind, "", "Reported limits")
            }
            Kind::ScopeLimit
                if record.commitment == Commitment::Proposed
                    && select::has(question, &["propose", "proposal", "design"]) =>
            {
                (record.kind, "", "Proposed design status")
            }
            Kind::ReleaseAddition
                if record.side == Side::After
                    && select::has(
                        question,
                        &["add", "adds", "changed", "change", "authoring"],
                    ) =>
            {
                (record.kind, record.section.as_str(), record.field.as_str())
            }
            Kind::Target
                if record.side == Side::After
                    && record.field != "Base dependency target"
                    && select::has(question, &["targets", "target", "optional", "integration"]) =>
            {
                (record.kind, record.section.as_str(), record.field.as_str())
            }
            _ => continue,
        };
        matched.entry(key).or_default().push(record);
    }
    for ((kind, section, label), rows) in matched.into_iter().take(8) {
        let mut result = QuestionFinding::documentary(
            format!("{kind:?}:{section}:{label}"),
            label.into(),
            vec!["question_terms", "qualified_source_assertion"],
        );
        let statements: Vec<_> = rows
            .iter()
            .map(|r| match r.kind {
                Kind::TableRow => format!("{}: {}", r.field, r.value),
                Kind::Target => format!("{}: {}", r.field, r.value),
                _ => r.value.clone(),
            })
            .collect();
        let origin = if rows.iter().all(|r| r.commitment == Commitment::Proposed) {
            "The source proposes"
        } else {
            "The source reports"
        };
        result.statement = format!(
            "{origin} the following within its recorded scope. {}",
            statements.join(" / ")
        );
        result.outcome = if kind == Kind::ReleaseAddition {
            "REPORTED_CHANGE"
        } else {
            "BOUNDED_BY_SOURCE"
        };
        result.documentary_refs.extend(rows.iter().map(|r| r.id));
        result
            .evidence_refs
            .extend(rows.iter().map(|r| r.evidence_span_id));
        result.adverse_evidence_refs.extend(
            rows.iter()
                .filter(|r| r.negative || r.commitment == Commitment::Requirement)
                .map(|r| r.evidence_span_id),
        );
        result.finish();
        out.push(result);
    }
}
