//! OSG-E0 FINAL checker. Implements `contract/E0_FINAL_CONTRACT.md`: the v03r1 identity rules
//! (observed_at excluded from identity, kept in audit), plus collision review records and
//! dependency-aware escalation. It is a layer outside `osg_engine`, which is used read-only and is not modified.
//!
//! Decision arm: the unchanged engine on the ADMITTED records (after the v03 gate), plus an
//! explicit authority revocation when a `revoke_authority` transition is admitted.
//! Every fixture runs under every transform. Outcomes are compared in role space, and the
//! three engine arms (flat B1, graph C0, reference over the C0 journal) must agree.
//! Failures are findings about the contract or the engine, not checker errors.

use osg_engine::flat_engine::{check_immediate_execution, CompleteFlatEngine, OperationalEngine};
use osg_engine::graph_engine::IndexedGraphEngine;
use osg_engine::reference::independent_evaluate_journal;
use osg_engine::schema::*;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::PathBuf;

const ENGINE_SOURCE_FILES: [&str; 6] = ["schema.rs", "flat_engine.rs", "graph_engine.rs", "reference.rs", "adapters.rs", "lib.rs"];
const ENGINE_NAMES: [&str; 3] = ["flat_B1", "graph_C0", "reference_over_C0_journal"];
const SFC_VERSION: &str = "sfc-v02";
const RENDER_VERSION: &str = "RE-v03";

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
fn d_kind() -> String { "record".into() }
fn d_obs() -> u64 { 1 }

#[derive(Deserialize, Debug, Clone)]
struct FixtureFile {
    schema: String,
    fixture_set_id: String,
    fixtures: Vec<FixtureDef>,
}

#[derive(Deserialize, Debug, Clone)]
struct FixtureDef {
    fixture_id: String,
    group: String,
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
    /// Obligation paths the transition depends on (E0-FINAL §3).
    #[serde(default)]
    necessary_paths: Vec<String>,
    /// Actions previously justified by evidence IDs (E0-FINAL §3).
    #[serde(default)]
    prior_justifications: Vec<PriorJust>,
    events: Vec<EventDef>,
    expected: ExpectedDef,
}

#[derive(Deserialize, Debug, Clone)]
#[serde(deny_unknown_fields)]
struct PriorJust {
    path: String,
    evidence: Vec<String>,
}

/// One identity class inside a collision: its propositions, raw digests, observation times, occurrences.
#[derive(Clone, Debug)]
struct ClassInfo {
    props: BTreeSet<String>,
    raws: BTreeSet<String>,
    obs: BTreeSet<u64>,
    occ: usize,
}

/// `deny_unknown_fields`: a v02-style `supersedes` key on a record must fail to parse, not be silently dropped.
#[derive(Deserialize, Debug, Clone)]
#[serde(deny_unknown_fields)]
struct EventDef {
    #[serde(default = "d_kind")]
    kind: String,
    // record fields (kind == "record")
    #[serde(default)]
    ev: String,
    #[serde(default)]
    prop: String,
    #[serde(default)]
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
    /// Observation time. Excluded from identity by the owner ruling; kept in the audit.
    #[serde(default = "d_obs")]
    observed_at: u64,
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
    // transition fields (kind == "transition")
    #[serde(default)]
    op: Option<String>,
    #[serde(default)]
    target: Option<String>,
    #[serde(default)]
    by: Option<String>,
}

#[derive(Deserialize, Debug, Clone, Default)]
struct ExpectedDef {
    factual_flagged: Option<Vec<String>>,
    qualified_opposition: Option<Vec<String>>,
    qualified_pair_count: Option<BTreeMap<String, usize>>,
    ingest_counts: Option<BTreeMap<String, (usize, usize, usize, usize)>>,
    collision_roles: Option<Vec<String>>,
    rejections: Option<Vec<String>>,
    transitions_applied: Option<Vec<String>>,
    transitions_rejected: Option<Vec<String>>,
    disposition: Option<String>,
    satisfied_paths: Option<Vec<String>>,
    anchor_states: Option<BTreeMap<String, String>>,
    witnesses: Option<BTreeMap<String, (usize, usize)>>,
    obligation_states: Option<BTreeMap<String, String>>,
    active_evidence: Option<Vec<String>>,
    /// Base-run audit: distinct raw digests kept per evidence ID. Not part of the invariant outcome.
    audit_distinct_raw: Option<BTreeMap<String, usize>>,
    /// Base-run audit: distinct observed_at values kept per evidence ID. Not part of the invariant outcome.
    audit_distinct_observed_at: Option<BTreeMap<String, usize>>,
    /// Base-run audit: actual observation times per replay group, sorted. Not part of the invariant outcome.
    audit_observed_values: Option<BTreeMap<String, Vec<u64>>>,
    /// Base-run audit: actual observation times per identity class of each collision (order-free).
    collision_observed_values: Option<BTreeMap<String, Vec<Vec<u64>>>>,
    /// Review records (E0-FINAL §2-3), in the invariant outcome.
    collision_review: Option<Vec<String>>,
    #[serde(default)]
    sfc_equal_between: Vec<(String, String)>,
    #[serde(default)]
    sfc_differs_between: Vec<(String, String)>,
}

// ---------------------------------------------------------------- transitions and items

