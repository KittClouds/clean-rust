#[cfg(feature = "serde")]
use serde::{Deserialize, Serialize};

use crate::core::MutationBuffer;

use fst::raw::Builder;
use std::io::Write;

/// Where one key lives inside the arena's byte storage.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
struct Span {
    start: u32,
    len: u32,
    /// `true` marks a deletion that shadows the persisted FST until the next rebuild.
    tombstone: bool,
}

/// A sorted, append-only buffer of pending set mutations.
///
/// Keys are stored once in a contiguous byte arena; the sorted `spans` list points into
/// it. Both inserts and removals are recorded, so a removal of a key that only exists in
/// the persisted FST still shadows it.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
pub struct CompactArenaSet {
    data: Vec<u8>,
    /// Sorted by the bytes each span points at, tombstones included.
    spans: Vec<Span>,
    /// Number of live entries; kept in step with the spans to make [`len`](Self::len) O(1).
    live: usize,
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
    pub fn insert(&mut self, key: &[u8]) -> bool {
        match self.search(key) {
            Ok(idx) if !self.spans[idx].tombstone => false,
            Ok(idx) => {
                self.spans[idx].tombstone = false;
                self.live += 1;
                true
            }
            Err(idx) => {
                self.push_span(idx, key, false);
                self.live += 1;
                true
            }
        }
    }

    /// Records a removal as a tombstone. Returns `true` when the key's state changed.
    ///
    /// A key that the buffer does not mention yet still gets a tombstone: the persisted
    /// FST may hold it, and the tombstone is what hides it until the next rebuild.
    pub fn remove(&mut self, key: &[u8]) -> bool {
        match self.search(key) {
            Ok(idx) if self.spans[idx].tombstone => false,
            Ok(idx) => {
                self.spans[idx].tombstone = true;
                self.live -= 1;
                true
            }
            Err(idx) => {
                self.push_span(idx, key, true);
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

    /// Whether the buffer holds no live entry. A buffer of only tombstones is empty.
    pub fn is_empty(&self) -> bool {
        self.live == 0
    }

    /// Drops every entry and reclaims the arena.
    pub fn clear(&mut self) {
        self.data.clear();
        self.spans.clear();
        self.live = 0;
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

    /// The status of `key`: `Some(true)` live, `Some(false)` tombstoned, `None` unmentioned.
    pub fn get_status(&self, key: &[u8]) -> Option<bool> {
        self.search(key).ok().map(|idx| !self.spans[idx].tombstone)
    }

    fn key_of(&self, span: &Span) -> &[u8] {
        &self.data[span.start as usize..(span.start + span.len) as usize]
    }

    fn search(&self, key: &[u8]) -> Result<usize, usize> {
        self.spans
            .binary_search_by(|span| self.key_of(span).cmp(key))
    }

    fn push_span(&mut self, idx: usize, key: &[u8], tombstone: bool) {
        let start = self.data.len() as u32;
        self.data.extend_from_slice(key);
        self.spans.insert(
            idx,
            Span {
                start,
                len: key.len() as u32,
                tombstone,
            },
        );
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
    fn status(&self, key: &[u8]) -> Option<Option<u64>> {
        self.get_status(key).map(|live| live.then_some(0))
    }

    fn live_len(&self) -> usize {
        self.len()
    }

    fn raw_len(&self) -> usize {
        self.len_raw()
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
