//! Fixture runner for the GR-00 v02 fixture notation (contract section 17).
//!
//! Format errors (unknown statement, wrong shape, bad token) stop the run: nothing is returned
//! and the caller exits with status 2. Operation outcomes are recorded as output lines:
//! `<fixture>\t<op>\tOP_ERROR\t<Class>\t<code>` for a recorded error, and a result line otherwise.
//! `<op>` is the query or receipt identifier, or `line:<n>` for statements without one.

use crate::canon::Identities;
use crate::error::Error;
use crate::eval::{self, Completion, FindCompletion};
use crate::registry::{snapshot_digest, Member, Registry};
use crate::signature::Signature;
use crate::store::{Admission, AdmitRequest, Store, TrustedHarness};
use crate::types::{Literal, Type};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FormatError {
    pub line: usize,
    pub reason: String,
}

enum Failure {
    Format(String),
    Op { op: String, error: Error },
}

fn fmt_err(line: usize, reason: &str) -> FormatError {
    FormatError {
        line,
        reason: reason.to_string(),
    }
}

struct Session {
    id: String,
    registry: Registry,
    store: Store,
    /// The only holder of admission authority in a fixture run: ADMIT is the sole evidence-writing
    /// statement, and it is the fixture harness that acquires the capability (amendment 02, section 4).
    harness: TrustedHarness,
}

/// Splits off the first whitespace-delimited token. Returns (token, rest with leading space removed).
fn next_token(s: &str) -> (&str, &str) {
    let s = s.trim_start();
    match s.find(char::is_whitespace) {
        Some(i) => (&s[..i], s[i..].trim_start()),
        None => (s, ""),
    }
}

fn need<'a>(s: &'a str, what: &str) -> Result<(&'a str, &'a str), Failure> {
    let (tok, rest) = next_token(s);
    if tok.is_empty() {
        return Err(Failure::Format(format!("missing {what}")));
    }
    Ok((tok, rest))
}

fn expect_end(rest: &str) -> Result<(), Failure> {
    if rest.trim().is_empty() {
        Ok(())
    } else {
        Err(Failure::Format("unexpected trailing tokens".to_string()))
    }
}

/// Unsigned decimal digits (packet 11.3). A value beyond u64 saturates, so it still reports
/// the operation error for an unpublished generation or an excessive budget.
fn digits(text: &str) -> Option<u64> {
    if text.is_empty() || !text.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    Some(text.parse().unwrap_or(u64::MAX))
}

fn parse_generation(tok: &str) -> Result<u64, Failure> {
    tok.strip_prefix('@')
        .and_then(digits)
        .ok_or_else(|| Failure::Format("generation must be @<digits>".to_string()))
}

fn parse_budget(tok: &str) -> Result<u64, Failure> {
    tok.strip_prefix("budget=")
        .and_then(digits)
        .ok_or_else(|| Failure::Format("budget must be budget=<digits>".to_string()))
}

/// Optional `budget=N` token, then the rest of the line.
fn optional_budget(rest: &str) -> Result<(u64, &str), Failure> {
    let (tok, after) = next_token(rest);
    if tok.starts_with("budget=") {
        Ok((parse_budget(tok)?, after))
    } else {
        Ok((crate::ident::DEFAULT_BUDGET, rest))
    }
}

fn op_err(op: &str, error: Error) -> Failure {
    Failure::Op {
        op: op.to_string(),
        error,
    }
}

/// Domain member token (packet sections 1.2, 2.1 and 6.3). A bad member is an operation
/// error on the statement, never a format error.
fn parse_member(kind: Type, token: &str) -> Result<Member, Error> {
    if kind == Type::Entity {
        crate::ident::check_identifier(token)?;
        return Ok(Member::Entity(token.to_string()));
    }
    match token.split_once(':') {
        Some((name, value)) if name == kind.name() => Literal::parse(name, value).map(Member::Lit),
        _ => Err(Error::new(
            crate::error::Class::RegistryRejected,
            "MEMBER_TYPE",
        )),
    }
}

