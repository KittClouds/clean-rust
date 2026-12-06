#[cfg(feature = "serde")]
use serde::{Deserialize, Serialize};

use crate::core::{admit_append, arena_limit, CompactionRule, MutationBuffer, ARENA_LIMIT};
use crate::error::{ArenaLimit, IncrementalFstError};

use fst::raw::Builder;
use std::io::Write;

/// Where one key lives in the arena, plus the value it carries or shadows.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
pub(crate) struct MapSpan {
    pub(crate) start: u32,
    pub(crate) len: u32,
    pub(crate) value: u64,
    pub(crate) tombstone: bool,
}

/// A sorted buffer of pending map mutations, kept base-relative by the engine.
///
/// Keys live once in a contiguous byte arena and each sorted span points at one, carrying
/// either a `u64` value or a tombstone. A tombstone always stores the value `0`.
///
/// The public [`insert`](Self::insert) and [`remove`](Self::remove) keep their original
/// meaning: they record the change without consulting any base.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
#[cfg_attr(feature = "serde", serde(try_from = "RawCompactArenaMap"))]
pub struct CompactArenaMap {
    data: Vec<u8>,
    /// Sorted by the bytes each span points at, tombstones included.
    spans: Vec<MapSpan>,
    /// Number of live entries; kept in step with the spans to make [`len`](Self::len) O(1).
    live: usize,
    /// Sum of span lengths. Arena bytes beyond this are dead and reclaimed by compaction.
    #[cfg_attr(feature = "serde", serde(skip))]
    referenced: usize,
}

/// The serialised form. Deserialisation goes through validation before any field is used.
#[cfg(feature = "serde")]
#[derive(Deserialize)]
struct RawCompactArenaMap {
    data: Vec<u8>,
    spans: Vec<MapSpan>,
    live: usize,
}

#[cfg(feature = "serde")]
impl TryFrom<RawCompactArenaMap> for CompactArenaMap {
    type Error = IncrementalFstError;

    fn try_from(raw: RawCompactArenaMap) -> std::result::Result<Self, Self::Error> {
        let shape: Vec<(u32, u32, bool)> = raw
            .spans
            .iter()
            .map(|span| (span.start, span.len, span.tombstone))
            .collect();
        let referenced = crate::core::check_arena(&raw.data, &shape, raw.live)?;
        if raw.spans.iter().any(|span| span.tombstone && span.value != 0) {
            return Err(IncrementalFstError::MalformedBuffer(
                "tombstone carries a non-zero value",
            ));
        }
        Ok(Self {
            data: raw.data,
            spans: raw.spans,
            live: raw.live,
            referenced,
        })
    }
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
    ///
    /// # Panics
    ///
    /// Panics if the arena would exceed `u32` addressing. [`try_insert`](Self::try_insert)
    /// reports that as an error instead.
    pub fn insert(&mut self, key: &[u8], value: u64) -> bool {
        self.try_insert(key, value)
            .expect("arena stays within u32 addressing")
    }

    /// Like [`insert`](Self::insert), but reports arena exhaustion as an error.
    pub fn try_insert(
        &mut self,
        key: &[u8],
        value: u64,
    ) -> std::result::Result<bool, IncrementalFstError> {
        if self.get(key) == Some(value) {
            return Ok(false);
        }
        self.apply_status(key, Some(Some(value)))?;
        Ok(true)
    }

    /// Tombstones `key`, recording a tombstone even when the key is unmentioned, so a key
    /// that only exists in the persisted FST is hidden until the next rebuild.
    ///
    /// # Panics
    ///
    /// Panics if the arena would exceed `u32` addressing. [`try_remove`](Self::try_remove)
    /// reports that as an error instead.
    pub fn remove(&mut self, key: &[u8]) -> bool {
        self.try_remove(key)
            .expect("arena stays within u32 addressing")
    }

