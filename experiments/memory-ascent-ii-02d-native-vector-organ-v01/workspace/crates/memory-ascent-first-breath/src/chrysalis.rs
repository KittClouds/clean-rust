//! An exact Chrysalis candidate lane beside the existing evidence consumer.

use crate::consumer::{Answer, EvidenceConsumer};
use dragonfly_lev_chrysalis::ApproximateDictionary;
use memory_ascent_bc1::RevisionRef;
use memory_ascent_graph::Universe;
use serde::Serialize;
use std::collections::BTreeSet;

const MAX_KEYS: usize = 200_000;
const MAX_BINDINGS_PER_KEY: usize = 32;

pub struct ChrysalisLane {
    generation: String,
    dictionary: ApproximateDictionary,
    bindings: Box<[Vec<RevisionRef>]>,
}

#[derive(Serialize)]
pub struct ChrysalisLookup {
    pub generation: String,
    pub current_candidates: Vec<RevisionRef>,
}

#[derive(Serialize)]
pub struct ShadowAnswer {
    pub answer: Answer,
    pub chrysalis: ChrysalisLookup,
}

impl ChrysalisLane {
    /// The host provides exact observed keys and revision bindings from its admitted lexicon.
    pub fn build(
        generation: String,
        entries: Vec<(String, Vec<RevisionRef>)>,
        universe: &Universe,
    ) -> Result<Self, String> {
        if generation.is_empty() || generation.len() > 128 || entries.len() > MAX_KEYS {
            return Err("Chrysalis generation or population outside admission bounds".into());
        }
        if entries.windows(2).any(|pair| pair[0].0 >= pair[1].0)
            || entries.iter().any(|(key, refs)| {
                key.is_empty() || key.len() > 256 || refs.len() > MAX_BINDINGS_PER_KEY
                    || refs.iter().any(|r| universe.node_of(r).is_none())
            })
        {
            return Err("Chrysalis entries require unique sorted keys and pinned revisions".into());
        }
        let dictionary = ApproximateDictionary::new().map_err(|e| e.to_string())?;
        for (batch, chunk) in entries.chunks(4096).enumerate() {
            dictionary.insert_all(chunk.iter().enumerate().map(|(i, (key, _))| {
                (key.as_str(), (batch * 4096 + i) as u64)
            })).map_err(|e| e.to_string())?;
        }
        Ok(Self {
            generation,
            dictionary,
            bindings: entries.into_iter().map(|(_, refs)| refs).collect(),
        })
    }
}

impl EvidenceConsumer<'_> {
    pub fn answer_with_chrysalis(
        &self,
        lane: &ChrysalisLane,
        generation: &str,
        word: &str,
        query: &[f32],
        top_k: usize,
        denied_resources: &BTreeSet<String>,
    ) -> Result<ShadowAnswer, String> {
        if lane.generation != generation || word.is_empty() {
            return Err("Chrysalis generation mismatch or empty key".into());
        }
        let hits = lane.dictionary.get(word).map_err(|e| e.to_string())?;
        let mut candidates = Vec::new();
        for reference in hits.into_iter().flat_map(|id| &lane.bindings[id as usize]) {
            if denied_resources.contains(&reference.resource_id)
                || self.universe.node_of(reference).is_none()
            {
                continue;
            }
            let current = self.organ.database().get_resource(&reference.resource_id)
                .map_err(|e| format!("{e:?}"))?;
            if current.is_some_and(|record| record.current_revision_id == reference.revision_id)
                && !candidates.contains(reference)
            {
                candidates.push(reference.clone());
            }
        }
        let answer = self.answer(word, query, top_k, denied_resources)?;
        Ok(ShadowAnswer {
            answer,
            chrysalis: ChrysalisLookup { generation: generation.into(), current_candidates: candidates },
        })
    }
}
