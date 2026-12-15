//! Persistent Scientist Notebook, Temporal Observatory, Epistemic Projection,
//! and Foxglove Wing storage engine (`kammi-notebook-store`).
//!
//! Structural guarantees:
//! - Physical domain isolation: `kinetic_kammi` (`notebook.sqlite`) and each
//!   `foxglove:<world_id>` (`foxglove_<world_id>.sqlite`) live in separate SQLite WAL
//!   databases sharing one schema and Rust engine.
//! - Zero authority escalation: working notes never gain V3 `verified`/`governing`
//!   status or `author_approved_canon` without explicit Owner authorization.
//! - Secret & custody boundary: blocks `custody:*`, sealed eval tokens, and credential
//!   patterns across writes, links, and reads.
//! - Transactional consistency: SQLite WAL + `synchronous = FULL`, CAS `expected_revision`,
//!   idempotency dedup, atomic FTS5 maintenance, and instant revocation.

pub mod schema;
pub mod store;
pub mod types;

pub use store::{MansionStores, SourceWorkspaceMap};
pub use types::{
    AccessTier, DomainAccessContext, DomainProjectInput, EpistemicLayer, EpistemicStance,
    LabBoardInput, LegacyBoardImportRow, MansionDomain, NotebookEntryRecord, NotebookError,
    NotebookLinkInput, NotebookSearchHit, NotebookSearchInput, NotebookWriteInput,
    TemporalQueryInput, TemporalWriteInput, WorkingAuthority, DEFAULT_SCIENTIFIC_DOMAIN,
    MAX_NOTE_BODY_BYTES, MAX_RESPONSE_JSON_BYTES,
};
