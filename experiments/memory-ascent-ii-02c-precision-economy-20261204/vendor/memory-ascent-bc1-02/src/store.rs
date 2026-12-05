use std::{
    fs,
    path::{Path, PathBuf},
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use rusqlite::{
    Connection, OptionalExtension, Transaction, TransactionBehavior, backup::Backup, params,
};
use serde::Serialize;
use sha2::{Digest, Sha256};

use crate::{schema, types::*};

const MAX_ID_BYTES: usize = 512;
const MAX_LABEL_BYTES: usize = 256;

pub struct Database {
    conn: Connection,
    path: PathBuf,
}

/// A bounded collection of verified payload ranges packed into one owned buffer.
/// `spans[i]` selects the bytes returned for request `i`.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct VerifiedBlobBatch {
    pub bytes: Vec<u8>,
    pub spans: Vec<std::ops::Range<usize>>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct RevisionMetadata {
    pub reference: RevisionRef,
    pub payload_digest: [u8; 32],
    pub payload_length: u64,
    pub format_id: String,
    pub schema_id: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct PersistentFootprint {
    pub database_bytes: u64,
    pub wal_bytes: u64,
    pub shared_memory_bytes: u64,
    pub database_and_wal_bytes: u64,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct DatabaseCounts {
    pub resources: u64,
    pub revisions: u64,
    pub payloads: u64,
    pub relations: u64,
    pub commits: u64,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct IntegrityReport {
    pub sqlite_messages: Vec<String>,
    pub foreign_key_violations: Vec<String>,
    pub payload_digest_mismatches: Vec<i64>,
    pub invalid_resource_heads: Vec<String>,
    pub schema_version: i64,
}

impl IntegrityReport {
    pub fn is_ok(&self) -> bool {
        self.sqlite_messages.len() == 1
            && self.sqlite_messages[0] == "ok"
            && self.foreign_key_violations.is_empty()
            && self.payload_digest_mismatches.is_empty()
            && self.invalid_resource_heads.is_empty()
            && self.schema_version == schema::SCHEMA_VERSION
    }
}

impl Database {
    pub(crate) fn connection_mut(&mut self) -> &mut Connection {
        &mut self.conn
    }

    pub fn open(path: impl AsRef<Path>) -> Result<Self, DatabaseError> {
        let path = path.as_ref();
        if let Some(parent) = path
            .parent()
            .filter(|parent| !parent.as_os_str().is_empty())
        {
            fs::create_dir_all(parent).map_err(|error| {
                DatabaseError::InvalidInput(format!("cannot create database directory: {error}"))
            })?;
        }
        let conn = Connection::open(path)?;
        Self::configure_connection(&conn)?;
        Self::initialize_schema(&conn)?;
        Self::validate_schema(&conn)?;
        Ok(Self {
            conn,
            path: path.to_path_buf(),
        })
    }

    fn configure_connection(conn: &Connection) -> Result<(), DatabaseError> {
        conn.busy_timeout(Duration::from_millis(2_000))?;
        conn.execute_batch("PRAGMA foreign_keys=ON; PRAGMA synchronous=FULL;")?;
        let mode: String = conn.query_row("PRAGMA journal_mode=WAL", [], |row| row.get(0))?;
        if !mode.eq_ignore_ascii_case("wal") {
            return Err(DatabaseError::InvalidInput(format!(
                "SQLite refused WAL mode; effective mode is {mode}"
            )));
        }
        let foreign_keys: i64 = conn.query_row("PRAGMA foreign_keys", [], |row| row.get(0))?;
        let synchronous: i64 = conn.query_row("PRAGMA synchronous", [], |row| row.get(0))?;
        if foreign_keys != 1 || synchronous != 2 {
            return Err(DatabaseError::InvalidInput(format!(
                "unexpected SQLite durability settings: foreign_keys={foreign_keys}, synchronous={synchronous}"
            )));
        }
        Ok(())
    }

    fn initialize_schema(conn: &Connection) -> Result<(), DatabaseError> {
        let version: i64 = conn.query_row("PRAGMA user_version", [], |row| row.get(0))?;
        match version {
            schema::SCHEMA_VERSION => return Ok(()),
            0 => {}
            other => return Err(DatabaseError::UnsupportedSchemaVersion(other)),
        }

        let existing_tables: i64 = conn.query_row(
            "SELECT count(*) FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
            [],
            |row| row.get(0),
        )?;
        if existing_tables != 0 {
            return Err(DatabaseError::InvalidInput(
                "unversioned database already contains application tables".into(),
            ));
        }
        conn.execute_batch("BEGIN IMMEDIATE;")?;
        let setup = conn
            .execute_batch(schema::CREATE_SCHEMA)
            .and_then(|()| conn.execute_batch(schema::IMMUTABILITY_TRIGGERS))
            .and_then(|()| conn.pragma_update(None, "user_version", schema::SCHEMA_VERSION));
        if let Err(error) = setup {
            let _ = conn.execute_batch("ROLLBACK;");
            return Err(DatabaseError::Sqlite(error));
        }
        conn.execute_batch("COMMIT;")?;
        Ok(())
    }

    fn validate_schema(conn: &Connection) -> Result<(), DatabaseError> {
        let table_names = schema_names(conn, "table")?;
        let expected_tables = ["commit_log", "payload", "relation", "resource", "revision"];
        if table_names.iter().map(String::as_str).collect::<Vec<_>>() != expected_tables {
            return Err(DatabaseError::InvalidInput(format!(
                "database schema table set differs from BC1-01 v1: {table_names:?}"
            )));
        }
        let trigger_names = schema_names(conn, "trigger")?;
        let expected_triggers = [
            "commit_immutable_delete",
            "commit_immutable_update",
            "payload_immutable_delete",
            "payload_immutable_update",
            "relation_immutable_delete",
            "relation_immutable_update",
            "revision_immutable_delete",
            "revision_immutable_update",
        ];
        if trigger_names.iter().map(String::as_str).collect::<Vec<_>>() != expected_triggers {
            return Err(DatabaseError::InvalidInput(format!(
                "database immutability trigger set differs from BC1-01 v1: {trigger_names:?}"
            )));
        }
        let index_names = schema_names(conn, "index")?;
        let expected_indexes = ["relation_from", "relation_to", "revision_by_resource"];
        if index_names.iter().map(String::as_str).collect::<Vec<_>>() != expected_indexes {
            return Err(DatabaseError::InvalidInput(format!(
                "database explicit index set differs from BC1-01 v1: {index_names:?}"
            )));
        }
        if !schema_names(conn, "view")?.is_empty() {
            return Err(DatabaseError::InvalidInput(
                "BC1-01 v1 does not define persistent views".into(),
            ));
        }
        Ok(())
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    pub fn effective_settings(&self) -> Result<DatabaseSettings, DatabaseError> {
        let journal_mode: String = self
            .conn
            .query_row("PRAGMA journal_mode", [], |row| row.get(0))?;
        let foreign_keys: i64 = self
            .conn
            .query_row("PRAGMA foreign_keys", [], |row| row.get(0))?;
        let synchronous: i64 = self
            .conn
            .query_row("PRAGMA synchronous", [], |row| row.get(0))?;
        let busy_timeout_ms: i64 = self
            .conn
            .query_row("PRAGMA busy_timeout", [], |row| row.get(0))?;
        Ok(DatabaseSettings {
            journal_mode,
            foreign_keys: foreign_keys == 1,
            synchronous,
            busy_timeout_ms,
        })
    }

    pub fn get_resource(&self, resource_id: &str) -> Result<Option<Resource>, DatabaseError> {
        self.conn
            .query_row(
                "SELECT resource_id, current_revision_id FROM resource WHERE resource_id=?1",
                [resource_id],
                |row| {
                    Ok(Resource {
                        resource_id: row.get(0)?,
                        current_revision_id: row.get(1)?,
                    })
                },
            )
            .optional()
            .map_err(Into::into)
    }

    pub fn counts(&self) -> Result<DatabaseCounts, DatabaseError> {
        self.conn
            .query_row(
                "SELECT (SELECT count(*) FROM resource),
                    (SELECT count(*) FROM revision),
                    (SELECT count(*) FROM payload),
                    (SELECT count(*) FROM relation),
                    (SELECT count(*) FROM commit_log)",
                [],
                |row| {
                    Ok(DatabaseCounts {
                        resources: row.get::<_, i64>(0)?.max(0) as u64,
                        revisions: row.get::<_, i64>(1)?.max(0) as u64,
                        payloads: row.get::<_, i64>(2)?.max(0) as u64,
                        relations: row.get::<_, i64>(3)?.max(0) as u64,
                        commits: row.get::<_, i64>(4)?.max(0) as u64,
                    })
                },
            )
            .map_err(Into::into)
    }

    pub fn get_revision(&self, reference: &RevisionRef) -> Result<Revision, DatabaseError> {
        let revision = self
            .conn
            .query_row(
                "SELECT r.revision_id, r.resource_id, p.digest, p.byte_length,
                    r.format_id, r.schema_id, r.created_commit_id, r.created_unix_ms, p.bytes
             FROM revision r JOIN payload p ON p.payload_id=r.payload_id
             WHERE r.resource_id=?1 AND r.revision_id=?2",
                params![reference.resource_id, reference.revision_id],
                |row| {
                    let digest: Vec<u8> = row.get(2)?;
                    let payload: Vec<u8> = row.get(8)?;
                    let digest: [u8; 32] = digest.try_into().map_err(|value: Vec<u8>| {
                        rusqlite::Error::FromSqlConversionFailure(
                            2,
                            rusqlite::types::Type::Blob,
                            format!("expected 32 digest bytes, got {}", value.len()).into(),
                        )
                    })?;
                    Ok(Revision {
                        reference: RevisionRef::new(
                            row.get::<_, String>(1)?,
                            row.get::<_, String>(0)?,
                        ),
                        payload_digest: digest,
                        payload_length: row.get::<_, i64>(3)?.max(0) as u64,
                        format_id: row.get(4)?,
                        schema_id: row.get(5)?,
                        created_commit_id: row.get(6)?,
                        created_unix_ms: row.get::<_, i64>(7)?.max(0) as u64,
                        payload,
                    })
                },
            )
            .optional()?
            .ok_or_else(|| DatabaseError::RevisionNotFound {
                resource_id: reference.resource_id.clone(),
                revision_id: reference.revision_id.clone(),
            })?;
        if revision.payload.len() as u64 != revision.payload_length {
            return Err(DatabaseError::PayloadDigestCollision);
        }
        Ok(revision)
    }

    /// Reads immutable revision identity and digest metadata without materializing payload bytes.
    pub fn get_revision_metadata(
        &self,
        reference: &RevisionRef,
    ) -> Result<RevisionMetadata, DatabaseError> {
        self.conn
            .query_row(
                "SELECT p.digest,p.byte_length,r.format_id,r.schema_id
                 FROM revision r JOIN payload p ON p.payload_id=r.payload_id
                 WHERE r.resource_id=?1 AND r.revision_id=?2",
                params![reference.resource_id, reference.revision_id],
                |row| {
                    let digest: Vec<u8> = row.get(0)?;
                    let digest: [u8; 32] = digest.try_into().map_err(|value: Vec<u8>| {
                        rusqlite::Error::FromSqlConversionFailure(
                            0,
                            rusqlite::types::Type::Blob,
                            format!("expected 32 digest bytes, got {}", value.len()).into(),
                        )
                    })?;
                    Ok(RevisionMetadata {
                        reference: reference.clone(),
                        payload_digest: digest,
                        payload_length: row.get::<_, i64>(1)?.max(0) as u64,
                        format_id: row.get(2)?,
                        schema_id: row.get(3)?,
                    })
                },
            )
            .optional()?
            .ok_or_else(|| DatabaseError::RevisionNotFound {
                resource_id: reference.resource_id.clone(),
                revision_id: reference.revision_id.clone(),
            })
    }

    pub fn read_payload_range(
        &self,
        reference: &RevisionRef,
        range: PayloadRange,
    ) -> Result<Vec<u8>, DatabaseError> {
        let (payload_id, byte_length) = self.payload_location(reference)?;
        let start = checked_sqlite_offset(range.offset, byte_length, range.length)?;
        let length = i64::try_from(range.length).map_err(|_| DatabaseError::RangeOutOfBounds)?;
        self.conn
            .query_row(
                "SELECT substr(bytes, ?1, ?2) FROM payload WHERE payload_id=?3",
                params![start, length, payload_id],
                |row| row.get(0),
            )
            .map_err(Into::into)
    }

    /// Reads a batch from one SQLite read snapshot after hashing the complete BLOB in bounded
    /// chunks. Unlike `read_payload_range`, this verifies current stored bytes on every batch.
    pub fn read_verified_blob_ranges(
        &mut self,
        reference: &RevisionRef,
        ranges: &[PayloadRange],
    ) -> Result<Vec<Vec<u8>>, DatabaseError> {
        if ranges.len() > 256 {
            return Err(DatabaseError::InvalidInput(
                "verified BLOB batch exceeds 256 ranges".into(),
            ));
        }
        let tx = self
            .conn
            .transaction_with_behavior(TransactionBehavior::Deferred)?;
        let (payload_id, byte_length, digest, format_id) = tx
            .query_row(
                "SELECT p.payload_id,p.byte_length,p.digest,r.format_id
                 FROM revision r JOIN payload p ON p.payload_id=r.payload_id
                 WHERE r.resource_id=?1 AND r.revision_id=?2",
                params![reference.resource_id, reference.revision_id],
                |row| {
                    Ok((
                        row.get::<_, i64>(0)?,
                        row.get::<_, i64>(1)?,
                        row.get::<_, Vec<u8>>(2)?,
                        row.get::<_, String>(3)?,
                    ))
                },
            )
            .optional()?
            .ok_or_else(|| DatabaseError::RevisionNotFound {
                resource_id: reference.resource_id.clone(),
                revision_id: reference.revision_id.clone(),
            })?;
        let expected_digest: [u8; 32] = digest.try_into().map_err(|value: Vec<u8>| {
            DatabaseError::InvalidInput(format!(
                "stored payload digest has {} bytes, expected 32",
                value.len()
            ))
        })?;
        let blob = tx.blob_open("main", "payload", "bytes", payload_id, true)?;
        if byte_length < 0 || blob.len() != byte_length as usize {
            return Err(DatabaseError::PayloadDigestCollision);
        }

        let mut hasher = Sha256::new();
        let mut scratch = [0_u8; 64 * 1024];
        let mut offset = 0_usize;
        while offset < blob.len() {
            let count = (blob.len() - offset).min(scratch.len());
            blob.read_at_exact(&mut scratch[..count], offset)?;
            hasher.update(&scratch[..count]);
            offset += count;
        }
        if hasher.finalize().as_slice() != expected_digest {
            return Err(DatabaseError::PayloadDigestCollision);
        }

        let mut output = Vec::with_capacity(ranges.len());
        for range in ranges {
            let end = range
                .offset
                .checked_add(
                    u64::try_from(range.length).map_err(|_| DatabaseError::RangeOutOfBounds)?,
                )
                .ok_or(DatabaseError::RangeOutOfBounds)?;
            let total = u64::try_from(byte_length).map_err(|_| DatabaseError::RangeOutOfBounds)?;
            if end > total {
                return Err(DatabaseError::RangeOutOfBounds);
            }
            if format_id == "text/utf-8"
                && (!blob_utf8_boundary(&blob, range.offset, total)?
                    || !blob_utf8_boundary(&blob, end, total)?)
            {
                return Err(DatabaseError::InvalidUtf8Boundary);
            }
            let start =
                usize::try_from(range.offset).map_err(|_| DatabaseError::RangeOutOfBounds)?;
            let mut bytes = vec![0_u8; range.length];
            blob.read_at_exact(&mut bytes, start)?;
            output.push(bytes);
        }
        drop(blob);
        tx.commit()?;
        Ok(output)
    }

    /// Reads and verifies only the requested ranges under one SQLite snapshot.
    /// The caller must supply a digest for each range from a separately validated,
    /// immutable directory bound to `expected_payload_digest` and `reference`.
    /// This establishes integrity only for returned ranges, not untouched bytes.
    pub fn read_verified_blob_ranges_by_digest(
        &mut self,
        reference: &RevisionRef,
        expected_payload_digest: [u8; 32],
        expected_format: &str,
        ranges: &[(PayloadRange, [u8; 32])],
    ) -> Result<VerifiedBlobBatch, DatabaseError> {
        if ranges.len() > 256 {
            return Err(DatabaseError::InvalidInput(
                "selectively verified BLOB batch exceeds 256 ranges".into(),
            ));
        }
        let tx = self
            .conn
            .transaction_with_behavior(TransactionBehavior::Deferred)?;
        let (payload_id, byte_length, digest, format_id) = tx
            .query_row(
                "SELECT p.payload_id,p.byte_length,p.digest,r.format_id
                 FROM revision r JOIN payload p ON p.payload_id=r.payload_id
                 WHERE r.resource_id=?1 AND r.revision_id=?2",
                params![reference.resource_id, reference.revision_id],
                |row| {
                    Ok((
                        row.get::<_, i64>(0)?,
                        row.get::<_, i64>(1)?,
                        row.get::<_, Vec<u8>>(2)?,
                        row.get::<_, String>(3)?,
                    ))
                },
            )
            .optional()?
            .ok_or_else(|| DatabaseError::RevisionNotFound {
                resource_id: reference.resource_id.clone(),
                revision_id: reference.revision_id.clone(),
            })?;
        let stored_digest: [u8; 32] = digest.try_into().map_err(|value: Vec<u8>| {
            DatabaseError::InvalidInput(format!(
                "stored payload digest has {} bytes, expected 32",
                value.len()
            ))
        })?;
        if stored_digest != expected_payload_digest || format_id != expected_format {
            return Err(DatabaseError::PayloadDigestCollision);
        }
        let blob = tx.blob_open("main", "payload", "bytes", payload_id, true)?;
        if byte_length < 0 || blob.len() != byte_length as usize {
            return Err(DatabaseError::PayloadDigestCollision);
        }
        let total = u64::try_from(byte_length).map_err(|_| DatabaseError::RangeOutOfBounds)?;
        let output_len = ranges.iter().try_fold(0_usize, |sum, (range, _)| {
            let end = range
                .offset
                .checked_add(
                    u64::try_from(range.length).map_err(|_| DatabaseError::RangeOutOfBounds)?,
                )
                .ok_or(DatabaseError::RangeOutOfBounds)?;
            if end > total {
                return Err(DatabaseError::RangeOutOfBounds);
            }
            sum.checked_add(range.length)
                .ok_or(DatabaseError::RangeOutOfBounds)
        })?;
        let mut bytes = Vec::with_capacity(output_len);
        let mut spans = Vec::with_capacity(ranges.len());
        for (range, expected_range_digest) in ranges {
            let start = bytes.len();
            let end = start
                .checked_add(range.length)
                .ok_or(DatabaseError::RangeOutOfBounds)?;
            bytes.resize(end, 0);
            let source_offset =
                usize::try_from(range.offset).map_err(|_| DatabaseError::RangeOutOfBounds)?;
            blob.read_at_exact(&mut bytes[start..end], source_offset)?;
            if Sha256::digest(&bytes[start..end]).as_slice() != expected_range_digest {
                return Err(DatabaseError::PayloadDigestCollision);
            }
            spans.push(start..end);
        }
        drop(blob);
        tx.commit()?;
        Ok(VerifiedBlobBatch { bytes, spans })
    }

    pub fn read_text_range(
        &self,
        reference: &RevisionRef,
        range: PayloadRange,
    ) -> Result<String, DatabaseError> {
        let (payload_id, byte_length, format_id) = self.payload_metadata(reference)?;
        if format_id != "text/utf-8" {
            return Err(DatabaseError::NotUtf8Text);
        }
        let end = range
            .offset
            .checked_add(range.length as u64)
            .ok_or(DatabaseError::RangeOutOfBounds)?;
        let byte_length_u64 =
            u64::try_from(byte_length).map_err(|_| DatabaseError::RangeOutOfBounds)?;
        if range.offset > byte_length_u64 || end > byte_length_u64 {
            return Err(DatabaseError::RangeOutOfBounds);
        }
        if !self.is_utf8_boundary(payload_id, byte_length, range.offset)?
            || !self.is_utf8_boundary(payload_id, byte_length, end)?
        {
            return Err(DatabaseError::InvalidUtf8Boundary);
        }
        let bytes = self.read_payload_range(reference, range)?;
        String::from_utf8(bytes).map_err(|_| DatabaseError::InvalidStoredUtf8)
    }

    fn payload_location(&self, reference: &RevisionRef) -> Result<(i64, i64), DatabaseError> {
        let (payload_id, length, _) = self.payload_metadata(reference)?;
        Ok((payload_id, length))
    }

    fn payload_metadata(
        &self,
        reference: &RevisionRef,
    ) -> Result<(i64, i64, String), DatabaseError> {
        self.conn
            .query_row(
                "SELECT p.payload_id, p.byte_length, r.format_id
             FROM revision r JOIN payload p ON p.payload_id=r.payload_id
             WHERE r.resource_id=?1 AND r.revision_id=?2",
                params![reference.resource_id, reference.revision_id],
                |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
            )
            .optional()?
            .ok_or_else(|| DatabaseError::RevisionNotFound {
                resource_id: reference.resource_id.clone(),
                revision_id: reference.revision_id.clone(),
            })
    }

    fn is_utf8_boundary(
        &self,
        payload_id: i64,
        byte_length: i64,
        offset: u64,
    ) -> Result<bool, DatabaseError> {
        if offset == byte_length as u64 {
            return Ok(true);
        }
        let position = i64::try_from(
            offset
                .checked_add(1)
                .ok_or(DatabaseError::RangeOutOfBounds)?,
        )
        .map_err(|_| DatabaseError::RangeOutOfBounds)?;
        let byte: Vec<u8> = self.conn.query_row(
            "SELECT substr(bytes, ?1, 1) FROM payload WHERE payload_id=?2",
            params![position, payload_id],
            |row| row.get(0),
        )?;
        Ok(byte.first().is_some_and(|value| value & 0xC0 != 0x80))
    }

    pub fn relations_from(&self, reference: &RevisionRef) -> Result<Vec<Relation>, DatabaseError> {
        self.relation_lookup(reference, true)
    }

    pub fn relations_to(&self, reference: &RevisionRef) -> Result<Vec<Relation>, DatabaseError> {
        self.relation_lookup(reference, false)
    }

    fn relation_lookup(
        &self,
        reference: &RevisionRef,
        forward: bool,
    ) -> Result<Vec<Relation>, DatabaseError> {
        let (resource_column, revision_column) = if forward {
            ("from_resource_id", "from_revision_id")
        } else {
            ("to_resource_id", "to_revision_id")
        };
        let sql = format!(
            "SELECT relation_id, relation_kind, from_resource_id, from_revision_id,
                    to_resource_id, to_revision_id, created_commit_id
             FROM relation WHERE {resource_column}=?1 AND {revision_column}=?2
             ORDER BY relation_id"
        );
        let mut statement = self.conn.prepare(&sql)?;
        let rows = statement.query_map(
            params![reference.resource_id, reference.revision_id],
            Relation::from_row,
        )?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn apply_change(&mut self, change: &ChangeSet) -> Result<CommitReceipt, DatabaseError> {
        self.apply_change_inner(change, || {})
    }

    /// Applies a change only while each declared resource head still matches. The head checks,
    /// change publication, and idempotency receipt share one `BEGIN IMMEDIATE` transaction.
    pub fn apply_change_with_read_set(
        &mut self,
        change: &ChangeSet,
        expected_heads: &[ResourceHeadExpectation],
    ) -> Result<CommitReceipt, DatabaseError> {
        validate_read_set(expected_heads)?;
        let request_digest = request_digest_with_read_set(change, expected_heads);
        self.apply_change_inner_with_digest(change, expected_heads, request_digest, || {})
    }

    #[cfg(feature = "test-fault-injection")]
    pub fn apply_change_with_read_set_crash_before_commit(
        &mut self,
        change: &ChangeSet,
        expected_heads: &[ResourceHeadExpectation],
    ) -> Result<CommitReceipt, DatabaseError> {
        validate_read_set(expected_heads)?;
        let request_digest = request_digest_with_read_set(change, expected_heads);
        self.apply_change_inner_with_digest(change, expected_heads, request_digest, || {
            std::process::abort()
        })
    }

    #[cfg(feature = "test-fault-injection")]
    pub fn apply_change_crash_before_commit(
        &mut self,
        change: &ChangeSet,
    ) -> Result<CommitReceipt, DatabaseError> {
        self.apply_change_inner(change, || std::process::abort())
    }

    fn apply_change_inner<F: FnOnce()>(
        &mut self,
        change: &ChangeSet,
        after_stage: F,
    ) -> Result<CommitReceipt, DatabaseError> {
        let request_digest = request_digest(change);
        self.apply_change_inner_with_digest(change, &[], request_digest, after_stage)
    }

    fn apply_change_inner_with_digest<F: FnOnce()>(
        &mut self,
        change: &ChangeSet,
        expected_heads: &[ResourceHeadExpectation],
        request_digest: [u8; 32],
        after_stage: F,
    ) -> Result<CommitReceipt, DatabaseError> {
        validate_change(change)?;
        let tx = self
            .conn
            .transaction_with_behavior(TransactionBehavior::Immediate)?;
        if let Some((existing_digest, committed_unix_ms)) = tx
            .query_row(
                "SELECT request_digest, committed_unix_ms FROM commit_log WHERE idempotency_key=?1",
                [&change.idempotency_key],
                |row| Ok((row.get::<_, Vec<u8>>(0)?, row.get::<_, i64>(1)?)),
            )
            .optional()?
        {
            if existing_digest.as_slice() != request_digest {
                return Err(DatabaseError::IdempotencyConflict(
                    change.idempotency_key.clone(),
                ));
            }
            let receipt = receipt_for(&tx, change, committed_unix_ms, true)?;
            tx.commit()?;
            return Ok(receipt);
        }

        for expectation in expected_heads {
            let actual = tx
                .query_row(
                    "SELECT current_revision_id FROM resource WHERE resource_id=?1",
                    [&expectation.resource_id],
                    |row| row.get::<_, String>(0),
                )
                .optional()?;
            if actual != expectation.current_revision_id {
                return Err(DatabaseError::StaleReadSet {
                    resource_id: expectation.resource_id.clone(),
                    expected: expectation.current_revision_id.clone(),
                    actual,
                });
            }
        }

        let committed_unix_ms = now_unix_ms()?;
        let committed_unix_ms_i64 = i64::try_from(committed_unix_ms).map_err(|_| {
            DatabaseError::InvalidInput("commit time exceeds SQLite integer range".into())
        })?;
        tx.execute(
            "INSERT INTO commit_log(commit_id,idempotency_key,request_digest,committed_unix_ms)
             VALUES(?1,?2,?3,?4)",
            params![
                change.commit_id,
                change.idempotency_key,
                request_digest.as_slice(),
                committed_unix_ms_i64
            ],
        )?;

        for mutation in &change.resources {
            apply_resource_mutation(&tx, mutation, &change.commit_id, committed_unix_ms)?;
        }
        for relation in &change.relations {
            insert_relation(&tx, relation, &change.commit_id)?;
        }

        after_stage();
        tx.commit()?;
        receipt_for_connection(&self.conn, change, committed_unix_ms, false)
    }

    pub fn integrity_check(&self) -> Result<IntegrityReport, DatabaseError> {
        let mut sqlite_messages = Vec::new();
        {
            let mut statement = self.conn.prepare("PRAGMA integrity_check")?;
            let rows = statement.query_map([], |row| row.get::<_, String>(0))?;
            for row in rows {
                sqlite_messages.push(row?);
            }
        }
        let mut foreign_key_violations = Vec::new();
        {
            let mut statement = self.conn.prepare("PRAGMA foreign_key_check")?;
            let rows = statement.query_map([], |row| {
                Ok(format!(
                    "table={} rowid={:?} parent={} fk={}",
                    row.get::<_, String>(0)?,
                    row.get::<_, Option<i64>>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, i64>(3)?
                ))
            })?;
            for row in rows {
                foreign_key_violations.push(row?);
            }
        }
        let mut payload_digest_mismatches = Vec::new();
        {
            let mut statement = self.conn.prepare(
                "SELECT payload_id,digest_algorithm,digest,byte_length,bytes FROM payload ORDER BY payload_id"
            )?;
            let rows = statement.query_map([], |row| {
                Ok((
                    row.get::<_, i64>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, Vec<u8>>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, Vec<u8>>(4)?,
                ))
            })?;
            for row in rows {
                let (id, algorithm, digest, length, bytes) = row?;
                let expected = Sha256::digest(&bytes);
                if algorithm != "sha256"
                    || digest.as_slice() != expected.as_slice()
                    || length != bytes.len() as i64
                {
                    payload_digest_mismatches.push(id);
                }
            }
        }
        let mut invalid_resource_heads = Vec::new();
        {
            let mut statement = self.conn.prepare(
                "SELECT r.resource_id,r.current_revision_id FROM resource r
                 LEFT JOIN revision v ON v.resource_id=r.resource_id AND v.revision_id=r.current_revision_id
                 WHERE v.revision_id IS NULL ORDER BY r.resource_id"
            )?;
            let rows = statement.query_map([], |row| {
                Ok(format!(
                    "{}/{}",
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?
                ))
            })?;
            for row in rows {
                invalid_resource_heads.push(row?);
            }
        }
        let schema_version = self
            .conn
            .query_row("PRAGMA user_version", [], |row| row.get(0))?;
        Ok(IntegrityReport {
            sqlite_messages,
            foreign_key_violations,
            payload_digest_mismatches,
            invalid_resource_heads,
            schema_version,
        })
    }

    pub fn create_backup(&self, destination: impl AsRef<Path>) -> Result<(), DatabaseError> {
        let destination = destination.as_ref();
        if destination.exists() {
            return Err(DatabaseError::BackupDestinationExists(
                destination.display().to_string(),
            ));
        }
        if let Some(parent) = destination.parent() {
            fs::create_dir_all(parent)
                .map_err(|error| DatabaseError::InvalidInput(error.to_string()))?;
        }
        let mut target = Connection::open(destination)?;
        target.busy_timeout(Duration::from_millis(2_000))?;
        let backup = Backup::new(&self.conn, &mut target)?;
        backup.run_to_completion(128, Duration::from_millis(0), None)?;
        Ok(())
    }

    pub fn persistent_footprint(&self) -> PersistentFootprint {
        let database_bytes = file_len(&self.path);
        let wal_bytes = file_len(Path::new(&format!("{}-wal", self.path.display())));
        let shared_memory_bytes = file_len(Path::new(&format!("{}-shm", self.path.display())));
        PersistentFootprint {
            database_bytes,
            wal_bytes,
            shared_memory_bytes,
            database_and_wal_bytes: database_bytes + wal_bytes,
        }
    }

    pub fn checkpoint_full(&self) -> Result<(), DatabaseError> {
        self.conn.execute_batch("PRAGMA wal_checkpoint(FULL)")?;
        Ok(())
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct DatabaseSettings {
    pub journal_mode: String,
    pub foreign_keys: bool,
    /// SQLite numeric setting: 2 means FULL.
    pub synchronous: i64,
    pub busy_timeout_ms: i64,
}

fn apply_resource_mutation(
    tx: &Transaction<'_>,
    mutation: &ResourceMutation,
    commit_id: &str,
    committed_unix_ms: u64,
) -> Result<(), DatabaseError> {
    validate_id("resource ID", &mutation.resource_id)?;
    validate_id("revision ID", &mutation.revision.revision_id)?;
    validate_label("format ID", &mutation.revision.format_id)?;
    validate_label("schema ID", &mutation.revision.schema_id)?;
    if mutation.revision.format_id == "text/utf-8"
        && std::str::from_utf8(&mutation.revision.payload).is_err()
    {
        return Err(DatabaseError::InvalidStoredUtf8);
    }

    let current: Option<String> = tx
        .query_row(
            "SELECT current_revision_id FROM resource WHERE resource_id=?1",
            [&mutation.resource_id],
            |row| row.get(0),
        )
        .optional()?;
    match &mutation.expected_current {
        None => {
            if current.is_some() {
                return Err(DatabaseError::ResourceAlreadyExists(
                    mutation.resource_id.clone(),
                ));
            }
            tx.execute(
                "INSERT INTO resource(resource_id,current_revision_id) VALUES(?1,?2)",
                params![mutation.resource_id, mutation.revision.revision_id],
            )?;
        }
        Some(expected) => {
            if expected.resource_id != mutation.resource_id {
                return Err(DatabaseError::InvalidExpectedRevisionOwner(
                    mutation.resource_id.clone(),
                ));
            }
            if current.as_deref() != Some(expected.revision_id.as_str()) {
                return Err(DatabaseError::StaleRevision {
                    resource_id: mutation.resource_id.clone(),
                    expected: Some(expected.revision_id.clone()),
                    actual: current,
                });
            }
            let updated = tx.execute(
                "UPDATE resource SET current_revision_id=?1
                 WHERE resource_id=?2 AND current_revision_id=?3",
                params![
                    mutation.revision.revision_id,
                    mutation.resource_id,
                    expected.revision_id
                ],
            )?;
            if updated != 1 {
                return Err(DatabaseError::StaleRevision {
                    resource_id: mutation.resource_id.clone(),
                    expected: Some(expected.revision_id.clone()),
                    actual: None,
                });
            }
        }
    }

    let already_exists: bool = tx.query_row(
        "SELECT EXISTS(SELECT 1 FROM revision WHERE revision_id=?1)",
        [&mutation.revision.revision_id],
        |row| row.get(0),
    )?;
    if already_exists {
        return Err(DatabaseError::RevisionAlreadyExists(
            mutation.revision.revision_id.clone(),
        ));
    }
    let payload_id = insert_or_check_payload(tx, &mutation.revision.payload)?;
    let committed_unix_ms = i64::try_from(committed_unix_ms).map_err(|_| {
        DatabaseError::InvalidInput("commit time exceeds SQLite integer range".into())
    })?;
    tx.execute(
        "INSERT INTO revision(revision_id,resource_id,payload_id,format_id,schema_id,created_commit_id,created_unix_ms)
         VALUES(?1,?2,?3,?4,?5,?6,?7)",
        params![mutation.revision.revision_id, mutation.resource_id, payload_id,
               mutation.revision.format_id, mutation.revision.schema_id, commit_id, committed_unix_ms],
    )?;
    Ok(())
}

fn insert_or_check_payload(tx: &Transaction<'_>, bytes: &[u8]) -> Result<i64, DatabaseError> {
    let digest = Sha256::digest(bytes);
    let existing = tx.query_row(
        "SELECT payload_id,byte_length,bytes FROM payload WHERE digest_algorithm='sha256' AND digest=?1",
        [digest.as_slice()],
        |row| Ok((row.get::<_, i64>(0)?, row.get::<_, i64>(1)?, row.get::<_, Vec<u8>>(2)?)),
    ).optional()?;
    if let Some((payload_id, byte_length, stored)) = existing {
        if byte_length != bytes.len() as i64 || stored.as_slice() != bytes {
            return Err(DatabaseError::PayloadDigestCollision);
        }
        return Ok(payload_id);
    }
    tx.execute(
        "INSERT INTO payload(digest_algorithm,digest,byte_length,bytes) VALUES('sha256',?1,?2,?3)",
        params![digest.as_slice(), bytes.len() as i64, bytes],
    )?;
    Ok(tx.last_insert_rowid())
}

fn insert_relation(
    tx: &Transaction<'_>,
    relation: &RelationInput,
    commit_id: &str,
) -> Result<(), DatabaseError> {
    validate_id("relation ID", &relation.relation_id)?;
    validate_id("relation source resource ID", &relation.from.resource_id)?;
    validate_id("relation source revision ID", &relation.from.revision_id)?;
    validate_id("relation target resource ID", &relation.to.resource_id)?;
    validate_id("relation target revision ID", &relation.to.revision_id)?;
    for reference in [&relation.from, &relation.to] {
        let exists: bool = tx.query_row(
            "SELECT EXISTS(SELECT 1 FROM revision WHERE resource_id=?1 AND revision_id=?2)",
            params![reference.resource_id, reference.revision_id],
            |row| row.get(0),
        )?;
        if !exists {
            return Err(DatabaseError::RevisionNotFound {
                resource_id: reference.resource_id.clone(),
                revision_id: reference.revision_id.clone(),
            });
        }
    }
    let id_exists: bool = tx.query_row(
        "SELECT EXISTS(SELECT 1 FROM relation WHERE relation_id=?1)",
        [&relation.relation_id],
        |row| row.get(0),
    )?;
    if id_exists {
        return Err(DatabaseError::RelationAlreadyExists(
            relation.relation_id.clone(),
        ));
    }
    let edge_exists: bool = tx.query_row(
        "SELECT EXISTS(SELECT 1 FROM relation WHERE relation_kind=?1 AND from_resource_id=?2
         AND from_revision_id=?3 AND to_resource_id=?4 AND to_revision_id=?5)",
        params![
            relation.kind.as_str(),
            relation.from.resource_id,
            relation.from.revision_id,
            relation.to.resource_id,
            relation.to.revision_id
        ],
        |row| row.get(0),
    )?;
    if edge_exists {
        return Err(DatabaseError::DuplicateRelation);
    }
    tx.execute(
        "INSERT INTO relation(relation_id,relation_kind,from_resource_id,from_revision_id,
                              to_resource_id,to_revision_id,created_commit_id)
         VALUES(?1,?2,?3,?4,?5,?6,?7)",
        params![
            relation.relation_id,
            relation.kind.as_str(),
            relation.from.resource_id,
            relation.from.revision_id,
            relation.to.resource_id,
            relation.to.revision_id,
            commit_id
        ],
    )?;
    Ok(())
}

fn validate_change(change: &ChangeSet) -> Result<(), DatabaseError> {
    validate_id("commit ID", &change.commit_id)?;
    validate_id("idempotency key", &change.idempotency_key)?;
    if change.resources.is_empty() && change.relations.is_empty() {
        return Err(DatabaseError::InvalidInput("empty change set".into()));
    }
    let mut resource_ids = std::collections::HashSet::with_capacity(change.resources.len());
    let mut revision_ids = std::collections::HashSet::with_capacity(change.resources.len());
    for mutation in &change.resources {
        validate_id("resource ID", &mutation.resource_id)?;
        validate_id("revision ID", &mutation.revision.revision_id)?;
        if !resource_ids.insert(&mutation.resource_id) {
            return Err(DatabaseError::InvalidInput(format!(
                "duplicate resource mutation {}",
                mutation.resource_id
            )));
        }
        if !revision_ids.insert(&mutation.revision.revision_id) {
            return Err(DatabaseError::InvalidInput(format!(
                "duplicate revision ID {}",
                mutation.revision.revision_id
            )));
        }
        if let Some(expected) = &mutation.expected_current {
            validate_id("expected resource ID", &expected.resource_id)?;
            validate_id("expected revision ID", &expected.revision_id)?;
        }
    }
    let mut relation_ids = std::collections::HashSet::with_capacity(change.relations.len());
    for relation in &change.relations {
        if !relation_ids.insert(&relation.relation_id) {
            return Err(DatabaseError::InvalidInput(format!(
                "duplicate relation ID {}",
                relation.relation_id
            )));
        }
    }
    Ok(())
}

fn validate_id(label: &str, value: &str) -> Result<(), DatabaseError> {
    if value.is_empty() || value.len() > MAX_ID_BYTES || value.as_bytes().contains(&0) {
        return Err(DatabaseError::InvalidInput(format!(
            "{label} must be nonempty, <= {MAX_ID_BYTES} bytes, and contain no NUL"
        )));
    }
    Ok(())
}

fn validate_label(label: &str, value: &str) -> Result<(), DatabaseError> {
    if value.is_empty() || value.len() > MAX_LABEL_BYTES || value.as_bytes().contains(&0) {
        return Err(DatabaseError::InvalidInput(format!(
            "{label} must be nonempty, <= {MAX_LABEL_BYTES} bytes, and contain no NUL"
        )));
    }
    Ok(())
}

fn request_digest(change: &ChangeSet) -> [u8; 32] {
    let mut hash = Sha256::new();
    put_bytes(&mut hash, b"memory-ascent-bc1-change-v1");
    put_bytes(&mut hash, change.commit_id.as_bytes());
    hash.update((change.resources.len() as u64).to_be_bytes());
    for mutation in &change.resources {
        put_bytes(&mut hash, mutation.resource_id.as_bytes());
        match &mutation.expected_current {
            Some(reference) => {
                hash.update([1]);
                put_bytes(&mut hash, reference.resource_id.as_bytes());
                put_bytes(&mut hash, reference.revision_id.as_bytes());
            }
            None => hash.update([0]),
        }
        put_bytes(&mut hash, mutation.revision.revision_id.as_bytes());
        put_bytes(&mut hash, mutation.revision.format_id.as_bytes());
        put_bytes(&mut hash, mutation.revision.schema_id.as_bytes());
        put_bytes(&mut hash, &mutation.revision.payload);
    }
    hash.update((change.relations.len() as u64).to_be_bytes());
    for relation in &change.relations {
        put_bytes(&mut hash, relation.relation_id.as_bytes());
        put_bytes(&mut hash, relation.kind.as_str().as_bytes());
        put_bytes(&mut hash, relation.from.resource_id.as_bytes());
        put_bytes(&mut hash, relation.from.revision_id.as_bytes());
        put_bytes(&mut hash, relation.to.resource_id.as_bytes());
        put_bytes(&mut hash, relation.to.revision_id.as_bytes());
    }
    hash.finalize().into()
}

fn validate_read_set(expectations: &[ResourceHeadExpectation]) -> Result<(), DatabaseError> {
    let mut resources = std::collections::HashSet::with_capacity(expectations.len());
    for expectation in expectations {
        validate_id("read-set resource ID", &expectation.resource_id)?;
        if !resources.insert(expectation.resource_id.as_str()) {
            return Err(DatabaseError::DuplicateReadSetResource(
                expectation.resource_id.clone(),
            ));
        }
        if let Some(revision_id) = &expectation.current_revision_id {
            validate_id("read-set revision ID", revision_id)?;
        }
    }
    Ok(())
}

fn request_digest_with_read_set(
    change: &ChangeSet,
    expectations: &[ResourceHeadExpectation],
) -> [u8; 32] {
    if expectations.is_empty() {
        return request_digest(change);
    }
    let mut ordered: Vec<_> = expectations.iter().collect();
    ordered.sort_by(|left, right| left.resource_id.cmp(&right.resource_id));
    let mut hash = Sha256::new();
    put_bytes(&mut hash, b"memory-ascent-bc1-read-set-change-v1");
    hash.update(request_digest(change));
    hash.update((ordered.len() as u64).to_be_bytes());
    for expectation in ordered {
        put_bytes(&mut hash, expectation.resource_id.as_bytes());
        match &expectation.current_revision_id {
            Some(revision_id) => {
                hash.update([1]);
                put_bytes(&mut hash, revision_id.as_bytes());
            }
            None => hash.update([0]),
        }
    }
    hash.finalize().into()
}

fn put_bytes(hash: &mut Sha256, bytes: &[u8]) {
    hash.update((bytes.len() as u64).to_be_bytes());
    hash.update(bytes);
}

fn receipt_for(
    tx: &Transaction<'_>,
    change: &ChangeSet,
    committed_unix_ms: i64,
    replayed: bool,
) -> Result<CommitReceipt, DatabaseError> {
    let revisions: i64 = tx.query_row(
        "SELECT count(*) FROM revision WHERE created_commit_id=?1",
        [&change.commit_id],
        |row| row.get(0),
    )?;
    let relations: i64 = tx.query_row(
        "SELECT count(*) FROM relation WHERE created_commit_id=?1",
        [&change.commit_id],
        |row| row.get(0),
    )?;
    Ok(CommitReceipt {
        commit_id: change.commit_id.clone(),
        idempotency_key: change.idempotency_key.clone(),
        committed_unix_ms: committed_unix_ms.max(0) as u64,
        resources_changed: change.resources.len(),
        revisions_created: revisions.max(0) as usize,
        relations_created: relations.max(0) as usize,
        replayed,
    })
}

fn receipt_for_connection(
    conn: &Connection,
    change: &ChangeSet,
    committed_unix_ms: u64,
    replayed: bool,
) -> Result<CommitReceipt, DatabaseError> {
    let tx = conn.unchecked_transaction()?;
    let receipt = receipt_for(&tx, change, committed_unix_ms as i64, replayed)?;
    tx.commit()?;
    Ok(receipt)
}

fn checked_sqlite_offset(
    offset: u64,
    byte_length: i64,
    length: usize,
) -> Result<i64, DatabaseError> {
    let end = offset
        .checked_add(u64::try_from(length).map_err(|_| DatabaseError::RangeOutOfBounds)?)
        .ok_or(DatabaseError::RangeOutOfBounds)?;
    if byte_length < 0 || end > byte_length as u64 {
        return Err(DatabaseError::RangeOutOfBounds);
    }
    i64::try_from(
        offset
            .checked_add(1)
            .ok_or(DatabaseError::RangeOutOfBounds)?,
    )
    .map_err(|_| DatabaseError::RangeOutOfBounds)
}

fn now_unix_ms() -> Result<u64, DatabaseError> {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_millis() as u64)
        .map_err(|_| DatabaseError::ClockBeforeEpoch)
}

fn file_len(path: &Path) -> u64 {
    fs::metadata(path)
        .map(|metadata| metadata.len())
        .unwrap_or(0)
}

fn schema_names(conn: &Connection, object_type: &str) -> Result<Vec<String>, DatabaseError> {
    let mut statement = conn.prepare(
        "SELECT name FROM sqlite_master WHERE type=?1 AND name NOT LIKE 'sqlite_%' ORDER BY name",
    )?;
    let names = statement.query_map([object_type], |row| row.get(0))?;
    names.collect::<Result<Vec<_>, _>>().map_err(Into::into)
}

fn blob_utf8_boundary(
    blob: &rusqlite::blob::Blob<'_>,
    offset: u64,
    byte_length: u64,
) -> Result<bool, DatabaseError> {
    if offset == byte_length {
        return Ok(true);
    }
    let mut byte = [0_u8; 1];
    blob.read_at_exact(
        &mut byte,
        usize::try_from(offset).map_err(|_| DatabaseError::RangeOutOfBounds)?,
    )?;
    Ok(byte[0] & 0xC0 != 0x80)
}