fn statement(
    session: &mut Session,
    kw: &str,
    rest: &str,
    line: usize,
    provenance: &str,
) -> Result<Option<String>, Failure> {
    let lineop = format!("line:{line}");
    match kw {
        "ENTITY" => {
            let (id, rest) = need(rest, "entity identifier")?;
            expect_end(rest)?;
            session
                .registry
                .declare_entity(id)
                .map_err(|e| op_err(&lineop, e))?;
            Ok(None)
        }
        "CONCEPT" => {
            let (id, rest) = need(rest, "concept identifier")?;
            expect_end(rest)?;
            session
                .registry
                .declare_concept(id)
                .map_err(|e| op_err(&lineop, e))?;
            Ok(None)
        }
        "PREDICATE" => {
            let (id, rest) = need(rest, "predicate identifier")?;
            let (ver, mut rest) = need(rest, "predicate version")?;
            if ver.is_empty() || !ver.bytes().all(|b| b.is_ascii_digit()) {
                return Err(Failure::Format("version must be a decimal".to_string()));
            }
            let mut roles = Vec::new();
            while !rest.is_empty() {
                let (tok, after) = next_token(rest);
                let (role, ty) = tok
                    .rsplit_once(':')
                    .filter(|(role, _)| !role.is_empty())
                    .ok_or_else(|| Failure::Format("role must be <role>:<type>".to_string()))?;
                let ty =
                    Type::parse(ty).ok_or_else(|| Failure::Format("unknown type".to_string()))?;
                roles.push((role.to_string(), ty));
                rest = after;
            }
            crate::ident::check_identifier(id).map_err(|e| op_err(&lineop, e))?;
            if !crate::ident::canonical_unsigned(ver) {
                let error = Error::new(crate::error::Class::InvalidExpression, "BAD_IDENTIFIER");
                return Err(op_err(&lineop, error));
            }
            match Signature::new(id, ver, roles) {
                Ok(sig) => session
                    .registry
                    .declare_predicate(sig)
                    .map_err(|e| op_err(&lineop, e))?,
                // Decision V05-1: rejections are reported at publication.
                Err(e) if e.code() == "DUPLICATE_ROLE" => session.registry.declare_rejected(e),
                Err(e) => return Err(op_err(&lineop, e)),
            }
            Ok(None)
        }
        "DOMAIN" => {
            let (ctx, rest) = need(rest, "context")?;
            let (id, rest) = need(rest, "domain identifier")?;
            let (ty, rest) = need(rest, "member type")?;
            let member_type = Type::parse(ty)
                .ok_or_else(|| Failure::Format("unknown member type".to_string()))?;
            let (comp, rest) = need(rest, "completeness")?;
            let complete = match comp {
                "complete" => true,
                "incomplete" => false,
                _ => {
                    return Err(Failure::Format(
                        "completeness must be complete or incomplete".to_string(),
                    ))
                }
            };
            let mut members = Vec::new();
            let mut cursor = rest;
            loop {
                let (tok, after) = next_token(cursor);
                if tok.is_empty() {
                    break;
                }
                members.push(parse_member(member_type, tok));
                cursor = after;
            }
            crate::ident::check_identifier(ctx).map_err(|e| op_err(&lineop, e))?;
            crate::ident::check_identifier(id).map_err(|e| op_err(&lineop, e))?;
            if members.len() > crate::ident::MAX_DOMAIN {
                let error = Error::new(crate::error::Class::ResourceLimit, "DOMAIN");
                return Err(op_err(&lineop, error));
            }
            match members.into_iter().collect::<Result<Vec<_>, _>>() {
                Ok(members) => session
                    .registry
                    .declare_domain(ctx, id, member_type, complete, members)
                    .map_err(|e| op_err(&lineop, e))?,
                Err(e) => session.registry.declare_rejected(e),
            }
            Ok(None)
        }
        "PUBLISH" => {
            expect_end(rest)?;
            session.registry.publish().map_err(|e| op_err(&lineop, e))?;
            Ok(None)
        }
        "ASSERT" => {
            let (ctx, prop) = need(rest, "context")?;
            let prop = prop.trim();
            let cp = Store::prepare_assertion(&session.registry, ctx, prop)
                .map_err(|e| op_err(&lineop, e))?;
            let id = session.store.record_assertion(&cp, provenance);
            Ok(Some(format!("ASSERT\tRECORDED\t{id}")))
        }
        "ADMIT" => {
            let (ctx, rest) = need(rest, "context")?;
            let (receipt, rest) = need(rest, "receipt identifier")?;
            let (pol, rest) = need(rest, "polarity")?;
            let positive = match pol {
                "positive" => true,
                "negative" => false,
                _ => {
                    return Err(Failure::Format(
                        "polarity must be positive or negative".to_string(),
                    ))
                }
            };
            let body = rest.trim();
            let (atom, source) = body.rsplit_once(char::is_whitespace).ok_or_else(|| {
                Failure::Format("ADMIT needs a proposition and a source".to_string())
            })?;
            let generation = session.registry.latest();
            let outcome = session
                .store
                .admit(
                    &session.harness,
                    &session.registry,
                    &AdmitRequest {
                        context: ctx,
                        receipt,
                        positive,
                        atom: atom.trim(),
                        generation,
                        source,
                    },
                )
                .map_err(|e| op_err(receipt, e))?;
            Ok(Some(match outcome {
                Admission::Accepted { sequence } => format!("ADMIT\tACCEPTED\t{sequence}"),
                Admission::Replayed { sequence } => format!("ADMIT\tREPLAYED\t{sequence}"),
            }))
        }
        "ASK" | "FIND" => {
            let (qid, rest) = need(rest, "query identifier")?;
            let (ctx, rest) = need(rest, "context")?;
            let (gtok, rest) = need(rest, "generation")?;
            let generation = parse_generation(gtok)?;
            let (budget, text) = optional_budget(rest)?;
            let text = text.trim();
            if text.is_empty() {
                return Err(Failure::Format("missing expression".to_string()));
            }
            crate::ident::check_identifier(qid).map_err(|e| op_err(qid, e))?;
            if kw == "ASK" {
                let r = eval::ask(
                    &session.registry,
                    &session.store,
                    ctx,
                    generation,
                    budget,
                    text,
                    provenance,
                )
                .map_err(|e| op_err(qid, e))?;
                let snap = &r.snapshot;
                let snapshot = format!(
                    "snapshot=ctx:{};registry:{};evidence:{};domain:{}",
                    snap.context,
                    snap.registry_generation,
                    snap.evidence_generation,
                    snap.domain_generation
                );
                Ok(Some(match r.completion {
                    Completion::Complete(s) => format!(
                        "ASK\tCOMPLETE\t{}\tsteps={}\t{}\t{}",
                        s.label(),
                        r.steps,
                        snapshot,
                        identity_fields(&r.identities)
                    ),
                    Completion::Incomplete(_) => {
                        format!("ASK\tINCOMPLETE\tBUDGET_EXHAUSTED\tsteps={}", r.steps)
                    }
                }))
            } else {
                let r = eval::find(
                    &session.registry,
                    &session.store,
                    ctx,
                    generation,
                    budget,
                    text,
                    provenance,
                )
                .map_err(|e| op_err(qid, e))?;
                let classes = r
                    .classes
                    .iter()
                    .map(|(m, s)| format!("{m}={}", s.label()))
                    .collect::<Vec<_>>()
                    .join(",");
                let domain = if r.domain_complete {
                    "complete"
                } else {
                    "incomplete"
                };
                let snap = &r.snapshot;
                let snapshot = format!(
                    "snapshot=ctx:{};registry:{};evidence:{};domain:{}",
                    snap.context,
                    snap.registry_generation,
                    snap.evidence_generation,
                    snap.domain_generation
                );
                let ids = identity_fields(&r.identities);
                Ok(Some(match &r.completion {
                    FindCompletion::Complete => format!(
                        "FIND\tCOMPLETE\tdomain={domain}\tsteps={}\t{snapshot}\t{ids}\tclasses={classes}",
                        r.steps
                    ),
                    FindCompletion::Incomplete { next, .. } => format!(
                        "FIND\tINCOMPLETE\tBUDGET_EXHAUSTED\tdomain={domain}\tsteps={}\t{snapshot}\t{ids}\tclasses={classes}\tnext={next}",
                        r.steps
                    ),
                }))
            }
        }
        "STATE" => {
            // Harness inspection statement, not one of the sixteen instructions (amendment 02, section 7).
            let (ctx, rest) = need(rest, "context")?;
            expect_end(rest)?;
            crate::ident::check_identifier(ctx).map_err(|e| op_err(&lineop, e))?;
            Ok(Some(state_line(ctx, &session.registry, &session.store)))
        }
        _ => Err(Failure::Format(format!("unknown statement {kw}"))),
    }
}

