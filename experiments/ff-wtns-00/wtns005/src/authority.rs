use crate::{
    Request, date, nonempty,
    source::{Evidence, PinnedPair, Span, digest},
    strict_json,
};
use ed25519_dalek::{Signature, VerifyingKey};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::{BTreeMap, BTreeSet};

pub const DOMAIN: &[u8] = b"WTNS governing-envelope v1\0";

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Trust {
    pub issuers: Vec<Issuer>,
    pub snapshot: Snapshot,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Snapshot {
    pub subject: String,
    pub jurisdiction: String,
    pub scope: String,
    pub as_of: String,
    pub envelope_digests: Vec<String>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Issuer {
    pub id: String,
    pub public_key: String,
    pub jurisdiction: String,
    pub subject: String,
    pub scope: String,
    pub priority: u16,
    pub required_witnesses: Vec<String>,
    pub capabilities: Vec<Capability>,
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq, PartialOrd, Ord)]
#[serde(rename_all = "snake_case")]
pub enum Capability {
    Adopt,
    Supersede,
    Revoke,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct SignedEnvelope {
    pub payload: String,
    pub signature: String,
}

pub fn envelope_digest(envelope: &SignedEnvelope) -> String {
    let mut raw = Vec::with_capacity(envelope.payload.len() + envelope.signature.len() + 1);
    raw.extend_from_slice(envelope.payload.as_bytes());
    raw.push(0);
    raw.extend_from_slice(envelope.signature.as_bytes());
    digest(&raw)
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct Envelope {
    id: String,
    issuer: String,
    jurisdiction: String,
    subject: String,
    scope: String,
    effective_from: String,
    effective_until: Option<String>,
    #[serde(default)]
    supersedes: Vec<String>,
    action: Action,
    witnesses: Vec<Witness>,
}

#[derive(Debug, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case", deny_unknown_fields)]
enum Action {
    Adopt { value: String },
    Revoke { target: String },
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct Witness {
    role: String,
    evidence: Span,
}

struct Verified {
    envelope: Envelope,
    priority: u16,
    evidence: Vec<Evidence>,
}

fn hex<const N: usize>(value: &str) -> Option<[u8; N]> {
    if value.len() != N * 2 {
        return None;
    }
    let mut decoded = [0; N];
    let nibble = |byte| match byte {
        b'0'..=b'9' => Some(byte - b'0'),
        b'a'..=b'f' => Some(byte - b'a' + 10),
        _ => None,
    };
    for (slot, chunk) in decoded.iter_mut().zip(value.as_bytes().chunks_exact(2)) {
        *slot = nibble(chunk[0])? * 16 + nibble(chunk[1])?;
    }
    Some(decoded)
}

fn check(
    req: &Request,
    pair: &PinnedPair,
    trust: &Trust,
    signed: &SignedEnvelope,
) -> Result<Verified, &'static str> {
    if signed.payload.len() > 24000 {
        return Err("envelope_exceeds_bound");
    }
    let e: Envelope =
        strict_json::parse(signed.payload.as_bytes()).map_err(|_| "invalid_envelope_schema")?;
    let mut candidates = trust.issuers.iter().filter(|i| {
        i.id == e.issuer
            && i.scope == req.scope
            && i.subject == req.subject
            && i.jurisdiction == req.jurisdiction
    });
    let issuer = candidates.next().ok_or("issuer_not_trusted_for_scope")?;
    if candidates.next().is_some() {
        return Err("ambiguous_issuer_registry");
    }
    let key = hex(&issuer.public_key).ok_or("invalid_public_key")?;
    let key = VerifyingKey::from_bytes(&key).map_err(|_| "invalid_public_key")?;
    let sig = Signature::from_bytes(&hex(&signed.signature).ok_or("invalid_signature_encoding")?);
    let mut message = Vec::with_capacity(DOMAIN.len() + signed.payload.len());
    message.extend_from_slice(DOMAIN);
    message.extend_from_slice(signed.payload.as_bytes());
    key.verify_strict(&message, &sig)
        .map_err(|_| "invalid_signature")?;
    let capabilities: BTreeSet<_> = issuer.capabilities.iter().copied().collect();
    if capabilities.len() != issuer.capabilities.len() {
        return Err("ambiguous_issuer_capabilities");
    }
    let action = match &e.action {
        Action::Adopt { .. } => Capability::Adopt,
        Action::Revoke { .. } => Capability::Revoke,
    };
    if !capabilities.contains(&action)
        || (!e.supersedes.is_empty() && !capabilities.contains(&Capability::Supersede))
    {
        return Err("issuer_action_not_permitted");
    }
    if !nonempty(&e.id, 100)
        || e.subject != req.subject
        || e.scope != req.scope
        || e.jurisdiction != req.jurisdiction
        || !date(&e.effective_from)
        || e.effective_until
            .as_ref()
            .is_some_and(|end| !date(end) || end <= &e.effective_from)
        || e.witnesses.len() > 12
        || e.witnesses.is_empty()
        || e.supersedes.len() > 24
        || e.supersedes.iter().any(|id| !nonempty(id, 100))
        || e.supersedes.iter().collect::<BTreeSet<_>>().len() != e.supersedes.len()
    {
        return Err("scope_time_or_record_bounds");
    }
    match &e.action {
        Action::Adopt { value } if !nonempty(value, 512) => return Err("invalid_adopted_value"),
        Action::Revoke { target }
            if !nonempty(target, 100)
                || !e.supersedes.is_empty()
                || e.effective_until.is_some() =>
        {
            return Err("invalid_revocation");
        }
        _ => {}
    }
    if issuer.required_witnesses.is_empty()
        || issuer
            .required_witnesses
            .iter()
            .any(|needed| !e.witnesses.iter().any(|w| w.role == *needed))
    {
        return Err("missing_required_witness");
    }
    let mut roles = BTreeSet::new();
    let evidence = e
        .witnesses
        .iter()
        .map(|w| {
            if !nonempty(&w.role, 96) || !roles.insert(w.role.as_str()) {
                return Err("duplicate_or_invalid_witness_role");
            }
            pair.verify(&w.evidence)
                .map_err(|_| "witness_not_bound_to_pinned_bytes")
        })
        .collect::<Result<_, _>>()?;
    Ok(Verified {
        envelope: e,
        priority: issuer.priority,
        evidence,
    })
}

pub fn resolve(req: &Request, pair: &PinnedPair, trust: Option<&Trust>) -> Value {
    let unresolved =
        |reason: &str| json!({"outcome":"authority_unresolved","state":null,"reason":reason});
    if req.authority.is_empty() {
        return unresolved("signed_authority_witnesses_missing");
    }
    let (Some(trust), Some(now)) = (trust, req.as_of.as_deref()) else {
        return unresolved("out_of_band_trust_and_as_of_required");
    };
    if trust.issuers.len() > 256
        || trust.snapshot.envelope_digests.len() > 48
        || req
            .authority
            .iter()
            .any(|row| row.payload.len() > 24_000 || row.signature.len() != 128)
    {
        return unresolved("authority_input_exceeds_contract_bounds");
    }
    let snapshot = &trust.snapshot;
    let declared: BTreeSet<_> = snapshot.envelope_digests.iter().cloned().collect();
    let supplied: BTreeSet<_> = req.authority.iter().map(envelope_digest).collect();
    if snapshot.subject != req.subject
        || snapshot.jurisdiction != req.jurisdiction
        || snapshot.scope != req.scope
        || snapshot.as_of != now
        || declared != supplied
        || declared.len() != snapshot.envelope_digests.len()
        || supplied.len() != req.authority.len()
    {
        return unresolved("authority_snapshot_incomplete_or_wrong_scope");
    }
    let mut by_id = BTreeMap::new();
    for env in &req.authority {
        let row = match check(req, pair, trust, env) {
            Ok(row) => row,
            Err(reason) => return unresolved(reason),
        };
        if by_id.insert(row.envelope.id.clone(), row).is_some() {
            return unresolved("duplicate_envelope_id");
        }
    }
    let mut retired = BTreeSet::new();
    // Ordering is validation of explicit edges, not inference of successor authority.
    for (id, row) in &by_id {
        let e = &row.envelope;
        let revokes = match &e.action {
            Action::Revoke { target } => Some(target),
            _ => None,
        };
        for target in e.supersedes.iter().chain(revokes) {
            let Some(old) = by_id.get(target) else {
                return unresolved("missing_referenced_predecessor");
            };
            if id == target
                || !matches!(old.envelope.action, Action::Adopt { .. })
                || row.priority < old.priority
                || e.effective_from <= old.envelope.effective_from
            {
                return unresolved("unauthorized_or_inconsistent_explicit_precedence");
            }
            if e.effective_from.as_str() <= now {
                retired.insert(target);
            }
        }
    }
    let mut active: Vec<_> = by_id
        .values()
        .filter(|r| {
            let e = &r.envelope;
            matches!(e.action, Action::Adopt { .. })
                && !retired.contains(&e.id)
                && e.effective_from.as_str() <= now
                && e.effective_until.as_deref().is_none_or(|end| now < end)
        })
        .collect();
    let Some(max) = active.iter().map(|row| row.priority).max() else {
        return unresolved("no_active_unrevoked_adoption");
    };
    active.retain(|row| row.priority == max);
    let first = match &active[0].envelope.action {
        Action::Adopt { value } => value,
        _ => unreachable!(),
    };
    if active
        .iter()
        .any(|row| !matches!(&row.envelope.action,Action::Adopt{value} if value == first))
    {
        return json!({"outcome":"conflict","state":null,"reason":"conflicting_active_adoptions_at_equal_precedence",
            "records": active.iter().map(|r| json!({"id":r.envelope.id,"issuer":r.envelope.issuer,
                "witnesses":r.evidence})).collect::<Vec<_>>()});
    }
    json!({"outcome":"established","state":first,"as_of":now,"scope":req.scope,
        "basis":"signed_external_envelope_under_pinned_issuer_trust",
        "records":active.iter().map(|r| json!({"id":r.envelope.id,"issuer":r.envelope.issuer,
            "effective_from":r.envelope.effective_from,"effective_until":r.envelope.effective_until,
            "witnesses":r.evidence})).collect::<Vec<_>>(),
        "retired_records":retired})
}
