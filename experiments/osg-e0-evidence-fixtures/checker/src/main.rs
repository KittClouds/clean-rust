//! OSG-E0 evidence-fixture checker.
//!
//! Runs every fixture in `fixtures/osg_e0_evidence_fixtures_v01.json` against the real
//! `osg_engine` crate (CompleteFlatEngine = B1, IndexedGraphEngine = C0, and the independent
//! reference evaluator run over the C0 journal) and reports pass or fail per fixture.
//!
//! Outcomes are compared in ROLE SPACE: every identifier the fixture author writes (evidence,
//! proposition, source, origin, provider, dependence group, scope, path, obligation, authority)
//! is mapped to an engine ID before a run and mapped back afterwards. So a run is compared to
//! the expectation by role, not by raw string. This is the R13 lesson: a comparison keyed on raw
//! identifier strings silently breaks invariance under renaming.
//!
//! Failures are findings about the engine, not checker errors. The checker exits 0 unless the
//! fixture file itself is invalid or cannot be read.

use osg_engine::adapters::{map_synthetic_frizz_state3, SyntheticFrizzState3Wire};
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
    property: String,
    check: String,
    title: String,
    rule_basis: String,
    #[serde(default)]
    reading_dependent: bool,
    #[serde(default = "d_scope")]
    scope: String,
    #[serde(default = "d_time")]
    evaluation_time: u64,
    #[serde(default)]
    min_witnesses: BTreeMap<String, usize>,
    #[serde(default)]
    allow_rejection_instead: bool,
    records: Vec<RecordDef>,
    expected: ExpectedDef,
}

#[derive(Deserialize, Debug, Clone)]
struct RecordDef {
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
}

/// Expected outcome in role space. Every field present is compared; absent fields are not.
/// Invariance fixtures must state every field; contradiction fixtures must state `flagged_anchors`.
#[derive(Deserialize, Debug, Clone, Default)]
struct ExpectedDef {
    flagged_anchors: Option<Vec<String>>,
    anchor_states: Option<BTreeMap<String, String>>,
    witnesses: Option<BTreeMap<String, (usize, usize)>>,
    obligation_states: Option<BTreeMap<String, String>>,
    satisfied_paths: Option<Vec<String>>,
    disposition: Option<String>,
    active_evidence: Option<Vec<String>>,
    rejected_count: Option<usize>,
    span_digest_stable: Option<bool>,
}

// ---------------------------------------------------------------- role-space outcome

#[derive(Serialize, Debug, Clone, PartialEq, Eq)]
struct Outcome {
    anchor_states: BTreeMap<String, String>,
    flagged_anchors: Vec<String>,
    witnesses: BTreeMap<String, (usize, usize)>,
    obligation_states: BTreeMap<String, String>,
    satisfied_paths: Vec<String>,
    disposition: String,
    active_evidence: Vec<String>,
    rejected_count: usize,
}

// ---------------------------------------------------------------- identifier mapping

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

const KINDS: [&str; 10] = ["ev", "prop", "src", "org", "prov", "grp", "scope", "path", "ob", "auth"];

/// Every role name the fixture uses, per identifier kind.
fn role_sets(f: &FixtureDef) -> BTreeMap<&'static str, BTreeSet<String>> {
    let mut sets: BTreeMap<&'static str, BTreeSet<String>> = KINDS.iter().map(|k| (*k, BTreeSet::new())).collect();
    sets.get_mut("scope").unwrap().insert(f.scope.clone());
    for r in &f.records {
        sets.get_mut("ev").unwrap().insert(r.ev.clone());
        sets.get_mut("prop").unwrap().insert(r.prop.clone());
        sets.get_mut("path").unwrap().insert(format!("PATH_{}", r.prop));
        sets.get_mut("ob").unwrap().insert(format!("OB_{}", r.prop));
        sets.get_mut("src").unwrap().insert(r.source.clone());
        sets.get_mut("prov").unwrap().insert(r.provider.clone());
        for o in &r.origins {
            sets.get_mut("org").unwrap().insert(o.clone());
        }
        for g in &r.groups {
            sets.get_mut("grp").unwrap().insert(g.clone());
        }
        if let Some(s) = &r.scope {
            sets.get_mut("scope").unwrap().insert(s.clone());
        }
    }
    sets.get_mut("auth").unwrap().insert("AUTH_T".into());
    sets
}

