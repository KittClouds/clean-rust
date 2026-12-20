use memory_ascent_bc1::{
    ChangeSet, Database, PayloadRange, ResourceMutation, RevisionInput, RevisionRef,
};
use rusqlite::{Connection, params};
use sha2::{Digest, Sha256};

fn store_fixture(path: &std::path::Path, bytes: &[u8]) -> ([u8; 32], RevisionRef) {
    let reference = RevisionRef::new("test:exact", "v1");
    let digest = Sha256::digest(bytes).into();
    let mut db = Database::open(path).expect("open fixture");
    db.apply_change(&ChangeSet {
        commit_id: "test:commit:1".into(),
        idempotency_key: "test:operation:1".into(),
        resources: vec![ResourceMutation {
            resource_id: reference.resource_id.clone(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: reference.revision_id.clone(),
                format_id: "application/test-exact".into(),
                schema_id: "test/v1".into(),
                payload: bytes.to_vec(),
            },
        }],
        relations: vec![],
    })
    .expect("store exact page");
    (digest, reference)
}

#[test]
fn selective_ranges_are_verified_and_corruption_scope_is_explicit() {
    let directory = tempfile::tempdir().expect("temporary directory");
    let path = directory.path().join("selective.sqlite");
    let original: Vec<u8> = (0..128).map(|value| value as u8).collect();
    let (whole_digest, reference) = store_fixture(&path, &original);
    let ranges = [
        (
            PayloadRange {
                offset: 8,
                length: 16,
            },
            Sha256::digest(&original[8..24]).into(),
        ),
        (
            PayloadRange {
                offset: 64,
                length: 8,
            },
            Sha256::digest(&original[64..72]).into(),
        ),
    ];
    let mut db = Database::open(&path).expect("reopen fixture");
    let batch = db
        .read_verified_blob_ranges_by_digest(
            &reference,
            whole_digest,
            "application/test-exact",
            &ranges,
        )
        .expect("verified ranges");
    assert_eq!(&batch.bytes[batch.spans[0].clone()], &original[8..24]);
    assert_eq!(&batch.bytes[batch.spans[1].clone()], &original[64..72]);

    let connection = Connection::open(&path).expect("open controlled corruption copy");
    // Temporarily suspend this trigger only on the disposable corruption fixture.
    connection
        .execute_batch("DROP TRIGGER payload_immutable_update;")
        .expect("disable immutability only in controlled corruption fixture");
    connection
        .execute(
            "UPDATE payload SET bytes=?1 WHERE payload_id=(
                SELECT r.payload_id FROM revision r
                WHERE r.resource_id=?2 AND r.revision_id=?3
             )",
            params![
                {
                    let mut corrupted = original.clone();
                    corrupted[8] ^= 0x80;
                    corrupted
                },
                reference.resource_id,
                reference.revision_id
            ],
        )
        .expect("corrupt requested range in isolated test database");
    connection
        .execute_batch("CREATE TRIGGER payload_immutable_update BEFORE UPDATE ON payload BEGIN SELECT RAISE(ABORT, 'payload is immutable'); END;")
        .expect("restore immutable-payload trigger after controlled mutation");
    let mut corrupted_db = Database::open(&path).expect("open corrupted fixture");
    assert!(
        corrupted_db
            .read_verified_blob_ranges_by_digest(
                &reference,
                whole_digest,
                "application/test-exact",
                &ranges,
            )
            .is_err()
    );
}

#[test]
fn untouched_corruption_is_outside_selective_claim_but_full_audit_detects_it() {
    let directory = tempfile::tempdir().expect("temporary directory");
    let path = directory.path().join("untouched.sqlite");
    let original: Vec<u8> = (0..128).map(|value| value as u8).collect();
    let (whole_digest, reference) = store_fixture(&path, &original);
    let connection = Connection::open(&path).expect("open controlled corruption copy");
    // Temporarily suspend this trigger only on the disposable corruption fixture.
    connection
        .execute_batch("DROP TRIGGER payload_immutable_update;")
        .expect("disable immutability only in controlled corruption fixture");
    connection
        .execute(
            "UPDATE payload SET bytes=?1 WHERE payload_id=(
                SELECT r.payload_id FROM revision r
                WHERE r.resource_id=?2 AND r.revision_id=?3
             )",
            params![
                {
                    let mut corrupted = original.clone();
                    corrupted[110] ^= 0x01;
                    corrupted
                },
                reference.resource_id,
                reference.revision_id
            ],
        )
        .expect("corrupt untouched range in isolated test database");
    connection
        .execute_batch("CREATE TRIGGER payload_immutable_update BEFORE UPDATE ON payload BEGIN SELECT RAISE(ABORT, 'payload is immutable'); END;")
        .expect("restore immutable-payload trigger after controlled mutation");
    let ranges = [(
        PayloadRange {
            offset: 8,
            length: 8,
        },
        Sha256::digest(&original[8..16]).into(),
    )];
    let mut db = Database::open(&path).expect("open corrupted fixture");
    assert!(
        db.read_verified_blob_ranges_by_digest(
            &reference,
            whole_digest,
            "application/test-exact",
            &ranges,
        )
        .is_ok()
    );
    assert!(
        db.read_verified_blob_ranges(&reference, &[ranges[0].0])
            .is_err()
    );
}

#[test]
fn selective_contract_rejects_wrong_binding_and_unbounded_requests() {
    let directory = tempfile::tempdir().expect("temporary directory");
    let path = directory.path().join("binding.sqlite");
    let bytes = vec![0xA5; 64];
    let (digest, reference) = store_fixture(&path, &bytes);
    let range = (
        PayloadRange {
            offset: 0,
            length: 8,
        },
        Sha256::digest(&bytes[..8]).into(),
    );
    let mut db = Database::open(&path).expect("open fixture");
    assert!(
        db.read_verified_blob_ranges_by_digest(
            &reference,
            [0x11; 32],
            "application/test-exact",
            &[range],
        )
        .is_err()
    );
    let too_many = vec![range; 257];
    assert!(
        db.read_verified_blob_ranges_by_digest(
            &reference,
            digest,
            "application/test-exact",
            &too_many,
        )
        .is_err()
    );
}
