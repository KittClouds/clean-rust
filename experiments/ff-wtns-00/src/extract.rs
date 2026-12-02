use std::ops::Range;

use crate::{Evidence, Source, checked_date, sha256, valid_atom};

pub(crate) struct Fact<'a> {
    pub value: &'a str,
    pub span: Range<usize>,
}

pub(crate) struct Change<'a> {
    pub from: &'a str,
    pub to: &'a str,
    pub effective: &'a str,
    pub span: Range<usize>,
}

#[derive(Default)]
pub(crate) struct Extracted<'a> {
    pub facts: Vec<Fact<'a>>,
    pub changes: Vec<Change<'a>>,
    pub transfers: Vec<Change<'a>>,
    pub unread: Vec<Range<usize>>,
}

pub(crate) fn value(s: &str) -> Option<&str> {
    // Multiword literals must have explicit boundaries. A clause such as
    // “V2 if approved” cannot be interpreted as an unconditional value.
    if let Some(quoted) = s.strip_prefix('"').and_then(|s| s.strip_suffix('"')) {
        valid_atom(quoted).then_some(quoted)
    } else {
        (valid_atom(s) && !s.contains(' ')).then_some(s)
    }
}

pub(crate) fn statement<'a>(line: &'a str, subject: &str) -> Option<&'a str> {
    if let Some((field, val)) = line.split_once(": ")
        && field.eq_ignore_ascii_case(subject)
    {
        return value(val);
    }
    let (val, field) = line.strip_suffix('.')?.split_once(" is the ")?;
    field.eq_ignore_ascii_case(subject).then_some(())?;
    value(val)
}

pub(crate) fn dated(line: &str) -> Option<(&str, &str)> {
    let (clause, date) = line.strip_suffix('.')?.split_once(", effective ")?;
    checked_date(date).then_some((clause, date))
}

pub(crate) fn transition<'a>(
    line: &'a str,
    subject: &str,
    span: Range<usize>,
) -> Option<Change<'a>> {
    let (clause, effective) = dated(line)?;
    let (to, rest) = clause.split_once(" replaces ")?;
    let (from, field) = rest.split_once(" as the ")?;
    field.eq_ignore_ascii_case(subject).then_some(())?;
    let (from, to) = (value(from)?, value(to)?);
    (from != to).then_some(Change {
        from,
        to,
        effective,
        span,
    })
}

pub(crate) fn transfer<'a>(line: &'a str, subject: &str, span: Range<usize>) -> Option<Change<'a>> {
    let (clause, effective) = dated(line)?;
    let (field, rest) = clause
        .strip_prefix("Authority for ")?
        .split_once(" transfers from ")?;
    field.eq_ignore_ascii_case(subject).then_some(())?;
    let (from, to) = rest.split_once(" to ")?;
    let (from, to) = (value(from)?, value(to)?);
    (from != to).then_some(Change {
        from,
        to,
        effective,
        span,
    })
}

pub(crate) fn extract<'a>(text: &'a str, subject: &str) -> Extracted<'a> {
    let mut out = Extracted::default();
    let mut start = 0;
    for end in memchr::memchr_iter(b'\n', text.as_bytes()).chain(std::iter::once(text.len())) {
        let full = &text[start..end];
        let line = full.trim();
        let left = start + full.len() - full.trim_start().len();
        let span = left..left + line.len();
        start = end + 1;
        if line.is_empty() {
            continue;
        }
        if let Some(value) = statement(line, subject) {
            out.facts.push(Fact { value, span });
        } else if let Some(change) = transition(line, subject, span.clone()) {
            out.changes.push(change);
        } else if let Some(change) = transfer(line, subject, span.clone()) {
            out.transfers.push(change);
        } else {
            out.unread.push(span);
        }
    }
    out
}

pub(crate) fn evidence(source: &Source, text: &str, span: Range<usize>) -> Evidence {
    let mut result = span_reference(source, text, span);
    result.snippet = Some(text[result.byte_start..result.byte_end].into());
    result
}

pub(crate) fn span_reference(source: &Source, text: &str, span: Range<usize>) -> Evidence {
    // Spans are cut directly from the verified string, not normalized text.
    let snippet = &text[span.clone()];
    Evidence {
        source_id: source.source_id.clone(),
        version_id: source.version_id.clone(),
        source_sha256: source.sha256.clone(),
        byte_start: span.start,
        byte_end: span.end,
        span_sha256: sha256(snippet.as_bytes()),
        snippet: None,
    }
}
