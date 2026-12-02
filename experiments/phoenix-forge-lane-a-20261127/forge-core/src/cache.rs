//! Transient content-addressed computation cache.
//!
//! Keyed only by `ComputeKey`. Payloads are region-local: no surfaces, no
//! absolute coordinates, no revision or position information. One entry serves
//! every instance (and every revision) whose key matches.

use crate::keys::ComputeKey;
use std::{collections::HashMap, sync::Arc};

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LocalMention {
    pub char_start: u32,
    pub char_end: u32,
    pub word_start: u32,
    pub word_end: u32,
    pub logit: f32,
    pub score: f32,
    pub query_id: u16,
    pub label_index: u8,
}

#[derive(Debug)]
pub struct RegionPayload {
    pub windows: u32,
    pub mentions: Box<[LocalMention]>,
}

struct Entry {
    payload: Arc<RegionPayload>,
    last_generation: u64,
}

#[derive(Default)]
pub struct ContentCache {
    entries: HashMap<ComputeKey, Entry>,
}

impl Clone for ContentCache {
    fn clone(&self) -> Self {
        Self {
            entries: self
                .entries
                .iter()
                .map(|(k, e)| {
                    (
                        *k,
                        Entry {
                            payload: Arc::clone(&e.payload),
                            last_generation: e.last_generation,
                        },
                    )
                })
                .collect(),
        }
    }
}

impl ContentCache {
    pub fn get(&mut self, key: &ComputeKey, generation: u64) -> Option<Arc<RegionPayload>> {
        self.entries.get_mut(key).map(|entry| {
            entry.last_generation = entry.last_generation.max(generation);
            Arc::clone(&entry.payload)
        })
    }

    pub fn contains(&self, key: &ComputeKey) -> bool {
        self.entries.contains_key(key)
    }

    pub fn insert(&mut self, key: ComputeKey, payload: Arc<RegionPayload>, generation: u64) {
        self.entries.insert(
            key,
            Entry {
                payload,
                last_generation: generation,
            },
        );
    }

    /// Drops entries not referenced since `min_generation`.
    pub fn retain_since(&mut self, min_generation: u64) -> usize {
        let before = self.entries.len();
        self.entries.retain(|_, e| e.last_generation >= min_generation);
        before - self.entries.len()
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }

    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    pub fn payload_bytes(&self) -> usize {
        self.entries
            .values()
            .map(|e| {
                std::mem::size_of::<RegionPayload>()
                    + e.payload.mentions.len() * std::mem::size_of::<LocalMention>()
            })
            .sum()
    }

    /// Drops all payloads (transient-data rule).
    pub fn clear(&mut self) {
        self.entries.clear();
    }
}
