#[cfg(feature = "serde")]
use serde::{Deserialize, Serialize};

use super::CompactArenaSet;

/// A point-in-time copy of a set's mutation buffer, ready to be serialized.
///
/// A set's whole state is two pieces: the bytes from
/// [`IncrementalFstSet::persisted_fst_as_bytes`](crate::IncrementalFstSet::persisted_fst_as_bytes)
/// and one of these from
/// [`IncrementalFstSet::buffers_snapshot`](crate::IncrementalFstSet::buffers_snapshot).
/// Restore them with
/// [`IncrementalFstSet::from_data`](crate::IncrementalFstSet::from_data) and
/// [`FstConfigOptions::with_initial_buffer`](crate::FstConfigOptions::with_initial_buffer).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
#[cfg_attr(feature = "serde", derive(Serialize, Deserialize))]
pub struct SetBufferSnapshot {
    buffer: CompactArenaSet,
}

impl SetBufferSnapshot {
    pub fn new(buffer: CompactArenaSet) -> Self {
        Self { buffer }
    }

    pub fn buffer(&self) -> &CompactArenaSet {
        &self.buffer
    }

    /// Takes the buffer out, ready for
    /// [`FstConfigOptions::with_initial_buffer`](crate::FstConfigOptions::with_initial_buffer).
    pub fn into_buffer(self) -> CompactArenaSet {
        self.buffer
    }
}

impl From<CompactArenaSet> for SetBufferSnapshot {
    fn from(buffer: CompactArenaSet) -> Self {
        Self { buffer }
    }
}
