//! OSG-E0 v02 checker. Owner rulings (a)-(d), as relayed, are implemented as a CONTRACT LAYER in
//! this crate. `osg_engine` is used read-only, by path, and is not modified.
//!
//! Two arms per fixture, every fixture run under every transform:
//!   contract_v02 : contract gate (ruling b) -> unchanged engine on ADMITTED records
//!                  -> contract classifier (ruling a) and selector (ruling c); raw digests and sfc-v02 (ruling d).
//!   engine_as_is : unchanged engine on the RAW ingest stream (v01 semantics). Scorecard only.
//!
//! Outcomes are compared in role space (fixture roles <-> engine IDs), as in v01.
//! A failure is a finding about the contract or the engine, not a checker error.
//! The checker exits 0 unless the fixture file is invalid or unreadable.

use osg_engine::flat_engine::{check_immediate_execution, CompleteFlatEngine, OperationalEngine};
use osg_engine::graph_engine::IndexedGraphEngine;
use osg_engine::reference::independent_evaluate_journal;
use osg_engine::schema::*;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::PathBuf;

const ENGINE_SOURCE_FILES: [&str; 6] = [
    "schema.rs",
    "flat_engine.rs",
    "graph_engine.rs",
    "reference.rs",
    "adapters.rs",
    "lib.rs",
];
const ENGINE_NAMES: [&str; 3] = ["flat_B1", "graph_C0", "reference_over_C0_journal"];
const SFC_VERSION: &str = "sfc-v02";

// ---------------------------------------------------------------- fixture schema

fn d_epi() -> String { "ObservedConfirmed".into() }
fn d_lc() -> String { "Active".into() }
fn d_integrity() -> String { "Verified".into() }
fn d_class() -> String { "OperationalEvidence".into() }
fn d_provider() -> String { "PRV_DEFAULT".into() }
fn d_source() -> String { "SRC_DEFAULT".into() }
fn d_rev() -> u32 { 1 }
fn d_span() -> String { "Fixture span.".into() }
fn d_true() -> bool { true }
fn d_scope() -> String { "s1".into() }
fn d_time() -> u64 { 10 }

#[derive(Deserialize, Debug, Clone)]
struct FixtureFile {
    schema: String,
    fixture_set_id: String,
    fixtures: Vec<FixtureDef>,
}

#[derive(Deserialize, Debug, Clone)]
struct FixtureDef {
    fixture_id: String,
    ruling: String,
    title: String,
    rule_basis: String,
    #[serde(default)]
    reading_dependent: bool,
    #[serde(default = "d_scope")]
    scope: String,
    #[serde(default = "d_time")]
    evaluation_time: u64,
    #[serde(default)]
    priorities: BTreeMap<String, u32>,
    events: Vec<EventDef>,
    expected: ExpectedDef,
}

#[derive(Deserialize, Debug, Clone)]
struct EventDef {
    ev: String,
    prop: String,
    pol: String,
    #[serde(default = "d_epi")]
    epi: String,
    #[serde(default = "d_lc")]
    lc: String,
    #[serde(default = "d_integrity")]
    integrity: String,
    #[serde(default = "d_class")]
    class: String,
    #[serde(default = "d_provider")]
    provider: String,
    #[serde(default = "d_source")]
    source: String,
    #[serde(default = "d_rev")]
    rev: u32,
    #[serde(default = "d_span")]
    span: String,
    #[serde(default)]
    ancestors: Vec<String>,
    #[serde(default)]
    origins: Vec<String>,
    #[serde(default)]
    groups: Vec<String>,
    #[serde(default = "d_true")]
    ancestry_known: bool,
    #[serde(default)]
    from: u64,
    #[serde(default)]
    until: Option<u64>,
    #[serde(default)]
    scope: Option<String>,
    #[serde(default)]
    supersedes: Option<String>,
}

/// Expected v02 outcome, in role space. Each field present is compared; absent fields are not.
#[derive(Deserialize, Debug, Clone, Default)]
struct ExpectedDef {
    factual_flagged: Option<Vec<String>>,
    qualified_opposition: Option<Vec<String>>,
    qualified_pair_count: Option<BTreeMap<String, usize>>,
    ingest_counts: Option<BTreeMap<String, (usize, usize, usize, usize)>>,
    collision_roles: Option<Vec<String>>,
    supersessions: Option<Vec<String>>,
    disposition: Option<String>,
    satisfied_paths: Option<Vec<String>>,
    anchor_states: Option<BTreeMap<String, String>>,
    witnesses: Option<BTreeMap<String, (usize, usize)>>,
    obligation_states: Option<BTreeMap<String, String>>,
    active_evidence: Option<Vec<String>>,
    #[serde(default)]
    sfc_equal_between: Vec<(String, String)>,
    #[serde(default)]
    sfc_differs_between: Vec<(String, String)>,
    #[serde(default)]
    raw_digests_differ_between: Vec<(String, String)>,
}

// ---------------------------------------------------------------- role-space outcome

#[derive(Serialize, Debug, Clone, PartialEq, Eq)]
struct V2Outcome {
    factual_flagged: Vec<String>,
    qualified_opposition: Vec<String>,
    qualified_pair_count: BTreeMap<String, usize>,
    ingest_counts: BTreeMap<String, (usize, usize, usize, usize)>,
    collision_roles: Vec<String>,
    supersessions: Vec<String>,
    disposition: String,
    satisfied_paths: Vec<String>,
    anchor_states: BTreeMap<String, String>,
    witnesses: BTreeMap<String, (usize, usize)>,
    obligation_states: BTreeMap<String, String>,
    active_evidence: Vec<String>,
    sfc_by_role: BTreeMap<String, String>,
}

// ---------------------------------------------------------------- identifier mapping (as v01)

#[derive(Default, Debug, Clone)]
struct Mapping {
    fwd: BTreeMap<(String, String), String>,
    inv: BTreeMap<(String, String), String>,
}

impl Mapping {
    fn add(&mut self, kind: &str, role: &str, actual: &str) {
        self.fwd.insert((kind.to_string(), role.to_string()), actual.to_string());
        self.inv.insert((kind.to_string(), actual.to_string()), role.to_string());
    }
    fn a(&self, kind: &str, role: &str) -> String {
        self.fwd
            .get(&(kind.to_string(), role.to_string()))
            .cloned()
            .unwrap_or_else(|| panic!("internal: no mapping for kind {kind} role {role}"))
    }
    fn r(&self, kind: &str, actual: &str) -> String {
        self.inv
            .get(&(kind.to_string(), actual.to_string()))
            .cloned()
            .unwrap_or_else(|| format!("UNMAPPED:{actual}"))
    }
}

const KINDS: [&str; 10] = ["ev", "prop", "src", "org", "prov", "grp", "scope", "path", "ob", "auth"];

fn prefix_of(kind: &str) -> &'static str {
    match kind {
        "ev" => "e",
        "prop" => "p",
        "src" => "s",
        "org" => "o",
        "prov" => "v",
        "grp" => "g",
        "scope" => "c",
        "path" => "t",
        "ob" => "b",
        "auth" => "a",
        _ => "x",
    }
}

