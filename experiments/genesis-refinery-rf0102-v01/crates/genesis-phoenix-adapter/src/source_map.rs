use genesis_coordinates::{RetrievalAnchor, RetrievedSource};
use genesis_types::{Blake3Digest, SourceByteSpan};
use phoenix_analysis_contract::{
    AnalysisSpanRecord, PhoenixStructuralSubstrateV1, StructuralSpanKind,
};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum SourceMapError {
    InvalidSubstrate,
    SourceIdentityMismatch,
    RevisionMismatch,
    SourceLengthMismatch,
    ContentDigestMismatch,
    OverlappingSentences,
    AnchorOutOfBounds,
    AnchorNotUtf8Boundary,
    NoContainingSentence,
    InvalidParagraphBinding,
    InvalidChapterBinding,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct ContextualRegion {
    pub anchor: SourceByteSpan,
    pub sentence: SourceByteSpan,
    pub paragraph: SourceByteSpan,
    pub chapter: Option<SourceByteSpan>,
    pub analysis_generation: u64,
}

#[derive(Clone, Copy, Debug)]
struct ParagraphMap {
    span: SourceByteSpan,
    chapter_index: u32,
}

/// Validated, read-only mapping from exact retrieval bytes into Phoenix's existing structural
/// sentence and paragraph spans. It retains only compact paragraph/chapter coordinates.
pub struct PhoenixSourceMap<'a> {
    substrate: &'a PhoenixStructuralSubstrateV1,
    source: RetrievedSource<'a>,
    paragraphs: Box<[ParagraphMap]>,
    chapters: Box<[SourceByteSpan]>,
}

impl<'a> PhoenixSourceMap<'a> {
    pub fn open(
        substrate: &'a PhoenixStructuralSubstrateV1,
        source: RetrievedSource<'a>,
    ) -> Result<Self, SourceMapError> {
        substrate
            .validate()
            .map_err(|_| SourceMapError::InvalidSubstrate)?;
        if substrate.binding.native_document_id != source.doc_id {
            return Err(SourceMapError::SourceIdentityMismatch);
        }
        if substrate.binding.document_revision != source.revision_id {
            return Err(SourceMapError::RevisionMismatch);
        }
        if substrate.source_len as usize != source.text.len() {
            return Err(SourceMapError::SourceLengthMismatch);
        }
        let digest = *blake3::hash(source.text.as_bytes()).as_bytes();
        if digest != substrate.binding.content_hash {
            return Err(SourceMapError::ContentDigestMismatch);
        }

        let mut previous_end = 0;
        for (index, sentence) in substrate.sentences.iter().enumerate() {
            if index > 0 && sentence.start < previous_end {
                return Err(SourceMapError::OverlappingSentences);
            }
            previous_end = sentence.end;
        }

        let paragraphs: Box<[_]> = substrate
            .spans
            .iter()
            .filter(|span| span.kind == StructuralSpanKind::Paragraph)
            .map(|span| ParagraphMap {
                span: span_range(span),
                chapter_index: span.parent_index,
            })
            .collect();
        let chapters: Box<[_]> = substrate
            .spans
            .iter()
            .filter(|span| span.kind == StructuralSpanKind::Chapter)
            .map(span_range)
            .collect();

        Ok(Self {
            substrate,
            source,
            paragraphs,
            chapters,
        })
    }

    pub fn map_anchor(&self, anchor: RetrievalAnchor) -> Result<ContextualRegion, SourceMapError> {
        let binding = anchor.source;
        if binding.doc_id != self.source.doc_id {
            return Err(SourceMapError::SourceIdentityMismatch);
        }
        if binding.revision_id != self.source.revision_id {
            return Err(SourceMapError::RevisionMismatch);
        }
        if binding.content_blake3 != Blake3Digest(self.substrate.binding.content_hash) {
            return Err(SourceMapError::ContentDigestMismatch);
        }
        let span = binding.span;
        if span.start_byte >= span.end_byte || span.end_byte > self.substrate.source_len {
            return Err(SourceMapError::AnchorOutOfBounds);
        }
        let start = span.start_byte as usize;
        let end = span.end_byte as usize;
        if !self.source.text.is_char_boundary(start) || !self.source.text.is_char_boundary(end) {
            return Err(SourceMapError::AnchorNotUtf8Boundary);
        }

        let after_start = self
            .substrate
            .sentences
            .partition_point(|sentence| sentence.start <= span.start_byte);
        let sentence = after_start
            .checked_sub(1)
            .and_then(|index| self.substrate.sentences.get(index))
            .filter(|sentence| sentence.start <= span.start_byte && span.end_byte <= sentence.end)
            .ok_or(SourceMapError::NoContainingSentence)?;
        let paragraph = *self
            .paragraphs
            .get(sentence.paragraph_index as usize)
            .ok_or(SourceMapError::InvalidParagraphBinding)?;
        if paragraph.span.start_byte > span.start_byte || span.end_byte > paragraph.span.end_byte {
            return Err(SourceMapError::InvalidParagraphBinding);
        }
        let chapter = *self
            .chapters
            .get(paragraph.chapter_index as usize)
            .ok_or(SourceMapError::InvalidChapterBinding)?;
        if chapter.start_byte > paragraph.span.start_byte
            || paragraph.span.end_byte > chapter.end_byte
        {
            return Err(SourceMapError::InvalidChapterBinding);
        }

        Ok(ContextualRegion {
            anchor: span,
            sentence: SourceByteSpan {
                start_byte: sentence.start,
                end_byte: sentence.end,
            },
            paragraph: paragraph.span,
            chapter: Some(chapter),
            analysis_generation: self.substrate.binding.analysis_generation,
        })
    }
}

