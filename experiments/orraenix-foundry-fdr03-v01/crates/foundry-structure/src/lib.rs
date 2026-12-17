pub mod chunks;
pub mod incremental;
pub mod references;
pub mod storage;
pub mod symbols;

pub use chunks::{CHUNK_FLAG_HAS_DOC, CHUNK_FLAG_SYNTAX_FALLBACK, ChunkRecord, StructuralChunk, build_structural_chunks};
pub use incremental::{ContentTask, CorpusIndexReport, StructurePipeline};
pub use references::{ReferenceRecord, RelationCandidateRecord};
pub use storage::{
    MappedPack, PackStats, PackedContentEntry, PackedContentView, StructurePackBuilder,
    StructureStore,
};
pub use symbols::{DocSpanRecord, NONE_ID, StringInterner, StringSpan, SymbolRecord};
