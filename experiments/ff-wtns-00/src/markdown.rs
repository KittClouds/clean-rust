//! Markdown scope and provenance for the WTNS-01 extractor.

use std::{error::Error, ops::Range, path::Path};

use serde::Serialize;

use crate::extract::{self, Change, Extracted, Fact, evidence, span_reference};
use crate::{Evidence, Outcome, Request, ResultRecord, Source, Status, resolve, verified_pair};

#[derive(Clone, Copy, PartialEq, Eq)]
enum Scope {
    Unscoped,
    Subject,
    Auxiliary,
    NonOperative,
}

#[derive(Default)]
pub(crate) struct Document<'a> {
    pub extracted: Extracted<'a>,
    pub authority: Vec<Fact<'a>>,
    pub negative: Vec<Fact<'a>>,
    pub proposals: Vec<Fact<'a>>,
    pub record_status: Vec<(Status, Range<usize>)>,
    auxiliary: Vec<Range<usize>>,
    pub excluded: Vec<Excluded>,
}

pub(crate) struct Excluded {
    pub reason: &'static str,
    pub span: Range<usize>,
}

#[derive(Serialize)]
struct ScopeReceipt {
    reason: &'static str,
    evidence: Evidence,
}

#[derive(Serialize)]
struct AuthorityReceipt {
    caller_asserted_authority: Option<String>,
    source_established_authority: Option<String>,
    basis: &'static str,
    source_attestations: Vec<(String, Evidence)>,
    source_record_status: Vec<(Status, Evidence)>,
}

#[derive(Serialize)]
pub struct MarkdownResult {
    schema: &'static str,
    pub decision: ResultRecord,
    authority: [AuthorityReceipt; 2],
    excluded_spans: Vec<ScopeReceipt>,
    negative_claims: Vec<crate::Claim>,
    proposed_claims: Vec<crate::Claim>,
}

/// Compare Markdown records using the original change resolver and raw source
/// coordinates. The authority receipts describe support within the pinned
/// text. Authentication remains the caller's responsibility.
pub fn compare_markdown(request: Request, base: &Path) -> Result<MarkdownResult, Box<dyn Error>> {
    let [before, after] = verified_pair(&request, base)?;
    let [old, new] = prepare_markdown(&request, [&before, &after]);
    Ok(resolve_markdown(&request, [&before, &after], [old, new]))
}

pub(crate) fn prepare_markdown<'a>(
    request: &Request,
    [before, after]: [&'a str; 2],
) -> [Document<'a>; 2] {
    let mut old = scan(before, &request.subject);
    let mut new = scan(after, &request.subject);
    admit_declared_proposals(&mut old, request.before.status);
    admit_declared_proposals(&mut new, request.after.status);
    let values: Vec<_> = [&old, &new]
        .into_iter()
        .flat_map(|doc| {
            doc.extracted.facts.iter().map(|fact| fact.value).chain(
                doc.extracted
                    .changes
                    .iter()
                    .flat_map(|change| [change.from, change.to]),
            )
        })
        .collect();
    classify_auxiliary(before, &request.subject, &values, &mut old);
    classify_auxiliary(after, &request.subject, &values, &mut new);
    [old, new]
}

