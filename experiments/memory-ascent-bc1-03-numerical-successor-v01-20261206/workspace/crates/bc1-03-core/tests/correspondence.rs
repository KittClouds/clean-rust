use memory_ascent_bc1_03::{
    ByteInterval, CandidateSpec, ChangeSet, Coordinate, Database, DatabaseError, GenerationOrdinal,
    OccurrenceIdentity, PayloadRange, PopulationSnapshot, ReadMode, RepresentationValue,
    ResourceMutation, RevisionInput, RevisionRef, SyntheticOccurrence, ValidityState,
    build_candidate, inspect_generation, publish_candidate, resolve_coordinate,
    resolve_coordinates, serialize_population, serialize_representation_values,
    validate_population,
};
use rusqlite::Connection;
use std::sync::{Arc, Barrier};
use std::thread;

const TEXT: &[u8] = "É\nA\r\nZ".as_bytes();

fn mutation(resource: &str, revision: &str, payload: Vec<u8>, format: &str) -> ResourceMutation {
    ResourceMutation {
        resource_id: resource.into(),
        expected_current: None,
        revision: RevisionInput {
            revision_id: revision.into(),
            format_id: format.into(),
            schema_id: "test/v1".into(),
            payload,
        },
    }
}

fn update(
    resource: &str,
    old: &str,
    revision: &str,
    payload: Vec<u8>,
    format: &str,
) -> ResourceMutation {
    ResourceMutation {
        resource_id: resource.into(),
        expected_current: Some(RevisionRef::new(resource, old)),
        revision: RevisionInput {
            revision_id: revision.into(),
            format_id: format.into(),
            schema_id: "test/v1".into(),
            payload,
        },
    }
}

fn apply(db: &mut Database, id: &str, resources: Vec<ResourceMutation>) {
    db.apply_change(&ChangeSet {
        commit_id: format!("commit-{id}"),
        idempotency_key: format!("key-{id}"),
        resources,
        relations: vec![],
    })
    .unwrap();
}

fn fixture() -> (tempfile::TempDir, Database, PopulationSnapshot) {
    let dir = tempfile::tempdir().unwrap();
    let mut db = Database::open(dir.path().join("coordinate.sqlite")).unwrap();
    apply(
        &mut db,
        "sources-r1",
        vec![
            mutation("text-a", "text-a-r1", TEXT.to_vec(), "text/utf-8"),
            mutation("text-b", "text-b-r1", TEXT.to_vec(), "text/utf-8"),
            mutation(
                "binary",
                "binary-r1",
                (0_u16..=255).map(|x| x as u8).collect(),
                "application/octet-stream",
            ),
        ],
    );
    apply(
        &mut db,
        "source-a-r2",
        vec![update(
            "text-a",
            "text-a-r1",
            "text-a-r2",
            b"revision two".to_vec(),
            "text/utf-8",
        )],
    );
    let members = vec![
        RevisionRef::new("text-a", "text-a-r1"),
        RevisionRef::new("text-a", "text-a-r2"),
        RevisionRef::new("text-b", "text-b-r1"),
        RevisionRef::new("binary", "binary-r1"),
    ];
    let population = PopulationSnapshot {
        format_version: 1,
        collection: RevisionRef::new("population", "population-r1"),
        members,
    };
    let population_bytes = serialize_population(&population).unwrap();
    apply(
        &mut db,
        "population-r1",
        vec![mutation(
            "population",
            "population-r1",
            population_bytes,
            "application/vnd.memory-ascent.population-snapshot.v1+json",
        )],
    );
    (dir, db, population)
}

fn occurrence(
    id: &str,
    kind: &str,
    source: &str,
    revision: &str,
    start: u64,
    end: u64,
    value: i64,
) -> SyntheticOccurrence {
    SyntheticOccurrence {
        occurrence: OccurrenceIdentity(id.into()),
        occurrence_kind: kind.into(),
        source: RevisionRef::new(source, revision),
        interval: ByteInterval::new(start, end).unwrap(),
        value,
    }
}

fn candidate_spec(
    population: &PopulationSnapshot,
    generation: &str,
    representation: &str,
    occurrences: Vec<SyntheticOccurrence>,
) -> CandidateSpec {
    CandidateSpec {
        generation: RevisionRef::new("generation", generation),
        expected_generation: None,
        representation: RevisionRef::new("representation", representation),
        expected_representation: None,
        population: population.collection.clone(),
        producer_id: "bc1-02-fixture".into(),
        configuration: memory_ascent_bc1_03::PayloadIdentity([7; 32]),
        commit_id: format!("commit-{generation}"),
        idempotency_key: format!("key-{generation}"),
        ordered_occurrences: occurrences,
    }
}

