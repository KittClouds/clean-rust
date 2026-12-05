use std::sync::RwLockReadGuard;

use crate::core::{Core, MergeCursor};
use crate::map::CompactArenaMap;

/// A sorted view over a map's persisted FST merged with its mutation buffer.
///
/// It holds a read lock for as long as it lives, so writers wait until the stream is
/// dropped. Returned by
/// [`IncrementalFstMap::stream`](crate::IncrementalFstMap::stream).
pub struct MergedMapStream<'a> {
    guard: RwLockReadGuard<'a, Core<CompactArenaMap>>,
    cursor: MergeCursor,
}

impl<'a> MergedMapStream<'a> {
    pub(crate) fn new(guard: RwLockReadGuard<'a, Core<CompactArenaMap>>) -> Self {
        Self {
            guard,
            cursor: MergeCursor::new(),
        }
    }
}

impl Iterator for MergedMapStream<'_> {
    type Item = (Vec<u8>, u64);

    fn next(&mut self) -> Option<Self::Item> {
        let core = &*self.guard;
        self.cursor.next(&core.persisted, &core.buffer)
    }
}