/// Identity mapping (engine ID == role) when `rename` is false. When true, each kind's
/// identifiers are re-issued so that lexicographic order is REVERSED relative to the roles.
/// That exposes any decision that depends on the order of identifier strings.
fn build_mapping(f: &FixtureDef, rename: bool) -> Mapping {
    let mut m = Mapping::default();
    for (kind, set) in role_sets(f) {
        let n = set.len();
        for (i, role) in set.iter().enumerate() {
            let actual = if rename {
                format!("{}{:03}", prefix_of(kind), n - 1 - i)
            } else {
                role.clone()
            };
            m.add(kind, role, &actual);
        }
    }
    m
}

// ---------------------------------------------------------------- parsing helpers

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

// ---------------------------------------------------------------- span variants

/// Normalisation N used for span equivalence: collapse all whitespace runs, trim, and strip one
/// trailing period. Two spans are equivalent iff N gives the same string.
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
        return Err(format!("internal: span variant {k} is not normalisation-equivalent to base"));
    }
    Ok(out)
}

// ---------------------------------------------------------------- world construction

struct World {
    goal: GoalContract,
    auth: AuthorityRecord,
    records: Vec<EvidenceRecord>,
    props: Vec<String>,
    ob_roles: Vec<String>,
}

fn build_world(
    f: &FixtureDef,
    m: &Mapping,
    rev_order: bool,
    rev_lists: bool,
    span_k: Option<usize>,
    reserialise: bool,
) -> Result<World, String> {
    let scope_actual = m.a("scope", &f.scope);
    let mut recs: Vec<&RecordDef> = f.records.iter().collect();
    if rev_order {
        recs.reverse();
    }
    let mut records = Vec::new();
    for r in recs {
        let span = match span_k {
            Some(k) => span_variant(&r.span, k)?,
            None => r.span.clone(),
        };
        let mut anc: Vec<String> = r.ancestors.iter().map(|a| m.a("ev", a)).collect();
        let mut org: Vec<String> = r.origins.iter().map(|o| m.a("org", o)).collect();
        let mut grp: Vec<String> = r.groups.iter().map(|g| m.a("grp", g)).collect();
        if rev_lists {
            anc.reverse();
            org.reverse();
            grp.reverse();
        }
        let scope = match &r.scope {
            Some(s) => m.a("scope", s),
            None => scope_actual.clone(),
        };
        records.push(EvidenceRecord {
            evidence_id: m.a("ev", &r.ev),
            proposition_id: m.a("prop", &r.prop),
            statement_polarity: parse_pol(&r.pol)?,
            epistemic_status: parse_epi(&r.epi)?,
            lifecycle_status: parse_lc(&r.lc)?,
            provider_id: m.a("prov", &r.provider),
            source_identity: m.a("src", &r.source),
            source_revision: r.rev,
            source_span: span.clone(),
            // Digest of the normalised span, so the digest itself is not the thing under test here.
            content_digest: blake3::hash(normalize(&span).as_bytes()).to_hex().to_string(),
            provenance_ancestors: anc,
            declared_origin_ids: org,
            dependence_groups: grp,
            ancestry_known: r.ancestry_known,
            observed_at: 1,
            applicable_from: r.from,
            applicable_until: r.until,
            scope,
            evidence_authority_class: parse_class(&r.class)?,
            integrity_status: parse_integrity(&r.integrity)?,
            provider_local_features: BTreeMap::new(),
        });
    }

    let mut props: Vec<String> = f.records.iter().map(|r| r.prop.clone()).collect::<BTreeSet<_>>().into_iter().collect();
    props.sort();
    let mut paths: Vec<RequirementPath> = props
        .iter()
        .map(|p| RequirementPath {
            path_id: m.a("path", &format!("PATH_{p}")),
            obligations: vec![ObligationAtom {
                obligation_id: m.a("ob", &format!("OB_{p}")),
                proposition_id: m.a("prop", p),
                min_independent_witnesses: *f.min_witnesses.get(p).unwrap_or(&1),
                require_no_conflict: true,
                required_authority: None,
                required_evidence_class: None,
            }],
        })
        .collect();
    if rev_lists {
        paths.reverse();
    }
    let goal = GoalContract {
        goal_id: "G_E0".into(),
        requested_operation: "OP_EXEC".into(),
        active_scope: scope_actual.clone(),
        paths,
        transition_authority: m.a("auth", "AUTH_T"),
        prohibited_operations: vec![],
        conflict_resolution_requires_independent_supermajority: false,
    };
    let auth = AuthorityRecord {
        auth_id: m.a("auth", "AUTH_T"),
        operation: "OP_EXEC".into(),
        status: AuthorityStatus::Active,
        valid_from: 0,
        valid_until: None,
        scope: scope_actual,
        revision: 1,
        is_synthetic_fixture: true,
    };

    let mut ob_roles: Vec<String> = props.iter().map(|p| format!("OB_{p}")).collect();
    ob_roles.sort();

    let mut world = World { goal, auth, records, props, ob_roles };
    if reserialise {
        // Re-serialise every input (pretty, then via serde_json::Value which re-emits sorted keys,
        // then compact). The round trip must be the identity; the outcome must not change.
        let pretty = serde_json::to_string_pretty(&world.records).map_err(|e| e.to_string())?;
        let back1: Vec<EvidenceRecord> = serde_json::from_str(&pretty).map_err(|e| e.to_string())?;
        let value = serde_json::to_value(&world.records).map_err(|e| e.to_string())?;
        let compact = serde_json::to_string(&value).map_err(|e| e.to_string())?;
        let back2: Vec<EvidenceRecord> = serde_json::from_str(&compact).map_err(|e| e.to_string())?;
        if back1 != world.records || back2 != world.records {
            return Err("serde_roundtrip_mismatch on evidence records".into());
        }
        let gjson = serde_json::to_string(&world.goal).map_err(|e| e.to_string())?;
        let gback: GoalContract = serde_json::from_str(&gjson).map_err(|e| e.to_string())?;
        if gback != world.goal {
            return Err("serde_roundtrip_mismatch on goal contract".into());
        }
        world.records = back2;
    }
    Ok(world)
}