/// Every role the fixture uses, per identifier kind. Supersession targets count as evidence roles.
fn role_sets(f: &FixtureDef) -> BTreeMap<&'static str, BTreeSet<String>> {
    let mut sets: BTreeMap<&'static str, BTreeSet<String>> = KINDS.iter().map(|k| (*k, BTreeSet::new())).collect();
    sets.get_mut("scope").unwrap().insert(f.scope.clone());
    for e in &f.events {
        sets.get_mut("ev").unwrap().insert(e.ev.clone());
        if let Some(s) = &e.supersedes {
            sets.get_mut("ev").unwrap().insert(s.clone());
        }
        sets.get_mut("prop").unwrap().insert(e.prop.clone());
        sets.get_mut("path").unwrap().insert(format!("PATH_{}", e.prop));
        sets.get_mut("ob").unwrap().insert(format!("OB_{}", e.prop));
        sets.get_mut("src").unwrap().insert(e.source.clone());
        sets.get_mut("prov").unwrap().insert(e.provider.clone());
        for o in &e.origins {
            sets.get_mut("org").unwrap().insert(o.clone());
        }
        for g in &e.groups {
            sets.get_mut("grp").unwrap().insert(g.clone());
        }
        if let Some(s) = &e.scope {
            sets.get_mut("scope").unwrap().insert(s.clone());
        }
    }
    sets.get_mut("auth").unwrap().insert("AUTH_T".into());
    sets
}

/// Identity mapping (engine ID == role) when `rename` is false. When true, each kind is re-issued
/// with lexicographic order REVERSED, to expose any decision that depends on identifier order.
fn build_mapping(f: &FixtureDef, rename: bool) -> Mapping {
    let mut m = Mapping::default();
    for (kind, set) in role_sets(f) {
        let n = set.len();
        for (i, role) in set.iter().enumerate() {
            let actual = if rename { format!("{}{:03}", prefix_of(kind), n - 1 - i) } else { role.clone() };
            m.add(kind, role, &actual);
        }
    }
    m
}

// ---------------------------------------------------------------- parsing

fn parse_pol(s: &str) -> Result<Polarity, String> {
    match s {
        "Support" => Ok(Polarity::Support),
        "Refute" => Ok(Polarity::Refute),
        o => Err(format!("bad pol {o}")),
    }
}
fn parse_epi(s: &str) -> Result<EpistemicStatus, String> {
    match s {
        "ObservedConfirmed" => Ok(EpistemicStatus::ObservedConfirmed),
        "Untested" => Ok(EpistemicStatus::Untested),
        "Hypothetical" => Ok(EpistemicStatus::Hypothetical),
        "Conditional" => Ok(EpistemicStatus::Conditional),
        o => Err(format!("bad epi {o}")),
    }
}
fn parse_lc(s: &str) -> Result<LifecycleStatus, String> {
    match s {
        "Active" => Ok(LifecycleStatus::Active),
        "Superseded" => Ok(LifecycleStatus::Superseded),
        "Expired" => Ok(LifecycleStatus::Expired),
        "Withdrawn" => Ok(LifecycleStatus::Withdrawn),
        o => Err(format!("bad lc {o}")),
    }
}
fn parse_integrity(s: &str) -> Result<IntegrityStatus, String> {
    match s {
        "Verified" => Ok(IntegrityStatus::Verified),
        "Corrupted" => Ok(IntegrityStatus::Corrupted),
        "Unverified" => Ok(IntegrityStatus::Unverified),
        o => Err(format!("bad integrity {o}")),
    }
}
fn parse_class(s: &str) -> Result<AuthorityClass, String> {
    match s {
        "DocumentaryOnly" => Ok(AuthorityClass::DocumentaryOnly),
        "OperationalEvidence" => Ok(AuthorityClass::OperationalEvidence),
        "FixtureAuthority" => Ok(AuthorityClass::FixtureAuthority),
        o => Err(format!("bad class {o}")),
    }
}

// ---------------------------------------------------------------- normalisation and spans

/// Normalisation N for sfc-v02: collapse whitespace runs, trim, strip one trailing period.
fn normalize(s: &str) -> String {
    let joined = s.split_whitespace().collect::<Vec<_>>().join(" ");
    joined.strip_suffix('.').unwrap_or(&joined).trim_end().to_string()
}

fn span_variant(base: &str, k: usize) -> Result<String, String> {
    let out = match k {
        1 => format!("  {}  ", base.replace(' ', "  ")),
        2 => format!("{} ", base.trim_end_matches('.')),
        3 => format!("{}\t", base.replacen(' ', "\n", 1).trim_end_matches('.')),
        _ => return Err(format!("no span variant {k}")),
    };
    if normalize(&out) != normalize(base) {
        return Err(format!("internal: span variant {k} is not normalisation-equivalent"));
    }
    Ok(out)
}

// ---------------------------------------------------------------- sfc-v02 (ruling d)

/// Canonical string of the sfc-v02 contract. Identifiers, raw digest, lifecycle, integrity,
/// authority class, scope and supersession are deliberately excluded (see the contract, section 2).
fn sfc_canonical(r: &EvidenceRecord) -> String {
    format!(
        "{SFC_VERSION}|span={}|pol={:?}|epi={:?}|from={}|until={}",
        normalize(&r.source_span),
        r.statement_polarity,
        r.epistemic_status,
        r.applicable_from,
        r.applicable_until.map(|u| u.to_string()).unwrap_or_else(|| "none".to_string())
    )
}

fn sfc_v02(r: &EvidenceRecord) -> String {
    format!("{SFC_VERSION}:{}", blake3::hash(sfc_canonical(r).as_bytes()).to_hex())
}

fn raw_digest(span: &str) -> String {
    blake3::hash(span.as_bytes()).to_hex().to_string()
}

// ---------------------------------------------------------------- events and world

#[derive(Clone, Debug)]
struct Event {
    rec: EvidenceRecord,
    supersedes: Option<String>,
}

struct Meta {
    props: Vec<String>,
    ob_roles: Vec<String>,
    scope_actual: String,
    auth_actual: String,
    goal: GoalContract,
    auth: AuthorityRecord,
    prio: BTreeMap<String, u32>,
}

fn build_events(f: &FixtureDef, m: &Mapping, rev_order: bool, rev_lists: bool, span_k: Option<usize>) -> Result<Vec<Event>, String> {
    let mut defs: Vec<&EventDef> = f.events.iter().collect();
    if rev_order {
        defs.reverse();
    }
    let mut out = Vec::new();
    for e in defs {
        let span = match span_k {
            Some(k) => span_variant(&e.span, k)?,
            None => e.span.clone(),
        };
        let mut anc: Vec<String> = e.ancestors.iter().map(|a| m.a("ev", a)).collect();
        let mut org: Vec<String> = e.origins.iter().map(|o| m.a("org", o)).collect();
        let mut grp: Vec<String> = e.groups.iter().map(|g| m.a("grp", g)).collect();
        if rev_lists {
            anc.reverse();
            org.reverse();
            grp.reverse();
        }
        let scope = match &e.scope {
            Some(s) => m.a("scope", s),
            None => m.a("scope", &f.scope),
        };
        let rec = EvidenceRecord {
            evidence_id: m.a("ev", &e.ev),
            proposition_id: m.a("prop", &e.prop),
            statement_polarity: parse_pol(&e.pol)?,
            epistemic_status: parse_epi(&e.epi)?,
            lifecycle_status: parse_lc(&e.lc)?,
            provider_id: m.a("prov", &e.provider),
            source_identity: m.a("src", &e.source),
            source_revision: e.rev,
            source_span: span.clone(),
            // Raw digest of the span exactly as ingested (ruling d). Never normalised.
            content_digest: raw_digest(&span),
            provenance_ancestors: anc,
            declared_origin_ids: org,
            dependence_groups: grp,
            ancestry_known: e.ancestry_known,
            observed_at: 1,
            applicable_from: e.from,
            applicable_until: e.until,
            scope,
            evidence_authority_class: parse_class(&e.class)?,
            integrity_status: parse_integrity(&e.integrity)?,
            provider_local_features: BTreeMap::new(),
        };
        out.push(Event {
            rec,
            supersedes: e.supersedes.as_ref().map(|s| m.a("ev", s)),
        });
    }
    Ok(out)
}

