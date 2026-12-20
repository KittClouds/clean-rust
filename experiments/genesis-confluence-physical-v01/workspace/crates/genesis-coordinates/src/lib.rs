#![forbid(unsafe_code)]

//! On-demand UTF-8 byte anchoring for documents already surviving native retrieval.
//!
//! Replay delegates token boundaries to the byte-frozen QPS scanner. The token-to-byte sidecar
//! is an in-memory differential candidate; this crate does not change the index format or persist
//! corpus-sized coordinate tables.

use genesis_core::acq_v01::scan_token_spans;
use genesis_core::pack_eval::{tokenize_qps_exact, TokenOcc};
use genesis_core::{ScoredCandidate, SearchResponse};
use genesis_types::{SourceBinding, SourceByteSpan};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum CoordinateError {
    SourceIdentityMismatch,
    RevisionMismatch,
    InvalidFullDocumentBinding,
    SourceDigestMismatch,
    SourceTooLarge,
    SidecarTokenCountMismatch,
}

/// A literal query-token occurrence located by the frozen tokenizer.
///
/// This is a retrieval anchor candidate. It does not prove that this token caused the document's
/// score or that the surrounding text supports a semantic claim.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct RetrievalAnchor {
    pub source: SourceBinding,
    pub query_position: u32,
    pub token_position: u32,
    pub segment: u32,
}

/// A non-owning view of the complete body text required by a retrieval result.
#[derive(Clone, Copy, Debug)]
pub struct RetrievedSource<'a> {
    pub doc_id: u64,
    pub revision_id: u64,
    pub text: &'a str,
}

/// Result of bounded replay. `truncated` is true if at least one additional matching token
/// existed beyond the caller's output limit. The scan remains deterministic and never grows
/// `out` beyond `max_anchors`.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct BoundedReplay {
    pub emitted: usize,
    pub truncated: bool,
}

/// Replay raw query tokens over one surviving document, emitting exact byte anchors into `out`.
/// Reuse `out` across candidates to amortize allocation. The document identity, revision and
/// content digest are checked before any coordinates are returned.
pub fn replay_query_anchors(
    candidate: ScoredCandidate,
    source: RetrievedSource<'_>,
    query: &str,
    out: &mut Vec<RetrievalAnchor>,
) -> Result<usize, CoordinateError> {
    let query_tokens = tokenize_qps_exact(query);
    out.clear();
    let _ = replay_with_tokens(candidate, source, &query_tokens, out, None)?;
    Ok(out.len())
}

/// As `replay_query_anchors`, with a hard bound on retained anchor records. This is intended for
/// online inspectors that must fail closed rather than allocate in proportion to repeated terms.
pub fn replay_query_anchors_bounded(
    candidate: ScoredCandidate,
    source: RetrievedSource<'_>,
    query: &str,
    max_anchors: usize,
    out: &mut Vec<RetrievalAnchor>,
) -> Result<BoundedReplay, CoordinateError> {
    let query_tokens = tokenize_qps_exact(query);
    out.clear();
    let truncated = replay_with_tokens(candidate, source, &query_tokens, out, Some(max_anchors))?;
    Ok(BoundedReplay {
        emitted: out.len(),
        truncated,
    })
}