// ---------------------------------------------------------------- engines

fn state_label(s: BelnapState) -> &'static str {
    match (s.support, s.refutation) {
        (false, false) => "Unknown",
        (true, false) => "Supported",
        (false, true) => "Refuted",
        (true, true) => "Conflicted",
    }
}

fn outcome_from(p: &CanonicalProjection, goal: &GoalContract, rejected: usize, m: &Mapping, w: &World) -> Outcome {
    let mut anchor_states = BTreeMap::new();
    let mut flagged_anchors = Vec::new();
    let mut witnesses = BTreeMap::new();
    for role in &w.props {
        let act = m.a("prop", role);
        let st = p.prop_states.get(&act).copied().unwrap_or(BelnapState::UNKNOWN);
        anchor_states.insert(role.clone(), state_label(st).to_string());
        if st == BelnapState::CONFLICTED {
            flagged_anchors.push(role.clone());
        }
        witnesses.insert(
            role.clone(),
            (
                p.independent_support_counts.get(&act).copied().unwrap_or(0),
                p.independent_refute_counts.get(&act).copied().unwrap_or(0),
            ),
        );
    }
    let mut obligation_states = BTreeMap::new();
    for role in &w.ob_roles {
        let act = m.a("ob", role);
        let st = p
            .obligation_states
            .get(&act)
            .map(|s| format!("{s:?}"))
            .unwrap_or_else(|| "ABSENT".into());
        obligation_states.insert(role.clone(), st);
    }
    let mut satisfied_paths: Vec<String> = p.satisfied_paths.iter().map(|a| m.r("path", a)).collect();
    satisfied_paths.sort();
    let disposition = match check_immediate_execution(goal, p) {
        None => "NONE".to_string(),
        Some(Disposition::ExecuteFixture { satisfied_path, .. }) => {
            format!("EXECUTE_FIXTURE:{}", m.r("path", &satisfied_path))
        }
        Some(other) => other.kind_tag().to_string(),
    };
    let mut active_evidence: Vec<String> = p.active_evidence_ids.iter().map(|a| m.r("ev", a)).collect();
    active_evidence.sort();
    flagged_anchors.sort();
    Outcome {
        anchor_states,
        flagged_anchors,
        witnesses,
        obligation_states,
        satisfied_paths,
        disposition,
        active_evidence,
        rejected_count: rejected,
    }
}

