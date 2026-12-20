//! ENG-IDX-01: Standalone Persistent Revision-Aware Documentary Section Index.
//! Zero coupling to phoenix-native workspace or BANK-06 execution.

pub mod qps;
pub mod sectionizer;
pub mod snapshot;
pub mod span_table;

use serde::{Deserialize, Serialize};
use thiserror::Error;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum QueryRevision {
    Current,
    Pinned(u64),
}

#[derive(Clone, Copy, Debug)]
pub struct ImmutableSourceRef<'a> {
    pub source_id: &'a str,
    pub raw_bytes: &'a [u8],
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct VerifiedSpan {
    pub doc_id: u32,
    pub revision_id: u64,
    pub byte_start: usize,
    pub byte_end: usize,
    pub heading_path: Vec<String>,
    pub text: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct SectionIndexCoverageReceipt {
    pub source_id: String,
    pub revision_id: u64,
    pub indexed_sections: usize,
    pub searched_sections: usize,
    pub returned_sections: usize,
    pub materialized_sections: usize,
    pub interpreted_sections: usize,
    pub bytes_materialized: usize,
    pub uninformative_heading_count: usize,
    pub defeater_exhaustion_claimed: bool,
}

#[derive(Debug, Error)]
pub enum IndexError {
    #[error("missing span table entry for doc_id={0}")]
    MissingSpanEntry(u32),
    #[error("source snapshot mismatch: expected {expected_hash}, got {actual_hash}")]
    SourceSnapshotMismatch { expected_hash: String, actual_hash: String },
    #[error("span bounds [{byte_start}..{byte_end}) out of doc bounds {doc_len}")]
    OutOfBoundsSpan { byte_start: usize, byte_end: usize, doc_len: usize },
    #[error("span BLAKE3 mismatch: expected {expected}, actual {actual}")]
    SpanChecksumMismatch { expected: String, actual: String },
    #[error("invalid strict UTF-8 codepoint boundary at [{byte_start}..{byte_end})")]
    InvalidUtf8Boundary { byte_start: usize, byte_end: usize },
    #[error("stale snapshot on Current query: snapshot rev {requested_or_pinned_rev} != latest rev {latest_rev}")]
    StaleCurrentRevision { requested_or_pinned_rev: u64, latest_rev: u64 },
    #[error("missing snapshot ({0}, rev {1})")]
    MissingSnapshot(String, u64),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("json error: {0}")]
    Json(#[from] serde_json::Error),
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::snapshot::SnapshotRegistry;
    use crate::span_table::SpanTableEntry;

    #[test]
    fn test_mid_codepoint_utf8_fails_closed() {
        // Construct a doc containing a 4-byte emoji (bytes 4..8)
        let raw = "Hi: \u{1F40B} whale".as_bytes();
        let mut table = crate::span_table::SectionSpanTable::default();
        // Deliberately slice mid-codepoint (4..6 splits the 4-byte whale emoji)
        let bad_slice = &raw[4..6];
        let bad_hash = blake3::hash(bad_slice).to_hex().to_string();
        table.insert(SpanTableEntry {
            doc_id: 0,
            source_id: "doc_utf8".into(),
            revision_id: 1,
            content_blake3_hex: blake3::hash(raw).to_hex().to_string(),
            source_byte_len: raw.len(),
            byte_start: 4,
            byte_end: 6,
            span_blake3_hex: bad_hash,
            heading_path: vec!["root".into()],
            channel_flags: 1,
            uninformative_heading: false,
        });
        let err = table
            .materialize_verified(0, &ImmutableSourceRef { source_id: "doc_utf8", raw_bytes: raw })
            .unwrap_err();
        assert!(matches!(err, IndexError::InvalidUtf8Boundary { byte_start: 4, byte_end: 6 }));
    }

    #[test]
    fn test_source_snapshot_mismatch_even_if_local_slice_identical() {
        // Two documents share an identical paragraph slice, verify mismatch fails!
        let raw1 = b"# H1\n\nIdentical clause here.\n";
        let raw2 = b"# H1\n\nIdentical clause here.\n\n## Next\nContradiction!\n";
        let mut reg = SnapshotRegistry::default();
        reg.build_and_publish(&ImmutableSourceRef { source_id: "d1", raw_bytes: raw1 }, 1, None).unwrap();
        let err = reg
            .query(1, QueryRevision::Current, &ImmutableSourceRef { source_id: "d1", raw_bytes: raw2 }, "Identical", 3, true)
            .unwrap_err();
        assert!(matches!(err, IndexError::SourceSnapshotMismatch { .. }));
    }

    #[test]
    fn test_historical_pinned_allowed_while_stale_current_rejected() {
        let r1 = b"# V1\n\nFirst release metric valid.\n";
        let r2 = b"# V2\n\nSecond release superseded first.\n";
        let mut reg = SnapshotRegistry::default();
        reg.build_and_publish(&ImmutableSourceRef { source_id: "docA", raw_bytes: r1 }, 1, None).unwrap();
        reg.build_and_publish(&ImmutableSourceRef { source_id: "docA", raw_bytes: r2 }, 2, None).unwrap();

        // Stale Current query passing rev=1 must fail closed
        let stale_err = reg
            .query(1, QueryRevision::Current, &ImmutableSourceRef { source_id: "docA", raw_bytes: r1 }, "metric", 2, true)
            .unwrap_err();
        assert!(matches!(stale_err, IndexError::StaleCurrentRevision { requested_or_pinned_rev: 1, latest_rev: 2 }));

        // Explicit historical Pinned(1) query succeeds cleanly!
        let (spans, receipt, _, _) = reg
            .query(1, QueryRevision::Pinned(1), &ImmutableSourceRef { source_id: "docA", raw_bytes: r1 }, "metric", 2, true)
            .unwrap();
        assert_eq!(spans.len(), 1);
        assert_eq!(receipt.interpreted_sections, 0);
        assert!(!receipt.defeater_exhaustion_claimed);
    }

    #[test]
    fn test_unicode_tables_nested_headings_and_tail_channel_retrieval() {
        let doc = concat!(
            "# Top Level \u{1F98A}\n\n",
            "## Sub \u{4E2D}\u{6587}\n\nPositive `op_sync_alpha` claim.\n\n",
            "| k | v |\n|---|---|\n| parity | pass |\n\n",
            "```rust\nlet unclosed_marker = 1;\n```\n\n",
            "## Next\n\nVERDICT: FAIL on tail latency.\n"
        );
        let raw = doc.as_bytes();
        let mut reg = SnapshotRegistry::default();
        reg.build_and_publish(&ImmutableSourceRef { source_id: "edge", raw_bytes: raw }, 1, None).unwrap();
        let (spans, receipt, _, _) = reg
            .query(1, QueryRevision::Current, &ImmutableSourceRef { source_id: "edge", raw_bytes: raw }, "op_sync_alpha", 1, true)
            .unwrap();
        // Top-k = 1 positive + tail ## Next via opposition channel!
        assert!(spans.iter().any(|s| s.text.contains("VERDICT: FAIL")));
        assert!(receipt.indexed_sections >= 2);
        assert_eq!(receipt.interpreted_sections, 0);
        assert!(!receipt.defeater_exhaustion_claimed);
    }

    #[test]
    fn test_100k_token_log_memory_and_integrity() {
        let mut doc = String::with_capacity(900_000);
        for i in 0..5000 {
            doc.push_str(&format!("## Log Entry {i}\n\nMetric step {i} recorded for `LOG_search.md` check alpha beta gamma delta epsilon zeta.\n\n"));
        }
        doc.push_str("## Next\n\nVERDICT: discontinued old cutoff.\n");
        let raw = doc.as_bytes();
        let mut reg = SnapshotRegistry::default();
        reg.build_and_publish(&ImmutableSourceRef { source_id: "long_log", raw_bytes: raw }, 1, None).unwrap();
        let (spans, receipt, _, _) = reg
            .query(1, QueryRevision::Current, &ImmutableSourceRef { source_id: "long_log", raw_bytes: raw }, "LOG_search.md", 2, true)
            .unwrap();
        assert!(!spans.is_empty());
        assert!(receipt.indexed_sections > 4000);
        assert!(spans.iter().any(|s| s.text.contains("discontinued")));
    }
}