pub(crate) fn resolve_markdown(
    request: &Request,
    [before, after]: [&str; 2],
    [mut old, mut new]: [Document<'_>; 2],
) -> MarkdownResult {
    let old_conflict = add_negative_obligations(&mut old);
    let new_conflict = add_negative_obligations(&mut new);
    let pair_denial = same_scope_denial(request, &old, &new);
    let (prior, old_disputed) = authority_receipt(&request.before, before, &old);
    let (replacement, new_disputed) = authority_receipt(&request.after, after, &new);
    let mut decision =
        resolve::resolve_extracted(request, before, after, &old.extracted, &new.extracted);
    if old_disputed || new_disputed {
        if old_disputed {
            decision
                .unresolved_authority
                .push("before_source_disputes_caller_metadata");
        }
        if new_disputed {
            decision
                .unresolved_authority
                .push("after_source_disputes_caller_metadata");
        }
        // A disagreement derived from disputed operative metadata is a
        // candidate conflict. Keep it in diagnostics and withhold authority.
        decision.outcome = Outcome::AuthorityUnresolved;
    }
    if old_conflict && !old_disputed && request.before.status == Status::Operative {
        decision
            .conflicts
            .push("before_affirms_and_denies_same_value");
        decision.outcome = Outcome::Conflict;
    }
    if new_conflict && !new_disputed && request.after.status == Status::Operative {
        decision
            .conflicts
            .push("after_affirms_and_denies_same_value");
        decision.outcome = Outcome::Conflict;
    }
    if pair_denial && !old_disputed && !new_disputed {
        decision
            .conflicts
            .push("one_operative_record_denies_other_value");
        decision.outcome = Outcome::Conflict;
    }
    if matches!(
        decision.outcome,
        Outcome::Conflict | Outcome::AuthorityUnresolved
    ) {
        decision.current_state = None;
        decision.factual_change = None;
        decision.authority_change = None;
        decision.wording_changed = None;
        decision.factual_transition = None;
        decision.authority_transition = None;
    }
    let sources = [
        (&request.before, before, &old),
        (&request.after, after, &new),
    ];
    let claim = |source: &Source, text: &str, item: &Fact<'_>| crate::Claim {
        value: item.value.into(),
        evidence: evidence(source, text, item.span.clone()),
    };
    let negative_claims = sources
        .into_iter()
        .flat_map(|(source, text, doc)| {
            doc.negative
                .iter()
                .map(move |item| claim(source, text, item))
        })
        .collect();
    let proposed_claims = sources
        .into_iter()
        .flat_map(|(source, text, doc)| {
            doc.proposals
                .iter()
                .map(move |item| claim(source, text, item))
        })
        .collect();
    let excluded_spans = sources
        .into_iter()
        .flat_map(|(source, text, doc)| {
            doc.excluded.iter().map(move |item| ScopeReceipt {
                reason: item.reason,
                evidence: span_reference(source, text, item.span.clone()),
            })
        })
        .collect();
    MarkdownResult {
        schema: "wtns.markdown.v1",
        decision,
        authority: [prior, replacement],
        excluded_spans,
        negative_claims,
        proposed_claims,
    }
}

fn add_negative_obligations(doc: &mut Document<'_>) -> bool {
    let mut conflict = false;
    for denied in &doc.negative {
        conflict |= doc
            .extracted
            .facts
            .iter()
            .any(|fact| fact.value == denied.value)
            || doc
                .extracted
                .changes
                .iter()
                .any(|change| change.to == denied.value);
        // Open-world negation never provides a replacement value.
        doc.extracted.unread.push(denied.span.clone());
    }
    doc.extracted.unread.sort_unstable_by_key(|span| span.start);
    conflict
}

fn same_scope_denial(request: &Request, old: &Document<'_>, new: &Document<'_>) -> bool {
    // This witness is confined to two operative, undated snapshots. A dated
    // denial might be first evidence of a real transition; keep it unresolved.
    request.as_of.is_none()
        && [&request.before, &request.after].into_iter().all(|source| {
            source.status == Status::Operative
                && source.authority.is_some()
                && source.effective_from.is_none()
                && source.effective_until.is_none()
        })
        && [old, new]
            .into_iter()
            .all(|doc| doc.extracted.changes.is_empty() && doc.extracted.transfers.is_empty())
        && [(old, new), (new, old)]
            .into_iter()
            .any(|(affirmed, denied)| {
                affirmed
                    .extracted
                    .facts
                    .iter()
                    .any(|pos| denied.negative.iter().any(|neg| pos.value == neg.value))
            })
}

fn admit_declared_proposals(doc: &mut Document<'_>, status: Status) {
    if status == Status::Proposal {
        doc.extracted
            .facts
            .extend(doc.proposals.iter().map(|fact| Fact {
                value: fact.value,
                span: fact.span.clone(),
            }));
    }
}

fn classify_auxiliary<'a>(text: &'a str, subject: &str, values: &[&str], doc: &mut Document<'a>) {
    for span in doc.auxiliary.drain(..) {
        let line = &text[span.clone()];
        let linked = contains_phrase(line, subject)
            || values.iter().any(|value| contains_phrase(line, value))
            || [
                "authority",
                "effective",
                "superseded",
                "withdrawn",
                "rollback",
                "rolled back",
                "replaced",
                "replaces",
                "reverted",
                "revoked",
                "rescinded",
                "no longer",
            ]
            .into_iter()
            .any(|word| contains_phrase(line, word));
        if linked {
            doc.extracted.unread.push(span);
        } else {
            doc.excluded.push(Excluded {
                reason: "auxiliary_section_without_claim_link",
                span,
            });
        }
    }
    doc.extracted.unread.sort_unstable_by_key(|span| span.start);
    doc.excluded.sort_unstable_by_key(|item| item.span.start);
}