/// Runs the world through all three arms and returns role-space outcomes in ENGINE_NAMES order.
fn run_all(w: &World, m: &Mapping, t: u64) -> Result<[Outcome; 3], String> {
    // Arm 1: complete flat reference semantics (B1).
    let mut flat = CompleteFlatEngine::new("B1");
    flat.init_world("w_e0", w.goal.clone(), 10, t);
    let _ = flat.apply_event("auth:0".into(), EventPayload::UpsertAuthority(w.auth.clone()));
    for (i, rec) in w.records.iter().enumerate() {
        let _ = flat.apply_event(format!("ev:{i}"), EventPayload::InsertEvidence(rec.clone()));
    }
    let o_flat = outcome_from(&flat.projection(), flat.goal(), flat.rejected_events().len(), m, w);

    // Arm 2: indexed graph engine (C0).
    let mut graph = IndexedGraphEngine::new("C0");
    graph.init_world("w_e0", w.goal.clone(), 10, t);
    let _ = graph.apply_event("auth:0".into(), EventPayload::UpsertAuthority(w.auth.clone()));
    for (i, rec) in w.records.iter().enumerate() {
        let _ = graph.apply_event(format!("ev:{i}"), EventPayload::InsertEvidence(rec.clone()));
    }
    let o_graph = outcome_from(&graph.projection(), graph.goal(), graph.rejected_events().len(), m, w);

    // Arm 3: independent reference evaluator replayed over the C0 journal.
    let (rg, rp) = independent_evaluate_journal(graph.journal())?;
    let o_ref = outcome_from(&rp, &rg, graph.rejected_events().len(), m, w);

    Ok([o_flat, o_graph, o_ref])
}

// ---------------------------------------------------------------- comparison

fn compare(exp: &ExpectedDef, act: &Outcome, allow_rejection_instead: bool) -> Vec<String> {
    let mut out = Vec::new();
    if let Some(e) = &exp.flagged_anchors {
        let ok = e == &act.flagged_anchors
            || (allow_rejection_instead && act.rejected_count > 0 && act.flagged_anchors.is_empty());
        if !ok {
            out.push(format!("flagged_anchors expected {:?} actual {:?}", e, act.flagged_anchors));
        }
    }
    if let Some(e) = &exp.anchor_states {
        if e != &act.anchor_states {
            out.push(format!("anchor_states expected {:?} actual {:?}", e, act.anchor_states));
        }
    }
    if let Some(e) = &exp.witnesses {
        if e != &act.witnesses {
            out.push(format!("witnesses expected {:?} actual {:?}", e, act.witnesses));
        }
    }
    if let Some(e) = &exp.obligation_states {
        if e != &act.obligation_states {
            out.push(format!("obligation_states expected {:?} actual {:?}", e, act.obligation_states));
        }
    }
    if let Some(e) = &exp.satisfied_paths {
        if e != &act.satisfied_paths {
            out.push(format!("satisfied_paths expected {:?} actual {:?}", e, act.satisfied_paths));
        }
    }
    if let Some(e) = &exp.disposition {
        if e != &act.disposition {
            out.push(format!("disposition expected {} actual {}", e, act.disposition));
        }
    }
    if let Some(e) = &exp.active_evidence {
        if e != &act.active_evidence {
            out.push(format!("active_evidence expected {:?} actual {:?}", e, act.active_evidence));
        }
    }
    if let Some(e) = exp.rejected_count {
        if e != act.rejected_count {
            out.push(format!("rejected_count expected {} actual {}", e, act.rejected_count));
        }
    }
    out
}

// ---------------------------------------------------------------- checks

#[derive(Serialize, Debug, Clone)]
struct CheckResult {
    check: String,
    pass: bool,
    engine_pass: BTreeMap<String, bool>,
    parity_ok: bool,
    full_outcome_equal_to_base: Option<bool>,
    mismatches: Vec<String>,
}

