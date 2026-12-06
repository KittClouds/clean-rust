#[cfg(feature = "serde")]
use serde::{Deserialize, Serialize};

use crate::core::{admit_append, arena_limit, CompactionRule, MutationBuffer, ARENA_LIMIT};
use crate::error::{ArenaLimit, IncrementalFstError};

use fst::raw::Builder;
use std::io::Write;

/// Where one key lives inside the arena's byte storage.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
pub(crate) struct Span {
    pub(crate) start: u32,
    pub(crate) len: u32,
    /// `true` marks a deletion that shadows the persisted FST until the next rebuild.
    pub(crate) tombstone: bool,
}

/// A sorted buffer of pending set mutations, kept base-relative by the engine.
///
/// Keys are stored once in a contiguous byte arena; the sorted `spans` list points into it.
/// A live entry records a key the persisted FST does not hold; a tombstone records a key it
/// does hold and the logical state removes.
///
/// The public [`insert`](Self::insert) and [`remove`](Self::remove) keep their original
/// meaning: they record the change without consulting any base. The engine uses the
/// base-aware [`MutationBuffer`] methods instead.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
#[cfg_attr(feature = "serde", serde(try_from = "RawCompactArenaSet"))]
pub struct CompactArenaSet {
    data: Vec<u8>,
    /// Sorted by the bytes each span points at, tombstones included.
    spans: Vec<Span>,
    /// Number of live entries; kept in step with the spans to make [`len`](Self::len) O(1).
    live: usize,
    /// Sum of span lengths. Arena bytes beyond this are dead and reclaimed by compaction.
    #[cfg_attr(feature = "serde", serde(skip))]
    referenced: usize,
}

/// The serialised form. Deserialisation goes through validation before any field is used.
#[cfg(feature = "serde")]
#[derive(Deserialize)]
struct RawCompactArenaSet {
    data: Vec<u8>,
    spans: Vec<Span>,
    live: usize,
}

#[cfg(feature = "serde")]
impl TryFrom<RawCompactArenaSet> for CompactArenaSet {
    type Error = IncrementalFstError;

    fn try_from(raw: RawCompactArenaSet) -> std::result::Result<Self, Self::Error> {
        let shape: Vec<(u32, u32, bool)> = raw
            .spans
            .iter()
            .map(|span| (span.start, span.len, span.tombstone))
            .collect();
        let referenced = crate::core::check_arena(&raw.data, &shape, raw.live)?;
        Ok(Self {
            data: raw.data,
            spans: raw.spans,
            live: raw.live,
            referenced,
        })
    }
}

impl CompactArenaSet {
    pub fn new() -> Self {
        Self::default()
    }

    /// Whether the buffer holds a live entry for `key`.
    pub fn contains(&self, key: &[u8]) -> bool {
        matches!(self.get_status(key), Some(true))
    }

    /// Records an insert. Returns `true` when the key's state changed, which is the case
    /// for a new key and for a tombstone that is being resurrected.
    ///
    /// # Panics
    ///
    /// Panics if the arena would exceed `u32` addressing. [`try_insert`](Self::try_insert)
    /// reports that as an error instead.
    pub fn insert(&mut self, key: &[u8]) -> bool {
        self.try_insert(key)
            .expect("arena stays within u32 addressing")
    }

    /// Like [`insert`](Self::insert), but reports arena exhaustion as an error.
    pub fn try_insert(&mut self, key: &[u8]) -> std::result::Result<bool, IncrementalFstError> {
        if self.get_status(key) == Some(true) {
            return Ok(false);
        }
        self.apply_status(key, Some(true))?;
        Ok(true)
    }

    /// Records a removal as a tombstone. Returns `true` when the key's state changed.
    ///
    /// A key that the buffer does not mention yet still gets a tombstone: the persisted FST
    /// may hold it, and the tombstone is what hides it until the next rebuild.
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
        if self.get_status(key) == Some(false) {
            return Ok(false);
        }
        self.apply_status(key, Some(false))?;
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

    /// Whether the buffer holds no live entry. A buffer of only tombstones is empty.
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