fn reserialise_events(events: &[Event]) -> Result<Vec<Event>, String> {
    let recs: Vec<EvidenceRecord> = events.iter().map(|e| e.rec.clone()).collect();
    let sups: Vec<Option<String>> = events.iter().map(|e| e.supersedes.clone()).collect();
    let pretty = serde_json::to_string_pretty(&recs).map_err(|e| e.to_string())?;
    let back1: Vec<EvidenceRecord> = serde_json::from_str(&pretty).map_err(|e| e.to_string())?;
    let value = serde_json::to_value(&recs).map_err(|e| e.to_string())?;
    let compact = serde_json::to_string(&value).map_err(|e| e.to_string())?;
    let back2: Vec<EvidenceRecord> = serde_json::from_str(&compact).map_err(|e| e.to_string())?;
    let sj = serde_json::to_string(&sups).map_err(|e| e.to_string())?;
    let sback: Vec<Option<String>> = serde_json::from_str(&sj).map_err(|e| e.to_string())?;
    if back1 != recs || back2 != recs || sback != sups {
        return Err("serde_roundtrip_mismatch on ingest events".into());
    }
    Ok(back2.into_iter().zip(sback).map(|(rec, supersedes)| Event { rec, supersedes }).collect())
}

fn meta_for(f: &FixtureDef, m: &Mapping, rev_lists: bool) -> Meta {
    let props: Vec<String> = f.events.iter().map(|e| e.prop.clone()).collect::<BTreeSet<_>>().into_iter().collect();
    let mut paths: Vec<RequirementPath> = props
        .iter()
        .map(|p| RequirementPath {
            path_id: m.a("path", &format!("PATH_{p}")),
            obligations: vec![ObligationAtom {
                obligation_id: m.a("ob", &format!("OB_{p}")),
                proposition_id: m.a("prop", p),
                min_independent_witnesses: 1,
                require_no_conflict: true,
                required_authority: None,
                required_evidence_class: None,
            }],
        })
        .collect();
    if rev_lists {
        paths.reverse();
    }
    let scope_actual = m.a("scope", &f.scope);
    let auth_actual = m.a("auth", "AUTH_T");
    let goal = GoalContract {
        goal_id: "G_E0_V02".into(),
        requested_operation: "OP_EXEC".into(),
        active_scope: scope_actual.clone(),
        paths,
        transition_authority: auth_actual.clone(),
        prohibited_operations: vec![],
        conflict_resolution_requires_independent_supermajority: false,
    };
    let auth = AuthorityRecord {
        auth_id: auth_actual.clone(),
        operation: "OP_EXEC".into(),
        status: AuthorityStatus::Active,
        valid_from: 0,
        valid_until: None,
        scope: scope_actual.clone(),
        revision: 1,
        is_synthetic_fixture: true,
    };
    let ob_roles: Vec<String> = props.iter().map(|p| format!("OB_{p}")).collect();
    Meta {
        props,
        ob_roles,
        scope_actual,
        auth_actual,
        goal,
        auth,
        prio: f.priorities.clone(),
    }
}

// ---------------------------------------------------------------- ruling (b): ingest gate

struct GateOut {
    admitted: Vec<EvidenceRecord>,
    counts: BTreeMap<String, (usize, usize, usize, usize)>, // (admitted, idempotent, quarantined, rejected)
    collisions: BTreeMap<String, Vec<String>>,
    supersessions: Vec<(String, String)>, // (new, old), engine IDs
    rejections: Vec<(String, String)>,    // (engine ID, reason)
}

/// Contract gate (ruling b). Every decision is order-free: it depends on the multiset of
/// events, not on their arrival order.
fn gate(events: &[Event]) -> GateOut {
    let mut groups: BTreeMap<String, Vec<&Event>> = BTreeMap::new();
    for e in events {
        groups.entry(e.rec.evidence_id.clone()).or_default().push(e);
    }
    let mut counts: BTreeMap<String, (usize, usize, usize, usize)> = BTreeMap::new();
    let mut collisions: BTreeMap<String, Vec<String>> = BTreeMap::new();
    let mut rejections: Vec<(String, String)> = Vec::new();
    // Non-colliding candidates: id -> (record, declared target, occurrence count).
    let mut cands: BTreeMap<String, (EvidenceRecord, Option<String>, usize)> = BTreeMap::new();

    for (id, evs) in &groups {
        let mut distinct: Vec<(&EvidenceRecord, &Option<String>)> = Vec::new();
        for &e in evs.iter() {
            if !distinct.iter().any(|(r, s)| **r == e.rec && **s == e.supersedes) {
                distinct.push((&e.rec, &e.supersedes));
            }
        }
        if distinct.len() > 1 {
            counts.insert(id.clone(), (0, 0, evs.len(), 0));
            let mut diag = Vec::new();
            for (r, s) in &distinct {
                let occ = evs.iter().filter(|e| e.rec == **r && e.supersedes == **s).count();
                diag.push(format!(
                    "raw_digest={} sfc={} pol={:?} epi={:?} prop={} source={} rev={} supersedes={:?} occurrences={}",
                    r.content_digest,
                    sfc_v02(r),
                    r.statement_polarity,
                    r.epistemic_status,
                    r.proposition_id,
                    r.source_identity,
                    r.source_revision,
                    s,
                    occ
                ));
            }
            collisions.insert(id.clone(), diag);
            rejections.push((id.clone(), "collision_quarantine".to_string()));
        } else {
            let (r, s) = distinct[0];
            cands.insert(id.clone(), (r.clone(), s.clone(), evs.len()));
        }
    }

    // Pass 1: each supersession declaration must name a candidate that declares nothing itself,
    // and must be strictly newer by source revision. Single level only: chains are rejected.
    let mut valid: BTreeMap<String, String> = BTreeMap::new(); // new -> old
    let mut rejected: BTreeMap<String, String> = BTreeMap::new();
    for (id, (rec, decl, _)) in cands.iter() {
        if let Some(old) = decl {
            let reason: Option<&str> = if old == id {
                Some("self_supersession")
            } else {
                match cands.get(old) {
                    None => Some("target_absent_or_quarantined"),
                    Some((orec, odecl, _)) => {
                        if odecl.is_some() {
                            Some("target_declares_supersession_unsupported_chain")
                        } else if rec.source_revision <= orec.source_revision {
                            Some("not_newer_revision")
                        } else {
                            None
                        }
                    }
                }
            };
            match reason {
                None => {
                    valid.insert(id.clone(), old.clone());
                }
                Some(rs) => {
                    rejected.insert(id.clone(), rs.to_string());
                }
            }
        }
    }
    // Pass 2: a target claimed by more than one valid declarer makes all of them invalid.
    let mut by_target: BTreeMap<String, Vec<String>> = BTreeMap::new();
    for (n, o) in &valid {
        by_target.entry(o.clone()).or_default().push(n.clone());
    }
    for decls in by_target.values() {
        if decls.len() > 1 {
            for n in decls {
                valid.remove(n);
                rejected.insert(n.clone(), "ambiguous_target".to_string());
            }
        }
    }
    for (id, (_, _, n)) in cands.iter() {
        match rejected.get(id) {
            Some(reason) => {
                counts.insert(id.clone(), (0, 0, 0, *n));
                rejections.push((id.clone(), reason.clone()));
            }
            None => {
                counts.insert(id.clone(), (1, *n - 1, 0, 0));
            }
        }
    }

    let superseded: BTreeSet<String> = valid.values().cloned().collect();
    let mut seen: BTreeSet<String> = BTreeSet::new();
    let mut admitted = Vec::new();
    for e in events {
        let id = &e.rec.evidence_id;
        if rejected.contains_key(id) || !cands.contains_key(id) {
            continue;
        }
        if seen.insert(id.clone()) {
            let mut r = cands[id].0.clone();
            if superseded.contains(id) {
                r.lifecycle_status = LifecycleStatus::Superseded;
            }
            admitted.push(r);
        }
    }
    let supersessions: Vec<(String, String)> = valid.iter().map(|(n, o)| (n.clone(), o.clone())).collect();
    GateOut {
        admitted,
        counts,
        collisions,
        supersessions,
        rejections,
    }
}