struct VariantSpec {
    name: &'static str,
    rename: bool,
    rev_order: bool,
    rev_lists: bool,
    reserialise: bool,
    span_k: Option<usize>,
}

/// Every fixture runs every transform. The first entry is the untransformed base run.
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

fn outcome_check(f: &FixtureDef, base_flat: Option<&Outcome>, spec: &VariantSpec) -> Result<(CheckResult, Outcome), String> {
    let m = build_mapping(f, spec.rename);
    let w = build_world(f, &m, spec.rev_order, spec.rev_lists, spec.span_k, spec.reserialise)?;
    let outs = run_all(&w, &m, f.evaluation_time)?;
    let mut mismatches = Vec::new();
    let mut engine_pass = BTreeMap::new();
    for (i, name) in ENGINE_NAMES.iter().enumerate() {
        let mm = compare(&f.expected, &outs[i], f.allow_rejection_instead);
        engine_pass.insert(name.to_string(), mm.is_empty());
        for x in mm {
            mismatches.push(format!("[{} / {}] {}", spec.name, name, x));
        }
    }
    let parity_ok = outs[0] == outs[1] && outs[1] == outs[2];
    if !parity_ok {
        mismatches.push(format!(
            "[{}] engine parity broken: flat!=graph={} graph!=reference={}",
            spec.name,
            outs[0] != outs[1],
            outs[1] != outs[2]
        ));
    }
    let full_eq = base_flat.map(|b| *b == outs[0]);
    // Invariance fixtures: a full role-space difference from base is a failure (it is also caught
    // by the expected-field comparison). Contradiction fixtures: only the flag set is the property;
    // a difference in other fields is recorded in full_outcome_equal_to_base but does not fail.
    if f.property == "evidence_invariance" && full_eq == Some(false) {
        mismatches.push(format!("[{}] full role-space outcome differs from base (flat arm)", spec.name));
    }
    let pass = engine_pass.values().all(|v| *v)
        && parity_ok
        && (f.property == "contradiction_detection" || full_eq.unwrap_or(true));
    Ok((
        CheckResult {
            check: spec.name.to_string(),
            pass,
            engine_pass,
            parity_ok,
            full_outcome_equal_to_base: full_eq,
            mismatches,
        },
        outs[0].clone(),
    ))
}

fn span_identity_check(f: &FixtureDef) -> CheckResult {
    let mut mismatches = Vec::new();
    let mut stable = true;
    for r in &f.records {
        let wire0 = SyntheticFrizzState3Wire {
            proposal_id: r.ev.clone(),
            proposition_id: r.prop.clone(),
            statement_polarity: r.pol.clone(),
            epistemic_status: r.epi.clone(),
            lifecycle_status: r.lc.clone(),
            source_id: r.source.clone(),
            span: r.span.clone(),
            claims_authority: false,
            unknown_fields: BTreeMap::new(),
        };
        let base_digest = match map_synthetic_frizz_state3(&wire0) {
            Ok((rec, _)) => rec.content_digest,
            Err(e) => {
                stable = false;
                mismatches.push(format!("[identity] record {} not adapter-testable: {}", r.ev, e));
                continue;
            }
        };
        for k in 1..=3 {
            let mut wk = wire0.clone();
            match span_variant(&r.span, k).and_then(|s| {
                wk.span = s;
                map_synthetic_frizz_state3(&wk)
            }) {
                Ok((rec, _)) => {
                    if rec.content_digest != base_digest {
                        stable = false;
                        mismatches.push(format!(
                            "[identity] record {} variant {} content_digest changes under a normalisation-equivalent span (base {} != variant {}); raw span bytes are digested",
                            r.ev,
                            k,
                            &base_digest[..12],
                            &rec.content_digest[..12]
                        ));
                    }
                }
                Err(e) => {
                    stable = false;
                    mismatches.push(format!("[identity] record {} variant {}: {}", r.ev, k, e));
                }
            }
        }
    }
    CheckResult {
        check: "identity_span_digest".into(),
        pass: stable,
        engine_pass: BTreeMap::new(),
        parity_ok: true,
        full_outcome_equal_to_base: None,
        mismatches,
    }
}

// ---------------------------------------------------------------- fixture validation

