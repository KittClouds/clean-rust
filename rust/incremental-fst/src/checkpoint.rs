use crate::core::FstBytes;
use crate::map::CompactArenaMap;
use crate::set::CompactArenaSet;
use fst::raw::Fst;

/// A coherent capture of one set or map.
///
/// The base bytes, the mutation buffer and the revision are taken together under one read
/// lock, so no rebuild can land between them. This is the supported way to persist state:
/// the older pair of calls, `persisted_fst_as_bytes` and `buffers_snapshot`, can straddle a
/// rebuild and lose a mutation.
///
/// A checkpoint is immutable and holds no lock. It shares the base FST with the container it
/// came from rather than copying it.
#[derive(Clone)]
pub struct Checkpoint<B> {
    generation: u64,
    revision: u64,
    base: Fst<FstBytes>,
    buffer: B,
}

/// A checkpoint of an [`IncrementalFstSet`](crate::IncrementalFstSet).
pub type SetCheckpoint = Checkpoint<CompactArenaSet>;

/// A checkpoint of an [`IncrementalFstMap`](crate::IncrementalFstMap).
pub type MapCheckpoint = Checkpoint<CompactArenaMap>;

impl<B> Checkpoint<B> {
    pub(crate) fn new(generation: u64, revision: u64, base: Fst<FstBytes>, buffer: B) -> Self {
        Self {
            generation,
            revision,
            base,
            buffer,
        }
    }

    /// Number of rebuilds the container had completed when the checkpoint was taken.
    pub fn generation(&self) -> u64 {
        self.generation
    }

    /// The container's change counter when the checkpoint was taken. It strictly increases
    /// with every change to the buffer or the base.
    pub fn revision(&self) -> u64 {
        self.revision
    }

    /// The persisted FST bytes. They load with `fst::Set::new` or `fst::Map::new`.
    pub fn base_bytes(&self) -> &[u8] {
        self.base.as_bytes()
    }

    /// The mutations not yet folded into the base.
    pub fn buffer(&self) -> &B {
        &self.buffer
    }

    pub(crate) fn into_parts(self) -> (Fst<FstBytes>, B) {
        (self.base, self.buffer)
    }
}