pub(crate) fn contains_phrase(line: &str, phrase: &str) -> bool {
    // Match case-insensitively on word boundaries without lowercasing or
    // rebuilding the UTF-8 source. Hyphens and dots can be part of versions.
    let word =
        |byte: u8| byte.is_ascii_alphanumeric() || byte == b'_' || byte == b'-' || !byte.is_ascii();
    line.as_bytes()
        .windows(phrase.len())
        .enumerate()
        .any(|(start, slice)| {
            slice.eq_ignore_ascii_case(phrase.as_bytes())
                && (start == 0 || !word(line.as_bytes()[start - 1]))
                && line
                    .as_bytes()
                    .get(start + slice.len())
                    .is_none_or(|b| !word(*b))
        })
}

fn starts_subject(title: &str, subject: &str) -> bool {
    title
        .get(..subject.len())
        .is_some_and(|s| s.eq_ignore_ascii_case(subject))
        && title[subject.len()..]
            .chars()
            .next()
            .is_none_or(|next| next.is_whitespace() || matches!(next, ':' | '|' | '—' | '–'))
}

pub(crate) fn heading(line: &str) -> Option<(usize, &str)> {
    let level = line.bytes().take_while(|byte| *byte == b'#').count();
    if !(1..=6).contains(&level) {
        return None;
    }
    let title = line[level..]
        .strip_prefix(' ')?
        .trim()
        .trim_end_matches('#')
        .trim_end();
    (!title.is_empty()).then_some((level, title))
}

fn section(title: &str, subject: &str, parent: Scope) -> Scope {
    if parent == Scope::NonOperative
        || [
            "draft",
            "proposals",
            "proposal",
            "examples",
            "example",
            "historical notes",
            "history",
            "rejected proposals",
            "quoted material",
            "archive",
        ]
        .into_iter()
        .any(|label| title.eq_ignore_ascii_case(label))
    {
        return Scope::NonOperative;
    }
    if starts_subject(title, subject) {
        return Scope::Subject;
    }
    if [
        "benchmark",
        "benchmarks",
        "performance",
        "installation",
        "build instructions",
        "references",
        "acknowledgements",
        "formatting",
        "resource usage",
    ]
    .into_iter()
    .any(|label| title.eq_ignore_ascii_case(label))
    {
        return Scope::Auxiliary;
    }
    parent
}

pub(crate) fn presentation(line: &str) -> &str {
    let line = line
        .strip_prefix("- ")
        .or_else(|| line.strip_prefix("* "))
        .or_else(|| line.strip_prefix("+ "))
        .unwrap_or(line);
    line.strip_prefix("**")
        .and_then(|text| text.strip_suffix("**"))
        .unwrap_or(line)
}

fn split_field(line: &str) -> Option<(&str, &str)> {
    let (key, value) = line.split_once(':')?;
    let key = key.strip_prefix("**").unwrap_or(key);
    Some((key, value.strip_prefix("**").unwrap_or(value).trim_start()))
}

fn status_value(raw: &str) -> Option<&'static str> {
    let raw = raw.trim_end_matches('.').trim();
    for (surface, canonical) in [
        ("planned", "proposed"),
        ("proposed", "proposed"),
        ("approved for testing", "approved for testing"),
        ("in production", "in production"),
        ("active", "active"),
        ("released", "released"),
        ("withdrawn", "withdrawn"),
        ("retired", "retired"),
        ("blocked", "blocked"),
        (
            "qualified construction curriculum",
            "qualified construction curriculum",
        ),
    ] {
        if raw.eq_ignore_ascii_case(surface) {
            return Some(canonical);
        }
        // A parenthetical is allowed only in the documented quantitative
        // construction-report form. Free-form caveats remain unresolved.
        if surface == "qualified construction curriculum"
            && let Some((prefix, suffix)) = raw.split_once(" (Full ")
            && prefix.eq_ignore_ascii_case(surface)
            && let Some(count) = suffix.strip_suffix("-Family Target Attained)")
            && !count.is_empty()
            && count.bytes().all(|b| b.is_ascii_digit() || b == b',')
        {
            return Some(canonical);
        }
    }
    None
}