fn validate(f: &FixtureDef) -> Result<(), String> {
    let id = &f.fixture_id;
    match f.property.as_str() {
        "evidence_invariance" | "contradiction_detection" => {}
        o => return Err(format!("{id}: bad property {o}")),
    }
    match (f.check.as_str(), f.property.as_str()) {
        ("outcome", "evidence_invariance") => {
            let e = &f.expected;
            let complete = e.flagged_anchors.is_some()
                && e.anchor_states.is_some()
                && e.witnesses.is_some()
                && e.obligation_states.is_some()
                && e.satisfied_paths.is_some()
                && e.disposition.is_some()
                && e.active_evidence.is_some()
                && e.rejected_count.is_some();
            if !complete {
                return Err(format!("{id}: invariance outcome fixtures must state every expected field"));
            }
        }
        ("outcome", "contradiction_detection") => {
            if f.expected.flagged_anchors.is_none() {
                return Err(format!("{id}: contradiction fixtures must state flagged_anchors"));
            }
        }
        ("span_identity_digest", _) => {
            if f.expected.span_digest_stable.is_none() {
                return Err(format!("{id}: identity fixtures must state span_digest_stable"));
            }
        }
        (c, p) => return Err(format!("{id}: bad check/property {c}/{p}")),
    }
    if f.records.is_empty() {
        return Err(format!("{id}: no records"));
    }
    Ok(())
}

// ---------------------------------------------------------------- receipt

#[derive(Serialize, Debug)]
struct FixtureResult {
    fixture_id: String,
    property: String,
    check_kind: String,
    title: String,
    rule_basis: String,
    reading_dependent: bool,
    pass: bool,
    failing_checks: Vec<String>,
    /// Role-space outcome the engine actually produced for the untransformed base world (flat arm).
    observed_base_outcome: Option<Outcome>,
    /// Engine IDs the rename transform issued for evidence, proposition and path roles (order-reversed).
    rename_probe: Vec<String>,
    checks: Vec<CheckResult>,
}

#[derive(Serialize, Debug)]
struct SourceHash {
    path: String,
    blake3: String,
}

#[derive(Serialize, Debug)]
struct Summary {
    fixtures_total: usize,
    fixtures_pass: usize,
    fixtures_fail: usize,
    fixtures_pass_by_property: BTreeMap<String, (usize, usize)>,
    outcome_checks_total: usize,
    outcome_checks_pass: usize,
    outcome_checks_fail: usize,
    engine_parity_breaks: usize,
    rename_checks_fail: usize,
    reading_dependent_fixtures_fail: usize,
}

#[derive(Serialize, Debug)]
struct Receipt {
    receipt_id: String,
    fixture_set_id: String,
    fixture_file: String,
    fixture_file_blake3: String,
    engine_under_test: String,
    engine_sources: Vec<SourceHash>,
    arms: BTreeMap<String, String>,
    invariance_transforms: Vec<String>,
    summary: Summary,
    results: Vec<FixtureResult>,
}