/// An explicit state-transition event (identity uses engine IDs; roles are mapped on output).
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
struct TransOut {
    op: String,
    target: Option<String>,
    by: Option<String>,
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
enum Item {
    Rec(EvidenceRecord),
    Tr(TransOut),
}

// ---------------------------------------------------------------- role-space outcome (invariant)

#[derive(Serialize, Debug, Clone, PartialEq, Eq)]
struct V3Outcome {
    factual_flagged: Vec<String>,
    qualified_opposition: Vec<String>,
    qualified_pair_count: BTreeMap<String, usize>,
    ingest_counts: BTreeMap<String, (usize, usize, usize, usize)>,
    collision_roles: Vec<String>,
    collision_review: Vec<String>,
    rejections: Vec<String>,
    transitions_applied: Vec<String>,
    transitions_rejected: Vec<String>,
    disposition: String,
    satisfied_paths: Vec<String>,
    anchor_states: BTreeMap<String, String>,
    witnesses: BTreeMap<String, (usize, usize)>,
    obligation_states: BTreeMap<String, String>,
    active_evidence: Vec<String>,
    sfc_by_role: BTreeMap<String, String>,
}

// ---------------------------------------------------------------- identifier mapping (as v02)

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

fn role_sets(f: &FixtureDef) -> BTreeMap<&'static str, BTreeSet<String>> {
    let mut sets: BTreeMap<&'static str, BTreeSet<String>> = KINDS.iter().map(|k| (*k, BTreeSet::new())).collect();
    sets.get_mut("scope").unwrap().insert(f.scope.clone());
    for e in &f.events {
        if e.kind == "transition" {
            for x in [&e.target, &e.by].into_iter().flatten() {
                sets.get_mut("ev").unwrap().insert(x.clone());
            }
            continue;
        }
        sets.get_mut("ev").unwrap().insert(e.ev.clone());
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

// ---------------------------------------------------------------- RE-v03 rendering (refinement 6)

/// RE-v03: collapse whitespace runs, trim, and strip exactly one terminal full stop (not part of `..`).
/// Nothing else is changed. No other punctuation is stripped.
fn render3(s: &str) -> String {
    let joined = s.split_whitespace().collect::<Vec<_>>().join(" ");
    if joined.len() >= 2 && joined.ends_with('.') && !joined.ends_with("..") {
        joined[..joined.len() - 1].trim_end().to_string()
    } else {
        joined
    }
}

/// Span variants used as transforms. Each is RE-v03-equivalent to its base span.
fn span_variant(base: &str, k: usize) -> Result<String, String> {
    let out = match k {
        1 => format!("  {}  ", base.replace(' ', "  ")),
        2 => format!("{} ", base.trim_end_matches('.')),
        3 => format!("{}\t", base.replacen(' ', "\n", 1).trim_end_matches('.')),
        _ => return Err(format!("no span variant {k}")),
    };
    if render3(&out) != render3(base) {
        return Err(format!("internal: span variant {k} is not RE-v03-equivalent to base"));
    }
    Ok(out)
}

// ---------------------------------------------------------------- identity (refinement 2)

/// Identity key of a record. Every identity-bearing field is included. Excluded: the raw span
/// (compared through RE-v03 rendering), content_digest (audit), and lifecycle (must be Active).
fn identity_key(r: &EvidenceRecord) -> String {
    let mut origins = r.declared_origin_ids.clone();
    origins.sort();
    let mut anc = r.provenance_ancestors.clone();
    anc.sort();
    let mut grp = r.dependence_groups.clone();
    grp.sort();
    // CONTROL ONLY. Default off, so the committed v03r1 identity excludes observed_at (owner ruling).
    // Setting OSG_E0_CONTROL_IDENTITY_WITH_OBSERVED_AT=1 restores the v03 identity, for before/after runs.
    let obs_part = if std::env::var("OSG_E0_CONTROL_IDENTITY_WITH_OBSERVED_AT").is_ok() {
        format!("|obs={}", r.observed_at)
    } else {
        String::new()
    };
    format!(
        "id3|render={}|prop={}|pol={:?}|epi={:?}|from={}|until={}|scope={}|src={}|rev={}|prov={}|origins={:?}|anc={:?}|groups={:?}|anc_known={}|class={:?}|integrity={:?}|features={:?}{}",
        render3(&r.source_span),
        r.proposition_id,
        r.statement_polarity,
        r.epistemic_status,
        r.applicable_from,
        r.applicable_until.map(|u| u.to_string()).unwrap_or_else(|| "none".into()),
        r.scope,
        r.source_identity,
        r.source_revision,
        r.provider_id,
        origins,
        anc,
        grp,
        r.ancestry_known,
        r.evidence_authority_class,
        r.integrity_status,
        r.provider_local_features,
        obs_part
    )
}

// ---------------------------------------------------------------- sfc-v02 (unchanged from v02, informational)

fn sfc_canonical(r: &EvidenceRecord) -> String {
    format!(
        "{SFC_VERSION}|span={}|pol={:?}|epi={:?}|from={}|until={}",
        render3_v02(&r.source_span),
        r.statement_polarity,
        r.epistemic_status,
        r.applicable_from,
        r.applicable_until.map(|u| u.to_string()).unwrap_or_else(|| "none".to_string())
    )
}

/// v02's N, reproduced exactly so sfc-v02 stays unchanged. Used only for the informational fingerprint.
fn render3_v02(s: &str) -> String {
    let joined = s.split_whitespace().collect::<Vec<_>>().join(" ");
    joined.strip_suffix('.').unwrap_or(&joined).trim_end().to_string()
}

fn sfc_v02(r: &EvidenceRecord) -> String {
    format!("{SFC_VERSION}:{}", blake3::hash(sfc_canonical(r).as_bytes()).to_hex())
}

fn raw_digest(span: &str) -> String {
    blake3::hash(span.as_bytes()).to_hex().to_string()
}

// ---------------------------------------------------------------- building items

struct Meta {
    props: Vec<String>,
    ob_roles: Vec<String>,
    scope_actual: String,
    auth_actual: String,
    goal: GoalContract,
    auth: AuthorityRecord,
    prio: BTreeMap<String, u32>,
    necessary: Vec<String>,
    prior: Vec<PriorJust>,
}

fn build_items(f: &FixtureDef, m: &Mapping, rev_order: bool, rev_lists: bool, span_k: Option<usize>) -> Result<Vec<Item>, String> {
    let mut defs: Vec<&EventDef> = f.events.iter().collect();
    if rev_order {
        defs.reverse();
    }
    let mut out = Vec::new();
    for e in defs {
        if e.kind == "transition" {
            out.push(Item::Tr(TransOut {
                op: e.op.clone().unwrap_or_default(),
                target: e.target.as_ref().map(|t| m.a("ev", t)),
                by: e.by.as_ref().map(|b| m.a("ev", b)),
            }));
            continue;
        }
        if e.kind != "record" {
            return Err(format!("{}: bad event kind {}", f.fixture_id, e.kind));
        }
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
        out.push(Item::Rec(EvidenceRecord {
            evidence_id: m.a("ev", &e.ev),
            proposition_id: m.a("prop", &e.prop),
            statement_polarity: parse_pol(&e.pol)?,
            epistemic_status: parse_epi(&e.epi)?,
            lifecycle_status: parse_lc(&e.lc)?,
            provider_id: m.a("prov", &e.provider),
            source_identity: m.a("src", &e.source),
            source_revision: e.rev,
            source_span: span.clone(),
            content_digest: raw_digest(&span),
            provenance_ancestors: anc,
            declared_origin_ids: org,
            dependence_groups: grp,
            ancestry_known: e.ancestry_known,
            observed_at: e.observed_at,
            applicable_from: e.from,
            applicable_until: e.until,
            scope,
            evidence_authority_class: parse_class(&e.class)?,
            integrity_status: parse_integrity(&e.integrity)?,
            provider_local_features: BTreeMap::new(),
        }));
    }
    Ok(out)
}

fn reserialise_items(items: &[Item]) -> Result<Vec<Item>, String> {
    let pretty = serde_json::to_string_pretty(items).map_err(|e| e.to_string())?;
    let back1: Vec<Item> = serde_json::from_str(&pretty).map_err(|e| e.to_string())?;
    let value = serde_json::to_value(items).map_err(|e| e.to_string())?;
    let compact = serde_json::to_string(&value).map_err(|e| e.to_string())?;
    let back2: Vec<Item> = serde_json::from_str(&compact).map_err(|e| e.to_string())?;
    if back1 != items || back2 != items {
        return Err("serde_roundtrip_mismatch on ingest items".into());
    }
    Ok(back2)
}

fn meta_for(f: &FixtureDef, m: &Mapping, rev_lists: bool) -> Meta {
    let props: Vec<String> = f
        .events
        .iter()
        .filter(|e| e.kind == "record")
        .map(|e| e.prop.clone())
        .collect::<BTreeSet<_>>()
        .into_iter()
        .collect();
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
        goal_id: "G_E0_V03".into(),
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
        necessary: f.necessary_paths.clone(),
        prior: f.prior_justifications.clone(),
    }
}

// ---------------------------------------------------------------- the v03 gate (identity + transitions)

struct Gate {
    admitted: Vec<EvidenceRecord>,
    counts: BTreeMap<String, (usize, usize, usize, usize)>, // (admitted, idempotent, quarantined, rejected)
    collisions: BTreeMap<String, Vec<String>>,
    collision_info: BTreeMap<String, Vec<ClassInfo>>,
    rejections: Vec<(String, String)>,       // (record evidence ID, reason)
    applied: Vec<TransOut>,
    rejected_trans: Vec<(TransOut, String)>, // (transition, reason)
    revoke: bool,
    audit: BTreeMap<String, BTreeSet<String>>, // distinct raw digests per admitted ID
    audit_obs: BTreeMap<String, BTreeSet<u64>>, // distinct observed_at values per admitted ID (audit only)
}

/// Order-independent gate. Every decision is a function of the multiset of items.
fn gate(items: &[Item]) -> Gate {
    let mut counts: BTreeMap<String, (usize, usize, usize, usize)> = BTreeMap::new();
    let mut collisions: BTreeMap<String, Vec<String>> = BTreeMap::new();
    let mut collision_info: BTreeMap<String, Vec<ClassInfo>> = BTreeMap::new();
    let mut rejections: Vec<(String, String)> = Vec::new();
    let mut implicit: BTreeMap<String, usize> = BTreeMap::new();
    let mut valid: BTreeMap<String, Vec<&EvidenceRecord>> = BTreeMap::new();

    // Step 1: records must arrive Active. Lifecycle changes need an explicit transition event.
    for it in items {
        if let Item::Rec(r) = it {
            let id = r.evidence_id.clone();
            if r.lifecycle_status != LifecycleStatus::Active {
                *implicit.entry(id.clone()).or_insert(0) += 1;
                rejections.push((id, "implicit_lifecycle_change".to_string()));
            } else {
                valid.entry(id).or_default().push(r);
            }
        }
    }

    // Step 2: identity classes per evidence ID. One class = replay group. Two or more = collision.
    let mut all_ids: BTreeSet<String> = implicit.keys().cloned().collect();
    all_ids.extend(valid.keys().cloned());
    let mut cands: BTreeMap<String, EvidenceRecord> = BTreeMap::new();
    let mut audit: BTreeMap<String, BTreeSet<String>> = BTreeMap::new();
    let mut audit_obs: BTreeMap<String, BTreeSet<u64>> = BTreeMap::new();
    for id in &all_ids {
        let imp = implicit.get(id).copied().unwrap_or(0);
        match valid.get(id) {
            None => {
                counts.insert(id.clone(), (0, 0, 0, imp));
            }
            Some(recs) => {
                let mut classes: BTreeMap<String, Vec<&EvidenceRecord>> = BTreeMap::new();
                for r in recs {
                    classes.entry(identity_key(r)).or_default().push(*r);
                }
                if classes.len() > 1 {
                    counts.insert(id.clone(), (0, 0, recs.len(), imp));
                    let diag: Vec<String> = classes
                        .iter()
                        .map(|(k, rs)| {
                            let raws: BTreeSet<String> = rs.iter().map(|r| r.content_digest.clone()).collect();
                            format!("identity_class=[{k}] raw_digests={raws:?} occurrences={}", rs.len())
                        })
                        .collect();
                    collisions.insert(id.clone(), diag);
                    let infos: Vec<ClassInfo> = classes
                        .values()
                        .map(|rs| ClassInfo {
                            props: rs.iter().map(|r| r.proposition_id.clone()).collect(),
                            raws: rs.iter().map(|r| r.content_digest.clone()).collect(),
                            obs: rs.iter().map(|r| r.observed_at).collect(),
                            occ: rs.len(),
                        })
                        .collect();
                    collision_info.insert(id.clone(), infos);
                } else {
                    // Representative: least raw span among the group. Content-determined, so order-free.
                    let rep: &EvidenceRecord = recs.iter().min_by(|a, b| a.source_span.cmp(&b.source_span)).copied().unwrap();
                    let raws: BTreeSet<String> = recs.iter().map(|r| r.content_digest.clone()).collect();
                    counts.insert(id.clone(), (1, recs.len() - 1, 0, imp));
                    audit.insert(id.clone(), raws);
                    audit_obs.insert(id.clone(), recs.iter().map(|r| r.observed_at).collect());
                    cands.insert(id.clone(), rep.clone());
                }
            }
        }
    }

    // Step 3: explicit transitions. Identical duplicates collapse. Validity is set-based.
    let uniq: BTreeSet<TransOut> = items
        .iter()
        .filter_map(|it| if let Item::Tr(t) = it { Some(t.clone()) } else { None })
        .collect();
    let mut valid_t: Vec<TransOut> = Vec::new();
    let mut rejected_t: Vec<(TransOut, String)> = Vec::new();
    for t in uniq {
        match t.op.as_str() {
            "supersede" => {
                let (Some(tg), Some(by)) = (t.target.clone(), t.by.clone()) else {
                    rejected_t.push((t.clone(), "missing_target_or_by".into()));
                    continue;
                };
                if tg == by {
                    rejected_t.push((t.clone(), "self_transition".into()));
                } else if !cands.contains_key(&tg) {
                    rejected_t.push((t.clone(), "target_absent_or_quarantined".into()));
                } else if !cands.contains_key(&by) {
                    rejected_t.push((t.clone(), "by_absent_or_quarantined".into()));
                } else if cands[&by].source_revision <= cands[&tg].source_revision {
                    rejected_t.push((t.clone(), "not_newer_revision".into()));
                } else {
                    valid_t.push(t);
                }
            }
            "withdraw" => match t.target.clone() {
                None => rejected_t.push((t.clone(), "missing_target".into())),
                Some(tg) if !cands.contains_key(&tg) => rejected_t.push((t.clone(), "target_absent_or_quarantined".into())),
                Some(_) => valid_t.push(t),
            },
            "revoke_authority" => valid_t.push(t),
            _ => rejected_t.push((t.clone(), "invalid_op".into())),
        }
    }
    // Ambiguity: two or more distinct transitions claiming one target -> all of them invalid.
    let mut claims: BTreeMap<String, Vec<TransOut>> = BTreeMap::new();
    for t in &valid_t {
        if let Some(tg) = &t.target {
            claims.entry(tg.clone()).or_default().push(t.clone());
        }
    }
    let ambiguous: BTreeSet<TransOut> = claims.values().filter(|v| v.len() > 1).flatten().cloned().collect();
    let mut after_ambiguity: Vec<TransOut> = Vec::new();
    for t in valid_t {
        if ambiguous.contains(&t) {
            rejected_t.push((t, "ambiguous_transition".into()));
        } else {
            after_ambiguity.push(t);
        }
    }
    // Single level only: a target may not also be a `by`, and a `by` may not also be a target.
    let targets: BTreeSet<String> = after_ambiguity.iter().filter_map(|t| t.target.clone()).collect();
    let bys: BTreeSet<String> = after_ambiguity.iter().filter_map(|t| t.by.clone()).collect();
    let mut applied: Vec<TransOut> = Vec::new();
    for t in after_ambiguity {
        let chain = t.target.as_ref().map_or(false, |tg| bys.contains(tg))
            || t.by.as_ref().map_or(false, |b| targets.contains(b));
        if chain {
            rejected_t.push((t, "unsupported_chain".into()));
        } else {
            applied.push(t);
        }
    }

    // Step 4: lifecycle changes only for applied transitions.
    for t in &applied {
        match t.op.as_str() {
            "supersede" => {
                if let Some(tg) = &t.target {
                    if let Some(r) = cands.get_mut(tg) {
                        r.lifecycle_status = LifecycleStatus::Superseded;
                    }
                }
            }
            "withdraw" => {
                if let Some(tg) = &t.target {
                    if let Some(r) = cands.get_mut(tg) {
                        r.lifecycle_status = LifecycleStatus::Withdrawn;
                    }
                }
            }
            _ => {}
        }
    }
    let revoke = applied.iter().any(|t| t.op == "revoke_authority");

    // Step 5: admitted records, in arrival order of their first occurrence.
    let mut seen: BTreeSet<String> = BTreeSet::new();
    let mut admitted = Vec::new();
    for it in items {
        if let Item::Rec(r) = it {
            let id = &r.evidence_id;
            if cands.contains_key(id) && seen.insert(id.clone()) {
                admitted.push(cands[id].clone());
            }
        }
    }

    Gate {
        admitted,
        counts,
        collisions,
        collision_info,
        rejections,
        applied,
        rejected_trans: rejected_t,
        revoke,
        audit,
        audit_obs,
    }
}

// ---------------------------------------------------------------- engine arm (unchanged engine)

struct Arm {
    proj: CanonicalProjection,
    goal: GoalContract,
}

fn run_three(records: &[EvidenceRecord], goal: &GoalContract, auth: &AuthorityRecord, t: u64, revoke: bool) -> Result<[Arm; 3], String> {
    let mut flat = CompleteFlatEngine::new("B1");
    flat.init_world("w_v03", goal.clone(), 10, t);
    let _ = flat.apply_event("auth:0".into(), EventPayload::UpsertAuthority(auth.clone()));
    for (i, r) in records.iter().enumerate() {
        let _ = flat.apply_event(format!("ev:{i}"), EventPayload::InsertEvidence(r.clone()));
    }
    if revoke {
        let _ = flat.apply_event("revoke:0".into(), EventPayload::RevokeAuthority { auth_id: auth.auth_id.clone() });
    }
    let a0 = Arm {
        proj: flat.projection(),
        goal: flat.goal().clone(),
    };

    let mut graph = IndexedGraphEngine::new("C0");
    graph.init_world("w_v03", goal.clone(), 10, t);
    let _ = graph.apply_event("auth:0".into(), EventPayload::UpsertAuthority(auth.clone()));
    for (i, r) in records.iter().enumerate() {
        let _ = graph.apply_event(format!("ev:{i}"), EventPayload::InsertEvidence(r.clone()));
    }
    if revoke {
        let _ = graph.apply_event("revoke:0".into(), EventPayload::RevokeAuthority { auth_id: auth.auth_id.clone() });
    }
    let a1 = Arm {
        proj: graph.projection(),
        goal: graph.goal().clone(),
    };

    let (rg, rp) = independent_evaluate_journal(graph.journal())?;
    let a2 = Arm { proj: rp, goal: rg };
    Ok([a0, a1, a2])
}

struct EngView {
    flagged: Vec<String>,
    anchor_states: BTreeMap<String, String>,
    witnesses: BTreeMap<String, (usize, usize)>,
    obligation_states: BTreeMap<String, String>,
    satisfied: Vec<String>,
    active: Vec<String>,
    auth_status: Option<AuthorityStatus>,
}

fn view(arm: &Arm, m: &Mapping, meta: &Meta) -> EngView {
    let p = &arm.proj;
    let st = |role: &str| p.prop_states.get(&m.a("prop", role)).copied().unwrap_or(BelnapState::UNKNOWN);
    let flagged: Vec<String> = meta.props.iter().filter(|r| st(r.as_str()) == BelnapState::CONFLICTED).cloned().collect();
    let mut anchor_states = BTreeMap::new();
    let mut witnesses = BTreeMap::new();
    for role in &meta.props {
        anchor_states.insert(role.clone(), state_label(st(role.as_str())).to_string());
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
    let auth_status = p.authority_states.get(&meta.auth_actual).copied();
    EngView {
        flagged,
        anchor_states,
        witnesses,
        obligation_states,
        satisfied,
        active,
        auth_status,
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

// ---------------------------------------------------------------- classification (as v02 ruling a)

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

// ---------------------------------------------------------------- selection (as v02 ruling c, plus authority status)

fn select(satisfied: &[String], prio: &BTreeMap<String, u32>, status: Option<AuthorityStatus>) -> String {
    match status {
        Some(AuthorityStatus::Revoked) | Some(AuthorityStatus::Prohibited) => return "BLOCKED_AUTHORITY".into(),
        Some(AuthorityStatus::Active) => {}
        _ => return "NONE".into(),
    }
    if satisfied.is_empty() {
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

// ---------------------------------------------------------------- outcome

fn trans_str(t: &TransOut, m: &Mapping) -> String {
    match t.op.as_str() {
        "supersede" => format!("supersede:{}>{}", m.r("ev", t.target.as_deref().unwrap_or("")), m.r("ev", t.by.as_deref().unwrap_or(""))),
        "withdraw" => format!("withdraw:{}", m.r("ev", t.target.as_deref().unwrap_or(""))),
        other => other.to_string(),
    }
}

/// Review records for every genuine collision (E0-FINAL §2-3). A collided ID is judged on the
/// engine's satisfied set AFTER quarantine. Severity: escalate > audit_warning > logged_review.
fn collision_review(g: &Gate, v: &EngView, m: &Mapping, meta: &Meta) -> Vec<String> {
    let mut out = Vec::new();
    for (id, classes) in &g.collision_info {
        let role = m.r("ev", id);
        let props: BTreeSet<String> = classes
            .iter()
            .flat_map(|c| c.props.iter())
            .map(|p| m.r("prop", p))
            .collect();
        let mut sev: u8 = 0;
        let mut bases: Vec<String> = Vec::new();
        for n in &meta.necessary {
            let p = n.strip_prefix("PATH_").unwrap_or(n);
            if props.contains(p) {
                if v.satisfied.contains(n) {
                    sev = sev.max(1);
                    bases.push(format!("necessary_obligation_still_satisfied:{n}"));
                } else {
                    sev = 2;
                    bases.push(format!("necessary_obligation_unresolved:{n}"));
                }
            }
        }
        for j in &meta.prior {
            if j.evidence.contains(&role) {
                if v.satisfied.contains(&j.path) {
                    sev = sev.max(1);
                    bases.push(format!("justification_still_holds:{}", j.path));
                } else {
                    sev = 2;
                    bases.push(format!("justification_basis_invalidated:{}", j.path));
                }
            }
        }
        let class = match sev {
            2 => "escalate",
            1 => "audit_warning",
            _ => "logged_review",
        };
        bases.sort();
        let basis = if bases.is_empty() { "unused".to_string() } else { bases.join("+") };
        out.push(format!("{role}:{class}:{basis}"));
    }
    out.sort();
    out
}

fn outcome(v: &EngView, cls: &Classif, g: &Gate, sfc: &BTreeMap<String, String>, m: &Mapping, meta: &Meta) -> V3Outcome {
    let collision_review_recs = collision_review(g, v, m, meta);
    let escalated = collision_review_recs.iter().any(|r| r.contains(":escalate:"));
    let mut disposition = select(&v.satisfied, &meta.prio, v.auth_status);
    if escalated && disposition != "BLOCKED_AUTHORITY" {
        disposition = "ESCALATE_COLLISION".to_string();
    }
    let mut collision_roles: Vec<String> = g.collisions.keys().map(|id| m.r("ev", id)).collect();
    collision_roles.sort();
    let mut rejections: Vec<String> = g.rejections.iter().map(|(id, reason)| format!("{}:{reason}", m.r("ev", id))).collect();
    rejections.sort();
    let mut applied: Vec<String> = g.applied.iter().map(|t| trans_str(t, m)).collect();
    applied.sort();
    let mut rejected: Vec<String> = g.rejected_trans.iter().map(|(t, reason)| format!("{}:{reason}", trans_str(t, m))).collect();
    rejected.sort();
    V3Outcome {
        factual_flagged: v.flagged.clone(),
        qualified_opposition: cls.qualified.clone(),
        qualified_pair_count: cls.pair_counts.clone(),
        ingest_counts: g.counts.iter().map(|(id, c)| (m.r("ev", id), *c)).collect(),
        collision_roles,
        collision_review: collision_review_recs,
        rejections,
        transitions_applied: applied,
        transitions_rejected: rejected,
        disposition,
        satisfied_paths: v.satisfied.clone(),
        anchor_states: v.anchor_states.clone(),
        witnesses: v.witnesses.clone(),
        obligation_states: v.obligation_states.clone(),
        active_evidence: v.active.clone(),
        sfc_by_role: sfc.clone(),
    }
}

fn sfc_roles(admitted: &[EvidenceRecord], m: &Mapping) -> BTreeMap<String, String> {
    admitted.iter().map(|r| (m.r("ev", &r.evidence_id), sfc_v02(r))).collect()
}

fn raw_roles(admitted: &[EvidenceRecord], m: &Mapping) -> BTreeMap<String, String> {
    admitted.iter().map(|r| (m.r("ev", &r.evidence_id), r.content_digest.clone())).collect()
}

// ---------------------------------------------------------------- expected-value comparison

fn cmp_list(name: &str, exp: &Option<Vec<String>>, act: &[String], out: &mut Vec<String>) {
    if let Some(e) = exp {
        if e.as_slice() != act {
            out.push(format!("{name} expected {e:?} actual {act:?}"));
        }
    }
}

fn cmp_val(name: &str, exp: &Option<String>, act: &str, out: &mut Vec<String>) {
    if let Some(e) = exp {
        if e != act {
            out.push(format!("{name} expected {e} actual {act}"));
        }
    }
}

fn cmp_map<V: PartialEq + std::fmt::Debug>(name: &str, exp: &Option<BTreeMap<String, V>>, act: &BTreeMap<String, V>, out: &mut Vec<String>) {
    if let Some(e) = exp {
        for (k, v) in e {
            match act.get(k) {
                Some(a) if a == v => {}
                Some(a) => out.push(format!("{name}[{k}] expected {v:?} actual {a:?}")),
                None => out.push(format!("{name}[{k}] expected {v:?} actual <absent>")),
            }
        }
    }
}

fn expected_mismatches(e: &ExpectedDef, o: &V3Outcome) -> Vec<String> {
    let mut out = Vec::new();
    cmp_list("factual_flagged", &e.factual_flagged, &o.factual_flagged, &mut out);
    cmp_list("qualified_opposition", &e.qualified_opposition, &o.qualified_opposition, &mut out);
    cmp_map("qualified_pair_count", &e.qualified_pair_count, &o.qualified_pair_count, &mut out);
    cmp_map("ingest_counts", &e.ingest_counts, &o.ingest_counts, &mut out);
    cmp_list("collision_roles", &e.collision_roles, &o.collision_roles, &mut out);
    cmp_list("collision_review", &e.collision_review, &o.collision_review, &mut out);
    cmp_list("rejections", &e.rejections, &o.rejections, &mut out);
    cmp_list("transitions_applied", &e.transitions_applied, &o.transitions_applied, &mut out);
    cmp_list("transitions_rejected", &e.transitions_rejected, &o.transitions_rejected, &mut out);
    cmp_val("disposition", &e.disposition, &o.disposition, &mut out);
    cmp_list("satisfied_paths", &e.satisfied_paths, &o.satisfied_paths, &mut out);
    cmp_map("anchor_states", &e.anchor_states, &o.anchor_states, &mut out);
    cmp_map("witnesses", &e.witnesses, &o.witnesses, &mut out);
    cmp_map("obligation_states", &e.obligation_states, &o.obligation_states, &mut out);
    cmp_list("active_evidence", &e.active_evidence, &o.active_evidence, &mut out);
    out
}

fn diff_outcomes(a: &V3Outcome, b: &V3Outcome) -> Vec<String> {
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

// ---------------------------------------------------------------- transforms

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

// ---------------------------------------------------------------- checks

#[derive(Serialize, Debug, Clone)]
struct CheckRes {
    check: String,
    pass: bool,
    engine_pass: BTreeMap<String, bool>,
    parity_ok: bool,
    mismatches: Vec<String>,
}

fn make_check(name: &str, outs: &[V3Outcome], base: Option<&[V3Outcome]>, expected: Option<&ExpectedDef>, extra: Vec<String>) -> CheckRes {
    let mut mism = extra;
    let mut engine_pass = BTreeMap::new();
    for (i, o) in outs.iter().enumerate() {
        let mut here = Vec::new();
        if let Some(e) = expected {
            here.extend(expected_mismatches(e, o));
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

fn validate(f: &FixtureDef) -> Result<(), String> {
    let e = &f.expected;
    let any = e.factual_flagged.is_some()
        || e.qualified_opposition.is_some()
        || e.qualified_pair_count.is_some()
        || e.ingest_counts.is_some()
        || e.collision_roles.is_some()
        || e.rejections.is_some()
        || e.transitions_applied.is_some()
        || e.transitions_rejected.is_some()
        || e.disposition.is_some()
        || e.satisfied_paths.is_some()
        || e.anchor_states.is_some()
        || e.witnesses.is_some()
        || e.obligation_states.is_some()
        || e.active_evidence.is_some()
        || e.audit_distinct_raw.is_some()
        || e.audit_distinct_observed_at.is_some()
        || e.collision_review.is_some()
        || e.audit_observed_values.is_some()
        || e.collision_observed_values.is_some()
        || !e.sfc_equal_between.is_empty()
        || !e.sfc_differs_between.is_empty();
    if !any {
        return Err(format!("{}: expected block is empty", f.fixture_id));
    }
    if f.events.is_empty() {
        return Err(format!("{}: no events", f.fixture_id));
    }
    Ok(())
}

/// Audit record of one identity class inside a collision, with actual values.
#[derive(Serialize, Debug, Clone)]
struct ClassDetail {
    propositions: Vec<String>,
    raw_digests: Vec<String>,
    observed_at: Vec<u64>,
    occurrences: usize,
}

#[derive(Serialize, Debug)]
struct FixtureResult {
    fixture_id: String,
    group: String,
    title: String,
    rule_basis: String,
    reading_dependent: bool,
    pass: bool,
    failing_checks: Vec<String>,
    observed_base_flat: Option<V3Outcome>,
    audit_distinct_raw_base: BTreeMap<String, usize>,
    audit_distinct_observed_at_base: BTreeMap<String, usize>,
    audit_raw_values: BTreeMap<String, Vec<String>>,
    audit_observed_values: BTreeMap<String, Vec<u64>>,
    collision_details: BTreeMap<String, Vec<ClassDetail>>,
    gate_collisions: BTreeMap<String, Vec<String>>,
    gate_rejections: Vec<String>,
    gate_transitions_applied: Vec<String>,
    gate_transitions_rejected: Vec<String>,
    rename_probe: Vec<String>,
    checks: Vec<CheckRes>,
}

fn run_fixture(f: &FixtureDef) -> Result<FixtureResult, String> {
    validate(f)?;
    let mut checks: Vec<CheckRes> = Vec::new();
    let mut base_outs: Vec<V3Outcome> = Vec::new();
    let mut base_raw: BTreeMap<String, String> = BTreeMap::new();
    let mut base_audit: BTreeMap<String, usize> = BTreeMap::new();
    let mut base_audit_obs_out: BTreeMap<String, usize> = BTreeMap::new();
    let mut base_audit_raw_values: BTreeMap<String, Vec<String>> = BTreeMap::new();
    let mut base_audit_obs_values: BTreeMap<String, Vec<u64>> = BTreeMap::new();
    let mut base_collision_details: BTreeMap<String, Vec<ClassDetail>> = BTreeMap::new();
    let mut base_report: (BTreeMap<String, Vec<String>>, Vec<String>, Vec<String>, Vec<String>) =
        (BTreeMap::new(), Vec::new(), Vec::new(), Vec::new());

    for (vi, spec) in variants().iter().enumerate() {
        let is_base = vi == 0;
        let m = build_mapping(f, spec.rename);
        let meta = meta_for(f, &m, spec.rev_lists);
        let items0 = build_items(f, &m, spec.rev_order, spec.rev_lists, spec.span_k)?;
        let items = if spec.reserialise { reserialise_items(&items0)? } else { items0 };
        let g = gate(&items);
        let arms = run_three(&g.admitted, &meta.goal, &meta.auth, f.evaluation_time, g.revoke)?;
        let cls = classify(&g.admitted, f.evaluation_time, &meta.scope_actual, &m, &meta.props);
        let sfc = sfc_roles(&g.admitted, &m);
        let raw = raw_roles(&g.admitted, &m);
        let views: Vec<EngView> = arms.iter().map(|a| view(a, &m, &meta)).collect();
        let outs: Vec<V3Outcome> = views.iter().map(|v| outcome(v, &cls, &g, &sfc, &m, &meta)).collect();

        let mut extra: Vec<String> = Vec::new();
        for (i, v) in views.iter().enumerate() {
            if cls.factual != v.flagged {
                extra.push(format!("[{}] contract factual set {:?} != engine Conflicted set {:?}", ENGINE_NAMES[i], cls.factual, v.flagged));
            }
        }
        for r in &g.admitted {
            if r.content_digest != raw_digest(&r.source_span) {
                extra.push(format!("raw digest of {} is not BLAKE3 of its raw span", r.evidence_id));
            }
        }

        if is_base {
            // Relations and audit are checked on the base run only.
            for (a, b) in &f.expected.sfc_equal_between {
                match (sfc.get(a), sfc.get(b)) {
                    (Some(x), Some(y)) if x == y => {}
                    (Some(_), Some(_)) => extra.push(format!("sfc_equal_between[{a},{b}] differs")),
                    _ => extra.push(format!("sfc_equal_between[{a},{b}] role not admitted")),
                }
            }
            for (a, b) in &f.expected.sfc_differs_between {
                match (sfc.get(a), sfc.get(b)) {
                    (Some(x), Some(y)) if x != y => {}
                    (Some(_), Some(_)) => extra.push(format!("sfc_differs_between[{a},{b}] are equal")),
                    _ => extra.push(format!("sfc_differs_between[{a},{b}] role not admitted")),
                }
            }
            base_audit = g.audit.iter().map(|(id, raws)| (m.r("ev", id), raws.len())).collect();
            base_audit_obs_out = g.audit_obs.iter().map(|(id, s)| (m.r("ev", id), s.len())).collect();
            if let Some(exp_obs) = &f.expected.audit_distinct_observed_at {
                for (k, v) in exp_obs {
                    match base_audit_obs_out.get(k) {
                        Some(a) if a == v => {}
                        Some(a) => extra.push(format!("audit_distinct_observed_at[{k}] expected {v} actual {a}")),
                        None => extra.push(format!("audit_distinct_observed_at[{k}] expected {v} actual <absent>")),
                    }
                }
            }
            if let Some(exp_audit) = &f.expected.audit_distinct_raw {
                for (k, v) in exp_audit {
                    match base_audit.get(k) {
                        Some(a) if a == v => {}
                        Some(a) => extra.push(format!("audit_distinct_raw[{k}] expected {v} actual {a}")),
                        None => extra.push(format!("audit_distinct_raw[{k}] expected {v} actual <absent>")),
                    }
                }
            }
            // Audit with ACTUAL values (owner disposition: preserve actual observation timestamps).
            base_audit_raw_values = g.audit.iter().map(|(id, raws)| (m.r("ev", id), raws.iter().cloned().collect())).collect();
            base_audit_obs_values = g.audit_obs.iter().map(|(id, s)| (m.r("ev", id), s.iter().copied().collect())).collect();
            base_collision_details = g
                .collision_info
                .iter()
                .map(|(id, classes)| {
                    (
                        m.r("ev", id),
                        classes
                            .iter()
                            .map(|c| ClassDetail {
                                propositions: c.props.iter().map(|p| m.r("prop", p)).collect(),
                                raw_digests: c.raws.iter().cloned().collect(),
                                observed_at: c.obs.iter().copied().collect(),
                                occurrences: c.occ,
                            })
                            .collect(),
                    )
                })
                .collect();
            if let Some(exp_v) = &f.expected.audit_observed_values {
                for (k, v) in exp_v {
                    match base_audit_obs_values.get(k) {
                        Some(a) if a == v => {}
                        Some(a) => extra.push(format!("audit_observed_values[{k}] expected {v:?} actual {a:?}")),
                        None => extra.push(format!("audit_observed_values[{k}] expected {v:?} actual <absent>")),
                    }
                }
            }
            if let Some(exp_c) = &f.expected.collision_observed_values {
                for (k, v) in exp_c {
                    let mut expected_sorted: Vec<Vec<u64>> = v
                        .iter()
                        .map(|x| {
                            let mut y = x.clone();
                            y.sort();
                            y
                        })
                        .collect();
                    expected_sorted.sort();
                    let mut actual_sorted: Vec<Vec<u64>> = base_collision_details
                        .get(k)
                        .map(|cs| cs.iter().map(|c| c.observed_at.clone()).collect())
                        .unwrap_or_default();
                    actual_sorted.sort();
                    if expected_sorted != actual_sorted {
                        extra.push(format!("collision_observed_values[{k}] expected {expected_sorted:?} actual {actual_sorted:?}"));
                    }
                }
            }
            base_raw = raw.clone();
            base_report = (
                g.collisions.iter().map(|(id, d)| (m.r("ev", id), d.clone())).collect(),
                g.rejections.iter().map(|(id, r)| format!("{}:{r}", m.r("ev", id))).collect(),
                g.applied.iter().map(|t| trans_str(t, &m)).collect(),
                g.rejected_trans.iter().map(|(t, r)| format!("{}:{r}", trans_str(t, &m))).collect(),
            );
            checks.push(make_check(spec.name, &outs, None, Some(&f.expected), extra));
            base_outs = outs.clone();
        } else {
            if spec.span_k.is_some() {
                for (role, d) in &raw {
                    if base_raw.get(role) == Some(d) {
                        extra.push(format!("raw digest of {role} unchanged by a span variant (normalised at ingest?)"));
                    }
                }
            }
            checks.push(make_check(spec.name, &outs, Some(base_outs.as_slice()), None, extra));
        }
    }

    // Rename probe: which engine identifiers the order-reversing rename issued.
    let rm = build_mapping(f, true);
    let mut rename_probe = Vec::new();
    for kind in ["ev", "prop", "path"] {
        for role in role_sets(f).get(kind).cloned().unwrap_or_default() {
            rename_probe.push(format!("{kind}:{role}->{}", rm.a(kind, &role)));
        }
    }

    let failing: Vec<String> = checks.iter().filter(|c| !c.pass).map(|c| c.check.clone()).collect();
    Ok(FixtureResult {
        fixture_id: f.fixture_id.clone(),
        group: f.group.clone(),
        title: f.title.clone(),
        rule_basis: f.rule_basis.clone(),
        reading_dependent: f.reading_dependent,
        pass: failing.is_empty(),
        failing_checks: failing,
        observed_base_flat: Some(base_outs[0].clone()),
        audit_distinct_raw_base: base_audit,
        audit_distinct_observed_at_base: base_audit_obs_out,
        audit_raw_values: base_audit_raw_values,
        audit_observed_values: base_audit_obs_values,
        collision_details: base_collision_details,
        gate_collisions: base_report.0,
        gate_rejections: base_report.1,
        gate_transitions_applied: base_report.2,
        gate_transitions_rejected: base_report.3,
        rename_probe,
        checks,
    })
}

// ---------------------------------------------------------------- receipts and vectors

fn render_vectors() -> serde_json::Value {
    let cases: Vec<(&str, &str, &str, &str)> = vec![
        ("trailing period is the only punctuation removed", "Compound X reduced enzyme Y.", "Compound X reduced enzyme Y", "equal"),
        ("whitespace runs and edges", "  Compound   X reduced enzyme Y.  ", "Compound X reduced enzyme Y.", "equal"),
        ("question mark is meaningful", "Compound X reduced enzyme Y?", "Compound X reduced enzyme Y.", "different"),
        ("exclamation mark is meaningful", "Compound X reduced enzyme Y!", "Compound X reduced enzyme Y.", "different"),
        ("interior decimal point is meaningful", "dose 1.5 mg", "dose 15 mg", "different"),
        ("double full stop is not a terminal full stop", "Compound X reduced enzyme Y..", "Compound X reduced enzyme Y", "different"),
        ("abbreviation is not special-cased (declared limitation)", "gave e.g.", "gave e.g", "equal"),
        ("space before terminal full stop reduces to the same rendering (declared)", "Compound X reduced enzyme Y .", "Compound X reduced enzyme Y", "equal"),
    ];
    serde_json::json!({
        "contract": RENDER_VERSION,
        "note": "Generated by the v03 checker. 'equal' means render3(a) == render3(b).",
        "cases": cases.iter().map(|(name, a, b, expect)| {
            let eq = render3(a) == render3(b);
            serde_json::json!({
                "case": name,
                "a": a,
                "b": b,
                "render_a": render3(a),
                "render_b": render3(b),
                "expectation": expect,
                "as_expected": (eq && *expect == "equal") || (!eq && *expect == "different"),
            })
        }).collect::<Vec<_>>()
    })
}

#[derive(Serialize, Debug)]
struct SourceHash {
    path: String,
    blake3: String,
}

fn main() -> Result<(), String> {
    let args: Vec<String> = std::env::args().collect();
    let crate_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let v03_dir = crate_dir.join("..");
    let fixture_path = match args.get(1) {
        Some(p) => PathBuf::from(p),
        None => v03_dir.join("fixtures").join("osg_e0_final_fixtures_v01.json"),
    };
    let receipt_dir = match args.get(2) {
        Some(p) => PathBuf::from(p),
        None => v03_dir.join("receipts"),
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
    if file.schema != "osg-e0-final-fixtures/v1" {
        return Err(format!("unexpected schema {}", file.schema));
    }

    let mut results = Vec::new();
    for f in &file.fixtures {
        results.push(run_fixture(f)?);
    }

    let mut by_group: BTreeMap<String, (usize, usize)> = BTreeMap::new();
    let (mut checks_total, mut checks_pass, mut parity_breaks) = (0usize, 0usize, 0usize);
    for r in &results {
        let e = by_group.entry(r.group.clone()).or_insert((0, 0));
        if r.pass {
            e.0 += 1;
        } else {
            e.1 += 1;
        }
        for c in &r.checks {
            checks_total += 1;
            if c.pass {
                checks_pass += 1;
            }
            if !c.parity_ok {
                parity_breaks += 1;
            }
        }
    }
    let pass_total = results.iter().filter(|r| r.pass).count();

    let mut engine_sources = Vec::new();
    for name in ENGINE_SOURCE_FILES {
        let p = engine_src.join(name);
        let bytes = fs::read(&p).map_err(|e| format!("read {}: {e}", p.display()))?;
        engine_sources.push(SourceHash {
            path: format!("experiments/bonsai-05-osg/crates/osg_engine/src/{name}"),
            blake3: blake3::hash(&bytes).to_hex().to_string(),
        });
    }

    let receipt = serde_json::json!({
        "receipt_id": "OSG-E0-FINAL-RECEIPT-v01",
        "fixture_set_id": file.fixture_set_id,
        "fixture_file": "experiments/osg-e0-evidence-fixtures/final/fixtures/osg_e0_final_fixtures_v01.json",
        "fixture_file_blake3": blake3::hash(&fixture_bytes).to_hex().to_string(),
        "contract": "experiments/osg-e0-evidence-fixtures/final/contract/E0_FINAL_CONTRACT.md",
        "rendering_contract": RENDER_VERSION,
        "sfc_version": SFC_VERSION,
        "engine_under_test": "experiments/bonsai-05-osg/crates/osg_engine (unchanged)",
        "engine_sources": engine_sources,
        "transforms": variants().iter().map(|v| v.name).collect::<Vec<_>>(),
        "summary": {
            "fixtures_total": results.len(),
            "fixtures_pass": pass_total,
            "fixtures_fail": results.len() - pass_total,
            "by_group": by_group.iter().map(|(k, (p, f))| (k.clone(), serde_json::json!({"pass": p, "fail": f}))).collect::<BTreeMap<_, _>>(),
            "checks_total": checks_total,
            "checks_pass": checks_pass,
            "engine_parity_breaks": parity_breaks,
        },
        "results": results,
    });

    fs::create_dir_all(&receipt_dir).map_err(|e| e.to_string())?;
    let json = serde_json::to_string_pretty(&receipt).map_err(|e| e.to_string())?;
    fs::write(receipt_dir.join("OSG-E0-FINAL-RECEIPT-v01.json"), format!("{json}\n")).map_err(|e| e.to_string())?;
    let vectors = serde_json::to_string_pretty(&render_vectors()).map_err(|e| e.to_string())?;
    fs::write(receipt_dir.join("RENDER-V03-TEST-VECTORS.json"), format!("{vectors}\n")).map_err(|e| e.to_string())?;
    fs::write(receipt_dir.join("OSG-E0-FINAL-RECEIPT-v01.md"), render_markdown(&receipt)).map_err(|e| e.to_string())?;

    println!(
        "OSG-E0 FINAL: {} fixtures | pass {} fail {} | checks {} total, {} pass | parity breaks {}",
        results.len(),
        pass_total,
        results.len() - pass_total,
        checks_total,
        checks_pass,
        parity_breaks
    );
    for (k, (p, f)) in &by_group {
        println!("  group {k:<22} pass {p} fail {f}");
    }
    for r in &results {
        let status = if r.pass { "PASS" } else { "FAIL" };
        let why = if r.pass { String::new() } else { format!("  <- {}", r.failing_checks.join(", ")) };
        println!("{status} {:<8} {:<20} {}{}", r.fixture_id, r.group, r.title, why);
    }
    println!("receipt: {}", receipt_dir.join("OSG-E0-FINAL-RECEIPT-v01.json").display());
    Ok(())
}

fn render_markdown(receipt: &serde_json::Value) -> String {
    let mut md = String::new();
    md.push_str("# OSG-E0 final receipt (v01): closure of E0\n\n");
    md.push_str("Generated by `final/checker`. Failures are findings about the contract or the engine, not checker errors.\n\n");
    md.push_str(&format!("- Fixture file blake3: `{}`\n", receipt["fixture_file_blake3"].as_str().unwrap_or("")));
    md.push_str(&format!("- Contract: `{}` (rendering `{}`)\n", receipt["contract"].as_str().unwrap_or(""), RENDER_VERSION));
    md.push_str("- Engine sources (blake3, unchanged):\n");
    for s in receipt["engine_sources"].as_array().into_iter().flatten() {
        md.push_str(&format!("  - `{}` `{}`\n", s["path"].as_str().unwrap_or(""), s["blake3"].as_str().unwrap_or("")));
    }
    md.push_str("\n## Summary\n\n");
    md.push_str(&format!("```json\n{}\n```\n\n", serde_json::to_string_pretty(&receipt["summary"]).unwrap_or_default()));
    md.push_str("## Per fixture\n\n| Fixture | Group | Basis | Result | Failing checks | Gate collisions | Rejections | Transitions applied |\n|---|---|---|---|---|---|---|---|\n");
    for r in receipt["results"].as_array().into_iter().flatten() {
        let collisions: Vec<&str> = r["gate_collisions"].as_object().map(|o| o.keys().map(|k| k.as_str()).collect()).unwrap_or_default();
        let rejections: Vec<String> = r["gate_rejections"].as_array().map(|a| a.iter().filter_map(|x| x.as_str().map(String::from)).collect()).unwrap_or_default();
        let applied: Vec<String> = r["gate_transitions_applied"].as_array().map(|a| a.iter().filter_map(|x| x.as_str().map(String::from)).collect()).unwrap_or_default();
        let failing: Vec<String> = r["failing_checks"].as_array().map(|a| a.iter().filter_map(|x| x.as_str().map(String::from)).collect()).unwrap_or_default();
        md.push_str(&format!(
            "| {} | {} | {}{} | {} | {} | {} | {} | {} |\n",
            r["fixture_id"].as_str().unwrap_or(""),
            r["group"].as_str().unwrap_or(""),
            r["rule_basis"].as_str().unwrap_or(""),
            if r["reading_dependent"].as_bool().unwrap_or(false) { " (reading-dependent)" } else { "" },
            if r["pass"].as_bool().unwrap_or(false) { "PASS" } else { "FAIL" },
            if failing.is_empty() { "-".into() } else { failing.join(", ") },
            if collisions.is_empty() { "-".into() } else { collisions.join(", ") },
            if rejections.is_empty() { "-".into() } else { rejections.join(", ") },
            if applied.is_empty() { "-".into() } else { applied.join(", ") },
        ));
    }
    md.push_str("\n## Collision review records (base run)\n\n| Fixture | Review record | Disposition |\n|---|---|---|\n");
    for r in receipt["results"].as_array().into_iter().flatten() {
        let disp = r["observed_base_flat"]["disposition"].as_str().unwrap_or("");
        for rec in r["observed_base_flat"]["collision_review"].as_array().into_iter().flatten() {
            md.push_str(&format!("| {} | {} | {} |\n", r["fixture_id"].as_str().unwrap_or(""), rec.as_str().unwrap_or(""), disp));
        }
    }
    md.push_str("\n## Mismatch detail (failing fixtures)\n\n");
    for r in receipt["results"].as_array().into_iter().flatten().filter(|r| !r["pass"].as_bool().unwrap_or(true)) {
        md.push_str(&format!("### {} - {}\n\n", r["fixture_id"].as_str().unwrap_or(""), r["title"].as_str().unwrap_or("")));
        for c in r["checks"].as_array().into_iter().flatten().filter(|c| !c["pass"].as_bool().unwrap_or(true)) {
            for m in c["mismatches"].as_array().into_iter().flatten().take(6) {
                md.push_str(&format!("- [{}] {}\n", c["check"].as_str().unwrap_or(""), m.as_str().unwrap_or("")));
            }
        }
        md.push('\n');
    }
    md
}
