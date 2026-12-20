#[cfg(feature = "serde")]
use serde::{Deserialize, Serialize};

use super::CompactArenaMap;

/// A point-in-time copy of a map's mutation buffer, ready to be serialized.
///
/// A map's whole state is two pieces: the bytes from
/// [`IncrementalFstMap::persisted_fst_as_bytes`](crate::IncrementalFstMap::persisted_fst_as_bytes)
/// and one of these from
/// [`IncrementalFstMap::buffers_snapshot`](crate::IncrementalFstMap::buffers_snapshot).
/// Restore them with
/// [`IncrementalFstMap::from_data`](crate::IncrementalFstMap::from_data) and
/// [`FstConfigOptions::with_initial_map_buffer`](crate::FstConfigOptions::with_initial_map_buffer).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
pub struct MapBufferSnapshot {
    buffer: CompactArenaMap,
}

impl MapBufferSnapshot {
    pub fn new(buffer: CompactArenaMap) -> Self {
        Self { buffer }
    }

    pub fn buffer(&self) -> &CompactArenaMap {
        &self.buffer
    }

    /// Takes the buffer out, ready for
    /// [`FstConfigOptions::with_initial_map_buffer`](crate::FstConfigOptions::with_initial_map_buffer).
    pub fn into_buffer(self) -> CompactArenaMap {
        self.buffer
    }
}

impl From<CompactArenaMap> for MapBufferSnapshot {
    fn from(buffer: CompactArenaMap) -> Self {
        Self { buffer }
    }
}