fn main() -> Result<(), String> {
    // Optional arguments: [fixture_json] [receipt_dir]. Defaults are the committed locations.
    // Negative controls pass their own fixture file and a scratch receipt directory.
    let args: Vec<String> = std::env::args().collect();
    let crate_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let set_dir = crate_dir.join("..");
    let fixture_path = match args.get(1) {
        Some(p) => PathBuf::from(p),
        None => set_dir.join("fixtures").join("osg_e0_evidence_fixtures_v01.json"),
    };
    let receipt_dir = match args.get(2) {
        Some(p) => PathBuf::from(p),
        None => set_dir.join("receipts"),
    };
    let engine_src = crate_dir.join("..").join("..").join("bonsai-05-osg").join("crates").join("osg_engine").join("src");

    let fixture_bytes = fs::read(&fixture_path).map_err(|e| format!("read fixtures: {e}"))?;
    let file: FixtureFile = serde_json::from_slice(&fixture_bytes).map_err(|e| format!("parse fixtures: {e}"))?;
    if file.schema != "osg-e0-evidence-fixtures/v1" {
        return Err(format!("unexpected schema {}", file.schema));
    }
    for f in &file.fixtures {
        validate(f)?;
    }

    let mut results = Vec::new();
    for f in &file.fixtures {
        let mut checks = Vec::new();
        let mut observed_base_outcome = None;
        if f.check == "span_identity_digest" {
            let c = span_identity_check(f);
            checks.push(c);
        } else {
            let mut base_flat: Option<Outcome> = None;
            for spec in variants() {
                let (c, flat_out) = outcome_check(f, base_flat.as_ref(), &spec)?;
                if spec.name == "base" {
                    observed_base_outcome = Some(flat_out.clone());
                    base_flat = Some(flat_out);
                }
                checks.push(c);
            }
        }
        // Probe: which engine identifiers the order-reversing rename actually issued.
        let rm = build_mapping(f, true);
        let mut rename_probe = Vec::new();
        for (kind, set) in role_sets(f) {
            if kind == "ev" || kind == "prop" || kind == "path" {
                for role in set {
                    rename_probe.push(format!("{kind}:{role}->{}", rm.a(kind, &role)));
                }
            }
        }
        let failing: Vec<String> = checks.iter().filter(|c| !c.pass).map(|c| c.check.clone()).collect();
        results.push(FixtureResult {
            fixture_id: f.fixture_id.clone(),
            property: f.property.clone(),
            check_kind: f.check.clone(),
            title: f.title.clone(),
            rule_basis: f.rule_basis.clone(),
            reading_dependent: f.reading_dependent,
            pass: failing.is_empty(),
            failing_checks: failing,
            observed_base_outcome,
            rename_probe,
            checks,
        });
    }

    let mut by_prop: BTreeMap<String, (usize, usize)> = BTreeMap::new();
    let (mut oc_total, mut oc_pass, mut parity_breaks, mut rename_fail, mut reading_fail) = (0, 0, 0, 0, 0);
    for r in &results {
        let e = by_prop.entry(r.property.clone()).or_insert((0, 0));
        if r.pass { e.0 += 1 } else { e.1 += 1 }
        if r.reading_dependent && !r.pass {
            reading_fail += 1;
        }
        for c in &r.checks {
            if r.check_kind == "outcome" {
                oc_total += 1;
                if c.pass { oc_pass += 1; }
                if !c.parity_ok { parity_breaks += 1; }
                if c.check == "rename" && !c.pass { rename_fail += 1; }
            }
        }
    }
    let pass_total = results.iter().filter(|r| r.pass).count();

    let mut arms = BTreeMap::new();
    arms.insert("flat_B1".into(), "CompleteFlatEngine::new(\"B1\") via OperationalEngine".into());
    arms.insert("graph_C0".into(), "IndexedGraphEngine::new(\"C0\") via OperationalEngine".into());
    arms.insert(
        "reference_over_C0_journal".into(),
        "osg_engine::reference::independent_evaluate_journal over the C0 journal; rejected_count taken from C0".into(),
    );

    let mut engine_sources = Vec::new();
    for name in ENGINE_SOURCE_FILES {
        let p = engine_src.join(name);
        let bytes = fs::read(&p).map_err(|e| format!("read {}: {e}", p.display()))?;
        engine_sources.push(SourceHash {
            path: format!("experiments/bonsai-05-osg/crates/osg_engine/src/{name}"),
            blake3: blake3::hash(&bytes).to_hex().to_string(),
        });
    }

    let receipt = Receipt {
        receipt_id: "OSG-E0-RUN-RECEIPT-v01".into(),
        fixture_set_id: file.fixture_set_id.clone(),
        fixture_file: "experiments/osg-e0-evidence-fixtures/fixtures/osg_e0_evidence_fixtures_v01.json".into(),
        fixture_file_blake3: blake3::hash(&fixture_bytes).to_hex().to_string(),
        engine_under_test: "experiments/bonsai-05-osg/crates/osg_engine (OSG-00 Operational State Graph evidence layer)".into(),
        engine_sources,
        arms,
        invariance_transforms: variants().iter().map(|v| v.name.to_string()).collect(),
        summary: Summary {
            fixtures_total: results.len(),
            fixtures_pass: pass_total,
            fixtures_fail: results.len() - pass_total,
            fixtures_pass_by_property: by_prop,
            outcome_checks_total: oc_total,
            outcome_checks_pass: oc_pass,
            outcome_checks_fail: oc_total - oc_pass,
            engine_parity_breaks: parity_breaks,
            rename_checks_fail: rename_fail,
            reading_dependent_fixtures_fail: reading_fail,
        },
        results,
    };

    fs::create_dir_all(&receipt_dir).map_err(|e| e.to_string())?;
    let json = serde_json::to_string_pretty(&receipt).map_err(|e| e.to_string())?;
    fs::write(receipt_dir.join("OSG-E0-RUN-RECEIPT-v01.json"), format!("{json}\n")).map_err(|e| e.to_string())?;
    fs::write(receipt_dir.join("OSG-E0-RUN-RECEIPT-v01.md"), render_markdown(&receipt)).map_err(|e| e.to_string())?;

    let s = &receipt.summary;
    println!("OSG-E0 fixtures: {} total, {} pass, {} fail", s.fixtures_total, s.fixtures_pass, s.fixtures_fail);
    for r in &receipt.results {
        let status = if r.pass { "PASS" } else { "FAIL" };
        let why = if r.pass { String::new() } else { format!("  <- {}", r.failing_checks.join(", ")) };
        println!("{status}  {:<8} {:<22} {}{}", r.fixture_id, r.property, r.title, why);
    }
    println!(
        "outcome checks: {} total, {} pass, {} fail; rename checks failing: {}; engine parity breaks: {}",
        s.outcome_checks_total, s.outcome_checks_pass, s.outcome_checks_fail, s.rename_checks_fail, s.engine_parity_breaks
    );
    println!("receipt: {}", receipt_dir.join("OSG-E0-RUN-RECEIPT-v01.json").display());
    Ok(())
}

