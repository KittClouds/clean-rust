//! Canonical BLAKE3 hash-chained event journal for OSG-01 (Gate G8).
//! Supports idempotent deduplication, deterministic replay, interrupt/resume,
//! and cryptographic tamper detection.

use crate::schema::{EventPayloadV1, LogicalTime};
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct JournalEntryV1 {
    pub seq: u64,
    pub event_id: String,
    pub logical_time: LogicalTime,
    pub payload: EventPayloadV1,
    pub prev_hash: String,
    pub entry_hash: String,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct EventJournalV1 {
    pub entries: Vec<JournalEntryV1>,
    seen_event_ids: BTreeSet<String>,
}

impl EventJournalV1 {
    pub fn new() -> Self {
        Self {
            entries: Vec::new(),
            seen_event_ids: BTreeSet::new(),
        }
    }

    pub fn head_hash(&self) -> String {
        self.entries
            .last()
            .map(|e| e.entry_hash.clone())
            .unwrap_or_else(|| "GENESIS_OSG01".to_string())
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }

    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    pub fn has_seen(&self, event_id: &str) -> bool {
        self.seen_event_ids.contains(event_id)
    }

    pub fn compute_entry_hash(
        seq: u64,
        event_id: &str,
        logical_time: LogicalTime,
        payload: &EventPayloadV1,
        prev_hash: &str,
    ) -> String {
        let mut h = blake3::Hasher::new();
        h.update(&seq.to_le_bytes());
        h.update(event_id.as_bytes());
        h.update(&logical_time.to_le_bytes());
        let pbytes = serde_json::to_vec(payload).expect("journal payload serialize");
        h.update(&pbytes);
        h.update(prev_hash.as_bytes());
        h.finalize().to_hex().to_string()
    }

    /// Returns `true` if newly appended, `false` if duplicate event_id (idempotent no-op).
    pub fn append(
        &mut self,
        event_id: String,
        logical_time: LogicalTime,
        payload: EventPayloadV1,
    ) -> bool {
        if !self.seen_event_ids.insert(event_id.clone()) {
            return false;
        }
        let seq = self.entries.len() as u64;
        let prev_hash = self.head_hash();
        let entry_hash =
            Self::compute_entry_hash(seq, &event_id, logical_time, &payload, &prev_hash);
        self.entries.push(JournalEntryV1 {
            seq,
            event_id,
            logical_time,
            payload,
            prev_hash,
            entry_hash,
        });
        true
    }

    pub fn verify_chain(&self) -> Result<(), String> {
        let mut expected_prev = "GENESIS_OSG01".to_string();
        for (i, e) in self.entries.iter().enumerate() {
            if e.seq != i as u64 {
                return Err(format!("SequenceMismatch at {i}: got {}", e.seq));
            }
            if e.prev_hash != expected_prev {
                return Err(format!("PrevHashMismatch at {i}"));
            }
            let recomputed = Self::compute_entry_hash(
                e.seq,
                &e.event_id,
                e.logical_time,
                &e.payload,
                &e.prev_hash,
            );
            if recomputed != e.entry_hash {
                return Err(format!("EntryHashTampered at {i}"));
            }
            expected_prev = e.entry_hash.clone();
        }
        Ok(())
    }

    /// Creates a tampered copy of the journal at `index` for Gate G8 negative audit.
    pub fn tamper_copy(&self, index: usize) -> Self {
        let mut copy = self.clone();
        if let Some(entry) = copy.entries.get_mut(index) {
            entry.logical_time = entry.logical_time.wrapping_add(1);
        }
        copy
    }
}
