use std::marker::PhantomData;

use crate::core::{FstBytes, MergeCursor};
use crate::map::CompactArenaMap;
use fst::raw::Fst;

/// A sorted snapshot of a map's live entries.
///
/// The stream owns the persisted FST handle and a copy of the mutation buffer, both taken
/// when [`IncrementalFstMap::stream`](crate::IncrementalFstMap::stream) was called. It holds
/// no lock, so it never blocks writers, including writers on the same thread. Its lifetime
/// parameter is kept so existing signatures still compile.
pub struct MergedMapStream<'a> {
    persisted: Fst<FstBytes>,
    buffer: CompactArenaMap,
    cursor: MergeCursor,
    _snapshot: PhantomData<&'a ()>,
}

impl<'a> MergedMapStream<'a> {
    pub(crate) fn new(persisted: Fst<FstBytes>, buffer: CompactArenaMap) -> Self {
        Self {
            persisted,
            buffer,
            cursor: MergeCursor::new(),
            _snapshot: PhantomData,
        }
    }
}

impl Iterator for MergedMapStream<'_> {
    type Item = (Vec<u8>, u64);

    fn next(&mut self) -> Option<Self::Item> {
        self.cursor.next(&self.persisted, &self.buffer)
    }
}