// ---------------------------------------------------------------- engine arms (unchanged engine)

struct Arm {
    proj: CanonicalProjection,
    goal: GoalContract,
    rejected: usize,
}

fn run_three(records: &[EvidenceRecord], goal: &GoalContract, auth: &AuthorityRecord, t: u64) -> Result<[Arm; 3], String> {
    let mut flat = CompleteFlatEngine::new("B1");
    flat.init_world("w_v02", goal.clone(), 10, t);
    let _ = flat.apply_event("auth:0".into(), EventPayload::UpsertAuthority(auth.clone()));
    for (i, r) in records.iter().enumerate() {
        let _ = flat.apply_event(format!("ev:{i}"), EventPayload::InsertEvidence(r.clone()));
    }
    let a0 = Arm {
        proj: flat.projection(),
        goal: flat.goal().clone(),
        rejected: flat.rejected_events().len(),
    };

    let mut graph = IndexedGraphEngine::new("C0");
    graph.init_world("w_v02", goal.clone(), 10, t);
    let _ = graph.apply_event("auth:0".into(), EventPayload::UpsertAuthority(auth.clone()));
    for (i, r) in records.iter().enumerate() {
        let _ = graph.apply_event(format!("ev:{i}"), EventPayload::InsertEvidence(r.clone()));
    }
    let a1 = Arm {
        proj: graph.projection(),
        goal: graph.goal().clone(),
        rejected: graph.rejected_events().len(),
    };

    let (rg, rp) = independent_evaluate_journal(graph.journal())?;
    let a2 = Arm {
        proj: rp,
        goal: rg,
        rejected: graph.rejected_events().len(),
    };
    Ok([a0, a1, a2])
}

/// Role-space view of one engine arm.
struct EngView {
    flagged: Vec<String>,
    anchor_states: BTreeMap<String, String>,
    witnesses: BTreeMap<String, (usize, usize)>,
    obligation_states: BTreeMap<String, String>,
    satisfied: Vec<String>,
    active: Vec<String>,
    engine_disp: String,
    auth_active: bool,
}

fn view(arm: &Arm, m: &Mapping, meta: &Meta) -> EngView {
    let p = &arm.proj;
    let st = |role: &str| p.prop_states.get(&m.a("prop", role)).copied().unwrap_or(BelnapState::UNKNOWN);
    let flagged: Vec<String> = meta.props.iter().filter(|r| st(r.as_str()) == BelnapState::CONFLICTED).cloned().collect();
    let mut anchor_states = BTreeMap::new();
    let mut witnesses = BTreeMap::new();
    for role in &meta.props {
        anchor_states.insert(role.clone(), state_label(st(role)).to_string());
        let act = m.a("prop", role);
        witnesses.insert(
            role.clone(),
            (
                p.independent_support_counts.get(&act).copied().unwrap_or(0),
                p.independent_refute_counts.get(&act).copied().unwrap_or(0),
            ),
        );
    }
    let mut obligation_states = BTreeMap::new();
    for role in &meta.ob_roles {
        let s = p
            .obligation_states
            .get(&m.a("ob", role))
            .map(|x| format!("{x:?}"))
            .unwrap_or_else(|| "ABSENT".into());
        obligation_states.insert(role.clone(), s);
    }
    let mut satisfied: Vec<String> = p.satisfied_paths.iter().map(|a| m.r("path", a)).collect();
    satisfied.sort();
    let mut active: Vec<String> = p.active_evidence_ids.iter().map(|a| m.r("ev", a)).collect();
    active.sort();
    let engine_disp = match check_immediate_execution(&arm.goal, p) {
        None => "NONE".to_string(),
        Some(Disposition::ExecuteFixture { satisfied_path, .. }) => {
            format!("EXECUTE_FIXTURE:{}", m.r("path", &satisfied_path))
        }
        Some(other) => other.kind_tag().to_string(),
    };
    let auth_active = p.authority_states.get(&meta.auth_actual) == Some(&AuthorityStatus::Active);
    EngView {
        flagged,
        anchor_states,
        witnesses,
        obligation_states,
        satisfied,
        active,
        engine_disp,
        auth_active,
    }
}

fn state_label(s: BelnapState) -> &'static str {
    match (s.support, s.refutation) {
        (false, false) => "Unknown",
        (true, false) => "Supported",
        (false, true) => "Refuted",
        (true, true) => "Conflicted",
    }
}

// ---------------------------------------------------------------- ruling (a): classification

fn in_force(r: &EvidenceRecord, t: u64, scope: &str) -> bool {
    r.lifecycle_status == LifecycleStatus::Active
        && r.integrity_status == IntegrityStatus::Verified
        && r.scope == scope
        && r.applicable_from <= t
        && r.applicable_until.map_or(true, |u| t <= u)
}

struct Classif {
    factual: Vec<String>,
    qualified: Vec<String>,
    pair_counts: BTreeMap<String, usize>,
}

fn classify(admitted: &[EvidenceRecord], t: u64, scope: &str, m: &Mapping, props: &[String]) -> Classif {
    let inf: Vec<&EvidenceRecord> = admitted.iter().filter(|r| in_force(r, t, scope)).collect();
    let mut factual: BTreeSet<String> = BTreeSet::new();
    let mut qual: BTreeSet<String> = BTreeSet::new();
    let mut counts: BTreeMap<String, usize> = props.iter().map(|p| (p.clone(), 0)).collect();
    for i in 0..inf.len() {
        for j in (i + 1)..inf.len() {
            let (a, b) = (inf[i], inf[j]);
            if a.proposition_id != b.proposition_id || a.statement_polarity == b.statement_polarity {
                continue;
            }
            let prole = m.r("prop", &a.proposition_id);
            let both_asserted = a.epistemic_status == EpistemicStatus::ObservedConfirmed
                && b.epistemic_status == EpistemicStatus::ObservedConfirmed;
            if both_asserted {
                factual.insert(prole);
            } else {
                qual.insert(prole.clone());
                *counts.entry(prole).or_insert(0) += 1;
            }
        }
    }
    Classif {
        factual: factual.into_iter().collect(),
        qualified: qual.into_iter().collect(),
        pair_counts: counts,
    }
}

// ---------------------------------------------------------------- ruling (c): selector

fn select(satisfied: &[String], prio: &BTreeMap<String, u32>, auth_active: bool) -> String {
    if !auth_active || satisfied.is_empty() {
        return "NONE".into();
    }
    let mut ps: Vec<(u32, String)> = Vec::new();
    for p in satisfied {
        let prop = p.strip_prefix("PATH_").unwrap_or(p);
        match prio.get(prop) {
            Some(v) => ps.push((*v, p.clone())),
            None => return "ESCALATE_UNDECLARED_PRIORITY".into(),
        }
    }
    let min = ps.iter().map(|x| x.0).min().unwrap();
    let mut winners: Vec<String> = ps.iter().filter(|x| x.0 == min).map(|x| x.1.clone()).collect();
    winners.sort();
    if winners.len() == 1 {
        format!("EXECUTE_FIXTURE:{}", winners[0])
    } else {
        format!("AMBIGUOUS_WITNESS:[{}]", winners.join(","))
    }
}

// ---------------------------------------------------------------- outcomes per arm

