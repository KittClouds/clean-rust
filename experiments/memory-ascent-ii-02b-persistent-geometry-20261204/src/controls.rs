use std::path::Path;
use std::time::Instant;

use memory_ascent_bc1::{
    ChangeSet, Database, DatabaseError, PopulationSnapshot, RelationInput, RelationKind,
    ResourceMutation, RevisionInput, RevisionRef, serialize_population,
};
use serde::Serialize;
use sha2::Digest as _;

use crate::coordinate::resolve_ordinal;
use crate::fixture::Fixture;
use crate::persistence::{
    GenerationState, StoredFixture, inspect_generation, owned_authority, prepare_publication,
    publish,
};

#[derive(Clone, Debug, Serialize)]
pub struct ControlReceipt {
    pub id: String,
    pub status: String,
    pub detail: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct PublicationControls {
    pub receipts: Vec<ControlReceipt>,
    pub stale_publication_mutated_state: bool,
    pub restore_integrity_ok: bool,
    pub restored_active_generation: String,
    pub historical_generation_retained: bool,
    pub restored_quantized_activation_matches: bool,
    pub restored_generation_correspondence_matches: bool,
    pub restored_exact_payload_matches: bool,
    pub q2_state_after_q4_publication: GenerationState,
    pub q2_historical_read_explicitly_allowed: bool,
    pub q4_state_after_publication: GenerationState,
    pub source_change_invalidates_currentness: bool,
    pub retirement_clears_current_but_preserves_history: bool,
    pub q2_prepare_publish_us: u64,
    pub q4_prepare_publish_us: u64,
    pub final_backup_us: u64,
}

pub fn run_publication_controls(
    db_path: &Path,
    fixture: &Fixture,
    stored: &StoredFixture,
    initial_db_backup: &Path,
    final_backup: &Path,
) -> Result<PublicationControls, Box<dyn std::error::Error>> {
    let mut receipts = Vec::new();
    let mut db = Database::open(db_path)?;
    let q2_started = Instant::now();
    let q2 = prepare_publication(&db, fixture, stored, 2, None, true, "")?;
    let first = publish(&mut db, &q2)?;
    let q2_prepare_publish_us = elapsed_us(q2_started);
    receipts.push(ControlReceipt {
        id: "atomic_publish_q2".into(),
        status: "PASS".into(),
        detail: format!(
            "{} resources, {} revisions, {} relations in one commit",
            first.resources_changed, first.revisions_created, first.relations_created
        ),
    });
    let replay = publish(&mut db, &q2)?;
    let retry_ok = replay.replayed && replay.commit_id == first.commit_id;
    let mut conflicting = q2.clone();
    conflicting.change.resources[0].revision.payload.push(0x7f);
    let conflict = db.apply_change_with_read_set(&conflicting.change, &conflicting.read_set);
    let conflict_ok = matches!(conflict, Err(DatabaseError::IdempotencyConflict(_)));
    receipts.push(ControlReceipt {
        id: "idempotent_retry_and_conflicting_binding".into(),
        status: if retry_ok && conflict_ok {
            "PASS"
        } else {
            "FAIL"
        }
        .into(),
        detail: format!(
            "same request replayed={retry_ok}; conflicting request rejected={conflict_ok}"
        ),
    });

    // Prepare two compare-and-swap publications against the same active head.
    let q2_head = q2.generation.clone();
    let q4_started = Instant::now();
    let q4 = prepare_publication(&db, fixture, stored, 4, Some(q2_head.clone()), false, "")?;
    let q4_preparation_us = elapsed_us(q4_started);
    let race = prepare_publication(&db, fixture, stored, 4, Some(q2_head), false, "race")?;
    let q4_publish_started = Instant::now();
    publish(&mut db, &q4)?;
    let q4_prepare_publish_us = q4_preparation_us.saturating_add(elapsed_us(q4_publish_started));
    let before_race = db.counts()?;
    let stale_result = publish(&mut db, &race);
    let after_race = db.counts()?;
    let stale_ok = matches!(stale_result, Err(DatabaseError::StaleReadSet { .. }))
        && before_race == after_race;
    receipts.push(ControlReceipt {
        id: "competing_generation_compare_and_swap".into(),
        status: if stale_ok { "PASS" } else { "FAIL" }.into(),
        detail: format!(
            "winner={} remains active; stale candidate rejected without state delta",
            q4.generation.revision_id
        ),
    });

    let source_receipt = stale_source_control(fixture, stored, initial_db_backup)?;
    receipts.push(source_receipt);
    let membership_receipt = membership_change_control(fixture, stored, initial_db_backup)?;
    receipts.push(membership_receipt);

    let resolved_q4 = resolve_ordinal(&db, &q4.generation, &stored.active_resource, 0, false)?;
    let missing_generation = RevisionRef::new("ma:vector:generation:unknown", "unknown-v1");
    let rejected_wrong_generation =
        resolve_ordinal(&db, &missing_generation, &stored.active_resource, 0, true)?;
    let wrong_generation_rejected = resolved_q4.entry.is_some()
        && rejected_wrong_generation.state == GenerationState::Unavailable
        && rejected_wrong_generation.entry.is_none();
    receipts.push(ControlReceipt {
        id: "generation_scoped_coordinate_identity".into(),
        status: if wrong_generation_rejected {
            "PASS"
        } else {
            "FAIL"
        }
        .into(),
        detail: format!(
            "q4 ordinal 0 resolved={}; unknown generation state={:?}",
            resolved_q4.entry.is_some(),
            rejected_wrong_generation.state
        ),
    });

    let q2_inspection = inspect_generation(&db, &q2.generation, &stored.active_resource)?;
    let q4_inspection = inspect_generation(&db, &q4.generation, &stored.active_resource)?;
    let explicit_history_ok = q2_inspection.state == GenerationState::Stale
        && !q2_inspection.readable(false)
        && q2_inspection.readable(true)
        && q4_inspection.state == GenerationState::Current
        && q4_inspection.readable(false);
    receipts.push(ControlReceipt {
        id: "current_versus_explicit_historical_read".into(),
        status: if explicit_history_ok { "PASS" } else { "FAIL" }.into(),
        detail: format!(
            "q4={:?}; q2={:?}; historical opt-in={}",
            q4_inspection.state,
            q2_inspection.state,
            q2_inspection.readable(true)
        ),
    });

    let active = db
        .get_resource(&stored.active_resource)?
        .ok_or("active generation missing")?;
    let q4_is_active = active.current_revision_id == q4.active.revision_id;
    let q2_retained = db.get_revision(&q2.generation).is_ok();
    let backup_started = Instant::now();
    db.create_backup(final_backup)?;
    let final_backup_us = elapsed_us(backup_started);
    drop(db);
    let restored = Database::open(final_backup)?;
    let integrity_ok = restored.integrity_check()?.is_ok();
    let restored_active = restored
        .get_resource(&stored.active_resource)?
        .ok_or("restored active generation missing")?;
    let active_ref = RevisionRef::new(&stored.active_resource, restored_active.current_revision_id);
    let restored_active_generation =
        serde_json::from_slice::<serde_json::Value>(&restored.get_revision(&active_ref)?.payload)?
            ["generation"]["resource_id"]
            .as_str()
            .unwrap_or_default()
            .to_owned();
    let restored_q4 = restored.get_revision(&q4.quantized)?;
    let expected = owned_authority(&fixture.header);
    let activated = phoenix_turboquant_owned::VerifiedQuantizedIndex::open_owned_bytes(
        &restored_q4.payload,
        Some(expected),
    )?;
    let restored_quantized_activation_matches =
        activated.len() == fixture.rows.len() && activated.bits() == 4;
    let restored_inspection =
        inspect_generation(&restored, &q4.generation, &stored.active_resource)?;
    let restored_coordinate = resolve_ordinal(
        &restored,
        &q4.generation,
        &stored.active_resource,
        2048,
        false,
    )?;
    let restored_generation_correspondence_matches = restored_inspection.state
        == GenerationState::Current
        && restored_inspection.entry_count == fixture.rows.len()
        && restored_coordinate.entry.as_ref().is_some_and(|entry| {
            entry.ordinal == 2048
                && entry.source
                    == fixture.sources[(fixture.rows[2048].source_id - 1) as usize].reference
        });
    let restored_exact = restored.get_revision(&stored.exact)?;
    let expected_exact_digest: [u8; 32] =
        sha2::Sha256::digest(std::fs::read(&fixture.exact_path)?).into();
    let restored_exact_payload_matches = restored_exact.payload_digest == expected_exact_digest
        && restored_exact.payload.len() as u64 == restored_exact.payload_length;
    receipts.push(ControlReceipt {
        id: "backup_restore_and_reactivation".into(),
        status: if integrity_ok
            && restored_quantized_activation_matches
            && restored_generation_correspondence_matches
            && restored_exact_payload_matches
            && q4_is_active
            && q2_retained
        {
            "PASS"
        } else {
            "FAIL"
        }
        .into(),
        detail: format!(
            "integrity={integrity_ok}; active-q4={q4_is_active}; historical-q2={q2_retained}; restored-index={restored_quantized_activation_matches}; correspondence={restored_generation_correspondence_matches}; exact={restored_exact_payload_matches}"
        ),
    });
    let source_change_invalidates_currentness =
        stale_current_source_control(fixture, stored, final_backup, &q4.generation)?;
    receipts.push(ControlReceipt {
        id: "source_revision_change_marks_generation_stale".into(),
        status: if source_change_invalidates_currentness { "PASS" } else { "FAIL" }.into(),
        detail: "a valid replacement source revision leaves the vector generation historically readable but no longer current".into(),
    });
    let retirement_clears_current_but_preserves_history =
        retire_active_generation(stored, final_backup, &q4.generation, &q2.generation)?;
    receipts.push(ControlReceipt {
        id: "retirement_clears_current_without_reviving_history".into(),
        status: if retirement_clears_current_but_preserves_history { "PASS" } else { "FAIL" }.into(),
        detail: "retirement removes active serving state; q4 and previously superseded q2 remain accessible only in explicit historical mode".into(),
    });
    Ok(PublicationControls {
        receipts,
        stale_publication_mutated_state: !stale_ok,
        restore_integrity_ok: integrity_ok,
        restored_active_generation,
        historical_generation_retained: q2_retained,
        restored_quantized_activation_matches,
        restored_generation_correspondence_matches,
        restored_exact_payload_matches,
        q2_state_after_q4_publication: q2_inspection.state,
        q2_historical_read_explicitly_allowed: q2_inspection.readable(true),
        q4_state_after_publication: q4_inspection.state,
        source_change_invalidates_currentness,
        retirement_clears_current_but_preserves_history,
        q2_prepare_publish_us,
        q4_prepare_publish_us,
        final_backup_us,
    })
}

fn stale_current_source_control(
    fixture: &Fixture,
    stored: &StoredFixture,
    backup: &Path,
    generation: &RevisionRef,
) -> Result<bool, Box<dyn std::error::Error>> {
    let path = backup.with_file_name("stale-current-source-control.sqlite");
    std::fs::copy(backup, &path)?;
    let mut db = Database::open(&path)?;
    let source = &fixture.sources[0];
    let mut payload = source.bytes.clone();
    payload.extend_from_slice(b"currentness-probe\r\n");
    db.apply_change(&ChangeSet {
        commit_id: "ii02b:control:currentness-source-change".into(),
        idempotency_key: "ii02b:control:currentness-source-change".into(),
        resources: vec![ResourceMutation {
            resource_id: source.reference.resource_id.clone(),
            expected_current: Some(source.reference.clone()),
            revision: RevisionInput {
                revision_id: "source-currentness-probe-v2".into(),
                format_id: "text/utf-8".into(),
                schema_id: "memory-ascent/synthetic-source/v1".into(),
                payload,
            },
        }],
        relations: Vec::new(),
    })?;
    let inspected = inspect_generation(&db, generation, &stored.active_resource)?;
    Ok(inspected.state == GenerationState::Stale
        && inspected.readable(true)
        && !inspected.readable(false))
}

fn retire_active_generation(
    stored: &StoredFixture,
    backup: &Path,
    current_generation: &RevisionRef,
    superseded_generation: &RevisionRef,
) -> Result<bool, Box<dyn std::error::Error>> {
    let path = backup.with_file_name("retirement-control.sqlite");
    std::fs::copy(backup, &path)?;
    let mut db = Database::open(&path)?;
    let active_resource = db
        .get_resource(&stored.active_resource)?
        .ok_or("active pointer missing before retirement")?;
    let active_head =
        RevisionRef::new(&stored.active_resource, active_resource.current_revision_id);
    let active_value: serde_json::Value =
        serde_json::from_slice(&db.get_revision(&active_head)?.payload)?;
    if active_value["generation"]["resource_id"].as_str()
        != Some(current_generation.resource_id.as_str())
        || active_value["generation"]["revision_id"].as_str()
            != Some(current_generation.revision_id.as_str())
    {
        return Ok(false);
    }
    let retired = RevisionRef::new(&stored.active_resource, "active-retired-v1");
    db.apply_change(&ChangeSet {
        commit_id: "ii02b:control:retire-active-generation".into(),
        idempotency_key: "ii02b:control:retire-active-generation".into(),
        resources: vec![ResourceMutation {
            resource_id: stored.active_resource.clone(),
            expected_current: Some(active_head),
            revision: RevisionInput {
                revision_id: retired.revision_id,
                format_id: "application/vnd.memory-ascent.active-vector-generation.v1+json".into(),
                schema_id: "memory-ascent/ii-02b/active/v1".into(),
                payload: serde_json::to_vec(&serde_json::json!({
                    "schema": "memory-ascent/ii-02b/active-vector-generation/v1",
                    "state": "retired"
                }))?,
            },
        }],
        relations: Vec::new(),
    })?;
    let current_after = inspect_generation(&db, current_generation, &stored.active_resource)?;
    let prior_after = inspect_generation(&db, superseded_generation, &stored.active_resource)?;
    Ok(current_after.state == GenerationState::Stale
        && prior_after.state == GenerationState::Stale
        && current_after.readable(true)
        && prior_after.readable(true)
        && !current_after.readable(false)
        && !prior_after.readable(false))
}

fn elapsed_us(start: Instant) -> u64 {
    start.elapsed().as_micros().min(u128::from(u64::MAX)) as u64
}

fn stale_source_control(
    fixture: &Fixture,
    stored: &StoredFixture,
    backup: &Path,
) -> Result<ControlReceipt, Box<dyn std::error::Error>> {
    let path = backup.with_file_name("stale-source-control.sqlite");
    std::fs::copy(backup, &path)?;
    let mut db = Database::open(&path)?;
    let pending = prepare_publication(&db, fixture, stored, 2, None, true, "stale-source")?;
    let source = &fixture.sources[0];
    let mut payload = source.bytes.clone();
    payload.extend_from_slice(b"source-replacement\r\n");
    db.apply_change(&ChangeSet {
        commit_id: "ii02b:control:source-replacement".into(),
        idempotency_key: "ii02b:control:source-replacement".into(),
        resources: vec![ResourceMutation {
            resource_id: source.reference.resource_id.clone(),
            expected_current: Some(source.reference.clone()),
            revision: RevisionInput {
                revision_id: "source-replacement-v2".into(),
                format_id: "text/utf-8".into(),
                schema_id: "memory-ascent/synthetic-source/v1".into(),
                payload,
            },
        }],
        relations: Vec::new(),
    })?;
    let before = db.counts()?;
    let result = super::persistence::publish(&mut db, &pending);
    let after = db.counts()?;
    let pass = matches!(result, Err(DatabaseError::StaleReadSet { .. })) && before == after;
    Ok(ControlReceipt {
        id: "source_replacement_during_construction".into(),
        status: if pass { "PASS" } else { "FAIL" }.into(),
        detail: "candidate pinned source-v1; source-v2 won before publication; stale read-set prevented vector publication".into(),
    })
}

fn membership_change_control(
    fixture: &Fixture,
    stored: &StoredFixture,
    backup: &Path,
) -> Result<ControlReceipt, Box<dyn std::error::Error>> {
    let path = backup.with_file_name("membership-control.sqlite");
    std::fs::copy(backup, &path)?;
    let mut db = Database::open(&path)?;
    let pending = prepare_publication(&db, fixture, stored, 2, None, true, "stale-membership")?;
    let mut members: Vec<_> = fixture
        .sources
        .iter()
        .map(|source| source.reference.clone())
        .collect();
    let added = RevisionRef::new("ma:source:synthetic:added", "source-added-v1");
    members.push(added.clone());
    let population_payload = serialize_population(&PopulationSnapshot {
        format_version: 1,
        collection: RevisionRef::new(&stored.population.resource_id, "members-v2"),
        members,
    })?;
    db.apply_change(&ChangeSet {
        commit_id: "ii02b:control:membership-addition".into(),
        idempotency_key: "ii02b:control:membership-addition".into(),
        resources: vec![
            ResourceMutation {
                resource_id: added.resource_id.clone(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: added.revision_id.clone(),
                    format_id: "text/utf-8".into(),
                    schema_id: "memory-ascent/synthetic-source/v1".into(),
                    payload: fixture.sources[0].bytes.clone(),
                },
            },
            ResourceMutation {
                resource_id: stored.population.resource_id.clone(),
                expected_current: Some(stored.population.clone()),
                revision: RevisionInput {
                    revision_id: "members-v2".into(),
                    format_id: "application/vnd.memory-ascent.population-snapshot.v1+json".into(),
                    schema_id: "memory-ascent/population/v1".into(),
                    payload: population_payload,
                },
            },
        ],
        relations: vec![RelationInput {
            relation_id: "ii02b:control:population-added-member".into(),
            kind: RelationKind::DependsOn,
            from: RevisionRef::new(&stored.population.resource_id, "members-v2"),
            to: added,
        }],
    })?;
    let before = db.counts()?;
    let result = super::persistence::publish(&mut db, &pending);
    let after = db.counts()?;
    let pass = matches!(result, Err(DatabaseError::StaleReadSet { .. })) && before == after;
    Ok(ControlReceipt {
        id: "population_addition_during_construction".into(),
        status: if pass { "PASS" } else { "FAIL" }.into(),
        detail: "candidate pinned members-v1; membership-v2 added a source before publication; stale read-set rejected candidate".into(),
    })
}
