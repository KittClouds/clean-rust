use std::{env, process::ExitCode};

use memory_ascent_bc1_03::{
    ByteInterval, CandidateSpec, ChangeSet, Database, GenerationOrdinal, OccurrenceIdentity,
    PayloadIdentity, PopulationSnapshot, RelationInput, RelationKind, ResourceMutation,
    RevisionInput, RevisionRef, SyntheticOccurrence, build_candidate, publish_candidate,
    serialize_population,
};

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("fixture: {message}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), String> {
    let mut args = env::args_os().skip(1);
    let first = args
        .next()
        .ok_or("usage: bc1-03-fixture <database-path> | --backup <source-db> <destination-db>")?;
    if first == "--backup" {
        let source = args.next().ok_or("--backup requires a source database")?;
        let destination = args
            .next()
            .ok_or("--backup requires a destination database")?;
        let db = Database::open(source).map_err(|e| e.to_string())?;
        db.create_backup(destination).map_err(|e| e.to_string())?;
        println!("{{\"backup\":\"complete\"}}");
        return Ok(());
    }
    let path = first;
    let mut db = Database::open(path).map_err(|e| e.to_string())?;
    let text4k = fixed_text(4 * 1024);
    let text1m = fixed_text(1024 * 1024);
    let binary16m = vec![0x5a; 16 * 1024 * 1024];
    let binary16m_copy = vec![0x5a; 16 * 1024 * 1024];
    let same = b"identical bytes retain separate resource identities\0".to_vec();
    let resources = vec![
        mutation("fixture:text-4k", "rev-text-4k", text4k, "text/utf-8"),
        mutation("fixture:text-1m", "rev-text-1m", text1m, "text/utf-8"),
        mutation(
            "fixture:binary-16m",
            "rev-binary-16m",
            binary16m,
            "application/octet-stream",
        ),
        mutation(
            "fixture:binary-16m-copy",
            "rev-binary-16m-copy",
            binary16m_copy,
            "application/octet-stream",
        ),
        mutation(
            "fixture:same-a",
            "rev-same-a",
            same.clone(),
            "application/octet-stream",
        ),
        mutation(
            "fixture:same-b",
            "rev-same-b",
            same,
            "application/octet-stream",
        ),
    ];
    db.apply_change(&ChangeSet {
        commit_id: "bc1-03-fixture-resources".into(),
        idempotency_key: "bc1-03-fixture-resources-v1".into(),
        resources,
        relations: vec![RelationInput {
            relation_id: "fixture:typed-link".into(),
            kind: RelationKind::DependsOn,
            from: RevisionRef::new("fixture:text-4k", "rev-text-4k"),
            to: RevisionRef::new("fixture:binary-16m", "rev-binary-16m"),
        }],
    })
    .map_err(|e| e.to_string())?;
    for (suffix, source, source_revision, span_end) in [
        ("4k", "fixture:text-4k", "rev-text-4k", 2_u64),
        ("1m", "fixture:text-1m", "rev-text-1m", 2_u64),
        ("16m", "fixture:binary-16m", "rev-binary-16m", 1_u64),
    ] {
        publish_fixture_generation(&mut db, suffix, source, source_revision, span_end, 256)?;
    }
    // Refusal-only boundary fixture. The gateway must reject this passport before
    // resolving its mappings; it is not part of the admitted 256-entry workload.
    publish_fixture_generation(
        &mut db,
        "overflow-refusal",
        "fixture:text-4k",
        "rev-text-4k",
        2,
        257,
    )?;
    publish_source_budget_refusal_generation(&mut db)?;
    let integrity = db.integrity_check().map_err(|e| e.to_string())?;
    if !integrity.is_ok() {
        return Err(format!("fixture integrity failed: {integrity:?}"));
    }
    println!(
        "{{\"resources\":6,\"admitted_generation_entries\":256,\"refusal_only_generation_entries\":257,\"source_budget_refusal_sources\":2,\"source_sizes\":[4096,1048576,16777216],\"integrity\":\"ok\"}}"
    );
    Ok(())
}