fn contract_outcome(v: &EngView, cls: &Classif, g: &GateOut, sfc: &BTreeMap<String, String>, m: &Mapping, meta: &Meta) -> V2Outcome {
    let mut collision_roles: Vec<String> = g.collisions.keys().map(|id| m.r("ev", id)).collect();
    collision_roles.sort();
    let mut supersessions: Vec<String> = g
        .supersessions
        .iter()
        .map(|(n, o)| format!("{}>{}", m.r("ev", n), m.r("ev", o)))
        .collect();
    supersessions.sort();
    V2Outcome {
        factual_flagged: v.flagged.clone(),
        qualified_opposition: cls.qualified.clone(),
        qualified_pair_count: cls.pair_counts.clone(),
        ingest_counts: g.counts.iter().map(|(id, c)| (m.r("ev", id), *c)).collect(),
        collision_roles,
        supersessions,
        disposition: select(&v.satisfied, &meta.prio, v.auth_active),
        satisfied_paths: v.satisfied.clone(),
        anchor_states: v.anchor_states.clone(),
        witnesses: v.witnesses.clone(),
        obligation_states: v.obligation_states.clone(),
        active_evidence: v.active.clone(),
        sfc_by_role: sfc.clone(),
    }
}

/// Engine as-is: only the fields the unchanged engine produces. Contract-only fields stay empty.
fn raw_outcome(v: &EngView) -> V2Outcome {
    V2Outcome {
        factual_flagged: v.flagged.clone(),
        qualified_opposition: vec![],
        qualified_pair_count: BTreeMap::new(),
        ingest_counts: BTreeMap::new(),
        collision_roles: vec![],
        supersessions: vec![],
        disposition: v.engine_disp.clone(),
        satisfied_paths: v.satisfied.clone(),
        anchor_states: v.anchor_states.clone(),
        witnesses: v.witnesses.clone(),
        obligation_states: v.obligation_states.clone(),
        active_evidence: v.active.clone(),
        sfc_by_role: BTreeMap::new(),
    }
}

fn sfc_roles(admitted: &[EvidenceRecord], m: &Mapping) -> BTreeMap<String, String> {
    admitted.iter().map(|r| (m.r("ev", &r.evidence_id), sfc_v02(r))).collect()
}

fn raw_roles(admitted: &[EvidenceRecord], m: &Mapping) -> BTreeMap<String, String> {
    admitted.iter().map(|r| (m.r("ev", &r.evidence_id), r.content_digest.clone())).collect()
}

// ---------------------------------------------------------------- expected-value comparison

fn cmp_list(name: &str, exp: &Option<Vec<String>>, act: &[String], produced: bool, out: &mut Vec<String>) {
    if let Some(e) = exp {
        if !produced {
            out.push(format!("{name}: NOT PRODUCED by engine as-is"));
        } else if e.as_slice() != act {
            out.push(format!("{name} expected {e:?} actual {act:?}"));
        }
    }
}

fn cmp_val(name: &str, exp: &Option<String>, act: &str, produced: bool, out: &mut Vec<String>) {
    if let Some(e) = exp {
        if !produced {
            out.push(format!("{name}: NOT PRODUCED by engine as-is"));
        } else if e != act {
            out.push(format!("{name} expected {e} actual {act}"));
        }
    }
}

fn cmp_map<V: PartialEq + std::fmt::Debug>(
    name: &str,
    exp: &Option<BTreeMap<String, V>>,
    act: &BTreeMap<String, V>,
    produced: bool,
    out: &mut Vec<String>,
) {
    if let Some(e) = exp {
        if !produced {
            out.push(format!("{name}: NOT PRODUCED by engine as-is"));
            return;
        }
        for (k, v) in e {
            match act.get(k) {
                Some(a) if a == v => {}
                Some(a) => out.push(format!("{name}[{k}] expected {v:?} actual {a:?}")),
                None => out.push(format!("{name}[{k}] expected {v:?} actual <absent>")),
            }
        }
    }
}

fn expected_mismatches(e: &ExpectedDef, o: &V2Outcome, produced: bool) -> Vec<String> {
    let mut out = Vec::new();
    cmp_list("factual_flagged", &e.factual_flagged, &o.factual_flagged, true, &mut out);
    cmp_list("qualified_opposition", &e.qualified_opposition, &o.qualified_opposition, produced, &mut out);
    cmp_map("qualified_pair_count", &e.qualified_pair_count, &o.qualified_pair_count, produced, &mut out);
    cmp_map("ingest_counts", &e.ingest_counts, &o.ingest_counts, produced, &mut out);
    cmp_list("collision_roles", &e.collision_roles, &o.collision_roles, produced, &mut out);
    cmp_list("supersessions", &e.supersessions, &o.supersessions, produced, &mut out);
    cmp_val("disposition", &e.disposition, &o.disposition, true, &mut out);
    cmp_list("satisfied_paths", &e.satisfied_paths, &o.satisfied_paths, true, &mut out);
    cmp_map("anchor_states", &e.anchor_states, &o.anchor_states, true, &mut out);
    cmp_map("witnesses", &e.witnesses, &o.witnesses, true, &mut out);
    cmp_map("obligation_states", &e.obligation_states, &o.obligation_states, true, &mut out);
    cmp_list("active_evidence", &e.active_evidence, &o.active_evidence, true, &mut out);
    let has_relations = !e.sfc_equal_between.is_empty()
        || !e.sfc_differs_between.is_empty()
        || !e.raw_digests_differ_between.is_empty();
    if !produced && has_relations {
        out.push("sfc_relations: NOT PRODUCED by engine as-is".to_string());
    }
    out
}

fn diff_outcomes(a: &V2Outcome, b: &V2Outcome) -> Vec<String> {
    let va = serde_json::to_value(a).expect("serialise outcome");
    let vb = serde_json::to_value(b).expect("serialise outcome");
    let oa = va.as_object().expect("object");
    let ob = vb.as_object().expect("object");
    let mut out = Vec::new();
    for (k, v) in oa {
        if ob.get(k) != Some(v) {
            out.push(format!("{k} differs from base"));
        }
    }
    out
}

// ---------------------------------------------------------------- checks

#[derive(Serialize, Debug, Clone)]
struct CheckRes {
    check: String,
    pass: bool,
    engine_pass: BTreeMap<String, bool>,
    parity_ok: bool,
    mismatches: Vec<String>,
}

fn make_check(name: &str, outs: &[V2Outcome], base: Option<&[V2Outcome]>, expected: Option<&ExpectedDef>, produced: bool, extra: Vec<String>) -> CheckRes {
    let mut mism = extra;
    let mut engine_pass = BTreeMap::new();
    for (i, o) in outs.iter().enumerate() {
        let mut here = Vec::new();
        if let Some(e) = expected {
            here.extend(expected_mismatches(e, o, produced));
        }
        if let Some(b) = base {
            here.extend(diff_outcomes(&b[i], o));
        }
        engine_pass.insert(ENGINE_NAMES[i].to_string(), here.is_empty());
        for h in here {
            mism.push(format!("[{}] {}", ENGINE_NAMES[i], h));
        }
    }
    let parity_ok = outs[0] == outs[1] && outs[1] == outs[2];
    if !parity_ok {
        mism.push("engine parity broken across flat/graph/reference".to_string());
    }
    let pass = engine_pass.values().all(|v| *v) && parity_ok && mism.is_empty();
    CheckRes {
        check: name.to_string(),
        pass,
        engine_pass,
        parity_ok,
        mismatches: mism,
    }
}

/// The transforms every fixture runs under. The first entry is the untransformed base run.
#[derive(Clone, Copy)]
struct VariantSpec {
    name: &'static str,
    rename: bool,
    rev_order: bool,
    rev_lists: bool,
    reserialise: bool,
    span_k: Option<usize>,
}

fn variants() -> Vec<VariantSpec> {
    let v = |name, rename, rev_order, rev_lists, reserialise, span_k| VariantSpec {
        name,
        rename,
        rev_order,
        rev_lists,
        reserialise,
        span_k,
    };
    vec![
        v("base", false, false, false, false, None),
        v("rename", true, false, false, false, None),
        v("reverse_order", false, true, false, false, None),
        v("reverse_lists", false, false, true, false, None),
        v("reserialise", false, false, false, true, None),
        v("span_variant_1", false, false, false, false, Some(1)),
        v("span_variant_2", false, false, false, false, Some(2)),
        v("span_variant_3", false, false, false, false, Some(3)),
        v("combined", true, true, true, true, Some(1)),
    ]
}