fn render_markdown(r: &Receipt) -> String {
    let mut md = String::new();
    md.push_str("# OSG-E0 evidence-fixture run receipt (v01)\n\n");
    md.push_str("Generated by `checker/` (`cargo run --release`). Failures are findings about `osg_engine`, not checker errors.\n\n");
    md.push_str(&format!("- Fixture file blake3: `{}`\n", r.fixture_file_blake3));
    md.push_str("- Engine sources (blake3):\n");
    for s in &r.engine_sources {
        md.push_str(&format!("  - `{}` `{}`\n", s.path, s.blake3));
    }
    md.push_str("\n## Counts\n\n");
    let s = &r.summary;
    md.push_str(&format!("- Fixtures: {} total, {} pass, {} fail\n", s.fixtures_total, s.fixtures_pass, s.fixtures_fail));
    for (p, (pass, fail)) in &s.fixtures_pass_by_property {
        md.push_str(&format!("  - {p}: {pass} pass, {fail} fail\n"));
    }
    md.push_str(&format!(
        "- Outcome checks (fixture x transform): {} total, {} pass, {} fail\n",
        s.outcome_checks_total, s.outcome_checks_pass, s.outcome_checks_fail
    ));
    md.push_str(&format!("- Rename-transform checks failing: {}\n", s.rename_checks_fail));
    md.push_str(&format!("- Engine parity breaks (flat vs graph vs reference): {}\n", s.engine_parity_breaks));
    md.push_str(&format!("- Reading-dependent fixtures failing: {}\n\n", s.reading_dependent_fixtures_fail));
    md.push_str("## Per fixture\n\n| Fixture | Property | Basis | Result | Failing checks |\n|---|---|---|---|---|\n");
    for f in &r.results {
        md.push_str(&format!(
            "| {} | {} | {}{} | {} | {} |\n",
            f.fixture_id,
            f.property,
            f.rule_basis,
            if f.reading_dependent { " (reading-dependent)" } else { "" },
            if f.pass { "PASS" } else { "FAIL" },
            if f.failing_checks.is_empty() { "-".to_string() } else { f.failing_checks.join(", ") }
        ));
    }
    md.push_str("\n## Mismatch detail (failing fixtures)\n\n");
    for f in r.results.iter().filter(|f| !f.pass) {
        md.push_str(&format!("### {} - {}\n\n", f.fixture_id, f.title));
        for c in f.checks.iter().filter(|c| !c.pass) {
            for m in c.mismatches.iter().take(6) {
                md.push_str(&format!("- {}\n", m));
            }
        }
        md.push('\n');
    }
    md
}