/// Query response convenience wrapper. Its output remains in native rank order, then source-token
/// and query-token order within each candidate.
pub fn replay_response_anchors(
    response: &SearchResponse,
    sources: &[RetrievedSource<'_>],
    query: &str,
    out: &mut Vec<RetrievalAnchor>,
) -> Result<usize, CoordinateError> {
    if sources.len() != response.hits.len() {
        return Err(CoordinateError::InvalidFullDocumentBinding);
    }
    out.clear();
    let query_tokens = tokenize_qps_exact(query);
    for (candidate, source) in response.hits.iter().copied().zip(sources.iter().copied()) {
        let _ = replay_with_tokens(candidate, source, &query_tokens, out, None)?;
    }
    Ok(out.len())
}

fn replay_with_tokens(
    candidate: ScoredCandidate,
    source: RetrievedSource<'_>,
    query_tokens: &[TokenOcc],
    out: &mut Vec<RetrievalAnchor>,
    max_anchors: Option<usize>,
) -> Result<bool, CoordinateError> {
    validate_full_source(candidate.source, source)?;
    if query_tokens.is_empty() {
        return Ok(false);
    }
    let mut truncated = false;
    let mut token_position = 0u32;
    scan_token_spans(source.text, |token| {
        let token_text = &source.text[token.start..token.end];
        for query_token in query_tokens {
            if qps_lowercase_eq(token_text, &query_token.token) {
                if max_anchors.is_none_or(|limit| out.len() < limit) {
                    let mut binding = candidate.source;
                    binding.span = SourceByteSpan {
                        start_byte: token.start as u32,
                        end_byte: token.end as u32,
                    };
                    out.push(RetrievalAnchor {
                        source: binding,
                        query_position: query_token.position,
                        token_position,
                        segment: token.segment,
                    });
                } else {
                    truncated = true;
                }
            }
        }
        token_position = token_position.saturating_add(1);
    });
    Ok(truncated)
}

/// Candidate token-position-to-byte-span sidecar. It is built only for the selected source and
/// has no persistent file format or index lifecycle.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct TokenByteSidecar {
    source: SourceBinding,
    spans: Box<[SourceByteSpan]>,
    segments: Box<[u32]>,
}

impl TokenByteSidecar {
    pub fn build(
        binding: SourceBinding,
        source: RetrievedSource<'_>,
    ) -> Result<Self, CoordinateError> {
        validate_full_source(binding, source)?;
        let mut spans = Vec::with_capacity(source.text.len() / 5);
        let mut segments = Vec::with_capacity(source.text.len() / 5);
        scan_token_spans(source.text, |token| {
            spans.push(SourceByteSpan {
                start_byte: token.start as u32,
                end_byte: token.end as u32,
            });
            segments.push(token.segment);
        });
        Ok(Self {
            source: binding,
            spans: spans.into_boxed_slice(),
            segments: segments.into_boxed_slice(),
        })
    }

    pub fn token_count(&self) -> usize {
        self.spans.len()
    }

    pub fn anchors(
        &self,
        source: RetrievedSource<'_>,
        query: &str,
        out: &mut Vec<RetrievalAnchor>,
    ) -> Result<usize, CoordinateError> {
        validate_full_source(self.source, source)?;
        let source_tokens = tokenize_qps_exact(source.text);
        if source_tokens.len() != self.spans.len() || self.segments.len() != self.spans.len() {
            return Err(CoordinateError::SidecarTokenCountMismatch);
        }
        let query_tokens = tokenize_qps_exact(query);
        out.clear();
        for token in &source_tokens {
            let index = token.position as usize;
            let span = self.spans[index];
            for query_token in &query_tokens {
                if token.token == query_token.token {
                    let mut binding = self.source;
                    binding.span = span;
                    out.push(RetrievalAnchor {
                        source: binding,
                        query_position: query_token.position,
                        token_position: token.position,
                        segment: self.segments[index],
                    });
                }
            }
        }
        Ok(out.len())
    }
}

fn validate_full_source(
    binding: SourceBinding,
    source: RetrievedSource<'_>,
) -> Result<(), CoordinateError> {
    if binding.doc_id != source.doc_id {
        return Err(CoordinateError::SourceIdentityMismatch);
    }
    if binding.revision_id != source.revision_id {
        return Err(CoordinateError::RevisionMismatch);
    }
    let Some(len) = u32::try_from(source.text.len()).ok() else {
        return Err(CoordinateError::SourceTooLarge);
    };
    if binding.span.start_byte != 0 || binding.span.end_byte != len {
        return Err(CoordinateError::InvalidFullDocumentBinding);
    }
    if blake3::hash(source.text.as_bytes()).as_bytes() != &binding.content_blake3.0 {
        return Err(CoordinateError::SourceDigestMismatch);
    }
    Ok(())
}

#[inline]
fn qps_lowercase_eq(source_token: &str, normalized_query: &str) -> bool {
    source_token
        .chars()
        .flat_map(char::to_lowercase)
        .eq(normalized_query.chars())
}