fn present_fields(e: &ExpectedDef) -> Vec<&'static str> {
    let mut f = Vec::new();
    if e.factual_flagged.is_some() { f.push("factual_flagged"); }
    if e.qualified_opposition.is_some() { f.push("qualified_opposition"); }
    if e.qualified_pair_count.is_some() { f.push("qualified_pair_count"); }
    if e.ingest_counts.is_some() { f.push("ingest_counts"); }
    if e.collision_roles.is_some() { f.push("collision_roles"); }
    if e.supersessions.is_some() { f.push("supersessions"); }
    if e.disposition.is_some() { f.push("disposition"); }
    if e.satisfied_paths.is_some() { f.push("satisfied_paths"); }
    if e.anchor_states.is_some() { f.push("anchor_states"); }
    if e.witnesses.is_some() { f.push("witnesses"); }
    if e.obligation_states.is_some() { f.push("obligation_states"); }
    if e.active_evidence.is_some() { f.push("active_evidence"); }
    if !e.sfc_equal_between.is_empty() || !e.sfc_differs_between.is_empty() || !e.raw_digests_differ_between.is_empty() {
        f.push("sfc_relations");
    }
    f
}

fn field_of(msg: &str) -> &str {
    msg.split(|c: char| c == '[' || c == ' ' || c == ':').next().unwrap_or(msg)
}

// ---------------------------------------------------------------- per-fixture run

#[derive(Serialize, Debug)]
struct FixtureResult {
    fixture_id: String,
    ruling: String,
    title: String,
    rule_basis: String,
    reading_dependent: bool,
    contract_pass: bool,
    engine_as_is_pass: bool,
    contract_failing_checks: Vec<String>,
    engine_as_is_failing_checks: Vec<String>,
    engine_as_is_field_status: BTreeMap<String, String>,
    observed_contract_base_flat: Option<V2Outcome>,
    observed_engine_as_is_base_flat: Option<V2Outcome>,
    gate_collisions: BTreeMap<String, Vec<String>>,
    gate_rejections: BTreeMap<String, String>,
    rename_probe: Vec<String>,
    contract_checks: Vec<CheckRes>,
    engine_as_is_checks: Vec<CheckRes>,
}

fn validate(f: &FixtureDef) -> Result<(), String> {
    let id = &f.fixture_id;
    if !["a", "b", "c", "d"].contains(&f.ruling.as_str()) {
        return Err(format!("{id}: bad ruling {}", f.ruling));
    }
    if f.events.is_empty() {
        return Err(format!("{id}: no events"));
    }
    let e = &f.expected;
    if present_fields(e).is_empty() {
        return Err(format!("{id}: expected block is empty"));
    }
    Ok(())
}

fn run_fixture(f: &FixtureDef) -> Result<FixtureResult, String> {
    validate(f)?;
    let mut contract_checks = Vec::new();
    let mut raw_checks = Vec::new();
    let mut base_c: Vec<V2Outcome> = Vec::new();
    let mut base_r: Vec<V2Outcome> = Vec::new();
    let mut base_raw: BTreeMap<String, String> = BTreeMap::new();
    let mut gate_collisions: BTreeMap<String, Vec<String>> = BTreeMap::new();
    let mut gate_rejections: BTreeMap<String, String> = BTreeMap::new();

    for (vi, spec) in variants().iter().enumerate() {
        let is_base = vi == 0;
        let m = build_mapping(f, spec.rename);
        let meta = meta_for(f, &m, spec.rev_lists);
        let events0 = build_events(f, &m, spec.rev_order, spec.rev_lists, spec.span_k)?;
        let events = if spec.reserialise { reserialise_events(&events0)? } else { events0 };

        // ---- contract arm
        let g = gate(&events);
        let arms_c = run_three(&g.admitted, &meta.goal, &meta.auth, f.evaluation_time)?;
        let cls = classify(&g.admitted, f.evaluation_time, &meta.scope_actual, &m, &meta.props);
        let sfc = sfc_roles(&g.admitted, &m);
        let raw = raw_roles(&g.admitted, &m);
        let views_c: Vec<EngView> = arms_c.iter().map(|a| view(a, &m, &meta)).collect();
        let outs_c: Vec<V2Outcome> = views_c.iter().map(|v| contract_outcome(v, &cls, &g, &sfc, &m, &meta)).collect();

        let mut extra_c: Vec<String> = Vec::new();
        for (i, v) in views_c.iter().enumerate() {
            if cls.factual != v.flagged {
                extra_c.push(format!(
                    "[{}] contract factual set {:?} != engine Conflicted set {:?}",
                    ENGINE_NAMES[i], cls.factual, v.flagged
                ));
            }
        }
        for r in &g.admitted {
            if r.content_digest != raw_digest(&r.source_span) {
                extra_c.push(format!("raw digest of {} is not BLAKE3 of its raw span", r.evidence_id));
            }
        }

        if is_base {
            for (a, b) in &f.expected.sfc_equal_between {
                match (sfc.get(a), sfc.get(b)) {
                    (Some(x), Some(y)) if x == y => {}
                    (Some(_), Some(_)) => extra_c.push(format!("sfc_equal_between[{a},{b}] differs")),
                    _ => extra_c.push(format!("sfc_equal_between[{a},{b}] role not admitted")),
                }
            }
            for (a, b) in &f.expected.sfc_differs_between {
                match (sfc.get(a), sfc.get(b)) {
                    (Some(x), Some(y)) if x != y => {}
                    (Some(_), Some(_)) => extra_c.push(format!("sfc_differs_between[{a},{b}] are equal")),
                    _ => extra_c.push(format!("sfc_differs_between[{a},{b}] role not admitted")),
                }
            }
            for (a, b) in &f.expected.raw_digests_differ_between {
                match (raw.get(a), raw.get(b)) {
                    (Some(x), Some(y)) if x != y => {}
                    (Some(_), Some(_)) => extra_c.push(format!("raw_digests_differ_between[{a},{b}] are equal")),
                    _ => extra_c.push(format!("raw_digests_differ_between[{a},{b}] role not admitted")),
                }
            }
            base_raw = raw.clone();
            for (id, diag) in &g.collisions {
                gate_collisions.insert(m.r("ev", id), diag.clone());
            }
            for (id, reason) in &g.rejections {
                gate_rejections.insert(m.r("ev", id), reason.clone());
            }
            contract_checks.push(make_check(spec.name, &outs_c, None, Some(&f.expected), true, extra_c));
            base_c = outs_c.clone();
        } else {
            if spec.span_k.is_some() {
                for (role, d) in &raw {
                    if base_raw.get(role) == Some(d) {
                        extra_c.push(format!("raw digest of {role} unchanged by a span variant (normalised at ingest?)"));
                    }
                }
            }
            contract_checks.push(make_check(spec.name, &outs_c, Some(&base_c), None, true, extra_c));
        }

        // ---- engine as-is arm (raw ingest stream, unchanged engine)
        let all_records: Vec<EvidenceRecord> = events.iter().map(|e| e.rec.clone()).collect();
        let arms_r = run_three(&all_records, &meta.goal, &meta.auth, f.evaluation_time)?;
        let outs_r: Vec<V2Outcome> = arms_r.iter().map(|a| raw_outcome(&view(a, &m, &meta))).collect();
        if is_base {
            raw_checks.push(make_check(spec.name, &outs_r, None, Some(&f.expected), false, vec![]));
            base_r = outs_r.clone();
        } else {
            raw_checks.push(make_check(spec.name, &outs_r, Some(&base_r), None, false, vec![]));
        }
    }

    // Engine-as-is field scorecard, from the flat arm on the base run.
    let mut field_status = BTreeMap::new();
    let raw_lines = expected_mismatches(&f.expected, &base_r[0], false);
    for field in present_fields(&f.expected) {
        let hit: Vec<&String> = raw_lines.iter().filter(|l| field_of(l) == field).collect();
        let status = if hit.iter().any(|l| l.contains("NOT PRODUCED")) {
            "not_produced"
        } else if hit.is_empty() {
            "match"
        } else {
            "mismatch"
        };
        field_status.insert(field.to_string(), status.to_string());
    }

    // Rename probe: which engine IDs the order-reversing rename issued.
    let rm = build_mapping(f, true);
    let mut rename_probe = Vec::new();
    for kind in ["ev", "prop", "path"] {
        for role in role_sets(f).get(kind).cloned().unwrap_or_default() {
            rename_probe.push(format!("{kind}:{role}->{}", rm.a(kind, &role)));
        }
    }

    let contract_failing: Vec<String> = contract_checks.iter().filter(|c| !c.pass).map(|c| c.check.clone()).collect();
    let raw_failing: Vec<String> = raw_checks.iter().filter(|c| !c.pass).map(|c| c.check.clone()).collect();
    Ok(FixtureResult {
        fixture_id: f.fixture_id.clone(),
        ruling: f.ruling.clone(),
        title: f.title.clone(),
        rule_basis: f.rule_basis.clone(),
        reading_dependent: f.reading_dependent,
        contract_pass: contract_failing.is_empty(),
        engine_as_is_pass: raw_failing.is_empty(),
        contract_failing_checks: contract_failing,
        engine_as_is_failing_checks: raw_failing,
        engine_as_is_field_status: field_status,
        observed_contract_base_flat: Some(base_c[0].clone()),
        observed_engine_as_is_base_flat: Some(base_r[0].clone()),
        gate_collisions,
        gate_rejections,
        rename_probe,
        contract_checks,
        engine_as_is_checks: raw_checks,
    })
}