fn publish_source_budget_refusal_generation(db: &mut Database) -> Result<(), String> {
    let population_ref = RevisionRef::new(
        "fixture:population-source-overflow",
        "population-source-overflow-r1",
    );
    let population = PopulationSnapshot {
        format_version: 1,
        collection: population_ref.clone(),
        members: vec![
            RevisionRef::new("fixture:binary-16m", "rev-binary-16m"),
            RevisionRef::new("fixture:binary-16m-copy", "rev-binary-16m-copy"),
        ],
    };
    db.apply_change(&ChangeSet {
        commit_id: "fixture:population-source-overflow-commit".into(),
        idempotency_key: "fixture:population-source-overflow-key".into(),
        resources: vec![mutation(
            &population_ref.resource_id,
            &population_ref.revision_id,
            serialize_population(&population).map_err(|error| error.to_string())?,
            "application/vnd.memory-ascent.population-snapshot.v1+json",
        )],
        relations: vec![],
    })
    .map_err(|error| error.to_string())?;
    let candidate = build_candidate(
        db,
        CandidateSpec {
            generation: RevisionRef::new(
                "fixture:generation-source-overflow",
                "generation-source-overflow-r1",
            ),
            expected_generation: None,
            representation: RevisionRef::new(
                "fixture:representation-source-overflow",
                "representation-source-overflow-r1",
            ),
            expected_representation: None,
            population: population_ref,
            producer_id: "bc1-03-refusal-only-fixture".into(),
            configuration: PayloadIdentity([0x37; 32]),
            commit_id: "fixture:generation-source-overflow-commit".into(),
            idempotency_key: "fixture:generation-source-overflow-key".into(),
            ordered_occurrences: vec![SyntheticOccurrence {
                occurrence: OccurrenceIdentity("fixture:source-overflow:occ-0".into()),
                occurrence_kind: "refusal_boundary".into(),
                source: RevisionRef::new("fixture:binary-16m", "rev-binary-16m"),
                interval: ByteInterval::new(0, 1).expect("one-byte fixture span"),
                value: 0,
            }],
        },
    )
    .map_err(|error| error.to_string())?;
    publish_candidate(db, &candidate).map_err(|error| error.to_string())?;
    Ok(())
}

fn fixed_text(length: usize) -> Vec<u8> {
    let mut bytes = Vec::with_capacity(length);
    bytes.extend_from_slice("é\r\n".as_bytes());
    bytes.resize(length, b'a');
    bytes
}

fn mutation(resource: &str, revision: &str, payload: Vec<u8>, format: &str) -> ResourceMutation {
    ResourceMutation {
        resource_id: resource.into(),
        expected_current: None,
        revision: RevisionInput {
            revision_id: revision.into(),
            format_id: format.into(),
            schema_id: "fixture/v1".into(),
            payload,
        },
    }
}

fn publish_fixture_generation(
    db: &mut Database,
    suffix: &str,
    source: &str,
    source_revision: &str,
    span_end: u64,
    occurrence_count: usize,
) -> Result<(), String> {
    let population = PopulationSnapshot {
        format_version: 1,
        collection: RevisionRef::new(
            format!("fixture:population-{suffix}"),
            format!("population-{suffix}-r1"),
        ),
        members: vec![RevisionRef::new(source, source_revision)],
    };
    let population_bytes = serialize_population(&population).map_err(|e| e.to_string())?;
    db.apply_change(&ChangeSet {
        commit_id: format!("fixture:population-commit-{suffix}"),
        idempotency_key: format!("fixture:population-key-{suffix}"),
        resources: vec![mutation(
            &population.collection.resource_id,
            &population.collection.revision_id,
            population_bytes,
            "application/vnd.memory-ascent.population-snapshot.v1+json",
        )],
        relations: vec![],
    })
    .map_err(|e| e.to_string())?;
    let occurrences = (0..occurrence_count)
        .map(|index| SyntheticOccurrence {
            occurrence: OccurrenceIdentity(format!("fixture:{suffix}:occ-{index}")),
            occurrence_kind: "fixture_probe".into(),
            source: RevisionRef::new(source, source_revision),
            interval: ByteInterval::new(0, span_end).expect("fixture span valid"),
            value: i64::try_from(index).expect("synthetic fixture ordinal fits i64"),
        })
        .collect();
    let candidate = build_candidate(
        db,
        CandidateSpec {
            generation: RevisionRef::new(
                format!("fixture:generation-{suffix}"),
                format!("generation-{suffix}-r1"),
            ),
            expected_generation: None,
            representation: RevisionRef::new(
                format!("fixture:representation-{suffix}"),
                format!("representation-{suffix}-r1"),
            ),
            expected_representation: None,
            population: population.collection,
            producer_id: "bc1-03-independent-fixture".into(),
            configuration: PayloadIdentity([0x03; 32]),
            commit_id: format!("fixture:generation-commit-{suffix}"),
            idempotency_key: format!("fixture:generation-key-{suffix}"),
            ordered_occurrences: occurrences,
        },
    )
    .map_err(|e| e.to_string())?;
    if candidate.passport().entries.len() != occurrence_count
        || candidate.passport().entries[0].ordinal != GenerationOrdinal(0)
    {
        return Err("generation fixture did not preserve expected ordinal contract".into());
    }
    publish_candidate(db, &candidate).map_err(|e| e.to_string())?;
    Ok(())
}