    /// Live keys in lexicographic order, tombstones skipped.
    pub fn iter(&self) -> LiveKeys<'_> {
        LiveKeys { set: self, idx: 0 }
    }

    /// Every entry in lexicographic order as `(key, is_tombstone)`.
    pub fn iter_raw(&self) -> RawEntries<'_> {
        RawEntries { set: self, idx: 0 }
    }

    /// Arena bytes plus span capacity, excluding the struct itself.
    pub fn size_in_bytes(&self) -> usize {
        self.data.len() + self.spans.capacity() * std::mem::size_of::<Span>()
    }

    /// Arena bytes, live or dead. White-box tests compare this across failed calls.
    #[cfg(test)]
    pub(crate) fn arena_bytes(&self) -> usize {
        self.data.len()
    }

    /// The status of `key`: `Some(true)` live, `Some(false)` tombstoned, `None` unmentioned.
    pub fn get_status(&self, key: &[u8]) -> Option<bool> {
        self.search(key).ok().map(|idx| !self.spans[idx].tombstone)
    }

    fn key_of(&self, span: &Span) -> &[u8] {
        let start = span.start as usize;
        &self.data[start..start + span.len as usize]
    }

    fn search(&self, key: &[u8]) -> std::result::Result<usize, usize> {
        self.spans
            .binary_search_by(|span| self.key_of(span).cmp(key))
    }

    /// Sets the entry for `key`: `Some(true)` live, `Some(false)` tombstone, `None` removes
    /// the entry. Returns the entry's previous record.
    fn apply_status(
        &mut self,
        key: &[u8],
        target: Option<bool>,
    ) -> std::result::Result<Option<Span>, ArenaLimit> {
        match self.search(key) {
            Ok(idx) => {
                let prior = self.spans[idx];
                match target {
                    None => {
                        self.spans.remove(idx);
                        self.account_remove(prior);
                    }
                    Some(live) => {
                        let next = Span {
                            tombstone: !live,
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
                let Some(live) = target else {
                    return Ok(None);
                };
                let start = self.append_key(key)?;
                let span = Span {
                    start,
                    len: key.len() as u32,
                    tombstone: !live,
                };
                self.spans.insert(idx, span);
                self.account_add(span);
                Ok(None)
            }
        }
    }

    /// Restores a record returned by [`apply_status`](Self::apply_status). It never appends
    /// key bytes. Compaction does not run between an apply and its undo, so an undone append
    /// gives its bytes back through [`release_tail`](Self::release_tail).
    fn undo_status(&mut self, key: &[u8], prior: Option<Span>) {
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
    fn release_tail(&mut self, span: Span) {
        let start = span.start as usize;
        debug_assert_eq!(
            self.data.len(),
            start + span.len as usize,
            "undo must unwind appends in reverse order"
        );
        self.data.truncate(start);
    }

    fn account_add(&mut self, span: Span) {
        if !span.tombstone {
            self.live += 1;
        }
        self.referenced += span.len as usize;
    }

    fn account_remove(&mut self, span: Span) {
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

impl<T: AsRef<[u8]>> FromIterator<T> for CompactArenaSet {
    fn from_iter<I: IntoIterator<Item = T>>(iter: I) -> Self {
        let mut set = Self::new();
        for key in iter {
            set.insert(key.as_ref());
        }
        set
    }
}

impl MutationBuffer for CompactArenaSet {
    type Prior = Option<Span>;

    fn status(&self, key: &[u8]) -> Option<Option<u64>> {
        self.get_status(key).map(|live| live.then_some(0))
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
        CompactArenaSet::clear(self)
    }

    fn entry_at(&self, idx: usize) -> Option<(&[u8], Option<u64>)> {
        self.spans
            .get(idx)
            .map(|span| (self.key_of(span), (!span.tombstone).then_some(0)))
    }

    fn write_entry<W: Write>(builder: &mut Builder<W>, key: &[u8], _value: u64) -> fst::Result<()> {
        builder.add(key)
    }

    fn apply(
        &mut self,
        key: &[u8],
        target: Option<Option<u64>>,
    ) -> std::result::Result<Option<Span>, ArenaLimit> {
        self.apply_status(key, target.map(|state| state.is_some()))
    }

    fn undo(&mut self, key: &[u8], prior: Option<Span>) {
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
        let span = Span {
            start,
            len: key.len() as u32,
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

/// Iterator over the live keys of a [`CompactArenaSet`].
pub struct LiveKeys<'a> {
    set: &'a CompactArenaSet,
    idx: usize,
}

impl<'a> Iterator for LiveKeys<'a> {
    type Item = &'a [u8];

    fn next(&mut self) -> Option<Self::Item> {
        while let Some(span) = self.set.spans.get(self.idx) {
            self.idx += 1;
            if !span.tombstone {
                return Some(self.set.key_of(span));
            }
        }
        None
    }
}

/// Iterator over every entry of a [`CompactArenaSet`], tombstones included.
pub struct RawEntries<'a> {
    set: &'a CompactArenaSet,
    idx: usize,
}

impl<'a> Iterator for RawEntries<'a> {
    type Item = (&'a [u8], bool);

    fn next(&mut self) -> Option<Self::Item> {
        let span = self.set.spans.get(self.idx)?;
        self.idx += 1;
        Some((self.set.key_of(span), span.tombstone))
    }
}
