//! Append-only BLAKE3 hash-chained canonical event journal with idempotency and tamper detection.

use crate::schema::{event_type_name, EventPayload, LogicalTime, StateEvent};
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;
use thiserror::Error;

pub const GENESIS_HASH: &str = "0000000000000000000000000000000000000000000000000000000000000000";
pub const JOURNAL_SCHEMA_VERSION: &str = "osg00.journal.v1";

#[derive(Debug, Error, PartialEq, Eq)]
pub enum JournalError {
    #[error("sequence id mismatch: expected {expected}, got {got}")]
    SequenceMismatch { expected: u64, got: u64 },
    #[error("previous hash mismatch at seq {seq}: expected {expected}, got {got}")]
    PreviousHashMismatch { seq: u64, expected: String, got: String },
    #[error("event hash verification failed at seq {seq}: expected {expected}, got {got}")]
    EventHashMismatch { seq: u64, expected: String, got: String },
    #[error("schema version mismatch at seq {seq}: {got}")]
    SchemaMismatch { seq: u64, got: String },
    #[error("terminal anchor mismatch: expected digest {expected_digest} count {expected_count}, got {got_digest} count {got_count}")]
    AnchorMismatch {
        expected_digest: String,
        expected_count: u64,
        got_digest: String,
        got_count: u64,
    },
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct EventJournal {
    pub events: Vec<StateEvent>,
    seen_event_ids: BTreeSet<String>,
}

#[derive(Serialize)]
struct HashEnvelope<'a> {
    sequence_id: u64,
    event_id: &'a str,
    event_type: &'a str,
    logical_time: LogicalTime,
    schema_version: &'a str,
    previous_event_hash: &'a str,
    canonical_payload: &'a EventPayload,
}

pub fn compute_event_hash(
    sequence_id: u64,
    event_id: &str,
    event_type: &str,
    logical_time: LogicalTime,
    schema_version: &str,
    previous_event_hash: &str,
    canonical_payload: &EventPayload,
) -> String {
    let env = HashEnvelope {
        sequence_id,
        event_id,
        event_type,
        logical_time,
        schema_version,
        previous_event_hash,
        canonical_payload,
    };
    let bytes = serde_json::to_vec(&env).expect("canonical event envelope serialization");
    blake3::hash(&bytes).to_hex().to_string()
}

impl EventJournal {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn head_hash(&self) -> String {
        self.events
            .last()
            .map(|e| e.event_hash.clone())
            .unwrap_or_else(|| GENESIS_HASH.to_string())
    }

    pub fn len(&self) -> u64 {
        self.events.len() as u64
    }

    pub fn is_empty(&self) -> bool {
        self.events.is_empty()
    }

    /// Appends a new event idempotently by event_id. Returns Ok(true) if appended, Ok(false) if duplicate ignored.
    pub fn append(&mut self, event_id: String, logical_time: LogicalTime, payload: EventPayload) -> bool {
        if self.seen_event_ids.contains(&event_id) {
            return false;
        }
        let seq = self.events.len() as u64;
        let prev = self.head_hash();
        let etype = event_type_name(&payload).to_string();
        let hash = compute_event_hash(
            seq,
            &event_id,
            &etype,
            logical_time,
            JOURNAL_SCHEMA_VERSION,
            &prev,
            &payload,
        );
        self.seen_event_ids.insert(event_id.clone());
        self.events.push(StateEvent {
            sequence_id: seq,
            event_id,
            event_type: etype,
            logical_time,
            schema_version: JOURNAL_SCHEMA_VERSION.to_string(),
            previous_event_hash: prev,
            canonical_payload: payload,
            event_hash: hash,
        });
        true
    }

    pub fn verify_chain(&self) -> Result<String, JournalError> {
        let mut prev = GENESIS_HASH.to_string();
        for (i, ev) in self.events.iter().enumerate() {
            let expected_seq = i as u64;
            if ev.sequence_id != expected_seq {
                return Err(JournalError::SequenceMismatch {
                    expected: expected_seq,
                    got: ev.sequence_id,
                });
            }
            if ev.schema_version != JOURNAL_SCHEMA_VERSION {
                return Err(JournalError::SchemaMismatch {
                    seq: ev.sequence_id,
                    got: ev.schema_version.clone(),
                });
            }
            if ev.previous_event_hash != prev {
                return Err(JournalError::PreviousHashMismatch {
                    seq: ev.sequence_id,
                    expected: prev,
                    got: ev.previous_event_hash.clone(),
                });
            }
            let recomputed = compute_event_hash(
                ev.sequence_id,
                &ev.event_id,
                &ev.event_type,
                ev.logical_time,
                &ev.schema_version,
                &ev.previous_event_hash,
                &ev.canonical_payload,
            );
            if ev.event_hash != recomputed {
                return Err(JournalError::EventHashMismatch {
                    seq: ev.sequence_id,
                    expected: recomputed,
                    got: ev.event_hash.clone(),
                });
            }
            prev = ev.event_hash.clone();
        }
        Ok(prev)
    }

    pub fn verify_against_anchor(&self, expected_digest: &str, expected_count: u64) -> Result<(), JournalError> {
        let head = self.verify_chain()?;
        if head != expected_digest || self.len() != expected_count {
            return Err(JournalError::AnchorMismatch {
                expected_digest: expected_digest.to_string(),
                expected_count,
                got_digest: head,
                got_count: self.len(),
            });
        }
        Ok(())
    }

    pub fn serialized_bytes(&self) -> usize {
        serde_json::to_vec(&self.events).map(|v| v.len()).unwrap_or(0)
    }
}
