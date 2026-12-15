use std::{
    sync::{Arc, Barrier},
    thread,
};

use orraea_foundation::{
    ChangeSet, Database, DatabaseError, PayloadRange, RelationInput, RelationKind,
    ResourceMutation, RevisionInput, RevisionRef,
};
use rusqlite::Connection;

fn new_resource(
    resource: &str,
    revision: &str,
    payload: Vec<u8>,
    format: &str,
) -> ResourceMutation {
    ResourceMutation {
        resource_id: resource.into(),
        expected_current: None,
        revision: RevisionInput {
            revision_id: revision.into(),
            format_id: format.into(),
            schema_id: "raw/v1".into(),
            payload,
        },
    }
}

fn update_resource(
    resource: &str,
    expected: &str,
    revision: &str,
    payload: Vec<u8>,
    format: &str,
) -> ResourceMutation {
    ResourceMutation {
        resource_id: resource.into(),
        expected_current: Some(RevisionRef::new(resource, expected)),
        revision: RevisionInput {
            revision_id: revision.into(),
            format_id: format.into(),
            schema_id: "raw/v1".into(),
            payload,
        },
    }
}

fn one_resource_change(
    resource: &str,
    revision: &str,
    payload: Vec<u8>,
    commit: &str,
    key: &str,
) -> ChangeSet {
    ChangeSet {
        commit_id: commit.into(),
        idempotency_key: key.into(),
        resources: vec![new_resource(
            resource,
            revision,
            payload,
            "application/octet-stream",
        )],
        relations: vec![],
    }
}