fn base_occurrences() -> Vec<SyntheticOccurrence> {
    vec![
        occurrence("a-text", "mention", "text-a", "text-a-r1", 0, 2, 101),
        occurrence("a-token", "token", "text-a", "text-a-r1", 0, 2, 102),
        occurrence("b-text", "mention", "text-b", "text-b-r1", 0, 2, 201),
        occurrence("a-current", "mention", "text-a", "text-a-r2", 0, 8, 301),
        occurrence("a-crlf", "line-ending", "text-a", "text-a-r1", 4, 6, 401),
        occurrence("binary-range", "bytes", "binary", "binary-r1", 0, 256, 501),
    ]
}

#[test]
fn ordinals_are_generation_bound_and_survive_reordering_and_batch_reads() {
    let (_dir, mut db, population) = fixture();
    let original = base_occurrences();
    let independent_expected: std::collections::HashMap<_, _> = original
        .iter()
        .map(|item| {
            (
                item.occurrence.0.clone(),
                (item.source.clone(), item.interval.clone(), item.value),
            )
        })
        .collect();
    let c1 = build_candidate(
        &db,
        candidate_spec(&population, "generation-r1", "values-r1", original.clone()),
    )
    .unwrap();
    publish_candidate(&mut db, &c1).unwrap();

    let mut reordered = original.clone();
    reordered.reverse();
    let mut c2_spec = candidate_spec(&population, "generation-r2", "values-r2", reordered);
    c2_spec.expected_generation = Some(RevisionRef::new("generation", "generation-r1"));
    c2_spec.expected_representation = Some(RevisionRef::new("representation", "values-r1"));
    let c2 = build_candidate(&db, c2_spec).unwrap();
    publish_candidate(&mut db, &c2).unwrap();

    let coords: Vec<_> = (0..original.len() as u32)
        .map(|ordinal| Coordinate {
            generation: RevisionRef::new("generation", "generation-r2"),
            ordinal: GenerationOrdinal(ordinal),
        })
        .collect();
    let resolved = resolve_coordinates(&mut db, &coords, ReadMode::RequireCurrent).unwrap();
    assert_eq!(resolved.len(), original.len());
    for row in &resolved {
        let (expected_source, expected_range, expected_value) =
            &independent_expected[&row.occurrence.0];
        assert_eq!(&row.source, expected_source);
        assert_eq!(&row.interval, expected_range);
        assert_eq!(row.value, *expected_value);
        assert_eq!(
            row.bytes,
            expected_source_bytes(expected_source, expected_range)
        );
        assert_eq!(row.validity.state, ValidityState::Current);
    }
    let by_occurrence: std::collections::HashMap<_, _> = resolved
        .iter()
        .map(|row| (row.occurrence.0.as_str(), row.bytes.as_slice()))
        .collect();
    assert_eq!(by_occurrence["a-text"], "É".as_bytes());
    assert_eq!(by_occurrence["a-token"], "É".as_bytes());
    assert_eq!(by_occurrence["a-crlf"], b"\r\n");
    assert_eq!(
        by_occurrence["binary-range"],
        (0_u16..=255).map(|x| x as u8).collect::<Vec<_>>()
    );

    let old = resolve_coordinate(
        &mut db,
        &Coordinate {
            generation: RevisionRef::new("generation", "generation-r1"),
            ordinal: GenerationOrdinal(0),
        },
        ReadMode::AllowHistorical,
    )
    .unwrap();
    assert!(old.historical_read);
    assert_eq!(old.validity.state, ValidityState::Stale);
    assert!(matches!(
        resolve_coordinate(
            &mut db,
            &Coordinate {
                generation: RevisionRef::new("generation", "generation-r1"),
                ordinal: GenerationOrdinal(0)
            },
            ReadMode::RequireCurrent
        ),
        Err(DatabaseError::GenerationNotCurrent(_))
    ));
    assert!(matches!(
        resolve_coordinates(
            &mut db,
            &[
                coords[0].clone(),
                Coordinate {
                    generation: RevisionRef::new("generation", "generation-r1"),
                    ordinal: GenerationOrdinal(1)
                }
            ],
            ReadMode::AllowHistorical
        ),
        Err(DatabaseError::GenerationMismatch)
    ));
    assert!(matches!(
        resolve_coordinate(
            &mut db,
            &Coordinate {
                generation: RevisionRef::new("generation", "generation-r2"),
                ordinal: GenerationOrdinal(99)
            },
            ReadMode::RequireCurrent
        ),
        Err(DatabaseError::CoordinateNotFound(99))
    ));
    assert_eq!(
        inspect_generation(&mut db, &RevisionRef::new("generation", "generation-r2"))
            .unwrap()
            .state,
        ValidityState::Current
    );
    assert!(matches!(
        resolve_coordinates(
            &mut db,
            &vec![coords[0].clone(); 257],
            ReadMode::RequireCurrent
        ),
        Err(DatabaseError::InvalidInput(_))
    ));
    assert!(matches!(
        db.read_payload_range(
            &RevisionRef::new("binary", "binary-r1"),
            PayloadRange {
                offset: u64::MAX,
                length: 2
            }
        ),
        Err(DatabaseError::RangeOutOfBounds)
    ));
    assert_eq!(
        db.read_payload_range(
            &RevisionRef::new("binary", "binary-r1"),
            PayloadRange {
                offset: 256,
                length: 0
            }
        )
        .unwrap(),
        Vec::<u8>::new()
    );
    assert!(matches!(
        db.read_verified_blob_ranges(
            &RevisionRef::new("binary", "binary-r1"),
            &[PayloadRange {
                offset: u64::MAX,
                length: 10
            }]
        ),
        Err(DatabaseError::RangeOutOfBounds)
    ));
}

