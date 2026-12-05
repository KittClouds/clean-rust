#![forbid(unsafe_code)]

//! Source-binding integrity checks. Passing these checks establishes that a referenced byte span
//! exists in the requested revision; it does not establish that the span entails a typed claim.

use genesis_types::SourceBinding;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum BindingFailure {
    SourceUnavailable,
    RevisionMismatch,
    ContentHashMismatch,
    InvalidUtf8OrByteRange,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum BindingCheck {
    Passed,
    Failed(BindingFailure),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct SourceBindingAssessment {
    pub revision: BindingCheck,
    pub content: BindingCheck,
    pub coordinates: BindingCheck,
}

impl SourceBindingAssessment {
    pub const fn is_valid(self) -> bool {
        matches!(self.revision, BindingCheck::Passed)
            && matches!(self.content, BindingCheck::Passed)
            && matches!(self.coordinates, BindingCheck::Passed)
    }
}

/// Provides only the exact source revision chosen by the caller's own access policy.
pub trait SourceResolver {
    fn resolve(&self, doc_id: u64) -> Option<(u64, &[u8])>;
}

/// Validates revision, content digest, and UTF-8 byte coordinates independently.
/// A passing result proves span existence, not semantic entailment.
pub fn verify_source_binding<R: SourceResolver + ?Sized>(
    binding: &SourceBinding,
    resolver: &R,
) -> SourceBindingAssessment {
    let Some((revision_id, bytes)) = resolver.resolve(binding.doc_id) else {
        let missing = BindingCheck::Failed(BindingFailure::SourceUnavailable);
        return SourceBindingAssessment {
            revision: missing,
            content: missing,
            coordinates: missing,
        };
    };

    let revision = if revision_id == binding.revision_id {
        BindingCheck::Passed
    } else {
        BindingCheck::Failed(BindingFailure::RevisionMismatch)
    };
    let content = if blake3::hash(bytes).as_bytes() == &binding.content_blake3.0 {
        BindingCheck::Passed
    } else {
        BindingCheck::Failed(BindingFailure::ContentHashMismatch)
    };
    let start = binding.span.start_byte as usize;
    let end = binding.span.end_byte as usize;
    let coordinates = match std::str::from_utf8(bytes) {
        Ok(text)
            if start <= end
                && end <= bytes.len()
                && text.is_char_boundary(start)
                && text.is_char_boundary(end) =>
        {
            BindingCheck::Passed
        }
        _ => BindingCheck::Failed(BindingFailure::InvalidUtf8OrByteRange),
    };
    SourceBindingAssessment {
        revision,
        content,
        coordinates,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use genesis_types::{Blake3Digest, SourceByteSpan};

    struct Fixture;

    impl SourceResolver for Fixture {
        fn resolve(&self, doc_id: u64) -> Option<(u64, &[u8])> {
            (doc_id == 4).then_some((8, "évidence".as_bytes()))
        }
    }

    fn binding(start_byte: u32, end_byte: u32) -> SourceBinding {
        SourceBinding {
            doc_id: 4,
            revision_id: 8,
            content_blake3: Blake3Digest(*blake3::hash("évidence".as_bytes()).as_bytes()),
            // Public fields can bypass SourceByteSpan::new, so the resolver validates ordering.
            span: SourceByteSpan {
                start_byte,
                end_byte,
            },
        }
    }

    #[test]
    fn verifies_exact_source_integrity_without_claiming_entailment() {
        assert!(verify_source_binding(&binding(0, 9), &Fixture).is_valid());
    }

    #[test]
    fn rejects_mid_codepoint_byte_offsets() {
        let source = verify_source_binding(&binding(0, 1), &Fixture);
        assert_eq!(
            source.coordinates,
            BindingCheck::Failed(BindingFailure::InvalidUtf8OrByteRange)
        );
        assert!(!source.is_valid());
    }

    #[test]
    fn rejects_reversed_and_out_of_range_spans() {
        for invalid in [binding(8, 2), binding(0, 10)] {
            let source = verify_source_binding(&invalid, &Fixture);
            assert_eq!(
                source.coordinates,
                BindingCheck::Failed(BindingFailure::InvalidUtf8OrByteRange)
            );
        }
    }
}
