use std::process::Command;

use memory_ascent_bc1_03::{
    ByteInterval, CandidateSpec, ChangeSet, Coordinate, Database, GenerationOrdinal,
    OccurrenceIdentity, PopulationSnapshot, ReadMode, ResourceMutation, RevisionInput, RevisionRef,
    SyntheticOccurrence, build_candidate, inspect_generation, publish_candidate,
    resolve_coordinate, serialize_population,
};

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

fn seed_generation_fixture(path: &std::path::Path) -> Database {
    let mut database = Database::open(path).unwrap();
    let population = PopulationSnapshot {
        format_version: 1,
        collection: RevisionRef::new("child-population", "child-population-r1"),
        members: vec![RevisionRef::new("child-source", "child-source-r1")],
    };
    database
        .apply_change(&ChangeSet {
            commit_id: "seed-generation-inputs".into(),
            idempotency_key: "seed-generation-inputs-key".into(),
            resources: vec![
                ResourceMutation {
                    resource_id: "child-source".into(),
                    expected_current: None,
                    revision: RevisionInput {
                        revision_id: "child-source-r1".into(),
                        format_id: "text/utf-8".into(),
                        schema_id: "test/v1".into(),
                        payload: b"ABCD".to_vec(),
                    },
                },
                ResourceMutation {
                    resource_id: "child-population".into(),
                    expected_current: None,
                    revision: RevisionInput {
                        revision_id: "child-population-r1".into(),
                        format_id: "application/vnd.memory-ascent.population-snapshot.v1+json"
                            .into(),
                        schema_id: "test/v1".into(),
                        payload: serialize_population(&population).unwrap(),
                    },
                },
            ],
            relations: vec![],
        })
        .unwrap();
    database
}

fn generation_candidate(database: &Database) -> memory_ascent_bc1_03::GenerationCandidate {
    build_candidate(
        database,
        CandidateSpec {
            generation: RevisionRef::new("child-generation", "child-generation-r1"),
            expected_generation: None,
            representation: RevisionRef::new("child-values", "child-values-r1"),
            expected_representation: None,
            population: RevisionRef::new("child-population", "child-population-r1"),
            producer_id: "interruption-child".into(),
            configuration: memory_ascent_bc1_03::PayloadIdentity([8; 32]),
            commit_id: "child-generation-commit".into(),
            idempotency_key: "child-generation-key".into(),
            ordered_occurrences: vec![SyntheticOccurrence {
                occurrence: OccurrenceIdentity("only-occurrence".into()),
                occurrence_kind: "test-span".into(),
                source: RevisionRef::new("child-source", "child-source-r1"),
                interval: ByteInterval::new(0, 4).unwrap(),
                value: 17,
            }],
        },
    )
    .unwrap()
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

#[test]
fn generation_publication_recovers_before_and_after_commit_and_restores_from_backup() {
    let dir = tempfile::tempdir().unwrap();
    let before_path = dir.path().join("generation-before.sqlite");
    let before = seed_generation_fixture(&before_path);
    let before_counts = before.counts().unwrap();
    drop(before);
    child(&before_path, "generation-before-commit");
    let mut before = Database::open(&before_path).unwrap();
    assert_eq!(before.counts().unwrap(), before_counts);
    assert!(before.get_resource("child-generation").unwrap().is_none());
    let retry = generation_candidate(&before);
    publish_candidate(&mut before, &retry).unwrap();
    assert_eq!(
        inspect_generation(
            &mut before,
            &RevisionRef::new("child-generation", "child-generation-r1")
        )
        .unwrap()
        .state,
        memory_ascent_bc1_03::ValidityState::Current
    );

    let after_path = dir.path().join("generation-after.sqlite");
    let after = seed_generation_fixture(&after_path);
    drop(after);
    child(&after_path, "generation-after-commit-before-ack");
    let mut after = Database::open(&after_path).unwrap();
    let committed_counts = after.counts().unwrap();
    assert_eq!(
        inspect_generation(
            &mut after,
            &RevisionRef::new("child-generation", "child-generation-r1")
        )
        .unwrap()
        .state,
        memory_ascent_bc1_03::ValidityState::Current
    );
    let retry = generation_candidate(&after);
    let replay = publish_candidate(&mut after, &retry).unwrap();
    assert!(replay.replayed);
    assert_eq!(after.counts().unwrap(), committed_counts);

    let backup_path = dir.path().join("backup").join("generation-restored.sqlite");
    after.create_backup(&backup_path).unwrap();
    let mut restored = Database::open(&backup_path).unwrap();
    let resolved = resolve_coordinate(
        &mut restored,
        &Coordinate {
            generation: RevisionRef::new("child-generation", "child-generation-r1"),
            ordinal: GenerationOrdinal(0),
        },
        ReadMode::RequireCurrent,
    )
    .unwrap();
    assert_eq!(resolved.bytes, b"ABCD");
    assert_eq!(resolved.value, 17);
    assert!(restored.integrity_check().unwrap().is_ok());
}