#[cfg(test)]
mod tests {
    use super::*;
    use genesis_types::{Blake3Digest, SourceByteSpan};

    fn candidate(text: &str) -> ScoredCandidate {
        ScoredCandidate {
            source: SourceBinding {
                doc_id: 12,
                revision_id: 7,
                content_blake3: Blake3Digest(*blake3::hash(text.as_bytes()).as_bytes()),
                span: SourceByteSpan::new(0, text.len() as u32).unwrap(),
            },
            score_bits: 1.0f64.to_bits(),
        }
    }

    #[test]
    fn replay_emits_exact_multibyte_byte_ranges_and_repeated_query_matches() {
        let text = "Café\r\nFOX café";
        let source = RetrievedSource {
            doc_id: 12,
            revision_id: 7,
            text,
        };
        let mut anchors = Vec::new();
        let count =
            replay_query_anchors(candidate(text), source, "CAFÉ café", &mut anchors).unwrap();
        assert_eq!(count, 4);
        let actual: Vec<_> = anchors
            .iter()
            .map(|anchor| {
                let span = anchor.source.span;
                (
                    &text[span.start_byte as usize..span.end_byte as usize],
                    anchor.query_position,
                    anchor.token_position,
                    anchor.segment,
                )
            })
            .collect();
        assert_eq!(
            actual,
            [
                ("Café", 0, 0, 0),
                ("Café", 1, 0, 0),
                ("café", 0, 2, 2),
                ("café", 1, 2, 2),
            ]
        );
    }

    #[test]
    fn transient_byte_sidecar_matches_direct_replay() {
        let text = "Alpha βeta alpha.\r\nALPHA";
        let candidate = candidate(text);
        let source = RetrievedSource {
            doc_id: 12,
            revision_id: 7,
            text,
        };
        let sidecar = TokenByteSidecar::build(candidate.source, source).unwrap();
        let mut replay = Vec::new();
        let mut mapped = Vec::new();
        replay_query_anchors(candidate, source, "alpha βETA", &mut replay).unwrap();
        sidecar.anchors(source, "alpha βETA", &mut mapped).unwrap();
        assert_eq!(mapped, replay);
    }

    #[test]
    fn replay_rejects_wrong_revision_content_and_partial_binding() {
        let text = "green fox";
        let mut source = candidate(text);
        let mut anchors = Vec::new();
        let resolved = RetrievedSource {
            doc_id: 12,
            revision_id: 8,
            text,
        };
        assert_eq!(
            replay_query_anchors(source, resolved, "fox", &mut anchors),
            Err(CoordinateError::RevisionMismatch)
        );

        source = candidate(text);
        source.source.span.end_byte -= 1;
        assert_eq!(
            replay_query_anchors(
                source,
                RetrievedSource {
                    doc_id: 12,
                    revision_id: 7,
                    text
                },
                "fox",
                &mut anchors,
            ),
            Err(CoordinateError::InvalidFullDocumentBinding)
        );
    }

    #[test]
    fn query_with_no_qps_tokens_produces_no_anchors() {
        let text = "No tokens?";
        let mut anchors = vec![RetrievalAnchor {
            source: candidate(text).source,
            query_position: 0,
            token_position: 0,
            segment: 0,
        }];
        assert_eq!(
            replay_query_anchors(
                candidate(text),
                RetrievedSource {
                    doc_id: 12,
                    revision_id: 7,
                    text
                },
                "...\r\n",
                &mut anchors,
            ),
            Ok(0)
        );
        assert!(anchors.is_empty());
    }

    #[test]
    fn bounded_replay_never_retains_more_than_its_limit() {
        let text = "fox fox fox fox";
        let source = RetrievedSource {
            doc_id: 12,
            revision_id: 7,
            text,
        };
        let mut anchors = Vec::new();
        let result =
            replay_query_anchors_bounded(candidate(text), source, "fox", 2, &mut anchors).unwrap();
        assert_eq!(result.emitted, 2);
        assert!(result.truncated);
        assert_eq!(anchors.len(), 2);
    }
}
