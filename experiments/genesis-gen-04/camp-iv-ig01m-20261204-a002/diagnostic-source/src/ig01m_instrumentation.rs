//! Measurement-only hooks for the isolated IG-01M source copy.
//! This module is not present in, and must never be copied back to, the frozen parent.

use std::cell::RefCell;
use std::mem::size_of;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct AccessEvent {
    pub event_sequence: u64,
    pub parent_event: Option<u64>,
    pub operation: &'static str,
    pub representation: &'static str,
    pub namespace: usize,
    pub document: usize,
    pub term_key: Option<u32>,
    pub responsibility: &'static str,
    pub outcome: &'static str,
    pub stream_start: Option<usize>,
    pub stream_end: Option<usize>,
    /// Count of stream block-count headers; kept distinct from directory-row visits.
    pub block_headers_visited: u64,
    pub headers_visited: u64,
    pub header_bytes_inspected: u64,
    pub payload_bytes_handed_to_decoder: u64,
    pub materialized_spans: u64,
    pub materialized_occurrences: u64,
    /// Capacity of the caller-owned position decode buffer observed for this operation.
    pub temporary_position_buffer_capacity_bytes: u64,
    /// Capacity of the enumeration descriptor buffer used by full-span scans.
    pub temporary_span_descriptor_capacity_bytes: u64,
    /// Capacity of the temporary event vector and nesting stack used by this trace.
    pub temporary_trace_event_capacity_bytes: u64,
    pub temporary_trace_stack_capacity_bytes: u64,
}

/// Versioned, owning JSONL record. This is the persistent observation contract; the internal
/// event remains an execution structure and does not acquire an implicit serialization schema.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct AccessEventRecordV1 {
    pub schema: String,
    pub event_sequence: u64,
    pub parent_event: Option<u64>,
    pub operation: String,
    pub representation: String,
    pub namespace: usize,
    pub document: usize,
    pub term_key: Option<u32>,
    pub responsibility: String,
    pub outcome: String,
    pub stream_start: Option<usize>,
    pub stream_end: Option<usize>,
    pub block_headers_visited: u64,
    pub headers_visited: u64,
    pub header_bytes_inspected: u64,
    pub payload_bytes_handed_to_decoder: u64,
    pub materialized_spans: u64,
    pub materialized_occurrences: u64,
    pub temporary_position_buffer_capacity_bytes: u64,
    pub temporary_span_descriptor_capacity_bytes: u64,
    pub temporary_trace_event_capacity_bytes: u64,
    pub temporary_trace_stack_capacity_bytes: u64,
}

impl AccessEvent {
    pub fn persistent_v1(&self) -> AccessEventRecordV1 {
        AccessEventRecordV1 {
            schema: "genesis.ig01m.access-event/v1".to_owned(),
            event_sequence: self.event_sequence,
            parent_event: self.parent_event,
            operation: self.operation.to_owned(),
            representation: self.representation.to_owned(),
            namespace: self.namespace,
            document: self.document,
            term_key: self.term_key,
            responsibility: self.responsibility.to_owned(),
            outcome: self.outcome.to_owned(),
            stream_start: self.stream_start,
            stream_end: self.stream_end,
            block_headers_visited: self.block_headers_visited,
            headers_visited: self.headers_visited,
            header_bytes_inspected: self.header_bytes_inspected,
            payload_bytes_handed_to_decoder: self.payload_bytes_handed_to_decoder,
            materialized_spans: self.materialized_spans,
            materialized_occurrences: self.materialized_occurrences,
            temporary_position_buffer_capacity_bytes: self.temporary_position_buffer_capacity_bytes,
            temporary_span_descriptor_capacity_bytes: self.temporary_span_descriptor_capacity_bytes,
            temporary_trace_event_capacity_bytes: self.temporary_trace_event_capacity_bytes,
            temporary_trace_stack_capacity_bytes: self.temporary_trace_stack_capacity_bytes,
        }
    }
}

#[derive(Default)]
struct TraceState {
    events: Vec<AccessEvent>,
    stack: Vec<usize>,
}

thread_local! {
    static TRACE: RefCell<Option<TraceState>> = const { RefCell::new(None) };
}

/// Capture only operations on the current thread. Nested calls attach to their parent event.
pub fn with_access_trace<R>(f: impl FnOnce() -> R) -> (R, Vec<AccessEvent>) {
    let previous = TRACE.with(|cell| cell.replace(Some(TraceState::default())));
    let result = f();
    let current = TRACE.with(|cell| cell.replace(previous));
    (result, current.map(|state| state.events).unwrap_or_default())
}

