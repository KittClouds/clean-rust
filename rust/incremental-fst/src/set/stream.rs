use std::sync::RwLockReadGuard;

use crate::core::{Core, MergeCursor};
use crate::set::CompactArenaSet;

/// A sorted view over a set's persisted FST merged with its mutation buffer.
///
/// It holds a read lock for as long as it lives, so writers wait until the stream is
/// dropped. Returned by
/// [`IncrementalFstSet::stream`](crate::IncrementalFstSet::stream).
pub struct MergedSetStream<'a> {
    guard: RwLockReadGuard<'a, Core<CompactArenaSet>>,
    cursor: MergeCursor,
}

impl<'a> MergedSetStream<'a> {
    pub(crate) fn new(guard: RwLockReadGuard<'a, Core<CompactArenaSet>>) -> Self {
        Self {
            guard,
            cursor: MergeCursor::new(),
        }
    }
}

impl Iterator for MergedSetStream<'_> {
    type Item = Vec<u8>;

    fn next(&mut self) -> Option<Self::Item> {
        let core = &*self.guard;
        self.cursor
            .next(&core.persisted, &core.buffer)
            .map(|(key, _)| key)
    }
}
