use std::marker::PhantomData;

use crate::core::{FstBytes, MergeCursor};
use crate::set::CompactArenaSet;
use fst::raw::Fst;

/// A sorted snapshot of a set's live keys.
///
/// The stream owns the persisted FST handle and a copy of the mutation buffer, both taken
/// when [`IncrementalFstSet::stream`](crate::IncrementalFstSet::stream) was called. It holds
/// no lock, so it never blocks writers, including writers on the same thread. Its lifetime
/// parameter is kept so existing signatures still compile.
pub struct MergedSetStream<'a> {
    persisted: Fst<FstBytes>,
    buffer: CompactArenaSet,
    cursor: MergeCursor,
    _snapshot: PhantomData<&'a ()>,
}

impl<'a> MergedSetStream<'a> {
    pub(crate) fn new(persisted: Fst<FstBytes>, buffer: CompactArenaSet) -> Self {
        Self {
            persisted,
            buffer,
            cursor: MergeCursor::new(),
            _snapshot: PhantomData,
        }
    }
}

impl Iterator for MergedSetStream<'_> {
    type Item = Vec<u8>;

    fn next(&mut self) -> Option<Self::Item> {
        self.cursor
            .next(&self.persisted, &self.buffer)
            .map(|(key, _)| key)
    }
}
