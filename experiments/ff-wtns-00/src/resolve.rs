use crate::extract::{Change, Extracted, Fact, evidence, extract, span_reference};
use crate::{Claim, CurrentState, Outcome, Request, ResultRecord, Source, Status, Transition};

#[derive(Clone, Copy, PartialEq, Eq)]
enum TimeScope {
    Applies,
    Outside,
    Unknown,
}

fn time_scope(source: &Source, as_of: Option<&str>, start: Option<&str>) -> TimeScope {
    let end = source.effective_until.as_deref();
    match (as_of, start, end) {
        (None, None, None) => TimeScope::Applies,
        (None, _, _) => TimeScope::Unknown,
        (Some(now), _, Some(end)) if now >= end => TimeScope::Outside,
        (Some(now), Some(start), _) if now < start => TimeScope::Outside,
        (Some(_), None, _) => TimeScope::Unknown,
        _ => TimeScope::Applies,
    }
}

fn effective_start<'a>(source: &'a Source, changes: [Option<&Change<'a>>; 2]) -> Option<&'a str> {
    source
        .effective_from
        .as_deref()
        .into_iter()
        .chain(changes.into_iter().flatten().map(|change| change.effective))
        .max()
}

fn unique_values<'a>(doc: &'a Extracted<'a>) -> (Option<&'a str>, bool) {
    let mut values = doc
        .facts
        .iter()
        .map(|fact| fact.value)
        .chain(doc.changes.iter().map(|change| change.to));
    let first = values.next();
    (first, values.any(|value| Some(value) != first))
}

fn unique_change<'a>(changes: &'a [Change<'a>]) -> (Option<&'a Change<'a>>, bool) {
    let first = changes.first();
    let Some(change) = first else {
        return (None, false);
    };
    let multiple = changes.iter().skip(1).any(|other| {
        (other.from, other.to, other.effective) != (change.from, change.to, change.effective)
    });
    (first, multiple)
}

fn claims(source: &Source, text: &str, doc: &Extracted<'_>) -> Vec<Claim> {
    doc.facts
        .iter()
        .map(|Fact { value, span }| (*value, span))
        .chain(doc.changes.iter().map(|change| (change.to, &change.span)))
        .map(|(value, span)| Claim {
            value: value.into(),
            evidence: evidence(source, text, span.clone()),
        })
        .collect()
}

fn transition(source: &Source, text: &str, change: &Change<'_>) -> Transition {
    Transition {
        from: change.from.into(),
        to: change.to.into(),
        effective: change.effective.into(),
        evidence: evidence(source, text, change.span.clone()),
    }
}

fn current(source: &Source, value: &str, effective: Option<&str>) -> Option<CurrentState> {
    Some(CurrentState {
        value: value.into(),
        authority: source.authority.clone()?,
        effective_from: effective.map(str::to_owned),
        source_id: source.source_id.clone(),
        version_id: source.version_id.clone(),
    })
}

pub(crate) fn resolve(request: &Request, before: &str, after: &str) -> ResultRecord {
    let old = extract(before, &request.subject);
    let new = extract(after, &request.subject);
    resolve_extracted(request, before, after, &old, &new)
}