/// Deterministic digest of one context and the registry, for rejection-atomicity checks.
fn state_line(ctx: &str, reg: &Registry, store: &Store) -> String {
    let latest = reg.latest();
    let registry_digest = snapshot_digest(
        reg.snapshot(latest)
            .expect("the latest generation is always published"),
    );
    let (ids, admitted, evidence, receipts) = match store.context(ctx) {
        Some(s) => (
            s.assertions()
                .iter()
                .map(|a| a.id.clone())
                .collect::<Vec<_>>()
                .join(","),
            s.admitted().len(),
            s.evidence_generation(),
            s.receipts()
                .iter()
                .map(|(k, d)| format!("{k}={d}"))
                .collect::<Vec<_>>()
                .join(","),
        ),
        None => (String::new(), 0, 0, String::new()),
    };
    format!(
        "STATE\t{ctx}\tregistry:{latest}\tregistry_digest={registry_digest}\tassertions={ids}\tadmitted={admitted}\tevidence={evidence}\treceipts={receipts}"
    )
}

fn identity_fields(ids: &Identities) -> String {
    format!(
        "source={}\tsemantic={}\tinstance={}",
        ids.source, ids.semantic, ids.instance
    )
}

/// Runs a fixture text. Returns output lines, or the first format error.
pub fn run_text(text: &str) -> Result<Vec<String>, FormatError> {
    let mut out = Vec::new();
    let mut session: Option<Session> = None;
    let mut fixtures = std::collections::BTreeSet::new();
    for (idx, raw) in text.lines().enumerate() {
        let line_no = idx + 1;
        let line = raw.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let (kw, rest) = next_token(line);
        if kw == "FIXTURE" {
            let (id, rest) = match need(rest, "fixture identifier") {
                Ok(v) => v,
                Err(Failure::Format(r)) => return Err(fmt_err(line_no, &r)),
                Err(Failure::Op { .. }) => unreachable!("need never returns an operation failure"),
            };
            if let Err(Failure::Format(r)) = expect_end(rest) {
                return Err(fmt_err(line_no, &r));
            }
            if crate::ident::check_identifier(id).is_err() {
                return Err(fmt_err(line_no, "invalid fixture identifier"));
            }
            // Amendment 04: identifiers are unique within one file.
            if !fixtures.insert(id.to_string()) {
                return Err(fmt_err(line_no, "duplicate fixture identifier"));
            }
            session = Some(Session {
                id: id.to_string(),
                registry: Registry::new(),
                store: Store::default(),
                harness: TrustedHarness::acquire("fixture-runner"),
            });
            continue;
        }
        let Some(s) = session.as_mut() else {
            return Err(fmt_err(line_no, "statement before FIXTURE"));
        };
        let provenance = format!("fixture:{}:line:{}", s.id, line_no);
        let fid = s.id.clone();
        match statement(s, kw, rest, line_no, &provenance) {
            Ok(None) => {}
            Ok(Some(body)) => {
                let opid = op_of(kw, rest, line_no);
                out.push(format!("{fid}\t{opid}\t{body}"));
            }
            Err(Failure::Format(r)) => return Err(fmt_err(line_no, &r)),
            Err(Failure::Op { op, error }) => {
                let op = if op.starts_with("line:") || op == "domain" {
                    format!("line:{line_no}")
                } else {
                    op
                };
                out.push(format!(
                    "{fid}\t{op}\tOP_ERROR\t{}\t{}",
                    error.class().name(),
                    error.code()
                ));
            }
        }
    }
    if session.is_none() {
        return Err(fmt_err(0, "no FIXTURE block"));
    }
    Ok(out)
}

/// Operation identifier for output lines: query id or receipt id where present, else the line.
fn op_of(kw: &str, rest: &str, line: usize) -> String {
    match kw {
        "ASK" | "FIND" => next_token(rest).0.to_string(),
        "ADMIT" => {
            let (_ctx, after) = next_token(rest);
            next_token(after).0.to_string()
        }
        _ => format!("line:{line}"),
    }
}
