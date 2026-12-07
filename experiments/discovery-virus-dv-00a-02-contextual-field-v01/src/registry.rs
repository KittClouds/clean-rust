//! Read-only loader for the pinned R05 entity registry snapshot.
//!
//! The registry is a *performance-reproduction input* only. It is not treated
//! as independently grounded supervision for corpus-native learning, and the
//! experimental instrument never writes to it.

use crate::alex::{EntityKind, Entry};
use crate::json::{self, Json};

#[derive(Clone, Debug)]
pub struct Registry {
    pub revision: u64,
    pub ner_revision: Option<u64>,
    pub entities: Vec<Entry>,
    pub source_sha256: String,
}

impl Registry {
    pub fn parse(text: &str, source_sha256: &str) -> Result<Self, String> {
        let root = json::parse(text)?;
        let revision = root
            .get("revision")
            .and_then(Json::as_u64)
            .ok_or("registry: missing revision")?;
        let ner_revision = root.get("ner_revision").and_then(Json::as_u64);
        let entities = root
            .get("entities")
            .and_then(Json::as_arr)
            .ok_or("registry: missing entities array")?;
        let mut out = Vec::with_capacity(entities.len());
        for raw in entities {
            let id = raw
                .get("id")
                .and_then(Json::as_u64)
                .ok_or("registry: entity missing id")?;
            let label = raw
                .get("label")
                .and_then(Json::as_str)
                .ok_or("registry: entity missing label")?
                .to_string();
            let kind = raw
                .get("kind")
                .and_then(Json::as_str)
                .map(EntityKind::parse)
                .ok_or("registry: entity missing kind")?;
            let aliases = raw
                .get("aliases")
                .and_then(Json::as_arr)
                .map(|items| {
                    items
                        .iter()
                        .filter_map(Json::as_str)
                        .map(str::to_string)
                        .collect::<Vec<_>>()
                })
                .unwrap_or_default();
            out.push(Entry {
                id,
                label,
                aliases,
                kind,
            });
        }
        Ok(Self {
            revision,
            ner_revision,
            entities: out,
            source_sha256: source_sha256.to_string(),
        })
    }

    pub fn entity_count(&self) -> usize {
        self.entities.len()
    }
}