fn passive<'a>(line: &'a str, subject: &str, span: Range<usize>) -> Option<Change<'a>> {
    let (clause, effective) = extract::dated(line)?;
    let (from, rest) = clause.split_once(" was replaced by ")?;
    let (to, field) = rest.split_once(" as the ")?;
    if !field.eq_ignore_ascii_case(subject) {
        return None;
    }
    let (from, to) = (extract::value(from)?, extract::value(to)?);
    (from != to).then_some(Change {
        from,
        to,
        effective,
        span,
    })
}

fn attestation<'a>(line: &'a str, subject: &str) -> Option<&'a str> {
    let (key, value) = split_field(line)?;
    let field = key.strip_prefix("Authority for ")?;
    if !field.eq_ignore_ascii_case(subject) {
        return None;
    }
    extract::value(value)
}

fn record_status(line: &str) -> Option<Status> {
    let (key, value) = split_field(line)?;
    if !key.eq_ignore_ascii_case("Record status") {
        return None;
    }
    match value.trim_end_matches('.') {
        "operative" | "adopted" => Some(Status::Operative),
        "draft" | "proposal" | "proposed" | "rejected" => Some(Status::Proposal),
        "unknown" => Some(Status::Unknown),
        _ => None,
    }
}

fn negative<'a>(line: &'a str, subject: &str) -> Option<&'a str> {
    let (value, field) = line.strip_suffix('.')?.split_once(" is not the ")?;
    if !field.eq_ignore_ascii_case(subject) {
        return None;
    }
    extract::value(value)
}

fn proposal<'a>(line: &'a str, subject: &str) -> Option<&'a str> {
    let (value, field) = line.strip_suffix('.')?.split_once(" is proposed as the ")?;
    if !field.eq_ignore_ascii_case(subject) {
        return None;
    }
    extract::value(value)
}

fn proposal_sentence(paragraph: &str, start: usize) -> Option<Range<usize>> {
    const FORMS: [&str; 2] = [
        "This is a proposed build assignment.",
        "This is a proposed release.",
    ];
    // Retain the sentence as proposal evidence and leave the paragraph
    // unresolved. This also prevents neighbors from silently changing scope.
    FORMS.into_iter().find_map(|form| {
        paragraph
            .match_indices(form)
            .find(|(at, _)| {
                (*at == 0 || paragraph[..*at].ends_with(". "))
                    && paragraph[at + form.len()..]
                        .chars()
                        .next()
                        .is_none_or(char::is_whitespace)
            })
            .map(|(at, _)| start + at..start + at + form.len())
    })
}

fn fence(line: &str) -> Option<(u8, usize, &str)> {
    let marker = *line.as_bytes().first()?;
    let width = line.bytes().take_while(|byte| *byte == marker).count();
    (matches!(marker, b'`' | b'~') && width >= 3).then(|| (marker, width, &line[width..]))
}