fn expected_source_bytes(reference: &RevisionRef, interval: &ByteInterval) -> Vec<u8> {
    let full = match (
        reference.resource_id.as_str(),
        reference.revision_id.as_str(),
    ) {
        ("text-a", "text-a-r1") | ("text-b", "text-b-r1") => TEXT.to_vec(),
        ("text-a", "text-a-r2") => b"revision two".to_vec(),
        ("binary", "binary-r1") => (0_u16..=255).map(|x| x as u8).collect(),
        _ => panic!("unexpected oracle source {reference:?}"),
    };
    full[interval.start as usize..interval.end as usize].to_vec()
}

#[test]
fn read_set_rejects_source_change_and_population_membership_change_atomically() {
    let (_dir, mut db, population) = fixture();
    let candidate = build_candidate(
        &db,
        candidate_spec(
            &population,
            "blocked-r1",
            "blocked-values-r1",
            base_occurrences(),
        ),
    )
    .unwrap();
    apply(
        &mut db,
        "source-a-r3",
        vec![update(
            "text-a",
            "text-a-r2",
            "text-a-r3",
            b"changed while building".to_vec(),
            "text/utf-8",
        )],
    );
    let before = db.counts().unwrap();
    assert!(
        matches!(publish_candidate(&mut db, &candidate), Err(DatabaseError::StaleReadSet { resource_id, .. }) if resource_id == "text-a")
    );
    assert_eq!(db.counts().unwrap(), before);
    assert!(db.get_resource("generation").unwrap().is_none());

    let (_dir, mut db, population) = fixture();
    let candidate = build_candidate(
        &db,
        candidate_spec(
            &population,
            "blocked-add-r1",
            "blocked-add-values-r1",
            base_occurrences(),
        ),
    )
    .unwrap();
    apply(
        &mut db,
        "added-source",
        vec![mutation(
            "added",
            "added-r1",
            b"new member".to_vec(),
            "text/utf-8",
        )],
    );
    let mut added = population.members.clone();
    added.push(RevisionRef::new("added", "added-r1"));
    let next_population = PopulationSnapshot {
        format_version: 1,
        collection: RevisionRef::new("population", "population-r2"),
        members: added,
    };
    apply(
        &mut db,
        "population-add",
        vec![update(
            "population",
            "population-r1",
            "population-r2",
            serialize_population(&next_population).unwrap(),
            "application/vnd.memory-ascent.population-snapshot.v1+json",
        )],
    );
    let before = db.counts().unwrap();
    assert!(
        matches!(publish_candidate(&mut db, &candidate), Err(DatabaseError::StaleReadSet { resource_id, .. }) if resource_id == "population")
    );
    assert_eq!(db.counts().unwrap(), before);
    assert!(db.get_resource("generation").unwrap().is_none());

    let (_dir, mut db, population) = fixture();
    let candidate = build_candidate(
        &db,
        candidate_spec(
            &population,
            "blocked-withdraw-r1",
            "blocked-withdraw-values-r1",
            base_occurrences(),
        ),
    )
    .unwrap();
    let mut withdrawn = population.members.clone();
    withdrawn.retain(|member| member != &RevisionRef::new("text-b", "text-b-r1"));
    let next_population = PopulationSnapshot {
        format_version: 1,
        collection: RevisionRef::new("population", "population-r2"),
        members: withdrawn,
    };
    apply(
        &mut db,
        "population-withdraw",
        vec![update(
            "population",
            "population-r1",
            "population-r2",
            serialize_population(&next_population).unwrap(),
            "application/vnd.memory-ascent.population-snapshot.v1+json",
        )],
    );
    let before = db.counts().unwrap();
    assert!(
        matches!(publish_candidate(&mut db, &candidate), Err(DatabaseError::StaleReadSet { resource_id, .. }) if resource_id == "population")
    );
    assert_eq!(db.counts().unwrap(), before);
}

