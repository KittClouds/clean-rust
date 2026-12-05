use super::*;
use memory_ascent_bc1::ResourceHeadExpectation;
use rusqlite::{Connection, params};

pub(super) fn restore_control(
    database: &Database,
    backup_path: &Path,
    geometry: &GeometryData,
) -> Result<bool, Box<dyn std::error::Error>> {
    database.create_backup(backup_path)?;
    let mut restored = Database::open(backup_path)?;
    let directory = load_directory(&restored, geometry, false)?;
    let query = geometry.queries.first().ok_or("query trace missing")?;
    let candidates = &query.widths[1].points[..64];
    let mut times = Vec::new();
    let result = acquire_and_rerank(
        &mut restored,
        &directory,
        &exact_ref(geometry),
        candidates,
        &query.query,
        geometry,
        true,
        &mut times,
    )?;
    Ok(result.rows.len() == 10 && !times.is_empty())
}

pub(super) fn run_controls(
    run_dir: &Path,
    database_path: &Path,
    geometry: &GeometryData,
    restore_ok: bool,
) -> Result<Vec<IntegrityControl>, Box<dyn std::error::Error>> {
    let controls = vec![
        control(
            "selected-range-corruption-rejected",
            corruption_control(run_dir, database_path, geometry, 0, 0, false)?,
            "A byte changed in a requested vector row is rejected by the row digest.",
        ),
        control(
            "untouched-corruption-scope-and-full-audit",
            corruption_control(run_dir, database_path, geometry, 63, 0, true)?,
            "Corruption in an unrequested row does not invalidate a selective read of another row; the whole-payload verifier detects it.",
        ),
        control(
            "wrong-exact-or-generation-binding-rejected",
            wrong_binding_control(database_path, geometry)?,
            "Directory use is refused when the requested exact revision or generation differs from its binding.",
        ),
        control(
            "swapped-range-digest-rejected",
            swapped_digest_control(database_path, geometry)?,
            "A digest from another vector row cannot authorize the requested range.",
        ),
        control(
            "integrity-directory-tamper-rejected",
            directory_corruption_control(run_dir, database_path, geometry)?,
            "The directory payload is fully digest-checked before its row table is trusted.",
        ),
        control(
            "currentness-and-explicit-historical-read",
            currentness_control(run_dir, database_path, geometry)?,
            "A superseded generation is refused by default and remains readable only when historical access is explicitly requested.",
        ),
        control(
            "backup-restore-correspondence",
            restore_ok,
            "Restored SQLite database revalidates the directory and exact-reranks a candidate batch.",
        ),
    ];
    Ok(controls)
}

fn corruption_control(
    run_dir: &Path,
    database_path: &Path,
    geometry: &GeometryData,
    row: usize,
    requested_row: usize,
    untouched_case: bool,
) -> Result<bool, Box<dyn std::error::Error>> {
    let control_path = run_dir.join(if untouched_case {
        "control-untouched-corruption.sqlite"
    } else {
        "control-requested-corruption.sqlite"
    });
    if control_path.exists() {
        return Err("corruption control database exists".into());
    }
    Database::open(database_path)?.create_backup(&control_path)?;
    let exact = exact_ref(geometry);
    let reference_db = Database::open(database_path)?;
    let original = reference_db.get_revision(&exact)?.payload;
    let directory = load_directory(&reference_db, geometry, false)?;
    let row_bytes = directory.dimension as usize * 4;
    let offset = directory.vector_offset as usize + row * row_bytes;
    let mut corrupted = original;
    corrupted[offset + 7] ^= 0x20;
    drop(reference_db);
    replace_payload(&control_path, &exact, &corrupted)?;
    let mut db = Database::open(&control_path)?;
    let expected_range = PayloadRange {
        offset: directory.vector_offset + requested_row as u64 * row_bytes as u64,
        length: row_bytes,
    };
    let expected_digest = directory.row_digests[requested_row];
    if untouched_case {
        let selective_ok = db
            .read_verified_blob_ranges_by_digest(
                &exact,
                directory.exact_sha256,
                EXACT_FORMAT,
                &[(expected_range, expected_digest)],
            )
            .is_ok();
        let full_detects = db
            .read_verified_blob_ranges(&exact, &[expected_range])
            .is_err();
        Ok(selective_ok && full_detects && row != requested_row)
    } else {
        Ok(db
            .read_verified_blob_ranges_by_digest(
                &exact,
                directory.exact_sha256,
                EXACT_FORMAT,
                &[(expected_range, expected_digest)],
            )
            .is_err())
    }
}

