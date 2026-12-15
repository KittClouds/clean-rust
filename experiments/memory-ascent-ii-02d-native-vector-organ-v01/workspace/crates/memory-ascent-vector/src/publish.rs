//! Atomic publication and retirement. Publication establishes the generation, its
//! representations, the population inventory, the consumed dependencies, the active pointer and the
//! commit receipt in one SQLite transaction, guarded by the expected read-set.

use memory_ascent_bc1::{
    ChangeSet, CommitReceipt, Database, DatabaseError, ResourceHeadExpectation, ResourceMutation,
    RevisionInput, RevisionRef,
};
use serde::Serialize;

use crate::build::{active_resource, BuiltGeneration};
use crate::error::{OrganError, Result};
use crate::identity::NumericalSpaceId;
use crate::passport::{ActivePointer, ACTIVE_FORMAT, ACTIVE_SCHEMA};

#[derive(Clone, Debug, Serialize)]
pub struct PublicationReceipt {
    pub generation: RevisionRef,
    pub active: RevisionRef,
    pub commit_id: String,
    pub replayed: bool,
    pub resources_changed: usize,
    pub revisions_created: usize,
    pub relations_created: usize,
}

fn map_error(error: DatabaseError) -> OrganError {
    match error {
        DatabaseError::StaleReadSet { .. }
        | DatabaseError::StaleRevision { .. }
        | DatabaseError::ResourceAlreadyExists(_)
        | DatabaseError::RevisionAlreadyExists(_)
        | DatabaseError::RelationAlreadyExists(_)
        | DatabaseError::IdempotencyConflict(_) => {
            OrganError::PublicationRefused(error.to_string())
        }
        other => OrganError::Database(other),
    }
}

fn receipt(built: &BuiltGeneration, commit: &CommitReceipt) -> PublicationReceipt {
    PublicationReceipt {
        generation: built.generation.clone(),
        active: built.active.clone(),
        commit_id: commit.commit_id.clone(),
        replayed: commit.replayed,
        resources_changed: commit.resources_changed,
        revisions_created: commit.revisions_created,
        relations_created: commit.relations_created,
    }
}

/// Publishes a constructed generation and makes it the active pointer for its space.
///
/// Refused publication (a changed source revision, population, representation or active head)
/// leaves the store unchanged.
pub fn publish_generation(
    db: &mut Database,
    built: &BuiltGeneration,
) -> Result<PublicationReceipt> {
    let commit = db
        .apply_change_with_read_set(&built.change, &built.read_set)
        .map_err(map_error)?;
    Ok(receipt(built, &commit))
}

/// Fault-injection publication: the transaction is interrupted before commit.
#[cfg(feature = "test-fault-injection")]
pub fn publish_generation_crash_before_commit(
    db: &mut Database,
    built: &BuiltGeneration,
) -> Result<PublicationReceipt> {
    let commit = db
        .apply_change_with_read_set_crash_before_commit(&built.change, &built.read_set)
        .map_err(map_error)?;
    Ok(receipt(built, &commit))
}

/// Retires the active pointer of a numerical space. Its generations become STALE, and their
/// immutable passports, representations and history are kept.
pub fn retire_active(db: &mut Database, space_id: &NumericalSpaceId) -> Result<CommitReceipt> {
    let resource = active_resource(space_id);
    let head = db.get_resource(&resource)?.ok_or_else(|| {
        OrganError::PublicationRefused("no active pointer exists to retire".into())
    })?;
    let previous = RevisionRef::new(resource.clone(), head.current_revision_id.clone());
    let previous_pointer: ActivePointer =
        serde_json::from_slice(&db.get_revision(&previous)?.payload)?;
    if previous_pointer.generation.is_none() {
        return Err(OrganError::PublicationRefused(
            "the numerical space is already retired".into(),
        ));
    }
    let sequence = previous_pointer.sequence + 1;
    let payload = serde_json::to_vec(&ActivePointer {
        schema: ACTIVE_SCHEMA.into(),
        space_id: space_id.to_hex(),
        sequence,
        generation: None,
        generation_id: None,
    })?;
    let change = ChangeSet {
        commit_id: format!("vector:active:{}:retire:{sequence}", space_id.to_hex()),
        idempotency_key: format!("vector:active:{}:retire:{sequence}:v1", space_id.to_hex()),
        resources: vec![ResourceMutation {
            resource_id: resource.clone(),
            expected_current: Some(previous.clone()),
            revision: RevisionInput {
                revision_id: format!("{resource}:{sequence}"),
                format_id: ACTIVE_FORMAT.into(),
                schema_id: ACTIVE_SCHEMA.into(),
                payload,
            },
        }],
        relations: Vec::new(),
    };
    let read_set = vec![ResourceHeadExpectation::new(
        resource,
        Some(previous.revision_id.clone()),
    )];
    db.apply_change_with_read_set(&change, &read_set)
        .map_err(map_error)
}
