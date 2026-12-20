use crate::{checked_date, extract, valid_atom};

use super::{Draft, Effect, Predicate, Relation, Status};

fn actor(text: &str) -> Option<&str> {
    let name = text
        .strip_prefix("the ")
        .or_else(|| text.strip_prefix("The "))
        .unwrap_or(text);
    // Delimit the named speaker/actor. Clause fragments and conjunctions
    // cannot be absorbed as part of a name.
    (valid_atom(name)
        && name.split_whitespace().count() <= 3
        && name.split_whitespace().all(|word| {
            word.chars().next().is_some_and(char::is_uppercase)
                || matches!(word, "board" | "committee" | "team" | "council")
        }))
    .then_some(text)
}

#[derive(Default)]
pub(super) struct Interpretation<'a> {
    pub claims: Vec<Draft<'a>>,
    pub edges: Vec<(usize, Relation, usize)>,
    pub unresolved: Option<&'static str>,
}

fn withdrawal_clause(line: &str) -> Option<(&str, Option<&str>)> {
    let (clause, date) = match line.split_once(", effective ") {
        Some((clause, date)) if checked_date(date) => (clause, Some(date)),
        Some(_) => return None,
        None => (line, None),
    };
    let target = clause
        .strip_suffix(" was subsequently withdrawn")
        .or_else(|| clause.strip_suffix(" was withdrawn"))?;
    Some((target, date))
}

fn approval(text: &str) -> Option<(&str, &str)> {
    let (speaker, target) = text.split_once(" approved ")?;
    Some((actor(speaker)?, extract::value(target)?))
}

pub(super) fn interpret<'a>(
    line: &'a str,
    subject: &str,
    values: &[&str],
    as_of: Option<&str>,
    record_expired: bool,
) -> Option<Interpretation<'a>> {
    let line = line.strip_suffix('.')?;
    if let Some((who, content)) = line.split_once(" reported that ") {
        let reporter = actor(who)?;
        let (assertion, subsequent) = match content.split_once(", but ") {
            Some((first, second)) => (first, Some(second)),
            None => (content, None),
        };
        let (approver, value) = approval(assertion)?;
        let mut out = Interpretation::default();
        let mut report = Draft::new(Predicate::Report, Status::Direct, value);
        report.actor = Some(reporter);
        out.claims.push(report);
        let mut approved = Draft::new(Predicate::Approval, Status::Reported, value);
        approved.actor = Some(approver);
        out.claims.push(approved);
        out.edges.push((0, Relation::Reports, 1));
        if !values.contains(&value) {
            out.unresolved = Some("reported_release_identity_unbound_to_question");
        }
        if let Some(clause) = subsequent {
            if let Some((target, date)) = withdrawal_clause(clause)
                && (target == "the release" || extract::value(target) == Some(value))
            {
                append_withdrawal(&mut out, value, date, as_of, record_expired);
                out.edges.push((2, Relation::Withdraws, 1));
            } else {
                out.unresolved = Some("uninterpreted_compound_constituent");
            }
        }
        return Some(out);
    }
    if let Some((target, date)) = withdrawal_clause(line) {
        let value = extract::value(target)?;
        let mut out = Interpretation::default();
        append_withdrawal(&mut out, value, date, as_of, record_expired);
        if !values.contains(&value) {
            out.unresolved = Some("withdrawn_release_identity_unbound_to_question");
        }
        return Some(out);
    }
    if let Some((who, value)) = line.split_once(" rejected the proposal for ") {
        let mut out = Interpretation::default();
        let value = extract::value(value)?;
        let mut claim = Draft::new(Predicate::Rejection, Status::Direct, value);
        claim.actor = Some(actor(who)?);
        out.claims.push(claim);
        // Rejecting a proposal does not deny every operative state with
        // the same value. Keep the possible effect open for reconciliation.
        out.unresolved = Some("rejected_proposal_scope_requires_reconciliation");
        return Some(out);
    }
    if let Some((state, qualifier)) = line.split_once(", subject to ")
        && let Some((raw, field)) = state.split_once(" is the ")
        && field.eq_ignore_ascii_case(subject)
        && let Some(value) = extract::value(raw)
        && !qualifier.is_empty()
    {
        let mut claim = Draft::new(Predicate::State, Status::Conditional, value);
        claim.condition = Some(qualifier);
        let mut condition = Draft::new(Predicate::Qualification, Status::Direct, value);
        condition.condition = Some(qualifier);
        return Some(Interpretation {
            claims: vec![claim, condition],
            edges: vec![(1, Relation::Qualifies, 0)],
            unresolved: Some("current_state_subject_to_unverified_condition"),
        });
    }
    None
}

fn append_withdrawal<'a>(
    out: &mut Interpretation<'a>,
    value: &'a str,
    date: Option<&'a str>,
    as_of: Option<&str>,
    record_expired: bool,
) {
    let mut claim = Draft::new(Predicate::Withdrawal, Status::Direct, value);
    claim.effective = date;
    // A dated future withdrawal cannot affect an earlier as-of answer.
    // Expiry of the record alone does not establish expiry of its events.
    claim.event_time_scope = match (date, as_of) {
        (Some(d), Some(at)) if at < d => Effect::Future,
        (Some(_), Some(_)) if !record_expired => Effect::AtOrBeforeQuery,
        _ => Effect::Unresolved,
    };
    if claim.event_time_scope != Effect::Future && out.unresolved.is_none() {
        out.unresolved = Some("withdrawal_requires_current_state_reconciliation");
    }
    out.claims.push(claim);
}
