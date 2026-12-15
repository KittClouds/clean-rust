//! Adapters from the inherited GLiNER native runner into Chimera's typed state.

use chimera_core::{ModelRef, Occurrence, OccurrenceId, SourceRef, SpanBytes, TypeScore};
use gliner25_fast_runner::fast_engine::{ExtractedMention, FastBoundaryEngine, FastConfig};
use gliner25_rs::processor::SchemaTask;
use std::collections::HashSet;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum PerceptionError {
    #[error("GLiNER runner failed: {0}")]
    Runner(#[from] anyhow::Error),
    #[error("occurrence identity collision for source {0}")]
    IdentityCollision(String),
    #[error("runner emitted invalid span for {source_id}: {message}")]
    InvalidSpan {
        source_id: String,
        message: &'static str,
    },
}

#[derive(Clone, Debug)]
pub struct SourceDocument<'a> {
    pub source_id: &'a str,
    pub revision: &'a str,
    pub text: &'a str,
}

pub struct GlinerPerceptor {
    engine: FastBoundaryEngine,
    model_ref: ModelRef,
}

impl GlinerPerceptor {
    pub fn load(
        config: FastConfig,
        schema_revision: impl Into<Box<str>>,
    ) -> Result<Self, PerceptionError> {
        let engine = FastBoundaryEngine::new(config)?;
        let model_ref = ModelRef {
            family: "fastino/gliner2.5-small-v1".into(),
            revision: "b5d42bf7dc7d01c40304ae4ed43c2f13c325a75b".into(),
            schema_revision: schema_revision.into(),
        };
        Ok(Self { engine, model_ref })
    }

    pub fn extract_entities(
        &mut self,
        documents: &[SourceDocument<'_>],
        labels: &[String],
    ) -> Result<
        (
            Vec<Vec<Occurrence>>,
            gliner25_fast_runner::fast_engine::BatchStageTimings,
        ),
        PerceptionError,
    > {
        if labels.is_empty() {
            return Ok((vec![Vec::new(); documents.len()], Default::default()));
        }
        let texts: Vec<&str> = documents.iter().map(|document| document.text).collect();
        let tasks = [SchemaTask::Entities(labels.to_vec())];
        let (mentions, timings) = self.engine.extract_windows(&texts, &tasks, "chimera-v01")?;
        let mut seen = HashSet::new();
        let mut result = Vec::with_capacity(mentions.len());
        for (document, extracted) in documents.iter().zip(mentions) {
            let mut occurrences = Vec::with_capacity(extracted.len());
            for mention in extracted {
                let occurrence = self.convert_mention(document, mention)?;
                if !seen.insert(occurrence.id) {
                    return Err(PerceptionError::IdentityCollision(
                        document.source_id.to_owned(),
                    ));
                }
                occurrences.push(occurrence);
            }
            result.push(occurrences);
        }
        Ok((result, timings))
    }

    pub fn runner_config(&self) -> &FastConfig {
        self.engine.config()
    }

    fn convert_mention(
        &self,
        document: &SourceDocument<'_>,
        mention: ExtractedMention,
    ) -> Result<Occurrence, PerceptionError> {
        let span = SpanBytes {
            start: u32::try_from(mention.byte_start).map_err(|_| PerceptionError::InvalidSpan {
                source_id: document.source_id.to_owned(),
                message: "start offset exceeds u32 ABI",
            })?,
            end: u32::try_from(mention.byte_end).map_err(|_| PerceptionError::InvalidSpan {
                source_id: document.source_id.to_owned(),
                message: "end offset exceeds u32 ABI",
            })?,
        };
        let source = SourceRef {
            source_id: document.source_id.into(),
            revision: document.revision.into(),
        };
        let occurrence = Occurrence {
            id: occurrence_id(&source, span, &mention.label, &mention.text),
            source,
            span,
            surface: mention.text.into_boxed_str(),
            type_hypotheses: smallvec::smallvec![TypeScore {
                label: mention.label.into_boxed_str(),
                score: mention.score,
            }],
            model: self.model_ref.clone(),
        };
        occurrence
            .validate_against(document.text)
            .map_err(|message| PerceptionError::InvalidSpan {
                source_id: document.source_id.to_owned(),
                message,
            })?;
        Ok(occurrence)
    }
}

fn occurrence_id(source: &SourceRef, span: SpanBytes, label: &str, surface: &str) -> OccurrenceId {
    let mut hasher = blake3::Hasher::new();
    hasher.update(b"CHIMERA-OCCURRENCE-V1\0");
    hash_field(&mut hasher, source.source_id.as_bytes());
    hash_field(&mut hasher, source.revision.as_bytes());
    hasher.update(&span.start.to_le_bytes());
    hasher.update(&span.end.to_le_bytes());
    hash_field(&mut hasher, label.as_bytes());
    hash_field(&mut hasher, surface.as_bytes());
    let digest = hasher.finalize();
    OccurrenceId(u64::from_le_bytes(
        digest.as_bytes()[..8].try_into().unwrap(),
    ))
}

fn hash_field(hasher: &mut blake3::Hasher, value: &[u8]) {
    hasher.update(&(value.len() as u64).to_le_bytes());
    hasher.update(value);
}