fn scan<'a>(text: &'a str, subject: &str) -> Document<'a> {
    let mut out = Document::default();
    let mut stack = [Scope::Unscoped; 7];
    let mut level = 0;
    let mut block = None;
    let mut comment = None;
    let mut start = 0;
    for end in memchr::memchr_iter(b'\n', text.as_bytes()).chain(std::iter::once(text.len())) {
        let full = &text[start..end];
        let line = full.trim();
        let indent = full.len() - full.trim_start_matches([' ', '\t']).len();
        let left = start + full.len() - full.trim_start().len();
        let span = left..left + line.len();
        start = end + 1;
        if line.is_empty() {
            continue;
        }
        let is_indented = indent >= 4 || full.starts_with('\t');
        if let Some((marker, width, _)) = &block {
            if !is_indented
                && fence(line)
                    .is_some_and(|(m, w, rest)| m == *marker && w >= *width && rest.is_empty())
            {
                block = None;
            }
            out.excluded.push(Excluded {
                reason: "fenced_example",
                span,
            });
            continue;
        }
        if comment.is_some() {
            if let Some((_, tail)) = line.split_once("-->") {
                comment = None;
                if !tail.trim().is_empty() {
                    out.extracted.unread.push(span);
                    continue;
                }
            }
            out.excluded.push(Excluded {
                reason: "markdown_comment",
                span,
            });
            continue;
        }
        if let Some((prefix, rest)) = line.split_once("<!--") {
            let tail = rest.split_once("-->").map(|(_, tail)| tail.trim());
            if tail.is_none() {
                comment = Some(span.clone());
            }
            if prefix.is_empty() && tail.is_none_or(str::is_empty) {
                out.excluded.push(Excluded {
                    reason: "markdown_comment",
                    span,
                });
            } else {
                out.extracted.unread.push(span);
            }
            continue;
        }
        if !is_indented && let Some((marker, width, _)) = fence(line) {
            block = Some((marker, width, span.clone()));
            out.excluded.push(Excluded {
                reason: "fenced_example",
                span,
            });
            continue;
        }
        if line.starts_with('>') {
            out.excluded.push(Excluded {
                reason: "blockquote",
                span,
            });
            continue;
        }
        if is_indented {
            // Indentation can introduce a code block or continue a list.
            out.extracted.unread.push(span);
            continue;
        }
        if let Some((next_level, title)) = heading(line) {
            let parent = stack[..next_level]
                .iter()
                .enumerate()
                .rev()
                .find(|(i, _)| *i <= level)
                .map_or(Scope::Unscoped, |(_, &scope)| scope);
            let scope = section(title, subject, parent);
            stack[next_level..].fill(scope);
            level = next_level;
            out.excluded.push(Excluded {
                reason: "section_heading",
                span,
            });
            continue;
        }
        let scope = stack[level];
        if scope == Scope::NonOperative {
            out.excluded.push(Excluded {
                reason: "nonoperative_section",
                span,
            });
            continue;
        }
        let line = presentation(line);
        let field_status = if scope == Scope::Subject {
            split_field(line).and_then(|(key, val)| {
                ["status", "disposition"]
                    .iter()
                    .any(|k| key.eq_ignore_ascii_case(k))
                    .then(|| status_value(val))
                    .flatten()
            })
        } else {
            None
        };
        if let Some(authority) = attestation(line, subject) {
            out.authority.push(Fact {
                value: authority,
                span,
            });
        } else if let Some(status) = record_status(line) {
            out.record_status.push((status, span));
        } else if let Some(value) = negative(line, subject) {
            out.negative.push(Fact { value, span });
        } else if let Some(value) = proposal(line, subject) {
            out.proposals.push(Fact { value, span });
        } else if let Some(value) = extract::statement(line, subject).or(field_status) {
            out.extracted.facts.push(Fact { value, span });
        } else if let Some(change) = extract::transition(line, subject, span.clone())
            .or_else(|| passive(line, subject, span.clone()))
        {
            out.extracted.changes.push(change);
        } else if let Some(change) = extract::transfer(line, subject, span.clone()) {
            out.extracted.transfers.push(change);
        } else if scope == Scope::Auxiliary {
            out.auxiliary.push(span);
        } else {
            if scope == Scope::Subject
                && let Some(proposal_span) =
                    proposal_sentence(line, line.as_ptr().addr() - text.as_ptr().addr())
            {
                out.proposals.push(Fact {
                    value: "proposed",
                    span: proposal_span,
                });
            }
            out.extracted.unread.push(span);
        }
    }
    if let Some((_, _, opening)) = block {
        out.extracted.unread.push(opening);
    }
    if let Some(opening) = comment {
        out.extracted.unread.push(opening);
    }
    out
}

fn authority_receipt(source: &Source, text: &str, doc: &Document<'_>) -> (AuthorityReceipt, bool) {
    let declared = source.authority.as_deref();
    let first = doc.authority.first().map(|fact| fact.value);
    let dispute = doc.authority.iter().any(|fact| {
        Some(fact.value) != first || declared.is_some_and(|holder| holder != fact.value)
    }) || doc.record_status.first().is_some_and(|(first, _)| {
        doc.record_status.iter().any(|(status, _)| {
            first != status || (source.status != Status::Unknown && *status != source.status)
        })
    });
    let textual = first.filter(|_| {
        !dispute && source.status == Status::Operative && doc.extracted.unread.is_empty()
    });
    let basis = if dispute {
        "disputed"
    } else if textual.is_some() {
        "source_attested"
    } else if declared.is_some() {
        "caller_asserted"
    } else {
        "unspecified"
    };
    (
        AuthorityReceipt {
            caller_asserted_authority: source.authority.clone(),
            source_established_authority: textual.map(str::to_owned),
            basis,
            source_attestations: doc
                .authority
                .iter()
                .map(|fact| (fact.value.into(), evidence(source, text, fact.span.clone())))
                .collect(),
            source_record_status: doc
                .record_status
                .iter()
                .map(|(status, span)| (*status, evidence(source, text, span.clone())))
                .collect(),
        },
        dispute,
    )
}
