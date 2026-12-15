use orraea_foundation::{
    AccessTier, Database, DatabaseMemoryExt, DatabaseMindExt, DependencyEdgeRecord, DependencyRole,
    EvidentialState, Family, FamilyData, Lifecycle, MaintainedArtifactRecord, MaintenanceState,
    OrganizationalKind, PinMode, RecordEnvelope, RecordKey, RecordMutation, RecordRef, RequestActor,
    TypedChangeSet,
};
use orraea_recall::{OutputProfile, RecallRequest, build_domain_representations, execute_recall};
use serde::{Deserialize, Serialize};

use crate::types::{MindError, now_unix_ms, sha256_hex};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "template", rename_all = "snake_case")]
pub enum ViewDomainTemplate {
    ScientificLibraryCampaign { campaign_id: Option<String> },
    ScientistNotebookWorkspace { author_filter: Option<String> },
    FoxglovePerspectiveView {
        branch_id: String,
        holder_id: Option<String>,
        max_disclosure_ordinal: Option<u64>,
        include_world_truth: bool,
    },
    AgentMemoryProfile { include_historical: bool },
    LifeboatProjectView { project_id: String },
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ViewDefinition {
    pub view_local_id: String,
    pub title: String,
    pub template: ViewDomainTemplate,
    pub audience_access_tier: AccessTier,
    pub families: Vec<Family>,
    pub max_items: usize,
    pub include_supporting_evidence: bool,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ViewEntryItem {
    pub reference: RecordRef,
    pub family: Family,
    pub lifecycle: Lifecycle,
    pub title: String,
    pub owner_principal_id: String,
    pub is_current: bool,
    pub summary_snippet: String,
    pub relation_count: usize,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct MaterializedViewPayload {
    pub view_id: String,
    pub domain_id: String,
    pub definition: ViewDefinition,
    pub construction_implementation_id: String,
    pub input_digest: String,
    pub item_count: usize,
    pub counts_by_lifecycle: Vec<(String, usize)>,
    pub items: Vec<ViewEntryItem>,
    pub rendered_text: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ViewReadResult {
    pub view_ref: RecordRef,
    pub maintenance_state: MaintenanceState,
    pub current_ready: bool,
    pub payload: MaterializedViewPayload,
    pub elapsed_micros: u64,
}

const VIEW_BUILDER_IMPL: &str = "orraea-mind/mental-atlas-v1";

pub fn view_create(
    db: &mut Database,
    actor: &RequestActor,
    def: &ViewDefinition,
    idempotency_key: &str,
) -> Result<ViewReadResult, MindError> {
    materialize_view_internal(db, actor, def, None, None, idempotency_key)
}

pub fn view_refresh(
    db: &mut Database,
    actor: &RequestActor,
    view_local_id: &str,
    expected_prior_rev: Option<&str>,
    idempotency_key: &str,
) -> Result<ViewReadResult, MindError> {
    let key = RecordKey::new(&actor.domain_id, view_local_id);
    let current = db.read_current(actor, &key)?;
    let prior: MaterializedViewPayload = serde_json::from_slice(&current.payload)
        .map_err(|e| MindError::InvalidInput(format!("corrupt view payload: {e}")))?;
    let expected_rev = expected_prior_rev.map(str::to_owned).or(Some(current.revision_id));
    materialize_view_internal(
        db,
        actor,
        &prior.definition,
        expected_rev.as_deref(),
        Some(&prior.input_digest),
        idempotency_key,
    )
}

/// Fail-closed view read: checks dependency readiness & maintained state BEFORE returning `current_ready = true`.
/// Stale or invalidated views are NEVER falsely served as current!
pub fn view_read(
    db: &Database,
    actor: &RequestActor,
    view_local_id: &str,
    allow_stale: bool,
) -> Result<ViewReadResult, MindError> {
    let t0 = std::time::Instant::now();
    let key = RecordKey::new(&actor.domain_id, view_local_id);
    let rec = db.read_current(actor, &key)?;
    let payload: MaterializedViewPayload = serde_json::from_slice(&rec.payload)
        .map_err(|e| MindError::InvalidInput(format!("invalid materialized view payload: {e}")))?;
    let view_ref = RecordRef {
        key: rec.key.clone(),
        revision_id: rec.revision_id.clone(),
    };

    // Check explicit maintained_artifact_state AND verify live dependency digests / permissions!
    let mut state = db
        .read_maintained_artifact(actor, &actor.domain_id, &rec.key.physical_id())?
        .map_or(MaintenanceState::RevalidationRequired, |m| m.maintenance_state);

    if state == MaintenanceState::Current {
        let deps = db.list_dependencies_of(actor, &view_ref)?;
        for d in deps {
            if let Some(tk) = d.target_key {
                match db.read_current(actor, &tk) {
                    Ok(cur) => {
                        if let Some(pinned_rev) = d.target_revision_id
                            && cur.revision_id != pinned_rev
                        {
                            state = MaintenanceState::Stale;
                            break;
                        }
                        if matches!(
                            cur.envelope.lifecycle,
                            Lifecycle::Withdrawn | Lifecycle::Rejected
                        ) {
                            state = MaintenanceState::Stale;
                            break;
                        }
                    }
                    Err(_) => {
                        state = MaintenanceState::Unavailable;
                        break;
                    }
                }
            }
        }
    }

    let current_ready = state == MaintenanceState::Current;
    if !current_ready && !allow_stale {
        return Err(MindError::StaleConflict(format!(
            "maintained view '{}' is {:?} and cannot be served as current without refresh",
            view_local_id, state
        )));
    }

    Ok(ViewReadResult {
        view_ref,
        maintenance_state: state,
        current_ready,
        payload,
        elapsed_micros: t0.elapsed().as_micros() as u64,
    })
}

fn materialize_view_internal(
    db: &mut Database,
    actor: &RequestActor,
    def: &ViewDefinition,
    expected_prior_rev: Option<&str>,
    prior_digest: Option<&str>,
    idempotency_key: &str,
) -> Result<ViewReadResult, MindError> {
    let t0 = std::time::Instant::now();
    let dom = &actor.domain_id;

    // 1. Acquire candidate records cleanly through Architecture of Recall / Bedrock respecting ACLs & Foxglove perspectives!
    let mut items = Vec::new();
    let mut digest_inputs = vec![serde_json::to_string(def).unwrap_or_default()];

    let raw_recs: Vec<(orraea_foundation::StoredRecord, bool)> = match &def.template {
        ViewDomainTemplate::FoxglovePerspectiveView {
            branch_id,
            holder_id,
            max_disclosure_ordinal,
            include_world_truth,
        } => {
            // Ensure contextual entries exist, then execute Recall with FoxglovePerspective boundary!
            let _ = build_domain_representations(
                db,
                actor,
                &format!("atlas-{}", idempotency_key),
                None,
                false,
            );
            let mut req = RecallRequest::simple(dom, "");
            req.profile = OutputProfile::FoxglovePerspective;
            req.branch_id = Some(branch_id.clone());
            req.families = def.families.clone();
            req.temporal.holder_id = holder_id.clone();
            req.temporal.max_disclosure_ordinal = *max_disclosure_ordinal;
            req.temporal.include_world_truth = *include_world_truth;
            req.budgets.enable_numerical = false;
            req.budgets.max_candidates_per_organ = def.max_items.max(16);
            let pkt = execute_recall(db, actor, &req, None, None)?;
            let mut v = Vec::new();
            for cand in pkt.ranked_candidates {
                if let Ok(rec) = db.read_record(
                    actor,
                    &RecordRef {
                        key: cand.key,
                        revision_id: cand.revision_id,
                    },
                ) {
                    v.push((rec, cand.is_current));
                }
            }
            v
        }
        _ => {
            let summaries = db.list_records(actor, dom, None, None, 2_000)?;
            let mut v = Vec::new();
            let include_hist = matches!(
                def.template,
                ViewDomainTemplate::AgentMemoryProfile {
                    include_historical: true
                }
            );
            for s in summaries {
                if s.key.local_id == def.view_local_id {
                    continue;
                }
                if !def.families.is_empty() && !def.families.contains(&s.family) {
                    continue;
                }
                let revs = if include_hist {
                    db.history(actor, &s.key).unwrap_or_else(|_| vec![s.revision_id.clone()])
                } else {
                    vec![s.revision_id.clone()]
                };
                for rv in revs {
                    let is_cur = rv == s.revision_id;
                    if let Ok(rec) = db.read_record(
                        actor,
                        &RecordRef {
                            key: s.key.clone(),
                            revision_id: rv,
                        },
                    ) {
                        v.push((rec, is_cur));
                    }
                }
            }
            v
        }
    };

    let mut counts: std::collections::BTreeMap<String, usize> = std::collections::BTreeMap::new();
    let mut deps_to_register = Vec::new();
    let rev_id = format!(
        "{}-v-{}-{}",
        def.view_local_id,
        now_unix_ms(),
        &sha256_hex(idempotency_key.as_bytes())[..8]
    );
    let view_key = RecordKey::new(dom, &def.view_local_id);

    for (rec, is_cur) in raw_recs {
        // Section 41 isolation: shared view NEVER absorbs Private or Sealed inputs!
        if def.audience_access_tier == AccessTier::DomainShared
            && rec.envelope.access_tier != AccessTier::DomainShared
        {
            continue;
        }
        if matches!(
            rec.envelope.family_data,
            FamilyData::Organizational {
                kind: OrganizationalKind::KnowledgeView,
                ..
            }
        ) {
            continue;
        }
        if let ViewDomainTemplate::ScientificLibraryCampaign {
            campaign_id: Some(cid),
        } = &def.template
        {
            let matches_camp = match &rec.envelope.family_data {
                FamilyData::Scientific { campaign_id, .. } => campaign_id.as_deref() == Some(cid.as_str()),
                _ => String::from_utf8_lossy(&rec.payload).contains(cid),
            };
            if !matches_camp {
                continue;
            }
        }
        if let ViewDomainTemplate::ScientistNotebookWorkspace {
            author_filter: Some(auth),
        } = &def.template
            && rec.envelope.owner_principal_id != *auth
        {
            continue;
        }

        if items.len() >= def.max_items.max(1) {
            break;
        }

        let lc_label = rec.envelope.lifecycle.as_str().to_owned();
        *counts.entry(lc_label).or_insert(0) += 1;

        let rr = RecordRef {
            key: rec.key.clone(),
            revision_id: rec.revision_id.clone(),
        };
        let rel_cnt = db.relations_from_record(actor, &rr).map_or(0, |r| r.len());
        let raw_txt = String::from_utf8_lossy(&rec.payload);
        let snippet = raw_txt.chars().take(240).collect::<String>();

        digest_inputs.push(format!("{}:{}:{}", rec.key.local_id, rec.revision_id, rec.payload_digest));
        deps_to_register.push(DependencyEdgeRecord {
            edge_id: format!(
                "dep-view-{}",
                sha256_hex(format!("{}:{}:{}:{}", def.view_local_id, rev_id, rec.key.local_id, rec.revision_id).as_bytes())[..16].to_owned()
            ),
            domain_id: dom.clone(),
            dependent_kind: "view".into(),
            dependent_key: view_key.clone(),
            dependent_revision_id: rev_id.clone(),
            dep_role: DependencyRole::Consumed,
            pin_mode: PinMode::CurrentHead,
            target_key: Some(rec.key.clone()),
            target_revision_id: Some(rec.revision_id.clone()),
            target_domain_scope: None,
            target_family: Some(rec.envelope.family_data.family()),
            negative_predicate: None,
            expected_absence_count: None,
            policy_version: 1,
            active: true,
            created_commit_id: format!("c-vdep-{rev_id}"),
        });

        items.push(ViewEntryItem {
            reference: rr,
            family: rec.envelope.family_data.family(),
            lifecycle: rec.envelope.lifecycle,
            title: rec.envelope.title,
            owner_principal_id: rec.envelope.owner_principal_id,
            is_current: is_cur,
            summary_snippet: snippet,
            relation_count: rel_cnt,
        });
    }

    let input_digest = sha256_hex(digest_inputs.join("|").as_bytes());
    let mut rendered_lines = vec![format!("# {} ({:?})", def.title, def.template)];
    for it in &items {
        rendered_lines.push(format!(
            "- [{} | {} | {:?} | owner={} | cur={}] {}: {}",
            it.reference.key.local_id,
            it.reference.revision_id,
            it.lifecycle,
            it.owner_principal_id,
            it.is_current,
            it.title,
            it.summary_snippet
        ));
    }

    let payload = MaterializedViewPayload {
        view_id: def.view_local_id.clone(),
        domain_id: dom.clone(),
        definition: def.clone(),
        construction_implementation_id: VIEW_BUILDER_IMPL.into(),
        input_digest: input_digest.clone(),
        item_count: items.len(),
        counts_by_lifecycle: counts.into_iter().collect(),
        items,
        rendered_text: rendered_lines.join("\n"),
    };

    let bytes = serde_json::to_vec(&payload).map_err(|e| MindError::InvalidInput(e.to_string()))?;
    let (holder_id, disc_ord, branch_id) = match &def.template {
        ViewDomainTemplate::FoxglovePerspectiveView {
            branch_id,
            holder_id,
            max_disclosure_ordinal,
            ..
        } => (holder_id.clone(), *max_disclosure_ordinal, Some(branch_id.clone())),
        _ => (None, None, None),
    };

    db.publish(
        actor,
        &TypedChangeSet {
            commit_id: format!("c-view-{idempotency_key}"),
            idempotency_key: idempotency_key.to_owned(),
            records: vec![RecordMutation {
                key: view_key.clone(),
                revision_id: rev_id.clone(),
                expected_current_revision_id: expected_prior_rev.map(str::to_owned),
                format_id: "application/json".into(),
                schema_id: "orraea/knowledge-view/v1".into(),
                payload: bytes,
                envelope: RecordEnvelope {
                    schema_version: 1,
                    lifecycle: Lifecycle::Proposed,
                    access_tier: def.audience_access_tier,
                    owner_principal_id: actor.principal_id.clone(),
                    branch_id: branch_id.clone(),
                    title: def.title.clone(),
                    family_data: FamilyData::Organizational {
                        kind: OrganizationalKind::KnowledgeView,
                        collection_id: Some(def.view_local_id.clone()),
                        title: def.title.clone(),
                        view_contract: Some(format!("{VIEW_BUILDER_IMPL}::{}", rev_id)),
                        members: payload.items.iter().map(|i| i.reference.clone()).collect(),
                        maintained_by: Some(actor.principal_id.clone()),
                    },
                    authority_evidence: None,
                    authority_rationale: Some(format!("Maintained view built by {VIEW_BUILDER_IMPL}")),
                },
                source_bindings: vec![],
                temporal_coordinates: vec![],
            }],
            relations: vec![],
            cross_domain_grants: vec![],
            external_references: vec![],
            legacy_mappings: vec![],
        },
    )?;

    if let Some(prev_r) = expected_prior_rev {
        let _ = db.deactivate_dependency_edges_for_dependent(
            actor,
            &RecordRef {
                key: view_key.clone(),
                revision_id: prev_r.to_owned(),
            },
        );
    }
    db.register_dependency_edges(actor, &deps_to_register)?;
    db.upsert_maintained_artifact_cas(
        actor,
        &MaintainedArtifactRecord {
            artifact_key: view_key.physical_id(),
            domain_id: dom.clone(),
            key: view_key.clone(),
            revision_id: rev_id.clone(),
            artifact_kind: "view".into(),
            maintenance_state: MaintenanceState::Current,
            evidential_state: None::<EvidentialState>,
            stale_reason: None,
            input_digest,
            access_tier: def.audience_access_tier,
            owner_principal_id: actor.principal_id.clone(),
            branch_id,
            holder_id,
            disclosure_ordinal: disc_ord,
            updated_unix_ms: now_unix_ms(),
            commit_id: format!("c-mview-{idempotency_key}"),
        },
        prior_digest,
    )?;

    Ok(ViewReadResult {
        view_ref: RecordRef {
            key: view_key,
            revision_id: rev_id,
        },
        maintenance_state: MaintenanceState::Current,
        current_ready: true,
        payload,
        elapsed_micros: t0.elapsed().as_micros() as u64,
    })
}