#[test]
fn arbitrary_bytes_identity_revisions_ranges_and_supported_backup() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("bedrock.sqlite");
    let mut db = Database::open(&path).unwrap();
    let every_byte: Vec<u8> = (0_u16..=255).map(|n| n as u8).collect();
    let large: Vec<u8> = (0..1_048_576).map(|n| n as u8).collect();
    let unicode = "Élodie\r\n山田 🦊\0evidence".as_bytes().to_vec();
    let shared = b"same bytes, independent resources\0".to_vec();
    let mut change = ChangeSet {
        commit_id: "commit-b1-create".into(),
        idempotency_key: "op-b1-create".into(),
        resources: vec![
            new_resource(
                "shared-a",
                "shared-a-r1",
                shared.clone(),
                "application/octet-stream",
            ),
            new_resource(
                "shared-b",
                "shared-b-r1",
                shared.clone(),
                "application/octet-stream",
            ),
            new_resource("empty", "empty-r1", vec![], "application/octet-stream"),
            new_resource(
                "all-bytes",
                "all-bytes-r1",
                every_byte.clone(),
                "application/octet-stream",
            ),
            new_resource("unicode", "unicode-r1", unicode.clone(), "text/utf-8"),
            new_resource(
                "large",
                "large-r1",
                large.clone(),
                "application/octet-stream",
            ),
            new_resource(
                "versioned",
                "versioned-r1",
                b"before".to_vec(),
                "text/utf-8",
            ),
        ],
        relations: vec![RelationInput {
            relation_id: "relation-shared-dep".into(),
            kind: RelationKind::DependsOn,
            from: RevisionRef::new("shared-a", "shared-a-r1"),
            to: RevisionRef::new("shared-b", "shared-b-r1"),
        }],
    };
    let first = db.apply_change(&change).unwrap();
    assert!(!first.replayed);
    let counts = db.counts().unwrap();
    assert_eq!(counts.resources, 7);
    assert_eq!(counts.revisions, 7);
    assert_eq!(
        counts.payloads, 6,
        "identical content deduplicates without merging resource identities"
    );
    assert_eq!(counts.relations, 1);
    assert_eq!(
        db.get_resource("shared-a").unwrap().unwrap().resource_id,
        "shared-a"
    );
    assert_eq!(
        db.get_resource("shared-b").unwrap().unwrap().resource_id,
        "shared-b"
    );
    assert_eq!(
        db.get_revision(&RevisionRef::new("empty", "empty-r1"))
            .unwrap()
            .payload,
        Vec::<u8>::new()
    );
    assert_eq!(
        db.get_revision(&RevisionRef::new("all-bytes", "all-bytes-r1"))
            .unwrap()
            .payload,
        every_byte
    );
    assert_eq!(
        db.get_revision(&RevisionRef::new("large", "large-r1"))
            .unwrap()
            .payload,
        large
    );
    assert_eq!(
        db.get_revision(&RevisionRef::new("unicode", "unicode-r1"))
            .unwrap()
            .payload,
        unicode
    );

    let text_ref = RevisionRef::new("unicode", "unicode-r1");
    assert_eq!(
        db.read_text_range(
            &text_ref,
            PayloadRange {
                offset: 0,
                length: 2
            }
        )
        .unwrap(),
        "É"
    );
    assert!(matches!(
        db.read_text_range(
            &text_ref,
            PayloadRange {
                offset: 1,
                length: 1
            }
        ),
        Err(DatabaseError::InvalidUtf8Boundary)
    ));
    assert!(matches!(
        db.read_text_range(
            &text_ref,
            PayloadRange {
                offset: 0,
                length: 1
            }
        ),
        Err(DatabaseError::InvalidUtf8Boundary)
    ));
    assert_eq!(
        db.read_payload_range(
            &RevisionRef::new("all-bytes", "all-bytes-r1"),
            PayloadRange {
                offset: 120,
                length: 24
            }
        )
        .unwrap(),
        (120_u16..144).map(|n| n as u8).collect::<Vec<_>>()
    );
    assert!(matches!(
        db.read_payload_range(
            &text_ref,
            PayloadRange {
                offset: 100_000,
                length: 1
            }
        ),
        Err(DatabaseError::RangeOutOfBounds)
    ));

    change.commit_id = "commit-b1-update".into();
    change.idempotency_key = "op-b1-update".into();
    change.resources = vec![update_resource(
        "versioned",
        "versioned-r1",
        "versioned-r2",
        b"after".to_vec(),
        "text/utf-8",
    )];
    change.relations = vec![RelationInput {
        relation_id: "relation-supersedes".into(),
        kind: RelationKind::Supersedes,
        from: RevisionRef::new("versioned", "versioned-r2"),
        to: RevisionRef::new("versioned", "versioned-r1"),
    }];
    db.apply_change(&change).unwrap();
    assert_eq!(
        db.get_resource("versioned")
            .unwrap()
            .unwrap()
            .current_revision_id,
        "versioned-r2"
    );
    assert_eq!(
        db.relations_from(&RevisionRef::new("versioned", "versioned-r2"))
            .unwrap()
            .len(),
        1
    );
    assert_eq!(
        db.relations_to(&RevisionRef::new("versioned", "versioned-r1"))
            .unwrap()
            .len(),
        1
    );
    let pre_reopen_counts = db.counts().unwrap();
    drop(db);
    let db = Database::open(&path).unwrap();
    assert_eq!(db.counts().unwrap(), pre_reopen_counts);
    assert_eq!(
        db.get_revision(&RevisionRef::new("all-bytes", "all-bytes-r1"))
            .unwrap()
            .payload
            .len(),
        256
    );
    assert_eq!(
        db.get_resource("versioned")
            .unwrap()
            .unwrap()
            .current_revision_id,
        "versioned-r2"
    );
    let settings = db.effective_settings().unwrap();
    assert_eq!(settings.journal_mode.to_lowercase(), "wal");
    assert!(settings.foreign_keys);
    assert_eq!(settings.synchronous, 2);
    assert_eq!(settings.busy_timeout_ms, 2_000);
    assert!(db.integrity_check().unwrap().is_ok());

    let tables: i64 = Connection::open(&path)
        .unwrap()
        .query_row(
            "SELECT count(*) FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
            [],
            |row| row.get(0),
        )
        .unwrap();
    assert_eq!(
        tables, 25,
        "ORRAEA v5 adds 4 Living Mind tables alongside 3 v4 representation tables and 18 canonical tables"
    );

    let backup_path = dir.path().join("restored").join("bedrock-copy.sqlite");
    db.create_backup(&backup_path).unwrap();
    let restored = Database::open(&backup_path).unwrap();
    assert!(restored.integrity_check().unwrap().is_ok());
    assert_eq!(restored.counts().unwrap(), db.counts().unwrap());
    assert_eq!(
        restored
            .get_revision(&RevisionRef::new("large", "large-r1"))
            .unwrap()
            .payload
            .len(),
        1_048_576
    );
    assert_eq!(
        restored
            .get_resource("versioned")
            .unwrap()
            .unwrap()
            .current_revision_id,
        "versioned-r2"
    );
    assert_eq!(
        restored
            .relations_from(&RevisionRef::new("versioned", "versioned-r2"))
            .unwrap()
            .len(),
        1
    );
}

