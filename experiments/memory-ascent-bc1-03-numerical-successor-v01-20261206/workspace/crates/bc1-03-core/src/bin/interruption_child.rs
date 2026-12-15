use std::path::PathBuf;

use memory_ascent_bc1_03::{
    ByteInterval, CandidateSpec, ChangeSet, Database, OccurrenceIdentity, PopulationSnapshot,
    ResourceMutation, RevisionInput, RevisionRef, SyntheticOccurrence, build_candidate,
    publish_candidate, publish_candidate_crash_before_commit,
};

fn change() -> ChangeSet {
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

fn generation_candidate(database: &Database) -> memory_ascent_bc1_03::GenerationCandidate {
    let population = PopulationSnapshot {
        format_version: 1,
        collection: RevisionRef::new("child-population", "child-population-r1"),
        members: vec![RevisionRef::new("child-source", "child-source-r1")],
    };
    build_candidate(
        database,
        CandidateSpec {
            generation: RevisionRef::new("child-generation", "child-generation-r1"),
            expected_generation: None,
            representation: RevisionRef::new("child-values", "child-values-r1"),
            expected_representation: None,
            population: population.collection.clone(),
            producer_id: "interruption-child".into(),
            configuration: memory_ascent_bc1_03::PayloadIdentity([8; 32]),
            commit_id: "child-generation-commit".into(),
            idempotency_key: "child-generation-key".into(),
            ordered_occurrences: vec![SyntheticOccurrence {
                occurrence: OccurrenceIdentity("only-occurrence".into()),
                occurrence_kind: "test-span".into(),
                source: RevisionRef::new("child-source", "child-source-r1"),
                interval: ByteInterval::new(0, 4).expect("valid test range"),
                value: 17,
            }],
        },
    )
    .expect("parent test seeded source and population")
}

fn main() {
    let mut args = std::env::args_os().skip(1);
    let stage = args
        .next()
        .and_then(|value| value.into_string().ok())
        .unwrap_or_default();
    let path = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| std::process::exit(2));
    let mut database = Database::open(path).unwrap_or_else(|_| std::process::exit(3));
    match stage.as_str() {
        "before-commit" => {
            let _ = database.apply_change_crash_before_commit(&change());
        }
        "after-commit-before-ack" => {
            database
                .apply_change(&change())
                .unwrap_or_else(|_| std::process::exit(4));
            std::process::abort();
        }
        "generation-before-commit" => {
            let candidate = generation_candidate(&database);
            let _ = publish_candidate_crash_before_commit(&mut database, &candidate);
        }
        "generation-after-commit-before-ack" => {
            let candidate = generation_candidate(&database);
            publish_candidate(&mut database, &candidate).unwrap_or_else(|_| std::process::exit(5));
            std::process::abort();
        }
        _ => std::process::exit(2),
    }
}
