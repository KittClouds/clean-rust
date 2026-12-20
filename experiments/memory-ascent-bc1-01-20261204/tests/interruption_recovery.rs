use std::process::Command;

use memory_ascent_bc1::{ChangeSet, Database, ResourceMutation, RevisionInput, RevisionRef};

fn interrupted_change() -> ChangeSet {
    ChangeSet {
        commit_id: "interrupted-commit".into(),
        idempotency_key: "interrupted-idempotency-key".into(),
        resources: vec![ResourceMutation {
            resource_id: "interrupted-resource".into(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: "interrupted-revision".into(),
                format_id: "application/octet-stream".into(),
                schema_id: "raw/v1".into(),
                payload: vec![0, 255, 1, 0, 42],
            },
        }],
        relations: vec![],
    }
}

fn child(path: &std::path::Path, stage: &str) {
    let status = Command::new(env!("CARGO_BIN_EXE_bc1-interruption-child"))
        .arg(stage)
        .arg(path)
        .status()
        .expect("launch interruption child");
    assert!(
        !status.success(),
        "the fixture must terminate before acknowledgement"
    );
}

#[test]
fn interruption_before_commit_rolls_back_and_retry_commits_once() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("before-commit.sqlite");
    drop(Database::open(&path).unwrap());
    child(&path, "before-commit");

    let mut database = Database::open(&path).unwrap();
    assert!(
        database
            .get_resource("interrupted-resource")
            .unwrap()
            .is_none()
    );
    assert_eq!(database.counts().unwrap().commits, 0);
    let committed = database.apply_change(&interrupted_change()).unwrap();
    assert!(!committed.replayed);
    assert_eq!(
        database
            .get_revision(&RevisionRef::new(
                "interrupted-resource",
                "interrupted-revision"
            ))
            .unwrap()
            .payload,
        vec![0, 255, 1, 0, 42]
    );
    assert!(database.integrity_check().unwrap().is_ok());
}

#[test]
fn interruption_after_commit_replays_original_result_without_duplicate_state() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("after-commit.sqlite");
    drop(Database::open(&path).unwrap());
    child(&path, "after-commit-before-ack");

    let mut database = Database::open(&path).unwrap();
    let committed_counts = database.counts().unwrap();
    assert_eq!(committed_counts.resources, 1);
    assert_eq!(committed_counts.revisions, 1);
    assert_eq!(committed_counts.commits, 1);
    let replay = database.apply_change(&interrupted_change()).unwrap();
    assert!(replay.replayed);
    assert_eq!(replay.commit_id, "interrupted-commit");
    assert_eq!(database.counts().unwrap(), committed_counts);
    assert!(database.integrity_check().unwrap().is_ok());
}