#[test]
fn commits_are_atomic_idempotent_and_revision_bound() {
    let dir = tempfile::tempdir().unwrap();
    let mut db = Database::open(dir.path().join("store.sqlite")).unwrap();
    let create = one_resource_change("doc", "doc-r1", b"one".to_vec(), "c1", "key1");
    let original = db.apply_change(&create).unwrap();
    let before = db.counts().unwrap();
    let replay = db.apply_change(&create).unwrap();
    assert!(replay.replayed);
    assert_eq!(replay.commit_id, original.commit_id);
    assert_eq!(replay.committed_unix_ms, original.committed_unix_ms);
    assert_eq!(db.counts().unwrap(), before);

    let mut conflicting_replay = create.clone();
    conflicting_replay.commit_id = "different-commit".into();
    conflicting_replay.resources[0].revision.payload = b"different bytes".to_vec();
    assert!(matches!(
        db.apply_change(&conflicting_replay),
        Err(DatabaseError::IdempotencyConflict(_))
    ));
    assert_eq!(db.counts().unwrap(), before);

    let wrong_owner = ChangeSet {
        commit_id: "wrong-owner".into(),
        idempotency_key: "wrong-owner-key".into(),
        resources: vec![ResourceMutation {
            resource_id: "doc".into(),
            expected_current: Some(RevisionRef::new("another-doc", "doc-r1")),
            revision: RevisionInput {
                revision_id: "doc-r2".into(),
                format_id: "raw".into(),
                schema_id: "raw/v1".into(),
                payload: b"two".to_vec(),
            },
        }],
        relations: vec![],
    };
    assert!(matches!(
        db.apply_change(&wrong_owner),
        Err(DatabaseError::InvalidExpectedRevisionOwner(_))
    ));

    let stale = ChangeSet {
        commit_id: "stale".into(),
        idempotency_key: "stale-key".into(),
        resources: vec![update_resource(
            "doc",
            "not-current",
            "doc-r2",
            b"two".to_vec(),
            "raw",
        )],
        relations: vec![],
    };
    assert!(matches!(
        db.apply_change(&stale),
        Err(DatabaseError::StaleRevision { .. })
    ));

    let dangling = ChangeSet {
        commit_id: "atomic-dangling".into(),
        idempotency_key: "atomic-dangling-key".into(),
        resources: vec![new_resource(
            "must-rollback",
            "must-rollback-r1",
            b"staged".to_vec(),
            "raw",
        )],
        relations: vec![RelationInput {
            relation_id: "dangling".into(),
            kind: RelationKind::Supports,
            from: RevisionRef::new("must-rollback", "must-rollback-r1"),
            to: RevisionRef::new("missing-resource", "missing-revision"),
        }],
    };
    assert!(matches!(
        db.apply_change(&dangling),
        Err(DatabaseError::RevisionNotFound { .. })
    ));
    assert_eq!(
        db.counts().unwrap(),
        before,
        "failed relation must roll back resource, revision, payload, and commit"
    );
    assert!(db.get_resource("must-rollback").unwrap().is_none());

    let bad_endpoint_owner = ChangeSet {
        commit_id: "bad-endpoint-owner".into(),
        idempotency_key: "bad-endpoint-owner-key".into(),
        resources: vec![],
        relations: vec![RelationInput {
            relation_id: "wrong-endpoint".into(),
            kind: RelationKind::DependsOn,
            from: RevisionRef::new("not-doc", "doc-r1"),
            to: RevisionRef::new("doc", "doc-r1"),
        }],
    };
    assert!(matches!(
        db.apply_change(&bad_endpoint_owner),
        Err(DatabaseError::RevisionNotFound { .. })
    ));
    assert_eq!(db.counts().unwrap(), before);
    assert!(db.integrity_check().unwrap().is_ok());
}