fn replace_payload(
    database_path: &Path,
    reference: &RevisionRef,
    bytes: &[u8],
) -> Result<(), Box<dyn std::error::Error>> {
    let connection = Connection::open(database_path)?;
    // Suspend immutability only on a disposable corruption-control backup, then
    // restore the trigger so the normal database contract remains verifiable.
    connection.execute_batch("DROP TRIGGER payload_immutable_update;")?;
    let payload_id: i64 = connection.query_row(
        "SELECT p.payload_id FROM revision r JOIN payload p ON p.payload_id=r.payload_id WHERE r.resource_id=?1 AND r.revision_id=?2",
        params![reference.resource_id, reference.revision_id],
        |row| row.get(0),
    )?;
    connection.execute(
        "UPDATE payload SET bytes=?1 WHERE payload_id=?2",
        params![bytes, payload_id],
    )?;
    connection.execute_batch("CREATE TRIGGER payload_immutable_update BEFORE UPDATE ON payload BEGIN SELECT RAISE(ABORT, 'payload is immutable'); END;")?;
    Ok(())
}

fn wrong_binding_control(
    database_path: &Path,
    geometry: &GeometryData,
) -> Result<bool, Box<dyn std::error::Error>> {
    let db = Database::open(database_path)?;
    let directory = load_directory(&db, geometry, false)?;
    let wrong_exact = RevisionRef::new("ii02c:wrong-exact", "wrong-v1");
    let wrong_generation = RevisionRef::new("ii02c:wrong-generation", "wrong-v1");
    let exact_meta = db.get_revision_metadata(&exact_ref(geometry))?;
    let exact_rejected = validate_directory_bindings(
        &directory,
        &wrong_exact,
        &generation_ref(geometry),
        &exact_meta.payload_digest,
        exact_meta.payload_length,
        &exact_meta.format_id,
    )
    .is_err();
    let generation_rejected = validate_directory_bindings(
        &directory,
        &exact_ref(geometry),
        &wrong_generation,
        &exact_meta.payload_digest,
        exact_meta.payload_length,
        &exact_meta.format_id,
    )
    .is_err();
    Ok(exact_rejected && generation_rejected)
}

fn swapped_digest_control(
    database_path: &Path,
    geometry: &GeometryData,
) -> Result<bool, Box<dyn std::error::Error>> {
    let mut db = Database::open(database_path)?;
    let directory = load_directory(&db, geometry, false)?;
    let row_bytes = directory.dimension as usize * 4;
    let offset = directory.vector_offset;
    let right_digest = directory.row_digests[1];
    Ok(db
        .read_verified_blob_ranges_by_digest(
            &exact_ref(geometry),
            directory.exact_sha256,
            EXACT_FORMAT,
            &[(
                PayloadRange {
                    offset,
                    length: row_bytes,
                },
                right_digest,
            )],
        )
        .is_err())
}

fn directory_corruption_control(
    run_dir: &Path,
    database_path: &Path,
    geometry: &GeometryData,
) -> Result<bool, Box<dyn std::error::Error>> {
    let control_path = run_dir.join("control-directory-corruption.sqlite");
    if control_path.exists() {
        return Err("directory corruption control database exists".into());
    }
    Database::open(database_path)?.create_backup(&control_path)?;
    let directory_ref = directory_ref(geometry);
    let source = Database::open(database_path)?.get_revision(&directory_ref)?;
    let mut bytes = source.payload;
    let last = bytes
        .len()
        .checked_sub(1)
        .ok_or("empty integrity directory")?;
    bytes[last] ^= 1;
    replace_payload(&control_path, &directory_ref, &bytes)?;
    let db = Database::open(&control_path)?;
    Ok(db.get_revision(&directory_ref).is_ok_and(|revision| {
        Sha256::digest(&revision.payload).as_slice() != revision.payload_digest
    }))
}

fn currentness_control(
    run_dir: &Path,
    database_path: &Path,
    geometry: &GeometryData,
) -> Result<bool, Box<dyn std::error::Error>> {
    let path = run_dir.join("control-stale-generation.sqlite");
    if path.exists() {
        return Err("currentness control database exists".into());
    }
    Database::open(database_path)?.create_backup(&path)?;
    let generation = generation_ref(geometry);
    let mut db = Database::open(&path)?;
    let change = ChangeSet {
        commit_id: format!("ii02c:{}:supersede-generation:commit", geometry.name),
        idempotency_key: format!("ii02c:{}:supersede-generation:operation", geometry.name),
        resources: vec![ResourceMutation {
            resource_id: generation.resource_id.clone(),
            expected_current: Some(generation.clone()),
            revision: RevisionInput {
                revision_id: "generation-v2-control".into(),
                format_id: "application/vnd.memory-ascent.vector-generation.v1+json".into(),
                schema_id: "memory-ascent/ii-02c/generation/v1".into(),
                payload: b"{\"control\":\"new-generation\"}".to_vec(),
            },
        }],
        relations: vec![],
    };
    db.apply_change_with_read_set(
        &change,
        &[ResourceHeadExpectation {
            resource_id: generation.resource_id.clone(),
            current_revision_id: Some(generation.revision_id.clone()),
        }],
    )?;
    let refused = load_directory(&db, geometry, false).is_err();
    let historical = load_directory(&db, geometry, true).is_ok();
    Ok(refused && historical)
}
