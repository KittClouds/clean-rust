#[cfg(feature = "serde")]
use serde::{Deserialize, Serialize};

use crate::core::MutationBuffer;

use fst::raw::Builder;
use std::io::Write;

/// Where one key lives in the arena, plus the value it carries or shadows.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
struct MapSpan {
    start: u32,
    len: u32,
    value: u64,
    tombstone: bool,
}

/// A sorted, append-only buffer of pending map mutations.
///
/// Keys live once in a contiguous byte arena and each sorted span points at one, carrying
/// either a `u64` value or a tombstone.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
pub struct CompactArenaMap {
    data: Vec<u8>,
    /// Sorted by the bytes each span points at, tombstones included.
    spans: Vec<MapSpan>,
    /// Number of live entries; kept in step with the spans to make [`len`](Self::len) O(1).
    live: usize,
}

impl CompactArenaMap {
    pub fn new() -> Self {
        Self::default()
    }

    /// The live value of `key`, or `None` when it is tombstoned or unmentioned.
    pub fn get(&self, key: &[u8]) -> Option<u64> {
        self.get_status(key).flatten()
    }

    pub fn contains_key(&self, key: &[u8]) -> bool {
        self.get(key).is_some()
    }

    /// `Some(Some(value))` live, `Some(None)` tombstoned, `None` unmentioned.
    pub fn get_status(&self, key: &[u8]) -> Option<Option<u64>> {
        self.search(key)
            .ok()
            .map(|idx| self.entry_value(&self.spans[idx]))
    }

    /// Sets `key` to `value`. Returns `true` when the entry changed: it was unmentioned,
    /// tombstoned, or held a different value.
    pub fn insert(&mut self, key: &[u8], value: u64) -> bool {
        match self.search(key) {
            Ok(idx) => {
                let span = &mut self.spans[idx];
                if !span.tombstone && span.value == value {
                    return false;
                }
                if span.tombstone {
                    self.live += 1;
                }
                span.tombstone = false;
                span.value = value;
                true
            }
            Err(idx) => {
                self.push_span(idx, key, value, false);
                self.live += 1;
                true
            }
        }
    }

    /// Tombstones `key`, recording a tombstone even when the key is unmentioned, so a key
    /// that only exists in the persisted FST is hidden until the next rebuild.
    pub fn remove(&mut self, key: &[u8]) -> bool {
        match self.search(key) {
            Ok(idx) => {
                let span = &mut self.spans[idx];
                if span.tombstone {
                    return false;
                }
                span.tombstone = true;
                span.value = 0;
                self.live -= 1;
                true
            }
            Err(idx) => {
                self.push_span(idx, key, 0, true);
                true
            }
        }
    }

    /// Number of live entries, excluding tombstones.
    pub fn len(&self) -> usize {
        self.live
    }

    /// Number of entries including tombstones.
    pub fn len_raw(&self) -> usize {
        self.spans.len()
    }

    /// Whether the buffer holds no live entry.
    pub fn is_empty(&self) -> bool {
        self.live == 0
    }

    /// Drops every entry and reclaims the arena.
    pub fn clear(&mut self) {
        self.data.clear();
        self.spans.clear();
        self.live = 0;
    }

    /// Live entries as `(key, value)` in lexicographic order.
    pub fn iter(&self) -> LiveEntries<'_> {
        LiveEntries { map: self, idx: 0 }
    }

    /// Every entry as `(key, Option<value>)` in lexicographic order, tombstones as `None`.
    pub fn iter_raw(&self) -> RawEntries<'_> {
        RawEntries { map: self, idx: 0 }
    }

    /// Arena bytes plus span capacity, excluding the struct itself.
    pub fn size_in_bytes(&self) -> usize {
        self.data.len() + self.spans.capacity() * std::mem::size_of::<MapSpan>()
    }

    fn key_of(&self, span: &MapSpan) -> &[u8] {
        &self.data[span.start as usize..(span.start + span.len) as usize]
    }

    fn entry_value(&self, span: &MapSpan) -> Option<u64> {
        (!span.tombstone).then_some(span.value)
    }

    fn search(&self, key: &[u8]) -> Result<usize, usize> {
        self.spans
            .binary_search_by(|span| self.key_of(span).cmp(key))
    }

    fn push_span(&mut self, idx: usize, key: &[u8], value: u64, tombstone: bool) {
        let start = self.data.len() as u32;
        self.data.extend_from_slice(key);
        self.spans.insert(
            idx,
            MapSpan {
                start,
                len: key.len() as u32,
                value,
                tombstone,
            },
        );
    }
}

impl<K: AsRef<[u8]>> FromIterator<(K, u64)> for CompactArenaMap {
    fn from_iter<I: IntoIterator<Item = (K, u64)>>(iter: I) -> Self {
        let mut map = Self::new();
        for (key, value) in iter {
            map.insert(key.as_ref(), value);
        }
        map
    }
}

impl MutationBuffer for CompactArenaMap {
    fn status(&self, key: &[u8]) -> Option<Option<u64>> {
        self.get_status(key)
    }

    fn live_len(&self) -> usize {
        self.len()
    }

    fn raw_len(&self) -> usize {
        self.len_raw()
    }

    fn clear(&mut self) {
        CompactArenaMap::clear(self)
    }

    fn entry_at(&self, idx: usize) -> Option<(&[u8], Option<u64>)> {
        self.spans
            .get(idx)
            .map(|span| (self.key_of(span), self.entry_value(span)))
    }

    fn write_entry<W: Write>(builder: &mut Builder<W>, key: &[u8], value: u64) -> fst::Result<()> {
        builder.insert(key, value)
    }
}

/// Iterator over the live entries of a [`CompactArenaMap`].
pub struct LiveEntries<'a> {
    map: &'a CompactArenaMap,
    idx: usize,
}

impl<'a> Iterator for LiveEntries<'a> {
    type Item = (&'a [u8], u64);

    fn next(&mut self) -> Option<Self::Item> {
        while let Some(span) = self.map.spans.get(self.idx) {
            self.idx += 1;
            if !span.tombstone {
                return Some((self.map.key_of(span), span.value));
            }
        }
        None
    }
}

/// Iterator over every entry of a [`CompactArenaMap`], tombstones included.
pub struct RawEntries<'a> {
    map: &'a CompactArenaMap,
    idx: usize,
}

impl<'a> Iterator for RawEntries<'a> {
    type Item = (&'a [u8], Option<u64>);

    fn next(&mut self) -> Option<Self::Item> {
        let span = self.map.spans.get(self.idx)?;
        self.idx += 1;
        Some((self.map.key_of(span), self.map.entry_value(span)))
    }
}