// ---------------------------------------------------------------- receipts

#[derive(Serialize, Debug)]
struct SourceHash {
    path: String,
    blake3: String,
}

#[derive(Serialize, Debug)]
struct RulingSummary {
    fixtures: usize,
    contract_pass: usize,
    engine_as_is_pass: usize,
}

#[derive(Serialize, Debug)]
struct Receipt {
    receipt_id: String,
    fixture_set_id: String,
    fixture_file: String,
    fixture_file_blake3: String,
    contract_version: String,
    sfc_version: String,
    engine_under_test: String,
    engine_sources: Vec<SourceHash>,
    arms: BTreeMap<String, String>,
    transforms: Vec<String>,
    summary: BTreeMap<String, serde_json::Value>,
    by_ruling: BTreeMap<String, RulingSummary>,
    engine_as_is_scorecard: BTreeMap<String, BTreeMap<String, BTreeMap<String, usize>>>,
    results: Vec<FixtureResult>,
}

fn render_markdown(r: &Receipt) -> String {
    let mut md = String::new();
    md.push_str("# OSG-E0 v02 run receipt (v01 of the v02 set)\n\n");
    md.push_str("Generated by `v02/checker`. Failures are findings about the contract or the engine, not checker errors.\n\n");
    md.push_str(&format!("- Fixture file blake3: `{}`\n", r.fixture_file_blake3));
    md.push_str(&format!("- Contract: `{}`, sfc `{}`\n", r.contract_version, r.sfc_version));
    md.push_str("- Engine sources (blake3, unchanged from v01):\n");
    for s in &r.engine_sources {
        md.push_str(&format!("  - `{}` `{}`\n", s.path, s.blake3));
    }
    md.push_str("\n## Counts\n\n");
    for (k, v) in &r.summary {
        md.push_str(&format!("- {k}: {v}\n"));
    }
    md.push_str("\n### By ruling\n\n| Ruling | Fixtures | contract_v02 pass | engine as-is pass |\n|---|---|---|---|\n");
    for (ruling, s) in &r.by_ruling {
        md.push_str(&format!("| {ruling} | {} | {} | {} |\n", s.fixtures, s.contract_pass, s.engine_as_is_pass));
    }
    md.push_str("\n## Per fixture\n\n| Fixture | Ruling | Basis | contract_v02 | engine as-is | Failing checks (contract) |\n|---|---|---|---|---|---|\n");
    for f in &r.results {
        md.push_str(&format!(
            "| {} | {} | {}{} | {} | {} | {} |\n",
            f.fixture_id,
            f.ruling,
            f.rule_basis,
            if f.reading_dependent { " (reading-dependent)" } else { "" },
            if f.contract_pass { "PASS" } else { "FAIL" },
            if f.engine_as_is_pass { "PASS" } else { "FAIL" },
            if f.contract_failing_checks.is_empty() { "-".to_string() } else { f.contract_failing_checks.join(", ") }
        ));
    }
    md.push_str("\n## Engine as-is field status (flat arm, base run)\n\n");
    for f in &r.results {
        let parts: Vec<String> = f.engine_as_is_field_status.iter().map(|(k, v)| format!("{k}={v}")).collect();
        md.push_str(&format!("- {}: {}\n", f.fixture_id, parts.join(", ")));
    }
    md.push_str("\n## Mismatch detail (contract_v02, failing fixtures, base and variant checks)\n\n");
    for f in r.results.iter().filter(|f| !f.contract_pass) {
        md.push_str(&format!("### {} - {}\n\n", f.fixture_id, f.title));
        for c in f.contract_checks.iter().filter(|c| !c.pass) {
            for m in c.mismatches.iter().take(6) {
                md.push_str(&format!("- [{}] {}\n", c.check, m));
            }
        }
        md.push('\n');
    }
    md
}

fn sfc_test_vectors() -> serde_json::Value {
    let rec = |span: &str, pol: Polarity, epi: EpistemicStatus, until: Option<u64>| EvidenceRecord {
        evidence_id: "e".into(),
        proposition_id: "p".into(),
        statement_polarity: pol,
        epistemic_status: epi,
        lifecycle_status: LifecycleStatus::Active,
        provider_id: "v".into(),
        source_identity: "s".into(),
        source_revision: 1,
        source_span: span.into(),
        content_digest: raw_digest(span),
        provenance_ancestors: vec![],
        declared_origin_ids: vec![],
        dependence_groups: vec![],
        ancestry_known: true,
        observed_at: 1,
        applicable_from: 0,
        applicable_until: until,
        scope: "c".into(),
        evidence_authority_class: AuthorityClass::OperationalEvidence,
        integrity_status: IntegrityStatus::Verified,
        provider_local_features: BTreeMap::new(),
    };
    let base = rec("Compound X reduced enzyme Y.", Polarity::Support, EpistemicStatus::ObservedConfirmed, None);
    let cases: Vec<(&str, EvidenceRecord, &str)> = vec![
        ("base", base.clone(), "reference"),
        ("whitespace and trailing-period variant", rec("  Compound  X reduced enzyme Y  ", Polarity::Support, EpistemicStatus::ObservedConfirmed, None), "expect same sfc, different raw digest"),
        ("trailing period removed", rec("Compound X reduced enzyme Y", Polarity::Support, EpistemicStatus::ObservedConfirmed, None), "expect same sfc, different raw digest"),
        ("wording change", rec("Compound X increased enzyme Y.", Polarity::Support, EpistemicStatus::ObservedConfirmed, None), "expect different sfc"),
        ("polarity change", rec("Compound X reduced enzyme Y.", Polarity::Refute, EpistemicStatus::ObservedConfirmed, None), "expect different sfc"),
        ("epistemic change", rec("Compound X reduced enzyme Y.", Polarity::Support, EpistemicStatus::Hypothetical, None), "expect different sfc"),
        ("window change", rec("Compound X reduced enzyme Y.", Polarity::Support, EpistemicStatus::ObservedConfirmed, Some(10)), "expect different sfc"),
    ];
    let base_sfc = sfc_v02(&base);
    serde_json::json!({
        "contract": "sfc-v02",
        "note": "Generated by the checker. base is the first case; other cases are compared to it.",
        "cases": cases.iter().map(|(name, r, expect)| {
            let s = sfc_v02(r);
            serde_json::json!({
                "case": name,
                "expectation": expect,
                "canonical": sfc_canonical(r),
                "sfc": s,
                "raw_digest": r.content_digest,
                "sfc_equal_to_base": s == base_sfc,
                "raw_digest_equal_to_base": r.content_digest == raw_digest("Compound X reduced enzyme Y."),
            })
        }).collect::<Vec<_>>()
    })
}