#[test]
fn concurrent_writers_have_one_winner_and_pinned_readers_see_one_snapshot() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("concurrent.sqlite");
    let mut seed = Database::open(&path).unwrap();
    seed.apply_change(&one_resource_change(
        "counter",
        "counter-r1",
        b"0".to_vec(),
        "seed",
        "seed-key",
    ))
    .unwrap();

    let barrier = Arc::new(Barrier::new(3));
    let mut workers = Vec::new();
    for index in 0..2 {
        let path = path.clone();
        let barrier = Arc::clone(&barrier);
        workers.push(thread::spawn(move || {
            let mut db = Database::open(path).unwrap();
            let change = ChangeSet {
                commit_id: format!("writer-{index}"),
                idempotency_key: format!("writer-key-{index}"),
                resources: vec![update_resource(
                    "counter",
                    "counter-r1",
                    &format!("counter-r{}", index + 2),
                    vec![index as u8 + 1],
                    "application/octet-stream",
                )],
                relations: vec![],
            };
            barrier.wait();
            db.apply_change(&change)
        }));
    }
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
    let current = seed
        .get_resource("counter")
        .unwrap()
        .unwrap()
        .current_revision_id;
    assert!(current == "counter-r2" || current == "counter-r3");

    let reader = Connection::open(&path).unwrap();
    reader
        .execute_batch("PRAGMA query_only=ON; BEGIN DEFERRED;")
        .unwrap();
    let old_head: String = reader
        .query_row(
            "SELECT current_revision_id FROM resource WHERE resource_id='counter'",
            [],
            |row| row.get(0),
        )
        .unwrap();
    let mut writer = Database::open(&path).unwrap();
    let next_revision = if old_head == "counter-r2" {
        "counter-r4"
    } else {
        "counter-r5"
    };
    writer
        .apply_change(&ChangeSet {
            commit_id: "reader-writer-commit".into(),
            idempotency_key: "reader-writer-key".into(),
            resources: vec![update_resource(
                "counter",
                &old_head,
                next_revision,
                b"new".to_vec(),
                "application/octet-stream",
            )],
            relations: vec![],
        })
        .unwrap();
    let pinned_head: String = reader
        .query_row(
            "SELECT current_revision_id FROM resource WHERE resource_id='counter'",
            [],
            |row| row.get(0),
        )
        .unwrap();
    let pinned_payload: Vec<u8> = reader.query_row(
        "SELECT p.bytes FROM revision v JOIN payload p ON p.payload_id=v.payload_id WHERE v.revision_id=?1",
        [&old_head], |row| row.get(0),
    ).unwrap();
    assert_eq!(pinned_head, old_head);
    assert!(!pinned_payload.is_empty());
    reader.execute_batch("COMMIT;").unwrap();
    assert_eq!(
        Database::open(&path)
            .unwrap()
            .get_resource("counter")
            .unwrap()
            .unwrap()
            .current_revision_id,
        next_revision
    );
}

#[test]
fn direct_tampering_is_detected_before_payload_deduplication() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("tamper.sqlite");
    let mut db = Database::open(&path).unwrap();
    db.apply_change(&one_resource_change(
        "original",
        "original-r1",
        b"kept bytes".to_vec(),
        "c0",
        "k0",
    ))
    .unwrap();
    let raw = Connection::open(&path).unwrap();
    raw.execute_batch("DROP TRIGGER payload_immutable_update;")
        .unwrap();
    raw.execute(
        "UPDATE payload SET bytes=?1 WHERE payload_id=1",
        [b"oops bytes".as_slice()],
    )
    .unwrap();
    let before = db.counts().unwrap();
    assert!(matches!(
        db.apply_change(&one_resource_change(
            "copy",
            "copy-r1",
            b"kept bytes".to_vec(),
            "c1",
            "k1"
        )),
        Err(DatabaseError::PayloadDigestCollision)
    ));
    assert_eq!(db.counts().unwrap(), before);
    assert!(!db.integrity_check().unwrap().is_ok());
}

#[test]
fn immutable_history_rejects_update_and_delete() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("immutable.sqlite");
    let mut db = Database::open(&path).unwrap();
    db.apply_change(&one_resource_change(
        "doc",
        "r1",
        b"immutable".to_vec(),
        "c1",
        "k1",
    ))
    .unwrap();
    drop(db);
    let raw = Connection::open(&path).unwrap();
    raw.execute_batch("PRAGMA foreign_keys=ON;").unwrap();
    assert!(
        raw.execute(
            "UPDATE revision SET format_id='changed' WHERE revision_id='r1'",
            []
        )
        .is_err()
    );
    assert!(
        raw.execute("DELETE FROM payload WHERE payload_id=1", [])
            .is_err()
    );
    assert!(
        raw.execute(
            "UPDATE commit_log SET committed_unix_ms=0 WHERE commit_id='c1'",
            []
        )
        .is_err()
    );
}

#[test]
fn open_rejects_unregistered_persistent_machinery() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("schema-boundary.sqlite");
    drop(Database::open(&path).unwrap());
    let raw = Connection::open(&path).unwrap();
    raw.execute_batch("CREATE TABLE extra_index_store(id INTEGER PRIMARY KEY, body BLOB);")
        .unwrap();
    drop(raw);
    assert!(matches!(
        Database::open(&path),
        Err(DatabaseError::InvalidInput(_))
    ));
}