#[test]
fn deterministic_packed_values_and_invalid_coordinates_are_rejected() {
    let values = vec![
        RepresentationValue {
            ordinal: GenerationOrdinal(4),
            value: -10,
        },
        RepresentationValue {
            ordinal: GenerationOrdinal(1),
            value: 99,
        },
    ];
    let packed = serialize_representation_values(&values).unwrap();
    assert_eq!(
        packed,
        serialize_representation_values(&[values[1].clone(), values[0].clone()]).unwrap()
    );
    assert!(serialize_representation_values(&[values[0].clone(), values[0].clone()]).is_err());
    assert!(validate_population(b"{\"format_version\":1").is_err());
    assert!(ByteInterval::new(u64::MAX, u64::MAX).unwrap().len().is_ok());
    assert!(ByteInterval::new(10, 9).is_err());
    assert!(matches!(ByteInterval::new(0, 1).unwrap().len(), Ok(1)));

    let (_dir, db, population) = fixture();
    let bad = occurrence("split-utf8", "mention", "text-a", "text-a-r1", 0, 1, 0);
    assert!(matches!(
        build_candidate(
            &db,
            candidate_spec(&population, "bad-r1", "bad-values-r1", vec![bad])
        ),
        Err(DatabaseError::InvalidUtf8Boundary)
    ));
    let mut duplicate = base_occurrences();
    duplicate[1].occurrence = duplicate[0].occurrence.clone();
    assert!(
        build_candidate(
            &db,
            candidate_spec(
                &population,
                "duplicate-r1",
                "duplicate-values-r1",
                duplicate
            )
        )
        .is_err()
    );
}

#[test]
fn absent_generation_is_unavailable_and_payload_tampering_is_invalid() {
    let (_dir, mut db, population) = fixture();
    let absent = RevisionRef::new("missing-generation", "missing-r1");
    assert_eq!(
        inspect_generation(&mut db, &absent).unwrap().state,
        ValidityState::Unavailable
    );
    assert!(matches!(
        resolve_coordinate(
            &mut db,
            &Coordinate {
                generation: absent,
                ordinal: GenerationOrdinal(0)
            },
            ReadMode::AllowHistorical
        ),
        Err(DatabaseError::GenerationUnavailable { .. })
    ));

    let candidate = build_candidate(
        &db,
        candidate_spec(
            &population,
            "tamper-r1",
            "tamper-values-r1",
            base_occurrences(),
        ),
    )
    .unwrap();
    publish_candidate(&mut db, &candidate).unwrap();
    let raw = Connection::open(_dir.path().join("coordinate.sqlite")).unwrap();
    raw.execute_batch("DROP TRIGGER payload_immutable_update;")
        .unwrap();
    raw.execute("UPDATE payload SET bytes=zeroblob(byte_length) WHERE payload_id=(SELECT payload_id FROM revision WHERE resource_id='generation' AND revision_id='tamper-r1')", []).unwrap();
    drop(raw);
    assert_eq!(
        inspect_generation(&mut db, &RevisionRef::new("generation", "tamper-r1"))
            .unwrap()
            .state,
        ValidityState::Invalid
    );
}