fn span_range(span: &AnalysisSpanRecord) -> SourceByteSpan {
    SourceByteSpan {
        start_byte: span.start,
        end_byte: span.end,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use genesis_types::SourceBinding;
    use phoenix_analysis_contract::{
        AnalysisChunkRecord, AnalysisModelIdentity, AnalysisSentenceRecord, StructuralDialogueHint,
        StructuralSentenceQuality,
    };

    fn model() -> AnalysisModelIdentity {
        AnalysisModelIdentity {
            model_id: "fixture".into(),
            artifact_hash: [1; 32],
            config_hash: [2; 32],
            runtime_id: "test".into(),
        }
    }

    fn fixture(text: &str) -> PhoenixStructuralSubstrateV1 {
        let digest = *blake3::hash(text.as_bytes()).as_bytes();
        PhoenixStructuralSubstrateV1 {
            schema: phoenix_analysis_contract::STRUCTURAL_SUBSTRATE_CONTRACT.into(),
            binding: phoenix_analysis_contract::DocumentAnalysisBinding {
                source_document_id: "synthetic".into(),
                native_document_id: 12,
                document_revision: 4,
                content_hash: digest,
                analysis_generation: 9,
                source_registry_revision: 2,
                target_registry_revision: 3,
                producer_binary_hash: [3; 32],
                chunker: model(),
                dynamic_ner: model(),
                nli: model(),
            },
            source_len: text.len() as u32,
            chunks: vec![AnalysisChunkRecord {
                start: 0,
                end: text.len() as u32,
                sentence_start: 0,
                sentence_end: 2,
                paragraph_start: 0,
                paragraph_end: 1,
                chapter_index: 0,
                token_count: 2,
                content_hash: 0,
                dialogue_hint: StructuralDialogueHint::None,
            }],
            sentences: vec![
                AnalysisSentenceRecord {
                    start: 0,
                    end: 6,
                    paragraph_index: 0,
                    chapter_index: 0,
                    token_count: 1,
                    content_hash: 0,
                    quality: StructuralSentenceQuality::Complete,
                    dialogue_hint: StructuralDialogueHint::None,
                },
                AnalysisSentenceRecord {
                    start: 7,
                    end: text.len() as u32,
                    paragraph_index: 0,
                    chapter_index: 0,
                    token_count: 1,
                    content_hash: 0,
                    quality: StructuralSentenceQuality::Complete,
                    dialogue_hint: StructuralDialogueHint::None,
                },
            ],
            spans: vec![
                AnalysisSpanRecord {
                    kind: StructuralSpanKind::Chapter,
                    start: 0,
                    end: text.len() as u32,
                    parent_index: u32::MAX,
                    child_start: 0,
                    child_end: 1,
                    token_count: 2,
                    content_hash: 0,
                    label: "Chapter 1".into(),
                    dialogue_hint: StructuralDialogueHint::None,
                },
                AnalysisSpanRecord {
                    kind: StructuralSpanKind::Paragraph,
                    start: 0,
                    end: text.len() as u32,
                    parent_index: 0,
                    child_start: 0,
                    child_end: 2,
                    token_count: 2,
                    content_hash: 0,
                    label: String::new(),
                    dialogue_hint: StructuralDialogueHint::None,
                },
            ],
        }
    }

    #[test]
    fn maps_exact_anchor_into_existing_sentence_paragraph_and_chapter() {
        let text = "Alpha. Beta.";
        let substrate = fixture(text);
        let map = PhoenixSourceMap::open(
            &substrate,
            RetrievedSource {
                doc_id: 12,
                revision_id: 4,
                text,
            },
        )
        .unwrap();
        let region = map
            .map_anchor(RetrievalAnchor {
                source: SourceBinding {
                    doc_id: 12,
                    revision_id: 4,
                    content_blake3: Blake3Digest(*blake3::hash(text.as_bytes()).as_bytes()),
                    span: SourceByteSpan::new(7, 11).unwrap(),
                },
                query_position: 0,
                token_position: 1,
                segment: 0,
            })
            .unwrap();
        assert_eq!(region.sentence, SourceByteSpan::new(7, 12).unwrap());
        assert_eq!(region.paragraph, SourceByteSpan::new(0, 12).unwrap());
        assert_eq!(region.chapter, Some(SourceByteSpan::new(0, 12).unwrap()));
        assert_eq!(region.analysis_generation, 9);
    }

    #[test]
    fn rejects_wrong_source_and_non_utf8_anchor() {
        let text = "Alpha. βeta.";
        let substrate = fixture(text);
        let map = PhoenixSourceMap::open(
            &substrate,
            RetrievedSource {
                doc_id: 12,
                revision_id: 4,
                text,
            },
        )
        .unwrap();
        let mut anchor = RetrievalAnchor {
            source: SourceBinding {
                doc_id: 99,
                revision_id: 4,
                content_blake3: Blake3Digest(*blake3::hash(text.as_bytes()).as_bytes()),
                span: SourceByteSpan::new(8, 10).unwrap(),
            },
            query_position: 0,
            token_position: 0,
            segment: 0,
        };
        assert_eq!(
            map.map_anchor(anchor),
            Err(SourceMapError::SourceIdentityMismatch)
        );
        anchor.source.doc_id = 12;
        assert_eq!(
            map.map_anchor(anchor),
            Err(SourceMapError::AnchorNotUtf8Boundary)
        );
    }
}