pub(crate) fn resolve_extracted(
    request: &Request,
    before: &str,
    after: &str,
    old: &Extracted<'_>,
    new: &Extracted<'_>,
) -> ResultRecord {
    let a = &request.before;
    let b = &request.after;
    let at = request.as_of.as_deref();
    let (before_value, old_disagreement) = unique_values(old);
    let (new_value, new_disagreement) = unique_values(new);
    let (old_change, old_multiple) = unique_change(&old.changes);
    let (change, new_multiple) = unique_change(&new.changes);
    let (transfer, transfer_multiple) = unique_change(&new.transfers);
    let (old_transfer, old_multiple_transfers) = unique_change(&old.transfers);
    let old_start = effective_start(a, [old_change, old_transfer]);
    let new_start = effective_start(b, [change, transfer]);
    let old_time = time_scope(a, at, old_start);
    let new_time = time_scope(b, at, new_start);
    let a_can_govern = a.status == Status::Operative && a.authority.is_some();
    let b_can_govern = b.status == Status::Operative && b.authority.is_some();
    let same_authority = a.authority.is_some() && a.authority == b.authority;
    let matches_transfer = transfer.is_some_and(|step| {
        Some(step.from) == a.authority.as_deref() && Some(step.to) == b.authority.as_deref()
    });
    let prior_from_cutover = change.filter(|_| {
        before_value.is_none()
            && old.unread.is_empty()
            && b_can_govern
            && new_time == TimeScope::Applies
            && (same_authority || matches_transfer)
    });
    let old_value = before_value.or(prior_from_cutover.map(|step| step.from));
    let matches_change =
        change.is_some_and(|step| Some(step.from) == old_value && Some(step.to) == new_value);
    let mut out = ResultRecord {
        schema: "wtns.compare.v0",
        subject: request.subject.clone(),
        as_of: request.as_of.clone(),
        sources: [a.into(), b.into()],
        outcome: Outcome::InsufficientEvidence,
        prior_claims: claims(a, before, old),
        replacement_claims: claims(b, after, new),
        factual_transition: None,
        authority_transition: None,
        wording_changed: None,
        factual_change: None,
        authority_change: None,
        current_state: None,
        missing_obligations: Vec::new(),
        conflicts: Vec::new(),
        unresolved_authority: Vec::new(),
        unread_spans: old
            .unread
            .iter()
            .map(|span| span_reference(a, before, span.clone()))
            .chain(
                new.unread
                    .iter()
                    .map(|span| span_reference(b, after, span.clone())),
            )
            .collect(),
    };

    if let Some(step) = prior_from_cutover {
        out.prior_claims.push(Claim {
            value: step.from.into(),
            evidence: evidence(b, after, step.span.clone()),
        });
    }

    if old_value.is_none() {
        out.missing_obligations.push("prior_state");
    }
    if new_value.is_none() {
        out.missing_obligations.push("replacement_state");
    }
    if !out.unread_spans.is_empty() {
        out.missing_obligations.push("uninterpreted_source_content");
    }
    if old_time == TimeScope::Unknown
        || (b.status != Status::Proposal && new_time == TimeScope::Unknown)
    {
        out.missing_obligations.push("effective_time_scope");
    }
    if a.status != Status::Proposal && (old_disagreement || old_multiple || old_multiple_transfers)
    {
        out.conflicts
            .push("incompatible_statements_in_before_record");
    }
    if b.status != Status::Proposal && (new_disagreement || new_multiple || transfer_multiple) {
        out.conflicts
            .push("incompatible_statements_in_after_record");
    }
    if old_transfer.is_some_and(|step| Some(step.to) != a.authority.as_deref()) {
        out.unresolved_authority
            .push("prior_transfer_does_not_bind_prior_authority");
    }

    let after_asserts = b.status != Status::Proposal && new_time != TimeScope::Outside;
    let different_values = matches!((old_value, new_value), (Some(x), Some(y)) if x != y);
    if after_asserts && transfer.is_some() && !matches_transfer {
        out.unresolved_authority
            .push("transfer_does_not_bind_declared_authorities");
    }
    if after_asserts && a_can_govern && b_can_govern && !same_authority && !matches_transfer {
        out.unresolved_authority
            .push("different_authorities_without_bound_transfer");
    }
    if after_asserts
        && (!a_can_govern || !b_can_govern)
        && (new_value.is_some() || transfer.is_some())
    {
        out.unresolved_authority
            .push("authority_or_operative_status_unestablished");
    }
    if after_asserts
        && a_can_govern
        && b_can_govern
        && different_values
        && !matches_change
        && old_time == TimeScope::Applies
        && new_time == TimeScope::Applies
    {
        out.conflicts
            .push("incompatible_operative_states_without_bound_replacement");
    }
    if after_asserts && different_values && !matches_change {
        out.missing_obligations.push("factual_transition");
    }
    if after_asserts && change.is_some() && !matches_change {
        out.missing_obligations
            .push("transition_bound_to_both_states");
    }
    if after_asserts
        && let (Some(fact), Some(authority)) = (change, transfer)
        && fact.effective != authority.effective
    {
        // Different dates imply an intermediate state that this pair-only
        // version does not establish under the new authority.
        out.unresolved_authority
            .push("factual_and_authority_cutovers_have_different_dates");
    }

    if !out.conflicts.is_empty() {
        out.outcome = Outcome::Conflict;
        return out;
    }
    if !out.unresolved_authority.is_empty() {
        out.outcome = Outcome::AuthorityUnresolved;
        return out;
    }
    let (Some(old_value), Some(new_value)) = (old_value, new_value) else {
        return out;
    };
    if !out.unread_spans.is_empty() {
        return out;
    }

    if b.status == Status::Proposal || new_time == TimeScope::Outside {
        if a_can_govern && old_time == TimeScope::Applies {
            // Only keep the old state before a known cutover. A record that
            // expired after becoming effective is not a reversion to old.
            let future = matches!((at, new_start), (Some(t), Some(start)) if t < start);
            if b.status == Status::Proposal || future {
                out.outcome = Outcome::NoSupportedChange;
                out.current_state = current(a, old_value, old_start);
                out.factual_change = Some(false);
                out.authority_change = Some(false);
                out.missing_obligations.clear();
                return out;
            }
        }
        if !a_can_govern {
            out.unresolved_authority
                .push("prior_operative_authority_unestablished");
            out.outcome = Outcome::AuthorityUnresolved;
        } else {
            out.missing_obligations.push("applicable_current_state");
        }
        return out;
    }
    let explicit_cutover = matches_change || matches_transfer;
    if new_time != TimeScope::Applies
        || (!explicit_cutover && old_time != TimeScope::Applies)
        || !a_can_govern
        || !b_can_govern
        || !out
            .missing_obligations
            .iter()
            .all(|item| *item == "effective_time_scope" && explicit_cutover)
    {
        return out;
    }

    out.missing_obligations.clear();
    out.factual_change = Some(different_values);
    out.authority_change = Some(!same_authority);
    if !different_values && !old_disagreement && !new_disagreement {
        out.wording_changed = out
            .prior_claims
            .first()
            .zip(out.replacement_claims.first())
            .map(|(a, b)| a.evidence.snippet != b.evidence.snippet);
    }
    out.current_state = current(b, new_value, new_start);
    out.factual_transition = change.map(|step| transition(b, after, step));
    out.authority_transition = transfer.map(|step| transition(b, after, step));
    out.outcome = if different_values || !same_authority {
        Outcome::SupportedChange
    } else {
        Outcome::NoSupportedChange
    };
    out
}
