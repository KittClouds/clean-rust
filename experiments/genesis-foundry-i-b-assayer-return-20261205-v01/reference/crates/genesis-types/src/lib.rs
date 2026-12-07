#![cfg_attr(not(feature = "std"), no_std)]
#![forbid(unsafe_code)]

//! Small shared contracts. This crate deliberately has no runtime dependencies.

/// A byte count; it cannot be passed where a model-word count is required.
#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct SourceBytes(pub u64);

/// A model-token/word count. It is intentionally distinct from source bytes.
#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct ModelWords(pub u64);

/// Stable graph node identity shared by read-only traversal and truth maintenance.
#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd)]
#[repr(transparent)]
pub struct NodeId(pub u64);

/// Substrate namespace for a local node ID. Local integers from Phoenix and Kammi are not
/// interchangeable without an explicit governed mapping.
#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd)]
#[repr(transparent)]
pub struct SubstrateId(pub u16);

/// Cross-substrate node identity. Generation binding remains a separate pinned snapshot value.
#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct NodeIdentity {
    pub substrate: SubstrateId,
    pub local_id: NodeId,
}

/// Canonical entity registry identity. Surface text is carried separately as evidence.
#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd)]
#[repr(transparent)]
pub struct EntityId(pub u64);

/// Stable edge identity used to make adjacency order total and deterministic.
#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd)]
#[repr(transparent)]
pub struct EdgeId(pub u64);

/// Stable source-span identity used to ground a typed witness.
#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd)]
#[repr(transparent)]
pub struct EvidenceSpanId(pub u64);

/// Version or revision identity; not a wall-clock timestamp.
#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd)]
#[repr(transparent)]
pub struct RevisionId(pub u64);

/// Finite automaton state used in graph traversal's visited product `(node, state)`.
#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd)]
#[repr(transparent)]
pub struct AutomatonState(pub u16);

/// Shared typed relation vocabulary. Unknown values remain explicit and never coerce.
#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub enum RelationType {
    DependsOn,
    Implements,
    Supersedes,
    DerivedFrom,
    MemberOf,
    MergedInto,
    SameEntity,
    CanonicalKeyEquivalence,
    DocumentContainsChapter,
    ChapterContainsParagraph,
    ParagraphContainsSentence,
    DocumentContainsDynamicChunk,
    Unknown(u16),
}

/// UTF-8 source byte offsets, compatible with Phoenix structural source coordinates.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct SourceByteSpan {
    pub start_byte: u32,
    pub end_byte: u32,
}

impl SourceByteSpan {
    pub const fn new(start_byte: u32, end_byte: u32) -> Option<Self> {
        if start_byte <= end_byte {
            Some(Self {
                start_byte,
                end_byte,
            })
        } else {
            None
        }
    }

    pub const fn len(self) -> SourceBytes {
        SourceBytes((self.end_byte - self.start_byte) as u64)
    }

    pub const fn is_empty(self) -> bool {
        self.start_byte == self.end_byte
    }
}

/// Content integrity is separate from authority or review status.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct Blake3Digest(pub [u8; 32]);

/// Immutable graph snapshot identity. The native revision is audit metadata; the digest binds
/// the complete generation so revisions cannot be inferred from the hash alone.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct GraphSnapshotBinding {
    pub revision: u64,
    pub generation_hash: Blake3Digest,
}

/// Immutable authority/governance snapshot identity, pinned alongside graph topology for a
/// reproducible query. It does not itself grant access or imply that a claim is true.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct AuthoritySnapshotBinding {
    pub revision: u64,
    pub generation_hash: Blake3Digest,
}

/// Topology and authority state observed together for one query execution.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct PinnedQueryEnvironment {
    pub topology: GraphSnapshotBinding,
    pub authority: AuthoritySnapshotBinding,
}

/// Identity of evidence within an immutable document revision.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct SourceBinding {
    pub doc_id: u64,
    pub revision_id: u64,
    pub content_blake3: Blake3Digest,
    pub span: SourceByteSpan,
}

/// Describes evidentiary/authority state; it is not derived from a hash match.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub enum AuthorityTier {
    Proposed,
    ReviewedAccepted,
    Verified,
    Governing,
    Superseded,
    Retracted,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn coordinate_units_and_order_are_explicit() {
        let span = SourceByteSpan::new(3, 9).unwrap();
        assert_eq!(span.len(), SourceBytes(6));
        assert!(SourceByteSpan::new(9, 3).is_none());
        let _model_words_are_a_distinct_unit = ModelWords(6);
    }

    #[test]
    fn local_node_numbers_are_namespaced_by_substrate() {
        let phoenix = NodeIdentity {
            substrate: SubstrateId(1),
            local_id: NodeId(7),
        };
        let kammi = NodeIdentity {
            substrate: SubstrateId(2),
            local_id: NodeId(7),
        };
        assert_ne!(phoenix, kammi);
    }
}