    /// Like [`remove`](Self::remove), but reports arena exhaustion as an error.
    pub fn try_remove(&mut self, key: &[u8]) -> std::result::Result<bool, IncrementalFstError> {
        if self.get_status(key) == Some(None) {
            return Ok(false);
        }
        self.apply_status(key, Some(None))?;
        Ok(true)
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
        self.referenced = 0;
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

    /// Arena bytes, live or dead. White-box tests compare this across failed calls.
    #[cfg(test)]
    pub(crate) fn arena_bytes(&self) -> usize {
        self.data.len()
    }

    fn key_of(&self, span: &MapSpan) -> &[u8] {
        let start = span.start as usize;
        &self.data[start..start + span.len as usize]
    }

    fn entry_value(&self, span: &MapSpan) -> Option<u64> {
        (!span.tombstone).then_some(span.value)
    }

    fn search(&self, key: &[u8]) -> std::result::Result<usize, usize> {
        self.spans
            .binary_search_by(|span| self.key_of(span).cmp(key))
    }

    /// Sets the entry for `key` to `target` and returns its previous record. `None` removes
    /// the entry altogether.
    fn apply_status(
        &mut self,
        key: &[u8],
        target: Option<Option<u64>>,
    ) -> std::result::Result<Option<MapSpan>, ArenaLimit> {
        match self.search(key) {
            Ok(idx) => {
                let prior = self.spans[idx];
                match target {
                    None => {
                        self.spans.remove(idx);
                        self.account_remove(prior);
                    }
                    Some(state) => {
                        let next = MapSpan {
                            value: state.unwrap_or(0),
                            tombstone: state.is_none(),
                            ..prior
                        };
                        self.account_remove(prior);
                        self.account_add(next);
                        self.spans[idx] = next;
                    }
                }
                Ok(Some(prior))
            }
            Err(idx) => {
                let Some(state) = target else {
                    return Ok(None);
                };
                let start = self.append_key(key)?;
                let span = MapSpan {
                    start,
                    len: key.len() as u32,
                    value: state.unwrap_or(0),
                    tombstone: state.is_none(),
                };
                self.spans.insert(idx, span);
                self.account_add(span);
                Ok(None)
            }
        }
    }

    /// Restores a record returned by [`apply_status`](Self::apply_status). It never appends
    /// key bytes. An undone append gives its bytes back through
    /// [`release_tail`](Self::release_tail).
    fn undo_status(&mut self, key: &[u8], prior: Option<MapSpan>) {
        match (self.search(key), prior) {
            (Ok(idx), Some(prior)) => {
                let current = self.spans[idx];
                self.account_remove(current);
                self.account_add(prior);
                self.spans[idx] = prior;
            }
            (Ok(idx), None) => {
                let current = self.spans.remove(idx);
                self.account_remove(current);
                self.release_tail(current);
            }
            (Err(idx), Some(prior)) => {
                self.spans.insert(idx, prior);
                self.account_add(prior);
            }
            (Err(_), None) => {}
        }
    }

    /// Appends `key` to the arena, checking that the arena stays within its limit.
    fn append_key(&mut self, key: &[u8]) -> std::result::Result<u32, ArenaLimit> {
        let start = self.data.len();
        admit_append(start, key.len(), arena_limit())?;
        debug_assert!(start <= ARENA_LIMIT);
        self.data.extend_from_slice(key);
        Ok(start as u32)
    }

    /// Gives back the bytes of `span`, the span an undone apply appended.
    ///
    /// Undo runs in reverse order of apply, and compaction does not run inside a call, so the
    /// span's bytes are the tail of the arena. Truncating restores the arena's length exactly.
    fn release_tail(&mut self, span: MapSpan) {
        let start = span.start as usize;
        debug_assert_eq!(
            self.data.len(),
            start + span.len as usize,
            "undo must unwind appends in reverse order"
        );
        self.data.truncate(start);
    }

    fn account_add(&mut self, span: MapSpan) {
        if !span.tombstone {
            self.live += 1;
        }
        self.referenced += span.len as usize;
    }

    fn account_remove(&mut self, span: MapSpan) {
        if !span.tombstone {
            self.live -= 1;
        }
        self.referenced -= span.len as usize;
    }

    /// Rewrites the arena without dead bytes once `rule` says they dominate. Production uses
    /// [`CompactionRule::PRODUCTION`]: the arena is at least 4 KiB and dead bytes are strictly
    /// more than half of it.
    fn compact_if_sparse(&mut self, rule: &CompactionRule) -> bool {
        let dead = self.data.len().saturating_sub(self.referenced);
        if !rule.is_due(self.data.len(), dead) || self.referenced > ARENA_LIMIT {
            return false;
        }
        let mut fresh = Vec::with_capacity(self.referenced);
        for span in &mut self.spans {
            let start = fresh.len();
            let old = span.start as usize;
            fresh.extend_from_slice(&self.data[old..old + span.len as usize]);
            span.start = start as u32;
        }
        self.data = fresh;
        true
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
    type Prior = Option<MapSpan>;

    fn status(&self, key: &[u8]) -> Option<Option<u64>> {
        self.get_status(key)
    }

    fn live_len(&self) -> usize {
        self.len()
    }

    fn raw_len(&self) -> usize {
        self.len_raw()
    }

    fn arena_len(&self) -> usize {
        self.data.len()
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

    fn apply(
        &mut self,
        key: &[u8],
        target: Option<Option<u64>>,
    ) -> std::result::Result<Option<MapSpan>, ArenaLimit> {
        self.apply_status(key, target)
    }

    fn undo(&mut self, key: &[u8], prior: Option<MapSpan>) {
        self.undo_status(key, prior)
    }

    fn push_entry(
        &mut self,
        key: &[u8],
        state: Option<u64>,
    ) -> std::result::Result<(), ArenaLimit> {
        debug_assert!(
            self.spans.last().is_none_or(|span| self.key_of(span) < key),
            "entries are pushed in strictly increasing key order"
        );
        let start = self.append_key(key)?;
        let span = MapSpan {
            start,
            len: key.len() as u32,
            value: state.unwrap_or(0),
            tombstone: state.is_none(),
        };
        self.spans.push(span);
        self.account_add(span);
        Ok(())
    }

    fn compact(&mut self, rule: &CompactionRule) -> bool {
        self.compact_if_sparse(rule)
    }

    #[cfg(feature = "pulse")]
    fn pulse_arena(&self) -> crate::pulse::ArenaProbe {
        crate::pulse::ArenaProbe {
            len: self.data.len(),
            referenced: self.referenced,
            data_capacity: self.data.capacity(),
            span_count: self.spans.len(),
            span_capacity: self.spans.capacity(),
        }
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