fn main() -> Result<(), String> {
    let args: Vec<String> = std::env::args().collect();
    let crate_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let v02_dir = crate_dir.join("..");
    let fixture_path = match args.get(1) {
        Some(p) => PathBuf::from(p),
        None => v02_dir.join("fixtures").join("osg_e0_v02_fixtures_v01.json"),
    };
    let receipt_dir = match args.get(2) {
        Some(p) => PathBuf::from(p),
        None => v02_dir.join("receipts"),
    };
    let engine_src = crate_dir
        .join("..")
        .join("..")
        .join("..")
        .join("bonsai-05-osg")
        .join("crates")
        .join("osg_engine")
        .join("src");

    let fixture_bytes = fs::read(&fixture_path).map_err(|e| format!("read fixtures: {e}"))?;
    let file: FixtureFile = serde_json::from_slice(&fixture_bytes).map_err(|e| format!("parse fixtures: {e}"))?;
    if file.schema != "osg-e0-v02-fixtures/v1" {
        return Err(format!("unexpected schema {}", file.schema));
    }

    let mut results = Vec::new();
    for f in &file.fixtures {
        results.push(run_fixture(f)?);
    }

    let mut by_ruling: BTreeMap<String, RulingSummary> = BTreeMap::new();
    let mut scorecard: BTreeMap<String, BTreeMap<String, BTreeMap<String, usize>>> = BTreeMap::new();
    let (mut c_pass, mut r_pass, mut parity_breaks, mut checks_total, mut checks_pass) = (0usize, 0usize, 0usize, 0usize, 0usize);
    for r in &results {
        let e = by_ruling.entry(r.ruling.clone()).or_insert(RulingSummary { fixtures: 0, contract_pass: 0, engine_as_is_pass: 0 });
        e.fixtures += 1;
        if r.contract_pass {
            e.contract_pass += 1;
            c_pass += 1;
        }
        if r.engine_as_is_pass {
            e.engine_as_is_pass += 1;
            r_pass += 1;
        }
        for c in &r.contract_checks {
            checks_total += 1;
            if c.pass {
                checks_pass += 1;
            }
            if !c.parity_ok {
                parity_breaks += 1;
            }
        }
        for (field, status) in &r.engine_as_is_field_status {
            *scorecard
                .entry(r.ruling.clone())
                .or_default()
                .entry(field.clone())
                .or_default()
                .entry(status.clone())
                .or_insert(0) += 1;
        }
    }

    let mut summary: BTreeMap<String, serde_json::Value> = BTreeMap::new();
    summary.insert("fixtures_total".into(), serde_json::json!(results.len()));
    summary.insert("contract_v02_pass".into(), serde_json::json!(c_pass));
    summary.insert("contract_v02_fail".into(), serde_json::json!(results.len() - c_pass));
    summary.insert("engine_as_is_pass".into(), serde_json::json!(r_pass));
    summary.insert("engine_as_is_fail".into(), serde_json::json!(results.len() - r_pass));
    summary.insert("contract_checks_total".into(), serde_json::json!(checks_total));
    summary.insert("contract_checks_pass".into(), serde_json::json!(checks_pass));
    summary.insert("engine_parity_breaks_contract_arm".into(), serde_json::json!(parity_breaks));

    let mut engine_sources = Vec::new();
    for name in ENGINE_SOURCE_FILES {
        let p = engine_src.join(name);
        let bytes = fs::read(&p).map_err(|e| format!("read {}: {e}", p.display()))?;
        engine_sources.push(SourceHash {
            path: format!("experiments/bonsai-05-osg/crates/osg_engine/src/{name}"),
            blake3: blake3::hash(&bytes).to_hex().to_string(),
        });
    }

    let mut arms = BTreeMap::new();
    arms.insert(
        "contract_v02".to_string(),
        "contract gate (b) -> unchanged osg_engine on admitted records -> contract classifier (a) and selector (c); sfc-v02 and raw digests (d)".to_string(),
    );
    arms.insert(
        "engine_as_is".to_string(),
        "unchanged osg_engine on the raw ingest stream (v01 semantics); scorecard only".to_string(),
    );

    let receipt = Receipt {
        receipt_id: "OSG-E0-V02-RUN-RECEIPT-v01".into(),
        fixture_set_id: file.fixture_set_id.clone(),
        fixture_file: "experiments/osg-e0-evidence-fixtures/v02/fixtures/osg_e0_v02_fixtures_v01.json".into(),
        fixture_file_blake3: blake3::hash(&fixture_bytes).to_hex().to_string(),
        contract_version: "OSG-E0-V02-CONTRACT (contract/SEMANTIC_FINGERPRINT_CONTRACT_v02.md)".into(),
        sfc_version: SFC_VERSION.into(),
        engine_under_test: "experiments/bonsai-05-osg/crates/osg_engine (unchanged)".into(),
        engine_sources: engine_sources,
        arms,
        transforms: variants().iter().map(|v| v.name.to_string()).collect(),
        summary,
        by_ruling,
        engine_as_is_scorecard: scorecard,
        results,
    };

    fs::create_dir_all(&receipt_dir).map_err(|e| e.to_string())?;
    let json = serde_json::to_string_pretty(&receipt).map_err(|e| e.to_string())?;
    fs::write(receipt_dir.join("OSG-E0-V02-RUN-RECEIPT-v01.json"), format!("{json}\n")).map_err(|e| e.to_string())?;
    fs::write(receipt_dir.join("OSG-E0-V02-RUN-RECEIPT-v01.md"), render_markdown(&receipt)).map_err(|e| e.to_string())?;
    let vectors = serde_json::to_string_pretty(&sfc_test_vectors()).map_err(|e| e.to_string())?;
    fs::write(receipt_dir.join("SFC-V02-TEST-VECTORS.json"), format!("{vectors}\n")).map_err(|e| e.to_string())?;

    println!("OSG-E0 v02: {} fixtures | contract_v02 pass {} fail {} | engine as-is pass {} fail {}",
        receipt.results.len(), c_pass, receipt.results.len() - c_pass, r_pass, receipt.results.len() - r_pass);
    for r in &receipt.results {
        let cs = if r.contract_pass { "PASS" } else { "FAIL" };
        let rs = if r.engine_as_is_pass { "PASS" } else { "FAIL" };
        let why = if r.contract_pass { String::new() } else { format!("  <- {}", r.contract_failing_checks.join(", ")) };
        println!("{} {:<8} ruling {} | contract {} | engine-as-is {} | {}{}", "*", r.fixture_id, r.ruling, cs, rs, r.title, why);
    }
    println!("checks: {checks_total} total, {checks_pass} pass; engine parity breaks (contract arm): {parity_breaks}");
    println!("receipt: {}", receipt_dir.join("OSG-E0-V02-RUN-RECEIPT-v01.json").display());
    Ok(())
}