#[test]
fn corrupted_computational_payload_and_out_of_population_source_are_rejected() {
    let (_dir, mut db, population) = fixture();
    let mut outside = base_occurrences();
    outside[0].source = RevisionRef::new("not-in-population", "unknown-r1");
    assert!(matches!(
        build_candidate(
            &db,
            candidate_spec(&population, "outside-r1", "outside-values-r1", outside)
        ),
        Err(DatabaseError::InvalidInput(_))
    ));

    let candidate = build_candidate(
        &db,
        candidate_spec(
            &population,
            "corrupt-values-r1",
            "corrupt-values-payload-r1",
            base_occurrences(),
        ),
    )
    .unwrap();
    publish_candidate(&mut db, &candidate).unwrap();
    let raw = Connection::open(_dir.path().join("coordinate.sqlite")).unwrap();
    raw.execute_batch("DROP TRIGGER payload_immutable_update;")
        .unwrap();
    raw.execute(
        "UPDATE payload SET bytes=zeroblob(byte_length) WHERE payload_id=(SELECT payload_id FROM revision WHERE resource_id='representation' AND revision_id='corrupt-values-payload-r1')",
        [],
    )
    .unwrap();
    drop(raw);
    assert_eq!(
        inspect_generation(
            &mut db,
            &RevisionRef::new("generation", "corrupt-values-r1")
        )
        .unwrap()
        .state,
        ValidityState::Invalid
    );
}

#[test]
fn candidate_read_set_contract_is_explicit_and_generation_local() {
    let (_dir, mut db, population) = fixture();
    let candidate = build_candidate(
        &db,
        candidate_spec(&population, "head-r1", "head-values-r1", base_occurrences()),
    )
    .unwrap();
    let receipt = publish_candidate(&mut db, &candidate).unwrap();
    assert!(!receipt.replayed);
    let replay = publish_candidate(&mut db, &candidate).unwrap();
    assert!(replay.replayed);
    assert_eq!(replay.commit_id, receipt.commit_id);

    let mut changed = candidate_spec(&population, "head-r2", "head-values-r2", base_occurrences());
    changed.expected_generation = Some(RevisionRef::new("generation", "head-r1"));
    changed.expected_representation = Some(RevisionRef::new("representation", "head-values-r1"));
    changed.idempotency_key = "key-head-r1".into();
    let conflicting = build_candidate(&db, changed).unwrap();
    assert!(matches!(
        publish_candidate(&mut db, &conflicting),
        Err(DatabaseError::IdempotencyConflict(_))
    ));
}

#[test]
fn competing_generations_have_one_atomic_winner() {
    let (dir, mut db, population) = fixture();
    let first = build_candidate(
        &db,
        candidate_spec(&population, "race-r1", "race-values-r1", base_occurrences()),
    )
    .unwrap();
    publish_candidate(&mut db, &first).unwrap();
    let before = db.counts().unwrap();
    drop(db);

    let candidates: Vec<_> = ["race-r2a", "race-r2b"]
        .into_iter()
        .map(|generation| {
            let db = Database::open(dir.path().join("coordinate.sqlite")).unwrap();
            let mut spec = candidate_spec(
                &population,
                generation,
                &format!("{generation}-values"),
                base_occurrences(),
            );
            spec.expected_generation = Some(RevisionRef::new("generation", "race-r1"));
            spec.expected_representation =
                Some(RevisionRef::new("representation", "race-values-r1"));
            build_candidate(&db, spec).unwrap()
        })
        .collect();
    let barrier = Arc::new(Barrier::new(3));
    let workers: Vec<_> = candidates
        .into_iter()
        .map(|candidate| {
            let path = dir.path().join("coordinate.sqlite");
            let barrier = Arc::clone(&barrier);
            thread::spawn(move || {
                let mut db = Database::open(path).unwrap();
                barrier.wait();
                publish_candidate(&mut db, &candidate)
            })
        })
        .collect();
    barrier.wait();
    let outcomes: Vec<_> = workers
        .into_iter()
        .map(|worker| worker.join().unwrap())
        .collect();
    assert_eq!(outcomes.iter().filter(|result| result.is_ok()).count(), 1);
    assert_eq!(
        outcomes
            .iter()
            .filter(|result| matches!(result, Err(DatabaseError::StaleRevision { .. })))
            .count(),
        1
    );
    let after = Database::open(dir.path().join("coordinate.sqlite")).unwrap();
    let counts = after.counts().unwrap();
    assert_eq!(counts.revisions, before.revisions + 2);
    assert_eq!(counts.commits, before.commits + 1);
    assert!(after.integrity_check().unwrap().is_ok());
}