pub(crate) fn begin(operation: &'static str, namespace: usize, document: usize, term: Option<u32>, responsibility: &'static str) -> Option<u64> {
    TRACE.with(|cell| {
        let mut guard = cell.borrow_mut();
        let state = guard.as_mut()?;
        let parent = state.stack.last().map(|&i| state.events[i].event_sequence);
        let seq = state.events.len() as u64 + 1;
        state.events.push(AccessEvent {
            event_sequence: seq,
            parent_event: parent,
            operation,
            representation: "idx_p2_stream",
            namespace,
            document,
            term_key: term,
            responsibility,
            outcome: "in_progress",
            ..AccessEvent::default()
        });
        let index = state.events.len() - 1;
        state.stack.push(index);
        state.events[index].temporary_trace_event_capacity_bytes =
            (state.events.capacity() * size_of::<AccessEvent>()) as u64;
        state.events[index].temporary_trace_stack_capacity_bytes =
            (state.stack.capacity() * size_of::<usize>()) as u64;
        Some(seq)
    })
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PinnedSourceIdentity {
    pub namespace: String,
    pub document_id: u64,
    pub revision_id: u64,
    pub byte_len: u64,
    pub content_blake3: [u8; 32],
}

pub fn verify_source_identity(expected: &PinnedSourceIdentity, observed: &PinnedSourceIdentity) -> Result<(), &'static str> {
    if expected.namespace != observed.namespace { return Err("namespace_mismatch"); }
    if expected.document_id != observed.document_id { return Err("document_id_mismatch"); }
    if expected.revision_id != observed.revision_id { return Err("revision_mismatch"); }
    if expected.byte_len != observed.byte_len { return Err("byte_length_mismatch"); }
    if expected.content_blake3 != observed.content_blake3 { return Err("content_digest_mismatch"); }
    Ok(())
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ReuseDecision {
    pub event_sequence: u64,
    pub disposition: &'static str,
    pub reused_from_event: Option<u64>,
}

/// Query-local exact-key replay. Call once per query; it never carries keys across invocations.
pub fn replay_exact_key_reuse(events: &[AccessEvent]) -> Vec<ReuseDecision> {
    let mut seen = std::collections::HashMap::<(usize, usize, u32), u64>::new();
    let mut result = Vec::with_capacity(events.len());
    for event in events {
        let eligible = event.responsibility == "selective_lookup"
            && event.term_key.is_some()
            && matches!(event.outcome, "hit" | "hit_empty" | "miss");
        let reused = if eligible {
            let key = (event.namespace, event.document, event.term_key.unwrap());
            seen.get(&key).copied().or_else(|| { seen.insert(key, event.event_sequence); None })
        } else { None };
        result.push(ReuseDecision {
            event_sequence: event.event_sequence,
            disposition: if reused.is_some() { "exact_key_reuse" } else { "physical_access" },
            reused_from_event: reused,
        });
    }
    result
}

pub(crate) fn finish(sequence: Option<u64>, outcome: &'static str, spans: u64, occurrences: u64) {
    if sequence.is_none() { return; }
    TRACE.with(|cell| {
        let mut guard = cell.borrow_mut();
        if let Some(state) = guard.as_mut() {
            if let Some(index) = state.events.iter().position(|event| Some(event.event_sequence) == sequence) {
                let event = &mut state.events[index];
                event.outcome = outcome;
                event.materialized_spans += spans;
                event.materialized_occurrences += occurrences;
                if state.stack.last().copied() == Some(index) {
                    state.stack.pop();
                } else if let Some(position) = state.stack.iter().rposition(|&active| active == index) {
                    state.stack.remove(position);
                }
            }
        }
    });
}

pub(crate) fn temporary_state(sequence: Option<u64>, position_capacity_bytes: usize, span_descriptor_capacity_bytes: usize) {
    let Some(sequence) = sequence else { return; };
    TRACE.with(|cell| {
        let mut guard = cell.borrow_mut();
        let Some(state) = guard.as_mut() else { return; };
        if let Some(event) = state.events.iter_mut().find(|event| event.event_sequence == sequence) {
            event.temporary_position_buffer_capacity_bytes = position_capacity_bytes as u64;
            event.temporary_span_descriptor_capacity_bytes = span_descriptor_capacity_bytes as u64;
        }
    });
}

pub(crate) fn header_visit(start: usize) {
    TRACE.with(|cell| {
        let mut guard = cell.borrow_mut();
        let Some(state) = guard.as_mut() else { return; };
        let Some(&index) = state.stack.last() else { return; };
        let event = &mut state.events[index];
        event.headers_visited += 1;
        event.stream_start.get_or_insert(start);
    });
}

pub(crate) fn block_header(bytes: usize) {
    TRACE.with(|cell| {
        let mut guard = cell.borrow_mut();
        if let Some(state) = guard.as_mut() {
            if let Some(&index) = state.stack.last() {
                state.events[index].block_headers_visited += 1;
                state.events[index].header_bytes_inspected += bytes as u64;
            }
        }
    });
}

pub(crate) fn header_complete(start: usize, end: usize, payload_bytes: usize) {
    TRACE.with(|cell| {
        let mut guard = cell.borrow_mut();
        if let Some(state) = guard.as_mut() {
            if let Some(&index) = state.stack.last() {
                let event = &mut state.events[index];
                event.header_bytes_inspected += end.saturating_sub(start) as u64;
                event.stream_end = Some(end.saturating_add(payload_bytes));
            }
        }
    });
}

pub(crate) fn header_failed(bytes: usize) {
    TRACE.with(|cell| {
        let mut guard = cell.borrow_mut();
        if let Some(state) = guard.as_mut() {
            if let Some(&index) = state.stack.last() {
                state.events[index].header_bytes_inspected += bytes as u64;
            }
        }
    });
}

pub(crate) fn payload_handed(bytes: usize) {
    TRACE.with(|cell| {
        let mut guard = cell.borrow_mut();
        if let Some(state) = guard.as_mut() {
            if let Some(&index) = state.stack.last() {
                state.events[index].payload_bytes_handed_to_decoder += bytes as u64;
            }
        }
    });
}

pub(crate) fn materialized(occurrences: usize) {
    TRACE.with(|cell| {
        let mut guard = cell.borrow_mut();
        if let Some(state) = guard.as_mut() {
            if let Some(&index) = state.stack.last() {
                let event = &mut state.events[index];
                event.materialized_spans += 1;
                event.materialized_occurrences += occurrences as u64;
            }
        }
    });
}
